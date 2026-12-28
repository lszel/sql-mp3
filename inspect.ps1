param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    $file = Get-Item -LiteralPath $Path
    $folder = $file.Directory.Name
    if ($folder -notin @("examples","mp3") -or $file.Directory.Parent.FullName -ne $PSScriptRoot) { throw "Place MP3 in examples/ or mp3/" }
    docker compose up -d --wait
    if ($LASTEXITCODE) { throw 'Database startup failed' }
    docker compose exec -T db psql -X -U postgres -d mp3 -v ON_ERROR_STOP=1 -v "filename=$folder/$($file.Name)" -f /mp3/sql/mp3.sql -f /mp3/sql/inspect.sql
    if ($LASTEXITCODE) { throw 'MP3 analysis failed' }
} finally { Pop-Location }
