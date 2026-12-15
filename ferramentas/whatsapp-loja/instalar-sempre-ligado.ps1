# instalar-sempre-ligado.ps1 - missao whatsapp-sempre-ligado-2026-12-14 (Danilo, 14/12 07:53: "faz o WhatsApp funcionar").
#
# Corre-se NO PC, a partir da pasta do repo (ferramentas\whatsapp-loja). Faz, por esta ordem, e escreve cada passo no
# e2e_log (fluxo whatsapp-sempre-ligado, device pc):
#   1. copia para a arvore viva (C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja) os ficheiros mudados,
#      cada um com copia de seguranca <ficheiro>.bak-AAAAMMDD-HHMMSS ao lado;
#   2. volta a registar a tarefa WhatsAppWebBora (guardiao-chrome.ps1) de 2 em 2 min e ao iniciar sessao, com
#      AllowStartIfOnBatteries + DontStopIfGoingOnBatteries + StartWhenAvailable (armadilha da bateria, 01/09);
#   3. reinicia o servidor do cerebro (para o pythonw do servidor_cerebro.py e arranca a tarefa CerebroWhatsAppBora);
#   4. espera o /saude responder com a versao nova; a extensao ve a versao nova no disco e recarrega-se sozinha.
#
# -Ensaio  mostra o que faria (ficheiros diferentes, tarefa, reinicio) e NAO muda nada.
# -SoCopiar  so o passo 1 (provas fora do Windows).
# TRAVA: um ficheiro da arvore viva que nao e nem a versao de que esta missao partiu (repo a8df8e4e) nem a nova foi
# mudado no PC por outra sessao: nao se pisa. O instalador para e diz qual; -Forcar copia na mesma (com .bak).
param(
  [switch]$Ensaio,
  [switch]$SoCopiar,
  [switch]$Forcar,
  [string]$Origem = $PSScriptRoot,
  [string]$Destino = 'C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja',
  [string]$Saude = 'http://127.0.0.1:8790/saude'
)
$ErrorActionPreference = 'Stop'
$VERSAO_SERVIDOR = 'v5-sempre-ligado-2026-12-14'
$VERSAO_EXTENSAO = 'v10c-2026-12-15-caixa'
$FICHEIROS = @(
  'servidor_cerebro.py',
  'guardiao-chrome.ps1',
  'cerebro/agente.py',
  'cerebro/voz_cerebro.py',
  'cerebro/propaganda.py',
  'cerebro/verdades.py',
  'cerebro/transcricao.py',
  'cerebro/tarefas.py',
  'vigia-whatsapp-bora/manifest.json',
  'vigia-whatsapp-bora/background_v9j.js',
  'vigia-whatsapp-bora/content.js',
  'vigia-whatsapp-bora/audio_pagina.js'
)
# sha256 sem \r (o git do PC pode ter posto CRLF) da versao de que a missao partiu; 'novo' = nao existia
$ANTES = @{
  'servidor_cerebro.py' = 'fb5158815168ed039abb10a2edc683d59b86b496fbfc49a342c21a1220fd6fd4'
  'guardiao-chrome.ps1' = '906e0327f4fdfc7b31792acdaa3da0ad6f54af7054e552ece61d9da366c3840d'
  'cerebro/tarefas.py' = 'bdf780281c1e96f71c270f95e148361c4b07985b7a20411ad91b6ac66ff532fb'
  'cerebro/agente.py' = 'd00478b4441658cc516c6cb5325f923034d93e1351602909571a6db573f548a7'
  'cerebro/voz_cerebro.py' = '2fbd58dc7b0379b5fb40ff452b6495c5297d2116483c426209a7e3959cb368a5'
  'cerebro/propaganda.py' = 'novo'
  'cerebro/verdades.py' = 'aff0cd569bc951705488f10295b213e7f26a675bd530ec6229244907b1e31b40'
  'cerebro/transcricao.py' = '61ed1a705d848cf97cda6b9bf1c2f048c2fd787973acc92a4e784dcbfc20c19e'
  'vigia-whatsapp-bora/manifest.json' = '529a96209140b1c57c92e44c47b0cf5aacee06f75cdeb057bc871f097884e2cf'
  'vigia-whatsapp-bora/background_v9j.js' = 'novo'
  'vigia-whatsapp-bora/content.js' = '65016e599eff97f6852fb99122085fc7ef82c55232316165258aca96b3ffb1e9'
  'vigia-whatsapp-bora/audio_pagina.js' = '1bea12693d21f626f9f792b0fa09c00c4eb54c8f461dddec0f32c29ef5a10dc4'
}
$carimbo = Get-Date -Format 'yyyyMMdd-HHmmss'
$passos = New-Object System.Collections.ArrayList
$prefixo = $(if ($Ensaio) { '[ENSAIO] ' } else { '' })

function Passo([string]$passo, [string]$estado, [string]$detalhe) {
  [void]$passos.Add(@{ passo = $passo; estado = $estado; detalhe = ($prefixo + $detalhe) })
  Write-Output ("{0}{1} [{2}] {3}" -f $prefixo, $passo, $estado, $detalhe)
}
function Hash([string]$p) {
  if (-not (Test-Path -LiteralPath $p)) { return '' }
  $b = [IO.File]::ReadAllBytes($p) | Where-Object { $_ -ne 13 }
  $sha = [Security.Cryptography.SHA256]::Create()
  return (($sha.ComputeHash([byte[]]@($b)) | ForEach-Object { $_.ToString('x2') }) -join '')
}

