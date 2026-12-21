# instalar-robo-facebook.ps1 - missao robo-facebook-2026-12-14 (porta navegador do PC).
#
# Corre-se NO PC, a partir da pasta do repo (ferramentas\robo-facebook). Faz, por esta ordem, e escreve cada passo no
# e2e_log (fluxo robo-facebook-2026-12-14, device pc):
#   1. copia para a arvore viva (C:\BoraLocal\Desktop-PC-antigo\ferramentas\robo-facebook) o servidor, o nucleo, o
#      guardiao e a extensao (cada ficheiro que ja la exista fica com copia .bak-AAAAMMDD-HHMMSS ao lado);
#   2. confirma que ha chaves do Supabase: o nucleo le o .env do robo do WhatsApp (..\whatsapp-loja\cerebro\.env), nao
#      se cria nenhum ficheiro de segredos novo;
#   3. regista a tarefa CerebroFacebookBora (guardiao-facebook.ps1) de 2 em 2 min e ao iniciar sessao, com
#      AllowStartIfOnBatteries + DontStopIfGoingOnBatteries + StartWhenAvailable (armadilha da bateria, 01/09);
#   4. arranca o servidor e espera o /saude da porta 8793 responder com a versao nova;
#   5. diz o caminho da extensao para "Carregar sem compactacao" em chrome://extensions do Chrome pessoal
#      (5b260cdd, perfil Default). Esse clique faz-se uma vez, por quem tiver o Chrome do PC (Claude.ai ou a sessao
#      do PC). A extensao abre o separador fixo do Business Suite numa janela propria; NUNCA abre o WhatsApp Web.
#
# Nao toca em nada do WhatsApp: outra pasta, outra porta (8793), outra tarefa, outra extensao.
# -Ensaio  mostra o que faria e NAO muda nada.
param(
  [switch]$Ensaio,
  [string]$Origem = $PSScriptRoot,
  [string]$Destino = 'C:\BoraLocal\Desktop-PC-antigo\ferramentas\robo-facebook',
  [string]$Saude = 'http://127.0.0.1:8793/saude'
)
$ErrorActionPreference = 'Stop'
$VERSAO_SERVIDOR = 'fb1-2026-12-14'
$FICHEIROS = @(
  'nucleo.py',
  'servidor_facebook.py',
  'guardiao-facebook.ps1',
  'vigia-facebook-bora/manifest.json',
  'vigia-facebook-bora/background.js',
  'vigia-facebook-bora/content.js'
)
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
$mudados = 0
foreach ($rel in $FICHEIROS) {
  $de = Join-Path $Origem $rel
  $para = Join-Path $Destino $rel
  if (-not (Test-Path -LiteralPath $de)) { Passo 'pc-instalar-copiar' 'falhou' ("falta no repo: {0}" -f $rel); exit 2 }
  if ((Hash $de) -eq (Hash $para)) { continue }
  $mudados++
  if ($Ensaio) { Write-Output ("{0}copiaria: {1}" -f $prefixo, $rel); continue }
  $pasta = Split-Path -Parent $para
  if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
  if (Test-Path -LiteralPath $para) { Copy-Item -LiteralPath $para -Destination ("{0}.bak-{1}" -f $para, $carimbo) -Force }
  Copy-Item -LiteralPath $de -Destination $para -Force
  if ((Hash $de) -ne (Hash $para)) { Passo 'pc-instalar-copiar' 'falhou' ("copia nao confere: {0}" -f $rel); exit 2 }
}
Passo 'pc-instalar-copiar' 'ok' ("{0} de {1} ficheiros {2} para {3}" -f $mudados, $FICHEIROS.Count, $(if ($Ensaio) { 'por copiar' } else { 'copiados' }), $Destino)

