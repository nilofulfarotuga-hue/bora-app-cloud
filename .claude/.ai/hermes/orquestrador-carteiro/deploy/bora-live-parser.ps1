param([Parameter(Mandatory=$true)][string]$Live, [switch]$RcDeLogin)
# -RcDeLogin (15/12/2026): sai com 41 quando o resultado e' uma falha de login. Sem isto a cadeia
# 'claude | parser' devolvia sempre 0 e as tarefas do relogio ficaram 5 dias mortas com 'Last Result 0'.
# So quem passa a bandeira muda de comportamento (run-claude-loop-pcnovo-limpo.cmd).
# bora-live-parser.ps1 — FASE 1.4 da reengenharia da esteira (2026-07-12).
# Lê o stream-json do `claude -p` (uma linha JSON por evento), escreve linhas LEGÍVEIS no
# LIVELOG (para o Danilo acompanhar com `assistir.cmd` / Get-Content -Wait) e emite SÓ o
# resultado final no stdout — que volta pela ponte ao carteiro/juiz exatamente como o texto
# de antes (a plumbing crítica não muda). Linhas não-JSON (erros tipo rate-limit) passam
# também para o stdout, para o carteiro as detetar.
#
# ============================================================================================
# FAILOVER DE PLANO — CORREÇÃO DA CEGUEIRA (2026-08-11, prova do ecrã do Danilo)
# ============================================================================================
# SINTOMA MEDIDO (bora-live.log, linhas 101058-101073, NÃO é simulação):
#   [16:04:25] fala  You've hit your session limit · resets 4:10pm (Europe/London)
#   [16:04:25] FIM   (turns=17 custo=$0.9385517999999999)
#   [11/08/2026 16:07:32,54] ==== nova ordem :: --model opus ====      <-- MESMO motor
#   [16:07:46] fala  You've hit your session limit · resets 4:10pm (Europe/London)
#   [16:07:46] FIM   (turns=1 custo=$0)
#
# CAUSA: o esgotamento de plano chega como TEXTO DO ASSISTENTE (evento `assistant`), e este
# parser só escrevia esse texto no LIVELOG — nunca no stdout. O carteiro recebia (a) um
# `result` longo, ou (b) `EXECUTOR-PAROU: ...` quando o result vinha vazio. Nem um nem outro
# contém a assinatura, e o `is_rate_limit()` do carteiro ainda exige saída <= 600 bytes
# (guarda anti-falso-positivo da ordem a73d). Resultado: o limite REAL passava invisível, o
# failover para o plano Go nunca corria, e o carteiro relançava no mesmo motor.
#
# CORREÇÃO: quando a assinatura real aparece, o parser converte-a num sinal CURTO e CANÓNICO
# no stdout (`##BORA-LIMITE-PLANO##` + a frase literal), suprimindo o resto — num bloqueio
# genuíno não há resultado real a preservar. Saída total ~140 bytes: passa a guarda dos 600
# do carteiro já em produção, logo o failover para qwen3.8-max dispara sem tocar na VPS.
#
# ANTI-FALSO-POSITIVO (a lição da a73d fica respeitada, e melhor): a decisão é tomada POR
# BLOCO de texto, não sobre a saída inteira. Um bloqueio genuíno é uma frase solta (~60 chars)
# emitida pelo CLI; um relatório que CITA a frase é um bloco longo. Teto de 200 chars por bloco.
#
# DISTINÇÃO DE ERROS QUE NÃO SÃO PLANO: rede/ferramenta/modelo (ECONNRESET, fetch failed,
# overloaded/529, 502/503/504, modelo inválido) nunca disparam este caminho — ver $naoPlanoRe.
$ErrorActionPreference = 'SilentlyContinue'
function TS { (Get-Date).ToString('HH:mm:ss') }
function Trim120([string]$s){ if($null -eq $s){return ''}; $s = ($s -replace '\s+',' ').Trim(); if($s.Length -gt 120){ $s.Substring(0,120)+'…' } else { $s } }

# Assinatura REAL do esgotamento do PLANO (Claude Code / Anthropic), incluindo a frase exata
# vista no ecrã do Danilo. Apóstrofo reto ' e tipográfico ’ ambos cobertos (o `.` da regex).
$rlRe = "(hit your (session|usage) limit|(session|usage) limit reached|reached your (usage|session)\s*limit|claude (ai )?usage limit|plan limit reached|5-hour limit)"
# Erros que NÃO são esgotamento de plano — rede, ferramenta, modelo. Nunca disparam failover.
$naoPlanoRe = "(ECONNRESET|ETIMEDOUT|ENOTFOUND|socket hang up|fetch failed|network error|connection (refused|reset)|overloaded|529|502 bad gateway|503 service|504 gateway|tool_use_error|tool result|model not found|invalid.{0,3}model|max.?turns|max.?budget)"

