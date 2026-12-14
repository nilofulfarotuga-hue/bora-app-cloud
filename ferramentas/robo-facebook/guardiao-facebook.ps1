# guardiao-facebook.ps1 - mantem vivo o servidor local do robo do Facebook (porta 8793). Missao robo-facebook-2026-12-14.
# Corrido pela tarefa agendada CerebroFacebookBora (ao iniciar sessao e de 2 em 2 min). Nao mexe no WhatsApp (8790).
$ErrorActionPreference = 'SilentlyContinue'
$dir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$pythonw = 'C:\Users\danil\AppData\Local\Programs\Python\Python312\pythonw.exe'
if (-not (Test-Path -LiteralPath $pythonw)) { $pythonw = (Get-Command pythonw.exe -ErrorAction SilentlyContinue).Source }

$aOuvir = Get-NetTCPConnection -LocalPort 8793 -State Listen -ErrorAction SilentlyContinue
if (-not $aOuvir -and $pythonw) {
  Start-Process -FilePath $pythonw -ArgumentList 'servidor_facebook.py' -WorkingDirectory $dir -WindowStyle Hidden
}
