# Installer OliveConnect sur un autre PC Windows

Procédure complète, depuis un PC Windows 10/11 vide, pour qu'un membre de l'équipe la suive sans aide. Le détail et la
justification de chaque choix sont dans [`07-plan-deploiement.md`](07-plan-deploiement.md) ; l'usage quotidien et la
démonstration dans [`08-guide-demarrage-et-demonstration.md`](08-guide-demarrage-et-demonstration.md).

Compter environ 1 h 30 (hors téléchargements). « (admin) » = PowerShell 7 ouvert **en tant qu'administrateur**.
Lancer les scripts avec `pwsh -NoProfile -File <script>` (depuis `cmd`, un `.ps1` seul s'ouvre dans le Bloc-notes).

## 1. Prérequis

| Logiciel | Version utilisée | Remarque |
|---|---|---|
| PowerShell 7 (`pwsh`) | 7.5 | `winget install Microsoft.PowerShell` |
| Git pour Windows | 2.x | fournit aussi `openssl` pour `verifier-securite.ps1` |
| JDK 21 | 21 | dans `C:\Program Files\Java\jdk-21` (pas seulement le raccourci « javapath ») |
| Node.js | 22 ou plus | construction d'Angular |
| MongoDB Community Server | 7.0 | installé **en service Windows** |
| MongoDB Shell (`mongosh`) | 2.x | scripts de sauvegarde et de test |

Téléchargés en zip (sommes SHA-256 vérifiées) et rangés dans `C:\oliveconnect\outils\` :
Nginx pour Windows 1.30 (`nginx\`), WinSW 2.12 (`winsw\WinSW-x64.exe`), mkcert 1.4.4 (`mkcert\`), MongoDB Database Tools
100.x (`mongodb-database-tools\`), ngrok 3 (`ngrok\`), Prometheus 3 (`prometheus\`), blackbox_exporter
(`blackbox_exporter\`), windows_exporter (`windows_exporter\`). Grafana 13 (zip OSS) et k6 vont dans
`D:\oliveconnect\outils\` (ou ailleurs si C: a de la place : adapter `custom.ini`, `grafana.xml` et `installer-supervision.ps1`).

Si un autre programme utilise déjà le port **8081** (ex. Oracle : `netstat -ano | findstr :8081`), ce n'est pas
bloquant : l'API écoute sur `127.0.0.1:8081` ; toujours écrire `127.0.0.1:8081`, jamais `localhost:8081`.

## 2. Dossiers et code

```powershell
git clone https://github.com/majdch22/OliveConnect.git D:\OliveConnect
cd D:\OliveConnect
New-Item -ItemType Directory -Force C:\oliveconnect\api, C:\oliveconnect\web, C:\oliveconnect\outils, C:\oliveconnect\logs, C:\oliveconnect\sauvegardes, C:\oliveconnect\certificats, C:\oliveconnect\secrets
```

## 3. Base de données (admin)

```powershell
pwsh -NoProfile -File deploiement\scripts\proteger-mongodb.ps1
```
Crée les comptes `administrateur`, `oliveconnect` (l'API), `sauvegarde`, `developpement` avec des mots de passe tirés au
hasard (dans `C:\oliveconnect\secrets\mongodb.env`), active l'authentification et redémarre MongoDB.

## 4. Construction et API (admin)

```powershell
pwsh -NoProfile -File deploiement\scripts\construire.ps1
pwsh -NoProfile -File deploiement\scripts\installer-api.ps1 -AdresseIp <adresse IP du PC>
```
`installer-api.ps1` demande l'e-mail et le mot de passe du premier administrateur de l'application (saisie masquée),
tire au hasard le secret des jetons, remplit `deploiement\services\oliveconnect-api.xml` et installe le service
`oliveconnect-api`. Contrôle : `curl.exe http://127.0.0.1:8081/actuator/health` → `{"status":"UP"}`.

## 5. Certificat HTTPS (admin)

```powershell
C:\oliveconnect\outils\mkcert\mkcert.exe -install
C:\oliveconnect\outils\mkcert\mkcert.exe -cert-file C:\oliveconnect\certificats\oliveconnect.pem -key-file C:\oliveconnect\certificats\oliveconnect-key.pem oliveconnect.local localhost 127.0.0.1 <adresse IP du PC>
Copy-Item "$(C:\oliveconnect\outils\mkcert\mkcert.exe -CAROOT)\rootCA.pem" C:\oliveconnect\certificat-racine-oliveconnect.crt
```
La racine (`certificat-racine-oliveconnect.crt`, partie publique) s'installe sur les téléphones de démonstration.
`rootCA-key.pem` ne quitte **jamais** le PC.

## 6. Nginx (admin)

```powershell
pwsh -NoProfile -File deploiement\scripts\installer-nginx.ps1 -AdresseIp <adresse IP du PC>
```
Copie la configuration, la valide (`nginx -t`), ajoute `oliveconnect.local` au fichier `hosts`, installe le service.
Contrôle : `https://oliveconnect.local` s'ouvre avec le cadenas.

## 7. Accès public ngrok (admin, facultatif)

Dans une fenêtre **normale** : `C:\oliveconnect\outils\ngrok\ngrok.exe config add-authtoken <jeton du compte d'équipe>`
(le jeton ne s'écrit nulle part ailleurs). Puis (admin) :
```powershell
pwsh -NoProfile -File deploiement\scripts\installer-ngrok.ps1 -Domaine <domaine>.ngrok-free.dev
pwsh -NoProfile -File deploiement\scripts\installer-api.ps1 -Reinstaller -DomaineNgrok <domaine>.ngrok-free.dev
```

## 8. Pare-feu, sauvegardes, journaux (admin)

```powershell
pwsh -NoProfile -File deploiement\scripts\configurer-pare-feu.ps1 -ReseauPrive
pwsh -NoProfile -File deploiement\scripts\copier-sauvegardes.ps1 -InstallerTache -Destination <disque externe ou dossier synchronisé>
pwsh -NoProfile -File deploiement\scripts\tourner-journaux-nginx.ps1 -InstallerTache
```

## 9. Supervision (admin)

```powershell
pwsh -NoProfile -File deploiement\scripts\installer-supervision.ps1
```
Grafana : http://127.0.0.1:3000, utilisateur `admin`, mot de passe dans `C:\oliveconnect\secrets\grafana-admin.txt`.

## 10. Vérifier

```powershell
pwsh -NoProfile -File deploiement\scripts\etat-serveur.ps1
pwsh -NoProfile -File deploiement\scripts\verifier-securite.ps1
pwsh -NoProfile -File deploiement\scripts\verifier-performance.ps1
pwsh -NoProfile -File deploiement\scripts\tester-restauration.ps1 -NouvelleSauvegarde
```

## Mettre à jour l'application

```powershell
git pull
pwsh -NoProfile -File deploiement\scripts\construire.ps1          # (admin) arrête l'API, copie, redémarre
pwsh -NoProfile -File deploiement\scripts\recharger-nginx.ps1     # (admin) seulement si deploiement\nginx a changé
```

## Restaurer une sauvegarde

1. Choisir le fichier : `C:\oliveconnect\sauvegardes\oliveconnect-AAAAMMJJ-HHMMSS.archive.gz` (ou sa copie externe).
2. Essai sans risque dans une base à part : `tester-restauration.ps1` (compare toutes les collections).
3. Restauration réelle (admin, API arrêtée) :
   ```powershell
   Stop-Service oliveconnect-api
   C:\oliveconnect\outils\mongodb-database-tools\bin\mongorestore.exe --uri "<MONGO_URI_SAUVEGARDE de mongodb.env>" --gzip --archive=<fichier> --drop
   Expand-Archive <fichier>.photos.zip C:\oliveconnect\uploads\signalements -Force
   Start-Service oliveconnect-api
   ```

## Dépannage

| Symptôme | Cause probable | Solution |
|---|---|---|
| `nginx -t` en échec | erreur de syntaxe, certificat absent | lire le message (fichier et ligne) ; `recharger-nginx.ps1` remet l'ancienne configuration tout seul |
| Le service `oliveconnect-api` ne démarre pas | MongoDB arrêté, mot de passe changé, Java introuvable | `C:\oliveconnect\logs\api\service\*.err.log` et `oliveconnect.log` ; `Start-Service MongoDB` ; relancer `installer-api.ps1 -Reinstaller` |
| `localhost:8081` répond autre chose | un autre programme (Oracle) écoute sur `[::]:8081` | utiliser `127.0.0.1:8081` |
| Page 502 / 50x | API arrêtée ou en démarrage (~20 s) | `Get-Service oliveconnect-api`, attendre, journal de l'API |
| Certificat refusé sur un téléphone | racine mkcert non installée, ou adresse IP absente du certificat | installer `certificat-racine-oliveconnect.crt` ; refaire le certificat avec la nouvelle IP (étape 5) |
| Page d'avertissement ngrok | offre gratuite | cliquer « Visit Site » une fois (les sondes envoient `ngrok-skip-browser-warning`) |
| Notifications en direct absentes par ngrok | domaine absent de `ORIGINES_AUTORISEES` | `installer-api.ps1 -Reinstaller -DomaineNgrok <domaine>` |
| Page sans styles, erreur « Content-Security-Policy » dans la console | script ou style externe ajouté au front | l'héberger localement ou l'ajouter à `securite-entetes.conf`, puis `recharger-nginx.ps1` |
| 429 « Trop de requêtes » pendant un essai | limitation de débit (S2) | attendre 1 minute ; pour un test de charge, voir `deploiement/k6/test-charge.js` |
| Téléphone du Wi-Fi qui n'arrive pas au site | réseau « Public » ou pare-feu | `configurer-pare-feu.ps1 -ReseauPrive` |
| Grafana vide | Prometheus arrêté | http://127.0.0.1:9090/targets ; `Restart-Service prometheus` |
| `mongodump` « not authorized » sur `system.buckets` | rôles des séries temporelles | `ajuster-roles-mongodb.ps1` |
