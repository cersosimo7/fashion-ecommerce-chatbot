$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Server = Join-Path $Root "server.ps1"
$Port = 4192

Start-Process `
  -FilePath "powershell" `
  -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Server`" -Port $Port" `
  -WorkingDirectory $Root `
  -WindowStyle Hidden `
  -RedirectStandardOutput (Join-Path $Root "server4192.out.log") `
  -RedirectStandardError (Join-Path $Root "server4192.err.log")

Start-Sleep -Seconds 1
Write-Host "Chatbot site running at http://localhost:$Port/"
