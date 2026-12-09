# guardiao-chrome.ps1 — a porta do PC e o WhatsApp Web no Chrome (perfil Default, onde a extensao
# Vigia esta carregada). Corrido pela tarefa agendada WhatsAppWebBora: ao iniciar sessao e de 10 em
# 10 min. Se nao houver Chrome a correr, abre-o no WhatsApp Web, escondido atras do resto.
# Armadilha provada a 01/09: schtasks grava DisallowStartIfOnBatteries=true por omissao e este
# portatil trabalha a bateria -> a tarefa fica "em fila" para sempre. A tarefa e criada ja com
# AllowStartIfOnBatteries + DontStopIfGoingOnBatteries + StartWhenAvailable.
$ErrorActionPreference = 'SilentlyContinue'
$exe = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$log = Join-Path $PSScriptRoot 'guardiao-chrome.log'
$temChrome = Get-Process chrome -ErrorAction SilentlyContinue
if (-not $temChrome) {
  Start-Process -FilePath $exe -ArgumentList @('--profile-directory=Default','--no-first-run','https://web.whatsapp.com')
  Add-Content $log ("{0} chrome estava fechado -> aberto no WhatsApp Web" -f (Get-Date -Format s))
}
# 08/12/2026: o Chrome pode estar aberto com o separador do WhatsApp descartado (14:41-14:48 ficou 7 min calado).
# O servidor (porta 8790) mede ha quanto tempo a extensao nao vem buscar a fila e avisa no Telegram; aqui fica no log.
try {
  $s = Invoke-RestMethod 'http://127.0.0.1:8790/saude' -TimeoutSec 5
  if ($s.extensao_calada_s -ge 180) {
    Add-Content $log ("{0} extensao calada ha {1} s (o servidor avisa no Telegram)" -f (Get-Date -Format s), $s.extensao_calada_s)
  }
} catch {
  Add-Content $log ("{0} servidor do WhatsApp (8790) sem resposta" -f (Get-Date -Format s))
}
