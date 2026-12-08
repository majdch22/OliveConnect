# Répétition de la soutenance (étape 15)

Liste à dérouler la veille de la soutenance. La partie **automatique** a été rejouée le 2026-12-08 (résultats
ci-dessous) ; la partie **manuelle** demande l'équipe, un téléphone et un PC sur un autre réseau. Les commandes
quotidiennes et le déroulé de la démonstration sont dans
[`08-guide-demarrage-et-demonstration.md`](08-guide-demarrage-et-demonstration.md).

## 1. Partie automatique — faite le 2026-12-08

| Contrôle | Commande | Résultat |
|---|---|---|
| État de tout le déploiement | `etat-serveur.ps1` | **16 OK, 2 KO** : services, site, API, MongoDB, accès public, 8/8 cibles Prometheus, Grafana OK ; KO = alerte « DisquePresquePlein » et C: à 2 % libre (voir 3) |
| Sécurité S1–S7 | `verifier-securite.ps1` | **37/37 OK** → [`preuves/securite.txt`](preuves/securite.txt) |
| Performance P1–P6 | `verifier-performance.ps1` | MISS → HIT ; gzip −71 % / −81 % ; `Cache-Control` conformes ; 1 connexion vers l'API pour 30 requêtes ; HTTP/2 → [`preuves/performance.txt`](preuves/performance.txt) |
| Accès public (ngrok) | `curl` vers le domaine ngrok | `/` 200 · `/api/public/vergers` 200 · `/api/profil` 401 · `/actuator/health` 403 · `/.env` 403 |
| Sauvegarde et restauration | `tester-restauration.ps1 -NouvelleSauvegarde` | 20 collections identiques (étape 9) → [`preuves/sauvegarde.txt`](preuves/sauvegarde.txt) |
| 100 utilisateurs simultanés | `lancer-test-charge.ps1` | 0 % d'erreur, 95 % < 14 ms, max 2,8 s (étape 13) → [`preuves/charge.txt`](preuves/charge.txt) |

## 2. Partie manuelle — à faire par l'équipe

Avant tout : les commandes administrateur encore en attente (section 3) doivent être passées, sinon le redémarrage
ne relancera pas ngrok ni la supervision.

- [ ] **Redémarrer le PC**, puis `etat-serveur.ps1` : MongoDB, API, Nginx, ngrok, windows_exporter, blackbox_exporter,
      Prometheus, Grafana repartent seuls (aucune ligne « lancé à la main »).
- [ ] **Téléphone sur le Wi-Fi** (racine mkcert installée) : `https://oliveconnect.local` ou `https://192.168.1.52`,
      cadenas ; connexion avec chaque profil ; déclaration avec « Ma position » (le GPS exige HTTPS) et photo.
      📷 Capture 1.
- [ ] **Téléphone en 4G ou PC sur un autre réseau** : adresse ngrok, « Visit Site », connexion, notification en direct
      reçue pendant qu'un autre profil agit. 📷 Capture 4.
- [ ] **Parcours complet** : déclaration → validation → planification → départ → livraison → pesée → clôture.
- [ ] **Page Supervision** : composants au vert, sauvegarde de la nuit présente, lien « Ouvrir Grafana ».
- [ ] **Mesures en direct** : DevTools (Protocol `h2`, `Content-Encoding: gzip`, `X-Cache-Statut: HIT`) 📷 Capture 2 ;
      `/.env` → 403 et 11 connexions rapides → page « Trop de requêtes » 📷 Capture 3 ; résumé de
      `verifier-securite.ps1` 📷 Capture 5.
- [ ] **Essai de panne** (admin) : `Stop-Service oliveconnect-api`, attendre 2 min : frise rouge dans « Disponibilité »,
      alerte « ApiAbsente » dans Prometheus, carte publique toujours servie (STALE) ; `Start-Service oliveconnect-api`,
      retour au vert. 📷 Capture 6.
- [ ] **Grafana** (« Disponibilité », « Serveur », « API ») et **Prometheus** (`/targets`, `/alerts`) ouverts dans des
      onglets ; capture des tableaux pendant un test de charge 📷 Capture 7.
- [ ] **Données de démonstration** : décision à prendre par l'équipe (voir 4).
- [ ] Coller les captures 1 à 7 aux emplacements « [Capture n — …] » des sections 10 et 11 du rapport, exporter en PDF,
      déposer sur Classroom.
- [ ] **Après la soutenance** : `ngrok-fermer.ps1`.

## 3. Points ouverts

- **Commandes administrateur** encore à passer une fois (PowerShell 7 en administrateur, depuis le dossier du dépôt) :
  arrêter le ngrok lancé à la main puis `installer-ngrok.ps1 -Domaine …` ; `installer-api.ps1 -Reinstaller
  -DomaineNgrok …` ; `installer-supervision.ps1` ; `configurer-pare-feu.ps1 -ReseauPrive` ;
  `copier-sauvegardes.ps1 -InstallerTache` ; `tourner-journaux-nginx.ps1 -InstallerTache` ; `construire.ps1` (pour
  le 95e centile dans le tableau « API »). Détail : [`09-installation.md`](09-installation.md).
- **Espace disque sur C:** : 2 % libre. Le déploiement n'en est pas la cause (données de Prometheus et Grafana sur D:),
  mais une sauvegarde ou une mise à jour peut échouer si C: se remplit : libérer quelques Go avant la soutenance
  (Nettoyage de disque, dossier Téléchargements, fichiers temporaires).
- **Branche principale** : fusionner la pull request `feature/deploiement` avant la remise, pour que le correcteur voie
  `deploiement/nginx/` sur la page d'accueil du dépôt.

## 4. Données de démonstration

La base de production ne contient que le compte administrateur. Les comptes de démonstration du profil `dev` ont un
mot de passe connu et public dans le dépôt : ne pas les charger tels quels sur le serveur exposé par ngrok. Deux
possibilités sûres : créer à la main, depuis l'interface, un compte par profil avec des mots de passe propres à la
soutenance (et les supprimer après), ou ne charger les comptes de démonstration qu'avec ngrok fermé
(`ngrok-fermer.ps1`) et les supprimer avant de le rouvrir.