# 2. chaves (so se ve se existem; o valor nunca se mostra)
# 21/12/2026 (fecho-tudo): pergunta-se ao proprio nucleo.py, que procura em varios .env (o do robo do WhatsApp nao tem a
# chave: ela vem do backend\.env do bora_app). Antes so se olhava para um ficheiro e o instalador parava com exit 4.
$pastaNucleo = $(if ($Ensaio) { $Origem } else { $Destino })
$py = "import sys; sys.path.insert(0, sys.argv[1]); import nucleo; e = nucleo._ler_env(); print('sim' if e.get('SUPABASE_SERVICE_ROLE_KEY') and e.get('SUPABASE_URL') else 'nao')"
$temChave = ((& python -I -c $py $pastaNucleo 2>$null) -join '').Trim() -eq 'sim'
if (-not $temChave) {
  Passo 'pc-instalar-chaves' 'falhou' 'o nucleo.py nao encontrou SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY em nenhum dos .env que conhece'
  if (-not $Ensaio) { exit 4 }
} else {
  Passo 'pc-instalar-chaves' 'ok' 'chaves do Supabase encontradas pelo nucleo.py (o valor nunca se mostra)'
}

# 3. tarefa CerebroFacebookBora
$guardiao = Join-Path $Destino 'guardiao-facebook.ps1'
if ($Ensaio) {
  Passo 'pc-instalar-tarefa' 'ok' ("registaria CerebroFacebookBora: powershell -File {0}, de 2 em 2 min e ao iniciar sessao, a bateria" -f $guardiao)
} else {
  $acao = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f $guardiao)
  $t1 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 2) -RepetitionDuration (New-TimeSpan -Days 3650)
  # 21/12/2026: -AtLogOn sem utilizador e de 'qualquer utilizador' e o Windows recusa sem administrador (Acesso negado).
  $t2 = New-ScheduledTaskTrigger -AtLogOn -User ("{0}\{1}" -f $env:USERDOMAIN, $env:USERNAME)
  $cfg = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 1)
  Register-ScheduledTask -TaskName 'CerebroFacebookBora' -Action $acao -Trigger @($t1, $t2) -Settings $cfg -Force | Out-Null
  $tk = Get-ScheduledTask -TaskName 'CerebroFacebookBora'
  Passo 'pc-instalar-tarefa' 'ok' ("CerebroFacebookBora registada; bateria permitida={0}" -f (-not $tk.Settings.DisallowStartIfOnBatteries))
}

# 4. (re)arrancar o servidor e esperar a versao
if ($Ensaio) {
  Passo 'pc-instalar-servidor' 'ok' 'pararia o pythonw do servidor_facebook.py (so esse) e arrancaria a tarefa CerebroFacebookBora'
} else {
  $procs = Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -and $_.CommandLine -match 'servidor_facebook\.py' }
  foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 2
  Start-ScheduledTask -TaskName 'CerebroFacebookBora'
  $s = $null
  for ($i = 0; $i -lt 30 -and -not ($s -and $s.versao -eq $VERSAO_SERVIDOR); $i++) {
    Start-Sleep -Seconds 2
    try { $s = Invoke-RestMethod $Saude -TimeoutSec 5 } catch { $s = $null }
  }
  if ($s -and $s.versao -eq $VERSAO_SERVIDOR) {
    Passo 'pc-instalar-servidor' 'ok' ("servidor {0} na 8793; robo ligado={1}" -f $s.versao, $s.robo_ligado)
  } else {
    Passo 'pc-instalar-servidor' 'falhou' ("o /saude da 8793 nao respondeu com {0} em 60 s (ver robo-facebook-log.jsonl)" -f $VERSAO_SERVIDOR)
  }
}

# 5. extensao
$ext = Join-Path $Destino 'vigia-facebook-bora'
Passo 'pc-instalar-extensao' 'precisa-claude-ai' ("carregar sem compactacao em chrome://extensions do Chrome pessoal (perfil Default): {0}. Uma vez so; depois abre sozinha o separador fixo do Business Suite" -f $ext)

# e2e_log pelo servidor novo (se nao responder, ficam so no ecra)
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
