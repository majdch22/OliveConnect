# Déploiement d'OliveConnect

Configuration complète de l'hébergement d'OliveConnect sur un PC Windows, **sans Docker**, avec **Nginx en proxy
inverse**. Aucun secret dans ce dossier : les mots de passe et jetons sont écrits par les scripts d'installation dans
`C:\oliveconnect\secrets` (accès SYSTEM et administrateurs seulement).

- Plan pas à pas, avec les résultats de chaque étape : [`docs/07-plan-deploiement.md`](../docs/07-plan-deploiement.md)
- Installation sur un autre PC : [`docs/09-installation.md`](../docs/09-installation.md)
- Démarrage quotidien et démonstration : [`docs/08-guide-demarrage-et-demonstration.md`](../docs/08-guide-demarrage-et-demonstration.md)
- Preuves (sorties des scripts de vérification) : [`docs/preuves/`](../docs/preuves)

## Architecture

```
                         Internet                                  Réseau local (Wi-Fi « Privé »)
                             │                                                │
              https://…ngrok-free.dev                    https://oliveconnect.local · https://192.168.1.52
                             │                                                │
                    serveurs de ngrok                              pare-feu Windows : 80/443 → nginx.exe
                             │ tunnel SORTANT (aucun port ouvert sur la box)   │
┌────────────────────────────┼────────────────────────────────────────────────┼───────────────────────────────┐
│ PC serveur                 ▼                                                ▼                               │
│                 agent ngrok (service)                        Nginx 1.30 (service) — 0.0.0.0:80 / :443        │
│                             └──────────► 127.0.0.1:8088 ───► │ hôtes virtuels : défaut (444) · redirection 301 │
│                                         (hôte virtuel ngrok) │ · HTTPS local · entrée ngrok                    │
│                                                              │ fichiers d'Angular (C:\oliveconnect\web)        │
│                                                              │ /api/ et /ws ──► proxy_pass                     │
│                                                              ▼                                                  │
│                                  API Spring Boot (service) — 127.0.0.1:8081 ──► MongoDB 7 — 127.0.0.1:27017    │
│                                                                                (authentification, 4 comptes)   │
│  Supervision (services, 127.0.0.1) : windows_exporter :9182 · blackbox_exporter :9115 · Prometheus :9090       │
│                                      · Grafana :3000 — sauvegardes : mongodump 3 h, copie 3 h 30                │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

Seul Nginx est joignable depuis le réseau. L'API, MongoDB, l'entrée du tunnel et la supervision n'écoutent que sur
`127.0.0.1`, et le pare-feu bloque en plus leurs ports.

## Mesures de sécurité (exigence : au moins 3)

| | Mesure | Configuration | Pourquoi | Preuve |
|---|---|---|---|---|
| S1 | HTTPS obligatoire : TLS 1.2 / 1.3 seulement, redirection 301, HSTS | [`nginx.conf` L109](nginx/nginx.conf#L109), [L99](nginx/nginx.conf#L99), [`securite-entetes.conf` L8](nginx/securite-entetes.conf#L8) | mots de passe et positions GPS chiffrés ; le GPS du navigateur exige HTTPS ; TLS 1.0/1.1 sont cassés | TLS 1.0/1.1 refusés, 301, HSTS |
| S2 | Limitation de débit : 10 connexions / min, 10 requêtes d'API / s par adresse | [`nginx.conf` L47-48](nginx/nginx.conf#L47), [`oliveconnect-commun.conf` L48](nginx/oliveconnect-commun.conf#L48) | freine le devinage de mots de passe et les abus, avant même l'API | 6 passent puis 429 |
| S3 | Signature masquée (`server_tokens off`) | [`nginx.conf` L30](nginx/nginx.conf#L30) | ne pas donner la version exacte à qui cherche une faille connue | `Server: nginx` |
| S4 | Fichiers cachés et sensibles refusés (`.env`, `.git`, `*.log`, `*.map`, `*.pem`…) | [`oliveconnect-commun.conf` L18-19](nginx/oliveconnect-commun.conf#L18) | une copie accidentelle dans le dossier web ne doit rien exposer | 403 |
| S5 | `/actuator/` réservé au serveur (`allow 127.0.0.1; deny all`), fermé par ngrok | [`nginx.conf` L117](nginx/nginx.conf#L117), [L135](nginx/nginx.conf#L135) | mesures internes de l'API | 403 depuis le réseau et Internet |
| S6 | Hôte par défaut qui ferme la connexion (`return 444`) | [`nginx.conf` L84-90](nginx/nginx.conf#L84) | ignore les robots qui visent l'adresse IP avec un nom quelconque | connexion fermée |
| S7 | En-têtes de sécurité (CSP, X-Frame-Options, nosniff, Referrer-Policy…), taille des envois limitée à 6 Mo | [`securite-entetes.conf`](nginx/securite-entetes.conf), [`nginx.conf` L33](nginx/nginx.conf#L33) | limite l'impact d'une injection de script, interdit l'intégration dans un cadre | 413 au-delà de 6 Mo |

Tout se rejoue avec [`scripts/verifier-securite.ps1`](scripts/verifier-securite.ps1) → [`docs/preuves/securite.txt`](../docs/preuves/securite.txt) (37 vérifications).
En plus de Nginx : MongoDB avec authentification et comptes à rôles séparés, pare-feu
([`configurer-pare-feu.ps1`](scripts/configurer-pare-feu.ps1)), secrets hors du dépôt, interface d'inspection de ngrok désactivée.

## Mesures de performance (exigence : au moins 3)

| | Mesure | Configuration | Pourquoi | Preuve |
|---|---|---|---|---|
| P1 | Cache du proxy inverse pour la carte publique (60 s) et les délégations (10 min), clé sans paramètres, copie servie si l'API tombe | [`oliveconnect-commun.conf` L56-65](nginx/oliveconnect-commun.conf#L56), [`nginx.conf` L66](nginx/nginx.conf#L66) | la page la plus vue ne sollicite ni l'API ni MongoDB ; continuité en cas de panne | MISS puis HIT, STALE API arrêtée |
| P2 | Compression gzip (niveau 5, à partir de 1 Ko) | [`nginx.conf` L53-54](nginx/nginx.conf#L53) | `main.js` 406 → 119 Ko (−71 %), `styles.css` 57 → 11 Ko (−81 %) : chargement plus rapide en 4G | tailles avant / après |
| P3 | Cache du navigateur : 1 an pour les fichiers à empreinte, 7 jours pour les images, `no-cache` pour `index.html` | [`oliveconnect-commun.conf` L28-37](nginx/oliveconnect-commun.conf#L28) | deuxième visite quasi instantanée, sans jamais servir une version périmée | `Cache-Control` |
| P4 | Connexions persistantes vers l'API (`keepalive 16`) | [`nginx.conf` L70-72](nginx/nginx.conf#L70) | pas de nouvelle connexion TCP par requête | connexions réutilisées |
| P5 | HTTP/2 | [`nginx.conf` L105](nginx/nginx.conf#L105) | plusieurs fichiers sur une seule connexion | `h2` |
| P6 | `open_file_cache` | [`nginx.conf` L61](nginx/nginx.conf#L61) | moins d'accès disque pour les fichiers statiques | — |

Se rejoue avec [`scripts/verifier-performance.ps1`](scripts/verifier-performance.ps1) → [`docs/preuves/performance.txt`](../docs/preuves/performance.txt).
Test de charge : [`k6/test-charge.js`](k6/test-charge.js) → [`docs/preuves/charge.txt`](../docs/preuves/charge.txt) —
100 utilisateurs connectés en même temps : 0 erreur, 95 % des réponses en moins de 15 ms, la plus lente en 2,8 s (exigence : moins de 10 s).

## Contenu du dossier

| Dossier | Contenu |
|---|---|
| [`nginx/`](nginx) | `nginx.conf` (contextes, 4 hôtes virtuels, zones de limitation, cache, upstream), `oliveconnect-commun.conf` (racine, emplacements, cache, API), `proxy-api.conf`, `securite-entetes.conf`, pages d'erreur `erreurs/` |
| [`services/`](services) | services Windows WinSW : API (modèle avec marques `{{…}}`), Nginx, supervision |
| [`ngrok/`](ngrok) | modèle de configuration du tunnel (sans jeton) |
| [`supervision/`](supervision) | Prometheus (`prometheus.yml`, `regles.yml`), sondes (`blackbox.yml`), Grafana (`custom.ini`, source de données et 3 tableaux provisionnés) |
| [`k6/`](k6) | test de charge |
| [`scripts/`](scripts) | installation, vérification, sauvegarde, journaux (voir ci-dessous) |
| [`variables.exemple.env`](variables.exemple.env) | variables de l'API, valeurs d'exemple |

| Script | Rôle | Droits |
|---|---|---|
| `proteger-mongodb.ps1`, `ajuster-roles-mongodb.ps1` | authentification MongoDB, comptes et rôles | admin |
| `construire.ps1` | compile l'API et Angular, copie dans `C:\oliveconnect` | admin (redémarre le service) |
| `installer-api.ps1`, `installer-nginx.ps1`, `installer-ngrok.ps1`, `installer-supervision.ps1` | services Windows | admin |
| `recharger-nginx.ps1` | `nginx -t` puis rechargement à chaud | admin |
| `configurer-pare-feu.ps1` | pare-feu Windows | admin |
| `ngrok-ouvrir.ps1`, `ngrok-fermer.ps1` | ouvre / ferme l'accès public | admin |
| `etat-serveur.ps1` | état de tout le déploiement en une commande | — |
| `verifier-securite.ps1`, `verifier-performance.ps1` | preuves S1–S7 et P1–P6 | — |
| `tester-restauration.ps1`, `copier-sauvegardes.ps1` | sauvegarde, restauration, copie hors du serveur | — (tâche : admin) |
| `tourner-journaux-nginx.ps1`, `analyser-journaux.ps1` | rotation et lecture des journaux | — (tâche : admin) |
| `preparer-comptes-charge.ps1`, `lancer-test-charge.ps1` | test de charge | — |