# 1. copiar
if (-not (Test-Path -LiteralPath $Destino)) {
  Passo 'instalar-copiar' 'falhou' ("a arvore viva nao existe: {0}" -f $Destino)
  exit 2
}
$mudados = 0
$pisados = @()
foreach ($rel in $FICHEIROS) {
  $de = Join-Path $Origem $rel
  $para = Join-Path $Destino $rel
  if (-not (Test-Path -LiteralPath $de)) { Passo 'instalar-copiar' 'falhou' ("falta no repo: {0}" -f $rel); exit 2 }
  $hViva = Hash $para
  if ((Hash $de) -eq $hViva) { Write-Output ("{0}igual: {1}" -f $prefixo, $rel); continue }
  $esperado = $ANTES[$rel]
  if ($hViva -and $esperado -ne 'novo' -and $hViva -ne $esperado) { $pisados += $rel; Write-Output ("{0}DIFERENTE no PC (mudado por outra sessao): {1}" -f $prefixo, $rel) }
}
if ($pisados.Count -and -not $Forcar) {
  Passo 'instalar-copiar' $(if ($Ensaio) { 'aviso' } else { 'falhou' }) ("no PC ha ficheiros diferentes do repo de que a missao partiu (nao se pisam sem -Forcar): {0}" -f ($pisados -join ', '))
  if (-not $Ensaio) { exit 3 }
}
foreach ($rel in $FICHEIROS) {
  $de = Join-Path $Origem $rel
  $para = Join-Path $Destino $rel
  if ((Hash $de) -eq (Hash $para)) { continue }
  $mudados++
  if ($Ensaio) { Write-Output ("{0}copiaria: {1}{2}" -f $prefixo, $rel, $(if (Test-Path -LiteralPath $para) { ' (com .bak)' } else { ' (novo)' })); continue }
  $pasta = Split-Path -Parent $para
  if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
  if (Test-Path -LiteralPath $para) { Copy-Item -LiteralPath $para -Destination ("{0}.bak-{1}" -f $para, $carimbo) -Force }
  Copy-Item -LiteralPath $de -Destination $para -Force
  if ((Hash $de) -ne (Hash $para)) { Passo 'instalar-copiar' 'falhou' ("copia nao confere: {0}" -f $rel); exit 2 }
  Write-Output ("copiado: {0}" -f $rel)
}
Passo 'instalar-copiar' 'ok' ("{0} de {1} ficheiros {2} para {3} (copias .bak-{4})" -f $mudados, $FICHEIROS.Count, $(if ($Ensaio) { 'por copiar' } else { 'copiados' }), $Destino, $carimbo)
if ($SoCopiar) { exit 0 }

# 2. tarefa WhatsAppWebBora de 2 em 2 min
$guardiao = Join-Path $Destino 'guardiao-chrome.ps1'
if ($Ensaio) {
  Passo 'instalar-tarefa' 'ok' ("registaria WhatsAppWebBora: powershell -File {0}, de 2 em 2 min e ao iniciar sessao, a bateria" -f $guardiao)
} else {
  $acao = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f $guardiao)
  $t1 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 2) -RepetitionDuration (New-TimeSpan -Days 3650)
  $t2 = New-ScheduledTaskTrigger -AtLogOn
  $cfg = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 1)
  Register-ScheduledTask -TaskName 'WhatsAppWebBora' -Action $acao -Trigger @($t1, $t2) -Settings $cfg -Force | Out-Null
  $tk = Get-ScheduledTask -TaskName 'WhatsAppWebBora'
  $rep = ($tk.Triggers | Where-Object { $_.Repetition.Interval }) | Select-Object -First 1
  Passo 'instalar-tarefa' 'ok' ("WhatsAppWebBora registada: repete {0}, bateria permitida={1}" -f $rep.Repetition.Interval, (-not $tk.Settings.DisallowStartIfOnBatteries))
}

# 3. reiniciar o servidor
if ($Ensaio) {
  Passo 'instalar-reiniciar' 'ok' 'pararia o pythonw do servidor_cerebro.py e arrancaria a tarefa CerebroWhatsAppBora'
} else {
  $procs = Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -and $_.CommandLine -match 'servidor_cerebro\.py' }
  foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 2
  Start-ScheduledTask -TaskName 'CerebroWhatsAppBora'
  Passo 'instalar-reiniciar' 'ok' ("{0} processo(s) do servidor parados; CerebroWhatsAppBora arrancada" -f @($procs).Count)
}

# 4. esperar a versao nova
if (-not $Ensaio) {
  $s = $null
  for ($i = 0; $i -lt 30 -and -not ($s -and $s.versao -eq $VERSAO_SERVIDOR); $i++) {
    Start-Sleep -Seconds 2
    try { $s = Invoke-RestMethod $Saude -TimeoutSec 5 } catch { $s = $null }
  }
  if ($s -and $s.versao -eq $VERSAO_SERVIDOR) {
    Passo 'instalar-saude' 'ok' ("servidor {0}; extensao no disco {1}; calada ha {2} s (a extensao recarrega-se sozinha em ate 1 min)" -f $s.versao, $s.extensao_versao, $s.extensao_calada_s)
  } else {
    Passo 'instalar-saude' 'falhou' ("o /saude nao respondeu com {0} em 60 s" -f $VERSAO_SERVIDOR)
  }
}

# e2e_log (pelo servidor novo; se nao responder, ficam so no ecra)
if (-not $Ensaio) {
  foreach ($x in $passos) {
    try {
      $corpo = $x | ConvertTo-Json -Compress
      Invoke-RestMethod -Uri ($Saude -replace '/saude$', '/e2e') -Method Post -ContentType 'application/json; charset=utf-8' `
        -Body ([Text.Encoding]::UTF8.GetBytes($corpo)) -TimeoutSec 5 | Out-Null
    } catch { Write-Output ("e2e_log nao escrito ({0}): {1}" -f $x.passo, $_.Exception.Message) }
  }
}
exit 0
