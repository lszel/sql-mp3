param([Parameter(Mandatory)][string]$Base64)
$ErrorActionPreference = 'Stop'
$stream = [IO.MemoryStream]::new([Convert]::FromBase64String($Base64))
$player = [Media.SoundPlayer]::new($stream)
try {
    $player.PlaySync()
} finally {
    $player.Dispose()
    $stream.Dispose()
}
