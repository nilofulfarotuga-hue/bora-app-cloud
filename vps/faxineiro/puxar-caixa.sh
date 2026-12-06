#!/usr/bin/env bash
# puxar-caixa.sh — missao vps-disco-cheio-04-12, bloco 7c (04/12/2026).
# Corre no PC do Danilo (Git Bash), de hora a hora, pela tarefa agendada do Windows "FaxineiroCaixaVPS".
# Copia em: C:\BoraLocal\ferramentas\faxineiro-vps\puxar-caixa.sh
#
# A caixa das transferencias da VPS (Taildrop, onde caiu a temp-bora que encheu o disco a 03/12) nao se apaga na VPS:
# o que la estiver ha mais de 3 dias vem para a quarentena do PC (C:\Users\danil\_QUARENTENA\<data>\vps-caixa-taildrop),
# confere-se ficheiro a ficheiro pelo sha256, escreve-se no indice.csv e SO DEPOIS sai da VPS.
# Ficheiro que nao bate certo fica na VPS e tenta-se na hora seguinte.
#
# Ensaio/prova: PUXAR_IDADE_MIN=<minutos> muda a idade minima (por defeito 4320 = 3 dias).
set -uo pipefail
export LC_ALL=C

VPS=root@srv1786862.hstgr.cloud
CHAVE="$HOME/.ssh/id_ed25519_vps"
CAIXA=/docker/hermes-agent-fvnc/data/tailscale/files
IDADE="${PUXAR_IDADE_MIN:-4320}"
DIA=$(date +%F)
RAIZ_Q="/c/Users/danil/_QUARENTENA/$DIA"
Q="$RAIZ_Q/vps-caixa-taildrop"
IND="$RAIZ_Q/indice.csv"
LOG=/c/BoraLocal/ferramentas/faxineiro-vps/puxar-caixa.log
ssh_vps() { ssh -o ConnectTimeout=20 -o ServerAliveInterval=15 -o BatchMode=yes -i "$CHAVE" "$VPS" "$@"; }
registar() { mkdir -p "$(dirname "$LOG")"; printf '[%s] %s\n' "$(date -Is)" "$*" >> "$LOG"; }

ESCOLHA="cd $CAIXA && find . -type f -mmin +$IDADE ! -name '*.partial' -print0"
lista=$(ssh_vps "$ESCOLHA | xargs -0 -r sha256sum") || { registar "VPS sem resposta"; exit 0; }
[ -n "$lista" ] || exit 0

mkdir -p "$Q"
ssh_vps "$ESCOLHA | tar --null -T - -cf -" | tar -xf - -C "$Q" || { registar "falhou a copia"; exit 1; }

[ -f "$IND" ] || echo "origem,destino,bytes,sha256,motivo,data" > "$IND"
conferidos=""
n_ok=0; n_mal=0
while IFS= read -r linha; do
  [ -n "$linha" ] || continue
  h=${linha:0:64}
  p=${linha:66}
  local_f="$Q/${p#./}"
  if [ -f "$local_f" ] && [ "$(sha256sum "$local_f" | cut -c1-64)" = "$h" ]; then
    printf '%s,%s,%s,%s,%s,%s\n' "srv1786862:$CAIXA/${p#./}" "$local_f" "$(stat -c %s "$local_f")" "$h" \
           "caixa Taildrop da VPS com mais de $IDADE min (faxineiro)" "$DIA" >> "$IND"
    conferidos+="$p"$'\n'
    n_ok=$((n_ok + 1))
  else
    n_mal=$((n_mal + 1))
  fi
done <<< "$lista"

if [ -n "$conferidos" ]; then
  printf '%s' "$conferidos" | ssh_vps "cd $CAIXA && xargs -d '\n' -r rm -f -- && find . -mindepth 2 -type d -empty -delete"
fi
registar "puxados e conferidos: $n_ok; nao bateram (ficam na VPS): $n_mal; destino $Q"
exit 0