# ============================================================================================
# FASE 1 MISSÃO DE FECHO (2026-08-11 23:2x) — O PLANO **GO** TAMBÉM SE ESGOTA
# ============================================================================================
# MEDIDO no bora-live.log do próprio Danilo (não é hipótese):
#   [21:24:38] fala  API Error: Request rejected (429) · 5-hour usage limit reached. Resets in
#              2hr 16min. To continue using this model now, e…
#   [22:01:13] fala  API Error: Request rejected (429) · 5-hour usage limit reached. Resets in
#              1hr 39min. ...
# 25 linhas destas no log e **ZERO** linhas "LIMITE limite do plano" -> este parser NUNCA
# reconheceu a mensagem. Motivo: o texto completo do CLI passa dos 200 chars do teto por bloco
# (guarda anti-falso-positivo da a73d), por isso `Is-LimitePlano` devolvia $false.
# Consequência em cadeia: quem acabava por "detectar" era o `is_rate_limit()` do carteiro.sh,
# que **atribuía o esgotamento ao plano CLAUDE** (escreveu .plano-esgotado até 22:01 UTC) e a
# seguir mandava a ordem para o qwen3.7-max — precisamente o motor que estava morto. O loop
# ficou a bater de 15 em 15 / 20 em 20 minutos contra um motor esgotado.
#
# CORREÇÃO (dois níveis, a lição da a73d fica intacta):
#  (1) assinatura DURA do 429 do gateway — o CLI escreve-a com esta forma exata e ninguém a
#      "cita" por acaso; para ela o teto sobe para 400 chars.
#  (2) o sinal canónico passa a dizer QUAL o motor e QUANTOS MINUTOS faltam, para o carteiro
#      poder marcar o degrau certo em vez de culpar sempre o plano Claude.
$rl429Re = "(request rejected \(429\)|429).{0,120}(usage limit reached|usage limit|limit reached)|usage limit reached\.\s*resets in"
$resetInRe = "resets in\s*(?:(\d+)\s*hr)?\s*(?:(\d+)\s*min)?"

function Is-LimitePlano([string]$s){
  if ([string]::IsNullOrWhiteSpace($s)) { return $false }
  $t = ($s -replace '\s+',' ').Trim()
  if ($t -imatch $naoPlanoRe) { return $false } # rede/tool/modelo -> nunca é limite de plano
  # (1) assinatura dura do 429: teto maior, porque a frase do CLI é comprovadamente longa.
  if ($t.Length -le 400 -and $t -imatch $rl429Re) { return $true }
  if ($t.Length -gt 200) { return $false }      # bloco longo = relatório que cita a frase
  return ($t -imatch $rlRe)
}

# Minutos até o reset, lidos da PRÓPRIA mensagem ("Resets in 2hr 16min" -> 136). 0 = não diz.
function Minutos-Reset([string]$s){
  if ([string]::IsNullOrWhiteSpace($s)) { return 0 }
  $m = [regex]::Match(($s -replace '\s+',' '), $resetInRe, 'IgnoreCase')
  if (-not $m.Success) { return 0 }
  $h = 0; $mi = 0
  if ($m.Groups[1].Success) { [void][int]::TryParse($m.Groups[1].Value, [ref]$h) }
  if ($m.Groups[2].Success) { [void][int]::TryParse($m.Groups[2].Value, [ref]$mi) }
  return ($h * 60 + $mi)
}

$loginFalhou = $false
$loginRe = "(failed to authenticate|oauth session expired|not logged in|please run /login|invalid api key|authentication_error)"
$planLimit = $false      # limite de plano REAL detetado neste arranque
$planLimitText = ''      # a frase literal, tal como o CLI a escreveu (leva a hora do reset)
$sinalEmitido = $false   # o sinal canónico já saiu no stdout (evita duplicar no flush final)
$modelo = ''             # FASE 1 (2026-08-11): QUAL motor corria quando o limite bateu

function Emite-SinalLimite($turns, $custo){
  if ($script:sinalEmitido) { return }
  $script:sinalEmitido = $true
  $reset = ''
  $m = [regex]::Match($script:planLimitText, '(?i)resets[^,;]{0,40}')
  if ($m.Success) { $reset = $m.Value.Trim() }
  $mins = Minutos-Reset $script:planLimitText
  Add-Content -LiteralPath $Live -Value "[$(TS)] LIMITE limite detectado no motor '$($script:modelo)' -> sinal canonico enviado ao carteiro (##BORA-LIMITE-PLANO##)$(if($reset){" - $reset"})$(if($mins){" [$mins min]"})"
  Write-Output "##BORA-LIMITE-PLANO##"
  Write-Output $script:planLimitText
  # FASE 1: sem estas duas linhas o carteiro não sabe QUEM se esgotou e culpa sempre o plano
  # Claude — foi assim que mandou trabalho para o qwen3.7-max morto durante 40 minutos.
  Write-Output "##BORA-MOTOR##: $($script:modelo)"
  Write-Output "##BORA-RESET-MIN##: $mins"
  Write-Output "LIMITE-DE-PLANO-REAL: sim turns=$turns custo=$custo"
}

