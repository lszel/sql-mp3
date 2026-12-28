param(
    [Parameter(Mandatory,Position=0)][string]$Path,
    [ValidateRange(0,3600000)][int]$LimitMs=5000,
    [ValidateRange(1,16)][int]$Workers=8,
    [string]$OutFile,
    [switch]$NoScreen,
    [switch]$NoPlay
)
$ErrorActionPreference = 'Stop'
$file = Get-Item -LiteralPath $Path
$folder = $file.Directory.Name
if ($folder -notin @("examples","mp3") -or $file.Directory.Parent.FullName -ne $PSScriptRoot) {
    throw 'Place MP3 in examples/ or mp3/'
}
if ($OutFile) {
    $out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
    if ([IO.Path]::GetExtension($out) -ne '.wav' -or (Test-Path -LiteralPath $out)) {
        throw 'Choose a new .wav file'
    }
}
Push-Location $PSScriptRoot
try {
    docker compose up -d --wait
    if ($LASTEXITCODE) { throw 'PostgreSQL startup failed' }
    if (!$NoPlay -and !$OutFile) {
        & .\scripts\stream.ps1 -FileName "$folder/$($file.Name)" -LimitMs $LimitMs -Workers $Workers -NoScreen:$NoScreen
        return
    }
    $wav = docker compose exec -T -u postgres -e PGOPTIONS=-cclient_min_messages=warning db sh /mp3/sql/render.sh "$folder/$($file.Name)" $LimitMs $Workers
    if ($LASTEXITCODE -or !$wav) { throw 'Decoder failed' }
    $base64 = $wav -join ''
    if ($OutFile) { [IO.File]::WriteAllBytes($out,[Convert]::FromBase64String($base64)) }
    if (!$NoPlay) { & .\scripts\audio.ps1 -Base64 $base64 }
} finally { Pop-Location }


