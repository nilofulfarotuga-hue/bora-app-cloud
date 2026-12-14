# guardiao-chrome.ps1 - a porta do PC e o WhatsApp Web no Chrome (perfil Default, onde a extensao
# Vigia esta carregada). Corrido pela tarefa agendada WhatsAppWebBora: ao iniciar sessao e de 2 em 2 min.
# Armadilha provada a 01/09: schtasks grava DisallowStartIfOnBatteries=true por omissao e este
# portatil trabalha a bateria -> a tarefa fica "em fila" para sempre. A tarefa e criada ja com
# AllowStartIfOnBatteries + DontStopIfGoingOnBatteries + StartWhenAvailable (instalar-sempre-ligado.ps1).
#
# 14/12/2026 (whatsapp-sempre-ligado, A): de 13/12 23:53 a 14/12 07:54 o robo esteve calado. O Chrome estava aberto,
# mas sem nenhum separador do WhatsApp Web, e este guardiao so abria o Chrome quando nao havia Chrome nenhum; o
# servidor so avisava no Telegram. Agora: Chrome aberto e extensao calada ha >= 180 s (/saude extensao_calada_s)
# -> abre https://web.whatsapp.com no perfil Default, no maximo uma vez a cada 10 min, com uma linha no log e no
# e2e_log (pelo servidor, POST /e2e).
#
# -Ensaio: decide e escreve o que faria, sem abrir nada. -SaudeJson: usa este texto em vez de perguntar ao servidor
# (provas). -Agora: hora em segundos Unix (provas).
param(
  [switch]$Ensaio,
  [string]$SaudeJson = '',
  [double]$Agora = 0,
  [string]$Pasta = $PSScriptRoot,
  [string]$ChromeExe = 'C:\Program Files\Google\Chrome\Application\chrome.exe',
  [int]$TemChrome = -1
)
$ErrorActionPreference = 'SilentlyContinue'
$CALADA_S = 180
$INTERVALO_S = 600
$log = Join-Path $Pasta 'guardiao-chrome.log'
$marca = Join-Path $Pasta 'guardiao-chrome.ultima-abertura'
if ($Agora -le 0) { $Agora = [double][DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }

function Escrever([string]$linha) {
  $l = ("{0} {1}{2}" -f (Get-Date -Format s), $(if ($Ensaio) { '[ENSAIO] ' } else { '' }), $linha)
  Add-Content -Path $log -Value $l
  Write-Output $l
}
function E2e([string]$passo, [string]$estado, [string]$detalhe) {
  if ($Ensaio) { return }
  try {
    $corpo = @{ passo = $passo; estado = $estado; detalhe = $detalhe } | ConvertTo-Json -Compress
    Invoke-RestMethod -Uri 'http://127.0.0.1:8790/e2e' -Method Post -ContentType 'application/json; charset=utf-8' `
      -Body ([Text.Encoding]::UTF8.GetBytes($corpo)) -TimeoutSec 5 | Out-Null
  } catch { }
}
function AbrirWhatsApp([string]$porque) {
  if (-not $Ensaio) {
    Start-Process -FilePath $ChromeExe -ArgumentList @('--profile-directory=Default', '--no-first-run', 'https://web.whatsapp.com')
    Set-Content -Path $marca -Value ([string][long]$Agora)
  }
  Escrever ("ABRIR WhatsApp Web: {0}" -f $porque)
  E2e 'guardiao-abriu-whatsapp' 'ok' $porque
}

if ($TemChrome -lt 0) { $TemChrome = [int][bool](Get-Process chrome -ErrorAction SilentlyContinue) }
if ($TemChrome -eq 0) {
  AbrirWhatsApp 'chrome estava fechado'
  exit 0
}
$s = $null
try {
  if ($SaudeJson) { $s = $SaudeJson | ConvertFrom-Json } else { $s = Invoke-RestMethod 'http://127.0.0.1:8790/saude' -TimeoutSec 5 }
} catch { $s = $null }
if (-not $s) {
  Escrever 'servidor do WhatsApp (8790) sem resposta (o guardiao-cerebro arranca-o)'
  exit 0
}
$calada = [double]$s.extensao_calada_s
if ($calada -lt $CALADA_S) { exit 0 }
$ultima = 0
if (Test-Path $marca) { $ultima = [double]((Get-Content $marca -TotalCount 1) -as [double]) }
if (($Agora - $ultima) -lt $INTERVALO_S) {
  Escrever ("extensao calada ha {0} s; WhatsApp Web aberto ha {1} s (espera 10 min entre aberturas)" -f [int]$calada, [int]($Agora - $ultima))
  exit 0
}
AbrirWhatsApp ("chrome aberto mas extensao calada ha {0} s (sem separador do WhatsApp Web ou adormecido)" -f [int]$calada)
exit 0