# FASE 1.6 (2026-07-13, elo 6): [Console]::In.ReadLine() nao deteta EOF de forma fiavel quando
# ha um conhost.exe anexado (caso do sshd do Windows a invocar cmd.exe) -- o parser ficava
# bloqueado a espera de mais input mesmo depois do claude.exe ter terminado e fechado o stdout,
# o que mantinha a sessao SSH aberta e o carteiro.sh preso num read sem EOF. StreamReader sobre
# OpenStandardInput() le o pipe redirecionado diretamente, sem depender do buffer de consola.
$stdinReader = New-Object System.IO.StreamReader([Console]::OpenStandardInput())
while ($null -ne ($line = $stdinReader.ReadLine())) {
  if ([string]::IsNullOrWhiteSpace($line)) { continue }
  $o = $null
  try { $o = $line | ConvertFrom-Json } catch { $o = $null }
  if ($null -eq $o) {
    Add-Content -LiteralPath $Live -Value "[$(TS)] warn  $line"
    # Linha crua (stderr do CLI): se for a assinatura do plano, marca — mas continua a passar
    # no stdout como sempre passou (este caminho já funcionava e não se mexe nele).
    if (Is-LimitePlano $line) {
      $planLimit = $true
      if (-not $planLimitText) { $planLimitText = ($line -replace '\s+',' ').Trim() }
      Add-Content -LiteralPath $Live -Value "[$(TS)] LIMITE limite do plano detectado (linha crua)"
    }
    Write-Output $line
    continue
  }
  switch ($o.type) {
    'system'    {
      # Só grava quando vem preenchido: o CLI emite eventos `system` de sub-agente com model
      # vazio (visto no log às 22:01:04, quatro seguidos) e apagavam o motor verdadeiro.
      if (-not [string]::IsNullOrWhiteSpace($o.model)) { $script:modelo = $o.model }
      Add-Content -LiteralPath $Live -Value "[$(TS)] start sessao iniciada (modelo $($o.model))"
    }
    'assistant' {
      foreach ($c in $o.message.content) {
        if ($c.type -eq 'text' -and -not [string]::IsNullOrWhiteSpace($c.text)) {
          Add-Content -LiteralPath $Live -Value "[$(TS)] fala  $(Trim120 $c.text)"
          # <<< AQUI estava a cegueira: esta frase morria no LIVELOG e nunca chegava ao carteiro.
          if (Is-LimitePlano $c.text) {
            $planLimit = $true
            if (-not $planLimitText) { $planLimitText = ($c.text -replace '\s+',' ').Trim() }
            Add-Content -LiteralPath $Live -Value "[$(TS)] LIMITE limite do plano detectado no texto do assistente"
          }
        } elseif ($c.type -eq 'tool_use') {
          $det = "$($c.input.command)$($c.input.file_path)$($c.input.pattern)$($c.input.description)"
          Add-Content -LiteralPath $Live -Value "[$(TS)] tool  $($c.name): $(Trim120 $det)"
        }
      }
    }
    'user'      { Add-Content -LiteralPath $Live -Value "[$(TS)] ret   resultado de ferramenta recebido" }
    'result'    {
      Add-Content -LiteralPath $Live -Value "[$(TS)] FIM   (turns=$($o.num_turns) custo=`$$($o.total_cost_usd))"
      # is_error e texto curto: um relatorio que cite a frase nao conta como falha de login.
      $txtErro = "$($o.result) $($o.error)".Trim()
      if ($o.is_error -and $txtErro.Length -le 300 -and $txtErro -imatch $loginRe) { $loginFalhou = $true }
      if ($planLimit) {
        # Bloqueio de plano: o stdout passa a ser SÓ o sinal canónico (curto). Não há resultado
        # real a preservar — o arranque foi cortado pelo limite, não pelo trabalho.
        Emite-SinalLimite $o.num_turns $o.total_cost_usd
      }
      elseif ($o.result) { Write-Output $o.result }
      elseif ($o.error) { Write-Output "ERRO: $($o.error)" }
      else {
        # FASE 1.10 (2026-07-17): type:result sem .result nem .error acontece quando o claude.exe
        # para por --max-turns/--max-budget-usd (o stream acaba sem produzir resultado). Antes
        # isto deixava o parser MUDO (0 bytes no stdout) e o carteiro.sh registava a causa errada
        # "SAIDA-VAZIA -- tarefa grande demais?" e retentava 5x a mesma tarefa contra o mesmo teto.
        # Regra dura: o parser nunca pode devolver 0 bytes -- se nao sabe o que dizer, diz o que aconteceu.
        Write-Output "EXECUTOR-PAROU: subtype=$($o.subtype) turns=$($o.num_turns) custo=$($o.total_cost_usd)"
      }
    }
  }
}
$stdinReader.Close()
# Flush final: se o limite bateu e o stream acabou SEM evento `result` (CLI morto a meio), o
# sinal sai à mesma — a mesma regra do "o parser nunca fica mudo", aplicada ao failover.
if ($planLimit -and -not $sinalEmitido) { Emite-SinalLimite '?' '?' }
if ($RcDeLogin -and $loginFalhou) {
  Add-Content -LiteralPath $Live -Value "[$(TS)] ERRO  falha de login do claude -> rc=41"
  exit 41
}
