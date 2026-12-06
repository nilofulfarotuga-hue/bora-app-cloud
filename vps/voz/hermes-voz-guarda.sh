#!/usr/bin/env bash
# hermes-voz-guarda.sh — o guarda da voz. Corre NO HOST, de 10 em 10 minutos.
#
# Porque no host e nao no container: dentro do container nao existe crontab
# (command not found, medido a 04/09), por isso o guarda antigo nunca poderia
# ter corrido de la. E foi por isso que a voz morreu em silencio.
#
# O que faz: gera um audio de prova. Se falhar, reinstala sozinho (voz-up.sh) e
# tenta outra vez. So se voltar a falhar e' que avisa no Telegram — e avisa UMA vez,
# nao de 10 em 10 minutos. Quando voltar a funcionar, limpa o aviso e volta a poder avisar.
set -uo pipefail
VOZ=/opt/data/voz
LOG=/var/log/hermes-voz-guarda.log
AVISADO=$VOZ/.guarda-avisado
BATIDA=$VOZ/.guarda-heartbeat

registar() { printf '[%s] %s\n' "$(date -Is)" "$1" >> "$LOG" 2>/dev/null; }
# 04/12/2026 (vps-disco-cheio-04-12): marcas por ficheiro temporario + rename. Com o disco cheio o '>' direto
# deixava a marca vazia ou por gravar e o aviso repetia-se. Devolve erro se nao gravou.
marca() { printf '%s' "$2" > "$1.tmp" 2>/dev/null && mv -f "$1.tmp" "$1"; }

testar() { timeout 240 python3 "$VOZ/voz.py" --teste 2>&1 | tail -1; }

avisar_telegram() {
  # texto simples, sem aspas duplas la dentro (a armadilha do PROMPT="...")
  timeout 120 python3 - "$1" <<'PYEOF' >/dev/null 2>&1
import sys, json, urllib.request, urllib.parse
env = {}
for p in ("/opt/data/.env",):
    try:
        for ln in open(p, encoding="utf-8"):
            ln = ln.strip()
            if ln and not ln.startswith("#") and "=" in ln:
                k, v = ln.split("=", 1)
                env.setdefault(k.strip(), v.strip().strip('"').strip("'"))
    except Exception:
        pass
tok, chat = env.get("TELEGRAM_BOT_TOKEN"), env.get("TELEGRAM_HOME_CHANNEL")
if tok and chat:
    d = urllib.parse.urlencode({"chat_id": chat, "text": sys.argv[1]}).encode()
    urllib.request.urlopen("http://172.16.1.1:8796/o/hermes-voz-guarda/bot%s/sendMessage" % tok, data=d, timeout=30)
PYEOF
/opt/data/voz/audio-add.sh "$1"  # voz-audio-add
}

r=$(testar)
case "$r" in
  NIVEL=*)
    marca "$BATIDA" "$(date -Is)"
    # 30/10/2026: o edge-tts tinha morrido (403) e o Piper tapou-o durante semanas. Avisar quando so ha reserva.
    case "$r" in
      *DEGRADADO*)
        registar "DEGRADADO $r"
        if [ ! -f "$VOZ/.guarda-degradado" ]; then marca "$VOZ/.guarda-degradado" "$(date -Is)" && avisar_telegram "A voz do Hermes esta a funcionar so pelo motor de reserva (o edge-tts nao serve). $r"; fi ;;
      *) rm -f "$VOZ/.guarda-degradado" ;;   # guarda-degradado
    esac
    if [ -f "$AVISADO" ]; then
      rm -f "$AVISADO"
      registar "RECUPEROU ($r) — aviso limpo"
      avisar_telegram "A voz voltou a funcionar. $r"
    else
      registar "OK $r"
    fi
    exit 0 ;;
esac

registar "FALHOU 1a vez: $r — a reinstalar"
bash "$VOZ/voz-up.sh" >> "$LOG" 2>&1
r2=$(testar)
case "$r2" in
  NIVEL=*)
    marca "$BATIDA" "$(date -Is)"
    registar "RECUPEROU depois de reinstalar: $r2"
    exit 0 ;;
esac

registar "FALHOU depois de reinstalar: $r2"
if [ ! -f "$AVISADO" ]; then
  # 04/12/2026 (vps-disco-cheio-04-12): com o disco cheio a marca nao gravava e o aviso saia de 10 em 10 min.
  # Sem marca gravada, nao se avisa.
  marca "$AVISADO" "$(date -Is)" || { registar "nao avisei: nao consegui gravar $AVISADO (disco cheio?)"; exit 1; }
  avisar_telegram "A voz do Bora esta em baixo e a reinstalacao automatica nao chegou. Motivo: ${r2:0:300}. Vou continuar a tentar de 10 em 10 minutos e aviso quando voltar. (aviso unico)"
  registar "avisado no Telegram (uma vez)"
fi
exit 1
