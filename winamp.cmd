@echo off
setlocal
cd /d "%~dp0"
if not "%~1"=="" (
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File ".\play-mp3.ps1" "%~f1" -LimitMs 0
) else (
    powershell -NoProfile -ExecutionPolicy RemoteSigned -Command "$song = Get-ChildItem -LiteralPath .\mp3 -Filter *.mp3 -File | Sort-Object Name | Select-Object -First 1; if (!$song) { throw 'Place an MP3 in mp3/' }; & .\play-mp3.ps1 -Path $song.FullName -LimitMs 0"
)
if errorlevel 1 pause
