<#
.SYNOPSIS
    Crée (ou supprime avec -Supprimer) les comptes fictifs du test de charge (étape 13 du plan de déploiement).

.DESCRIPTION
    Sans droits administrateur (le compte Windows doit pouvoir lire C:\oliveconnect\secrets\mongodb.env).
    - -Nombre comptes « agriculteur » actifs, faciles à reconnaître et à retirer : e-mail essai.charge.NNN@essai-charge.invalid
      (domaine réservé, qui ne peut appartenir à personne), téléphone +2165999NNNN, nom « Essai charge NNN ».
    - Un mot de passe tiré au hasard, commun à ces comptes, écrit dans C:\oliveconnect\secrets\essai-charge.env (jamais
      affiché, jamais dans git) ; il est chiffré avec BCrypt, comme ceux de l'application (classe BCrypt de Spring
      Security, lancée par jshell).
    - Les comptes sont insérés avec le compte MongoDB de l'application (readWrite sur la base de production).
    -Supprimer retire tous les comptes @essai-charge.invalid et le fichier du mot de passe : à faire juste après le test.
#>
param(
    [int]$Nombre = 100,
    [string]$Racine = 'C:\oliveconnect',
    [switch]$Supprimer
)
$ErrorActionPreference = 'Stop'
$mongosh = (Get-Command mongosh -ErrorAction SilentlyContinue).Source
if (-not $mongosh) { throw 'mongosh introuvable.' }
$secrets = @{}
Get-Content (Join-Path $Racine 'secrets\mongodb.env') | Where-Object { $_ -match '^[A-Z_]+=' } |
    ForEach-Object { $cle, $valeur = $_ -split '=', 2; $secrets[$cle] = $valeur }
$uri = $secrets['MONGO_URI_PRODUCTION']
$fichierMotDePasse = Join-Path $Racine 'secrets\essai-charge.env'

if ($Supprimer) {
    $n = & $mongosh $uri --quiet --eval "print(db.utilisateurs.deleteMany({ email: /@essai-charge\.invalid$/ }).deletedCount)"
    Remove-Item $fichierMotDePasse -ErrorAction SilentlyContinue
    Write-Host "$n compte(s) du test de charge supprimé(s)." -ForegroundColor Green
    return
}

# Mot de passe tiré au hasard, chiffré avec BCrypt (coût 10, comme BCryptPasswordEncoder par défaut)
$octets = [byte[]]::new(18); [Security.Cryptography.RandomNumberGenerator]::Fill($octets)
$motDePasse = 'Ch' + [Convert]::ToBase64String($octets).Replace('+', 'x').Replace('/', 'y') + '7!'
$jar = Get-ChildItem "$env:USERPROFILE\.m2\repository\org\springframework\security\spring-security-crypto" -Recurse -Filter *.jar |
    Sort-Object { [version]($_.Directory.Name -replace '[^\d.]', '') } | Select-Object -Last 1
if (-not $jar) { throw 'spring-security-crypto introuvable dans le dépôt Maven local (construire le backend une fois).' }
$java = Join-Path $env:TEMP 'oliveconnect-bcrypt.jsh'
@"
System.out.println(org.springframework.security.crypto.bcrypt.BCrypt.hashpw(System.getenv("MDP_ESSAI"), org.springframework.security.crypto.bcrypt.BCrypt.gensalt(10)));
/exit
"@ | Set-Content $java -Encoding ascii
$env:MDP_ESSAI = $motDePasse
$empreinte = (& jshell --class-path $jar.FullName -q $java 2>$null | Where-Object { $_ -match '^\$2[aby]\$10\$' } | Select-Object -First 1)
Remove-Item Env:\MDP_ESSAI; Remove-Item $java
if (-not $empreinte) { throw 'Le chiffrement BCrypt a échoué (jshell).' }

$script = @"
const maintenant = new Date(), docs = [];
for (let i = 1; i <= $Nombre; i++) {
  const n = String(i).padStart(3, '0');
  docs.push({ _class: 'tn.oliveconnect.utilisateur.Utilisateur', nom: 'charge ' + n, prenom: 'Essai',
    email: 'essai.charge.' + n + '@essai-charge.invalid', telephone: '+2165999' + String(i).padStart(4, '0'),
    motDePasse: '$empreinte', motDePasseProvisoire: false, role: 'AGRICULTEUR', statut: 'ACTIF',
    agriculteur: { delegation: 'SFAX_SUD', numeroAdherent: 'ESSAI-' + n, dateAcceptationConditions: maintenant },
    tentativesEchouees: 0, visiteGuideeTerminee: true, dateCreation: maintenant });
}
db.utilisateurs.deleteMany({ email: /@essai-charge\.invalid$/ });
print(db.utilisateurs.insertMany(docs).insertedIds ? docs.length : 0);
"@
$cree = & $mongosh $uri --quiet --eval $script
Set-Content -Path $fichierMotDePasse -Value "MDP_ESSAI_CHARGE=$motDePasse" -NoNewline -Encoding ascii
icacls $fichierMotDePasse /inheritance:r /grant:r "*S-1-5-32-544:F" "*S-1-5-18:F" "${env:USERNAME}:F" | Out-Null
$motDePasse = $null
Write-Host "$cree compte(s) de test créé(s) (essai.charge.001 à $('{0:000}' -f $Nombre) @essai-charge.invalid) ; mot de passe dans $fichierMotDePasse." -ForegroundColor Green
Write-Host 'Après le test : preparer-comptes-charge.ps1 -Supprimer'
