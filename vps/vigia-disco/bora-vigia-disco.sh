#!/usr/bin/env bash
# bora-vigia-disco.sh — missao vps-disco-cheio-04-12 (04/12/2026).
# Na VPS: /usr/local/bin/bora-vigia-disco.sh, cron do root de 30 em 30 min.
#
# A 03/12 as 22h o disco da VPS encheu e partiu tudo em silencio (voz, porteiro, Hermes, marcas de
# "ja avisado" -> lacos de avisos). Isto avisa no Telegram quando o disco / passa de 85%,
# no MAXIMO UMA VEZ POR DIA (dia de Lisboa).
#
# Nunca em laco: a marca do dia fica em /run (memoria, grava mesmo com o disco cheio) e o aviso
# so sai DEPOIS de a marca ficar gravada. Se a marca nao gravar, nao se avisa.
# Ensaio: VIGIA_DISCO_ENSAIO=1 escreve o texto no ecra e nao manda nada.
set -uo pipefail

LIMITE="${VIGIA_DISCO_LIMITE:-85}"
GRITAR=/docker/hermes-agent-fvnc/data/scripts/gritar.sh
LOG=/var/log/vigia-disco.log
DIA=$(TZ=Europe/Lisbon date +%F)
MARCA=/run/bora-vigia-disco.avisado

uso=$(df --output=pcent / | tail -1 | tr -dc '0-9')
livre=$(df -h --output=avail / | tail -1 | tr -d ' ')
total=$(df -h --output=size / | tail -1 | tr -d ' ')
printf '[%s] uso=%s%% livre=%s\n' "$(date -Is)" "$uso" "$livre" >> "$LOG" 2>/dev/null

[ -n "$uso" ] && [ "$uso" -gt "$LIMITE" ] || exit 0

texto="O disco da VPS esta a ${uso}% (sobram ${livre} de ${total}). Acima de ${LIMITE}% as coisas comecam a partir: a 03/12 encheu e caiu a voz, o porteiro e o Hermes. Convem limpar ou aumentar o disco. Aviso unico de hoje."

if [ "${VIGIA_DISCO_ENSAIO:-0}" = "1" ]; then
  echo "ENSAIO (nao enviado): $texto"
  exit 0
fi

[ "$(cat "$MARCA" 2>/dev/null)" = "$DIA" ] && exit 0
printf '%s' "$DIA" > "$MARCA" 2>/dev/null || exit 0
[ "$(cat "$MARCA" 2>/dev/null)" = "$DIA" ] || exit 0

"$GRITAR" "$texto" 2>/dev/null
printf '[%s] avisado no Telegram (%s%%)\n' "$(date -Is)" "$uso" >> "$LOG" 2>/dev/null
exit 0
