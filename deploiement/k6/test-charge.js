// Test de charge d'OliveConnect (étape 13 du plan de déploiement) — k6.
//
// Exigence : 100 utilisateurs connectés en même temps, chaque réponse en moins de 10 s.
// Lancement (voir deploiement/scripts/lancer-test-charge.ps1, qui prépare les variables) :
//   k6 run -e MOT_DE_PASSE=… deploiement/k6/test-charge.js
//
// Deux populations, en parallèle :
//  1. « utilisateurs » : 100 agriculteurs (comptes fictifs essai.charge.NNN@essai-charge.invalid, préparés par
//     preparer-comptes-charge.ps1). Chacun se connecte une fois, puis enchaîne les écrans de son espace : profil,
//     ses demandes, liste des variétés, compteur de notifications, carte publique ; pause de 1 à 3 s entre deux tours
//     (temps de lecture d'un vrai utilisateur). Ils passent par l'entrée de Nginx réservée au tunnel ngrok
//     (127.0.0.1:8088) avec une adresse d'origine différente par utilisateur (X-Forwarded-For, prise en compte par
//     real_ip) : la limitation de débit de Nginx (S2) s'applique à chacun comme à 100 personnes réelles, au lieu de
//     bloquer « une seule adresse » qui enverrait tout. Chaîne testée : Nginx → API → MongoDB.
//  2. « navigateurs » : 20 visiteurs qui chargent la page d'accueil en HTTPS (TLS, HTTP/2, gzip, fichiers statiques).
//
// Seuils (étape 13) : 95 % des requêtes en moins de 1 s, aucune au-delà de 10 s, moins de 1 % d'erreurs.
import http from 'k6/http';
import { check, sleep, group } from 'k6';
import { Counter } from 'k6/metrics';

const ENTREE_API = __ENV.ENTREE_API || 'http://127.0.0.1:8088';
const HOTE_PUBLIC = __ENV.HOTE_PUBLIC || 'brentley-vasoinhibitory-together.ngrok-free.dev';
const SITE_HTTPS = __ENV.SITE_HTTPS || 'https://oliveconnect.local';
const MOT_DE_PASSE = __ENV.MOT_DE_PASSE;
const NB_COMPTES = parseInt(__ENV.NB_COMPTES || '100', 10);
const PALIER = __ENV.PALIER || '2m';

const refusLimitation = new Counter('refus_limitation_429');
const cacheHit = new Counter('cache_nginx_hit');

export const options = {
  scenarios: {
    utilisateurs: {
      executor: 'ramping-vus',
      exec: 'utilisateur',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 100 },   // montée à 100 utilisateurs simultanés
        { duration: PALIER, target: 100 },  // palier
        { duration: '10s', target: 0 },
      ],
      gracefulRampDown: '10s',
    },
    navigateurs: {
      executor: 'constant-vus',
      exec: 'navigateur',
      vus: 20,
      duration: '2m40s',
    },
  },
  thresholds: {
    'http_req_duration': ['p(95)<1000', 'max<10000'],
    'http_req_duration{scenario:utilisateurs}': ['p(95)<1000'],
    'http_req_duration{scenario:navigateurs}': ['p(95)<1000'],
    'http_req_failed': ['rate<0.01'],
    'checks': ['rate>0.99'],
  },
  summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
};

export function setup() {
  if (!MOT_DE_PASSE) throw new Error('Variable MOT_DE_PASSE absente (lancer-test-charge.ps1 la fournit).');
  const accueil = http.get(`${SITE_HTTPS}/`);
  const main = (accueil.body.match(/main-[A-Z0-9]+\.js/) || [])[0];
  const styles = (accueil.body.match(/styles-[A-Z0-9]+\.css/) || [])[0];
  return { main, styles };
}

// Une adresse d'origine fictive par utilisateur (plage 198.18.0.0/15, réservée aux tests de performance)
function adresse() {
  return `198.18.${Math.floor(__VU / 250)}.${(__VU % 250) + 1}`;
}
function entetes(jeton) {
  const h = { Host: HOTE_PUBLIC, 'X-Forwarded-For': adresse(), 'Accept-Encoding': 'gzip' };
  if (jeton) h.Authorization = `Bearer ${jeton}`;
  return { headers: h };
}
function noter(reponse) {
  if (reponse.status === 429) refusLimitation.add(1);
  if (reponse.headers['X-Cache-Statut'] === 'HIT') cacheHit.add(1);
}

let jeton = null;   // propre à chaque utilisateur virtuel (une connexion, puis réutilisation du jeton)

export function utilisateur() {
  if (!jeton) {
    group('connexion', () => {
      const numero = String(((__VU - 1) % NB_COMPTES) + 1).padStart(3, '0');
      const r = http.post(`${ENTREE_API}/api/connexion`,
        JSON.stringify({ identifiant: `essai.charge.${numero}@essai-charge.invalid`, motDePasse: MOT_DE_PASSE }),
        { headers: { ...entetes().headers, 'Content-Type': 'application/json' }, tags: { ecran: 'connexion' } });
      noter(r);
      check(r, { 'connexion réussie': (x) => x.status === 200 && !!x.json('jeton') });
      if (r.status === 200) jeton = r.json('jeton');
    });
    if (!jeton) { sleep(2); return; }
  }
  group('espace agriculteur', () => {
    for (const [ecran, chemin] of [
      ['profil', '/api/profil'],
      ['demandes', '/api/agriculteur/demandes'],
      ['varietes', '/api/listes/varietes'],
      ['notifications', '/api/notifications/nombre-non-lues'],
      ['carte publique', '/api/public/vergers'],
    ]) {
      const r = http.get(`${ENTREE_API}${chemin}`, { ...entetes(jeton), tags: { ecran } });
      noter(r);
      check(r, { [`${ecran} : 200`]: (x) => x.status === 200 });
    }
  });
  sleep(1 + Math.random() * 2);
}

export function navigateur(donnees) {
  group('page d\'accueil (HTTPS)', () => {
    const requetes = [['GET', `${SITE_HTTPS}/`, null, { tags: { ecran: 'accueil' } }]];
    if (donnees.main) requetes.push(['GET', `${SITE_HTTPS}/${donnees.main}`, null, { tags: { ecran: 'main.js' } }]);
    if (donnees.styles) requetes.push(['GET', `${SITE_HTTPS}/${donnees.styles}`, null, { tags: { ecran: 'styles.css' } }]);
    for (const r of http.batch(requetes)) {
      check(r, { 'fichier statique : 200': (x) => x.status === 200 });
    }
  });
  sleep(2 + Math.random() * 3);
}
