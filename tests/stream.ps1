param([string]$Path,[string]$Wav)
$ErrorActionPreference='Stop'
$file=Get-Item -LiteralPath $Path
$reference=[IO.File]::OpenRead((Get-Item -LiteralPath $Wav).FullName)
$reference.Position=44
$buffers=0
$frames=0
$timer=[Diagnostics.Stopwatch]::StartNew()
try {
    docker compose exec -T -u postgres -e PGOPTIONS=-cclient_min_messages=warning db sh /mp3/sql/stream.sh "$($file.Directory.Name)/$($file.Name)" 0 8 true | ForEach-Object {
        if ($_.StartsWith('A')) {
            $data=[Convert]::FromBase64String($_.Substring(1))
            $expected=[byte[]]::new($data.Length)
            if ($reference.Read($expected,0,$data.Length) -ne $data.Length -or
                ![Linq.Enumerable]::SequenceEqual([byte[]]$expected,[byte[]]$data)) { throw "Mismatch in buffer $buffers" }
            $buffers++
            if ($buffers -eq 3) { Write-Host "Prebuffer ms $($timer.ElapsedMilliseconds)" }
        } elseif ($_.StartsWith('V')) {
            $parts=$_.Substring(1).Split(':')
            if ([long]$parts[0] -ne $frames*4410) { throw 'Video timing' }
            $screen=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($parts[1])) -replace '\x1b\[[0-9;]*m',''
            $rows=$screen.Split("`n")
            if ($rows.Count -ne 20 -or ($rows | Where-Object { $_.Length -ne 92 })) { throw 'Screen dimensions' }
            $frames++
        } elseif ($_ -match '^H[12] ([0-9]+)$') { $samples=[long]$Matches[1] } else { throw 'Invalid record' }
    }
    if ($LASTEXITCODE -or $reference.Position -ne $reference.Length -or $frames -ne [Math]::Ceiling($samples/4410.0)) { throw 'Incomplete stream' }
    Write-Host "$buffers matching buffers, $frames screen, $($timer.ElapsedMilliseconds) ms"
} finally { $reference.Dispose() }

