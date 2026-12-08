<#
.SYNOPSIS
    Lance le test de charge k6 (étape 13) et range le résultat dans docs\preuves\charge.txt.

.DESCRIPTION
    Sans droits administrateur. Prérequis : preparer-comptes-charge.ps1 (comptes fictifs + mot de passe), k6 dans
    D:\oliveconnect\outils\k6. Ouvrir Grafana (tableau « API » et « Serveur ») pendant le test.
    1. Lit le mot de passe des comptes fictifs (jamais affiché) et lance deploiement\k6\test-charge.js.
    2. Compte, dans les journaux de Nginx, les réponses servies par le cache (cache=HIT) et les refus 429 pendant le test.
    3. Relève le processeur et la mémoire du serveur pendant le test dans Prometheus (si disponible).
    4. Écrit le résumé dans docs\preuves\charge.txt (et le détail JSON dans docs\preuves\charge-resume.json).
    -SupprimerComptes retire les comptes fictifs à la fin.
#>
param(
    [string]$Palier = '2m',
    [switch]$SupprimerComptes
)
$ErrorActionPreference = 'Stop'
$depot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$k6 = 'D:\oliveconnect\outils\k6\k6.exe'
$fichierMotDePasse = 'C:\oliveconnect\secrets\essai-charge.env'
if (-not (Test-Path $fichierMotDePasse)) { throw "Comptes fictifs absents : lancer d'abord preparer-comptes-charge.ps1." }
$preuves = Join-Path $depot 'docs\preuves'
$sortie = Join-Path $preuves 'charge.txt'
$json = Join-Path $preuves 'charge-resume.json'

$debut = Get-Date
$env:MOT_DE_PASSE = ((Get-Content $fichierMotDePasse -Raw) -split '=', 2)[1].Trim()
$env:K6_NO_USAGE_REPORT = 'true'
try {
    & $k6 run --quiet -e PALIER=$Palier --summary-export $json (Join-Path $depot 'deploiement\k6\test-charge.js') 2>&1 |
        Tee-Object -Variable resultat | Out-Host
    $codeK6 = $LASTEXITCODE
} finally { Remove-Item Env:\MOT_DE_PASSE }
$fin = Get-Date

# Journaux de Nginx sur la période du test
$lignes = Get-ChildItem C:\oliveconnect\logs\nginx -Filter '*-access.log' | ForEach-Object {
    $flux = [IO.FileStream]::new($_.FullName, 'Open', 'Read', 'ReadWrite, Delete'); $l = [IO.StreamReader]::new($flux)
    while ($null -ne ($x = $l.ReadLine())) { $x }; $l.Dispose()
} | Where-Object {
    $m = [regex]::Match($_, '\[(?<d>[^\]]+)\]'); $m.Success -and ([datetime]$m.Groups['d'].Value) -ge $debut -and ([datetime]$m.Groups['d'].Value) -le $fin
}
$hit = @($lignes | Where-Object { $_ -match 'cache=HIT' }).Count
$miss = @($lignes | Where-Object { $_ -match 'cache=(MISS|EXPIRED)' }).Count
$bypass = @($lignes | Where-Object { $_ -match 'cache=BYPASS' }).Count
$r429 = @($lignes | Where-Object { $_ -match 'statut=429' }).Count
$r5xx = @($lignes | Where-Object { $_ -match 'statut=5\d\d' }).Count

# Ressources du serveur pendant le test (Prometheus)
$ressources = ''
try {
    $duree = [int]($fin - $debut).TotalSeconds
    $q = { param($expr) (Invoke-RestMethod ("http://127.0.0.1:9090/api/v1/query?query=" + [uri]::EscapeDataString($expr)) -TimeoutSec 5).data.result[0].value[1] }
    $cpuMax = & $q "max_over_time((100 - avg(rate(windows_cpu_time_seconds_total{mode=`"idle`"}[1m])) * 100)[${duree}s:15s])"
    $cpuApi = & $q "max_over_time((process_cpu_usage{job=`"oliveconnect-api`"} * 100)[${duree}s:15s])"
    $tas = & $q "max_over_time(sum(jvm_memory_used_bytes{job=`"oliveconnect-api`",area=`"heap`"})[${duree}s:15s])"
    $ressources = "processeur du serveur au plus {0:N0} % ; processeur de l'API au plus {1:N0} % ; mémoire Java (tas) au plus {2:N0} Mo" -f [double]$cpuMax, [double]$cpuApi, ([double]$tas / 1MB)
} catch { $ressources = 'Prometheus indisponible : pas de relevé des ressources' }

$texte = @(
    "# Test de charge d'OliveConnect (k6) — $(Get-Date $debut -Format 'yyyy-MM-dd HH:mm') à $(Get-Date $fin -Format 'HH:mm')"
    "# 100 utilisateurs connectés simultanés (montée 30 s, palier $Palier) + 20 visiteurs HTTPS, lancé sur le serveur lui-même"
    ''
) + ($resultat | ForEach-Object { "$_" } | Where-Object { $_ -notmatch '^\s*$|^\s*(execution|script|output|scenarios|\*)' -or $_ -match '█|✓|✗' }) + @(
    ''
    "## Côté Nginx pendant le test"
    "   réponses de l'API servies par le cache (HIT) : $hit ; allées jusqu'à l'API (MISS/EXPIRED) : $miss ; requêtes avec jeton, qui contournent le cache par conception (BYPASS) : $bypass"
    "   refus par limitation de débit (429) : $r429 ; erreurs serveur (5xx) : $r5xx"
    "## Côté serveur (Prometheus)"
    "   $ressources"
    ''
    "Résultat k6 : $(if ($codeK6 -eq 0) { 'tous les seuils sont respectés' } else { "seuils NON respectés (code $codeK6)" })"
)
$texte | Set-Content $sortie -Encoding utf8NoBOM
Write-Host "`nRésumé enregistré dans $sortie"
if ($SupprimerComptes) { & (Join-Path $PSScriptRoot 'preparer-comptes-charge.ps1') -Supprimer }
exit $codeK6
