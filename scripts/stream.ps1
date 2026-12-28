param([string]$FileName,[int]$LimitMs,[int]$Workers,[switch]$NoScreen,[switch]$CaptureFrames)
$ErrorActionPreference = 'Stop'
if (!('SqlAudioQueue' -as [type])) { Add-Type -Path "$PSScriptRoot\AudioQueue.cs" }
$display = 'off'
$queue = $null

$clock = [Diagnostics.Stopwatch]::StartNew()
$started = $false
if ($CaptureFrames) { $display = 'true' } elseif (!$NoScreen -and ![Console]::IsOutputRedirected -and [Console]::WindowWidth -gt 92 -and [Console]::WindowHeight -ge 21) {
    $display = 'true'
}
try {
    docker compose exec -T -u postgres -e PGOPTIONS=-cclient_min_messages=warning db sh /mp3/sql/stream.sh $FileName $LimitMs $Workers $display | ForEach-Object {
        if ($_ -match '^H([12]) ([0-9]+)$') {
            $channels = [int]$Matches[1]
            $remaining = [long]$Matches[2]*2*$channels
            $queue = [SqlAudioQueue]::new($channels)
            if ($display -eq 'true') { $colour = $queue.EnableColour() }
        } elseif ($_.StartsWith('A')) {
            $pcm = [Convert]::FromBase64String($_.Substring(1))
            if ($pcm.Length -gt $remaining) {  $pcm = [byte[]]$pcm[0..($remaining-1)]  }
            $remaining -= $pcm.Length
            $queue.Add($pcm)
            if (!$started -and ($queue.Buffered -ge 3 -or $remaining -eq 0)) {
                $queue.Start()
                $started = $true
                Write-Host ("Playing {0}  |  44.1 kHz  |  buffered in {1:n2} s" -f $FileName,$clock.Elapsed.TotalSeconds)
            }
        } elseif ($_ -match '^V([0-9]+):(.+)$') {
            $tick = [long]$Matches[1]
            $frame = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[2]))
            if (!$colour) { $frame = $frame -replace '\x1b\[[0-9;]*m','' }
            $queue.Picture($tick,$frame.Replace("`n","`r`n"))
        } else { throw 'Unexpected decoder output' }
    }
    if ($LASTEXITCODE -or !$queue -or $remaining -ne 0) { throw 'Incomplete audio stream' }
    $queue.Finish()
    while ($queue.Buffered -gt 0) { Start-Sleep -Milliseconds 40 }
} finally {
    if ($queue) { $queue.Dispose() }
}
Write-Host "Buffer underruns: $($queue.Underruns)  |  Frames: $($queue.Presented)"
