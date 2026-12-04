#!/usr/bin/env bash
# faxineiro-vps.sh — missao vps-disco-cheio-04-12, bloco 7 (04/12/2026). Pedido do Danilo: "o VPS vai trabalhando
# e o que nao prestar ja vai limpando, nao quero que aconteca mais isto".
#
# Na VPS: /usr/local/bin/faxineiro-vps.sh, corrido como root pelo faxineiro-vps.timer (systemd) de 10 em 10 min.
# Nao depende do Docker nem do Hermes: a 03/12 o disco encheu e o Hermes caiu junto.
#
# Cada corrida: mede o disco. Limpeza normal de hora a hora; acima de LIMITE_URGENTE (80%) limpa ja.
# Acima de 95% apaga a reserva de emergencia (2 GB) para os servicos continuarem de pe; volta a cria-la com folga.
# Depois de limpar, se o disco continuar acima de 85%: aviso no Telegram, no maximo uma vez por dia, com as 5 pastas
# que mais ocupam. Resumo de UMA linha por dia no e2e_log (fluxo faxineiro-vps).
#
# SO APAGA O QUE SE REGENERA (lista fechada em limpar()). Dados, volumes, imagens em uso, .env, repositorios, bases e
# arquivos de trabalho (ex.: os .tgz do Jai) nao se tocam. A caixa das transferencias (Taildrop) NAO se apaga aqui:
# o PC puxa-a para a quarentena com sha256 (puxar-caixa.sh) e so depois sai da VPS; aqui so se mede e avisa.
#
# Marcas ("ja avisei hoje", contadores) em /run: e memoria, grava mesmo com o disco cheio, e escreve-se por ficheiro
# temporario + rename. Sem marca gravada nao se avisa: nunca em laco.
#
# Uso: faxineiro-vps.sh [auto|normal|urgente]   (auto = o do timer)
#      FAXINEIRO_LIMITE_URGENTE=NN  para provar a limpeza urgente sem esperar pelos 80%
#      FAXINEIRO_E2E=1              regista esta corrida no e2e_log com o df antes/depois
set -uo pipefail
export LC_ALL=C

LIMITE_URGENTE="${FAXINEIRO_LIMITE_URGENTE:-80}"
LIMITE_AVISO="${FAXINEIRO_LIMITE_AVISO:-85}"
LIMITE_RESERVA=95                 # acima disto a reserva sai
RESERVA_USO_MAX_DEPOIS=93         # so se cria a reserva se depois dela o disco ficar <= 93% (folga contra o vai-e-vem)
RESERVA=/var/lib/faxineiro/reserva-emergencia.bin
RESERVA_KB=$((2 * 1024 * 1024))
CAIXA_MAX_KB=$((2 * 1024 * 1024))
RUN=/run/faxineiro
LOG=/var/log/faxineiro-vps.log
DADOS=/docker/hermes-agent-fvnc/data
CAIXA="$DADOS/tailscale/files"
GRITAR="$DADOS/scripts/gritar.sh"
HOJE=$(TZ=Europe/Lisbon date +%F)
AGORA=$(date +%s)
MODO="${1:-auto}"

mkdir -p "$RUN" /var/lib/faxineiro 2>/dev/null

registar() { printf '[%s] %s\n' "$(date -Is)" "$*" >> "$LOG" 2>/dev/null; }
marca() { printf '%s' "$2" > "$RUN/$1.tmp" 2>/dev/null && mv -f "$RUN/$1.tmp" "$RUN/$1"; }
ler() { cat "$RUN/$1" 2>/dev/null; }
somar() { local v; v=$(ler "$1"); marca "$1" $(( ${v:-0} + $2 )); }
uso() { df --output=pcent / | tail -1 | tr -dc '0-9'; }
livre_kb() { df -k --output=avail / | tail -1 | tr -dc '0-9'; }
total_kb() { df -k --output=size / | tail -1 | tr -dc '0-9'; }
df_linha() { df -h / | tail -1 | awk '{print $2" total, "$3" usados, "$4" livres ("$5")"}'; }

e2e() {   # fluxo passo estado detalhe -> public.e2e_log pela chave de servico do cerebro do WhatsApp
  timeout 60 python3 - "$@" <<'PYEOF' >/dev/null 2>&1
import sys
sys.path.insert(0, "/opt/whatsapp-bora")
from cerebro import supa
f, p, e, d = sys.argv[1:5]
supa.insert("e2e_log", {"fluxo": f, "passo": p, "estado": e, "detalhe": d[:4000], "device": "vps",
                        "run_id": "faxineiro-vps"}, devolve=False)
PYEOF
}

# ---------------------------------------------------------------- lista fechada do que se apaga
limpar() {
  apt-get clean >/dev/null 2>&1
  journalctl --vacuum-size=500M >/dev/null 2>&1
  # revisoes de snap desativadas + ficheiros da cache do snapd que ja nenhum snap usa
  snap list --all 2>/dev/null | awk '/disabled/{print $1, $3}' | while read -r n r; do
    snap remove "$n" --revision="$r" >/dev/null 2>&1
  done
  find /var/lib/snapd/cache -type f -links 1 -delete 2>/dev/null
  # docker: so a cache de build e as imagens penduradas (dangling). Nunca volumes, nunca imagens em uso.
  timeout 300 docker builder prune -af >/dev/null 2>&1
  timeout 300 docker image prune -f >/dev/null 2>&1
  # caches de pacotes (npm, pip, uv, pnpm) e pycache do Hermes
  rm -rf /root/.npm/_cacache /root/.cache/pip /root/.cache/uv \
         "$DADOS/.npm/_cacache" "$DADOS/cache/uv" "$DADOS/.cache/pip" "$DADOS/.cache/hermes-pycache" \
         "$DADOS/home/.npm/_cacache" "$DADOS/home/.cache/pip" "$DADOS/home/.cache/uv" 2>/dev/null
  for h in "$DADOS"/profiles/*/home; do
    [ -d "$h" ] || continue
    rm -rf "$h/.npm/_cacache" "$h/.cache/pip" "$h/.cache/uv" 2>/dev/null
  done
  # pnpm: so o conteudo do armazem que nenhum node_modules usa (ficheiros com uma so ligacao)
  for s in "$DADOS"/home/.local/share/pnpm/store "$DADOS"/profiles/*/home/.local/share/pnpm/store; do
    [ -d "$s" ] && find "$s" -type f -links 1 -path "*/files/*" -delete 2>/dev/null
  done
  # temporarios com mais de 1 h (e sem uso ha 1 h). Fora: as pastas privadas do systemd e os sockets.
  find /tmp -xdev -type f -mmin +60 -amin +60 \
       -not -path "/tmp/systemd-private-*" -not -path "/tmp/.X11-unix/*" -not -path "/tmp/tmux-*" -delete 2>/dev/null
  find "$DADOS/voz/tmp" -maxdepth 1 -type f -mmin +60 -delete 2>/dev/null
  # logs ja rodados com mais de 7 dias
  find /var/log -xdev -type f \( -name "*.gz" -o -regex '.*\.[0-9]+$' -o -name "*.old" \) -mtime +7 -delete 2>/dev/null
  find /opt /root /docker -xdev -type f -regextype posix-extended \
       -regex '.*\.(log|out)\.[0-9]+(\.gz)?$' -mtime +7 \
       -not -path "*backup*" -not -path "*bkp*" -not -path "*/provas/*" -not -path "*/.git/*" -delete 2>/dev/null
  # rodar ja os logs que passaram do tamanho maximo (o logrotate do sistema so corre uma vez por dia)
  for c in /etc/logrotate.d/bora-vps-disco /etc/logrotate.d/bora-vps-todos; do
    [ -f "$c" ] && timeout 300 logrotate "$c" >/dev/null 2>&1
  done
}

# ---------------------------------------------------------------- logrotate para todos os logs de /opt, /root, /docker
gerar_logrotate() {
  local destino=/etc/logrotate.d/bora-vps-todos tmp=/var/lib/faxineiro/bora-vps-todos.novo d
  {
    echo "# Gerado pelo faxineiro-vps.sh ($HOJE). Nao editar: volta a ser gerado uma vez por dia."
    echo "# Todas as pastas de /opt, /root e /docker com logs (*.log, *.out) acima de 1 MB."
    echo "# Fora: pastas ja tratadas noutros ficheiros, logs do Hermes (roda-os ele), /root/whatsapp-bora (o vigia le o ligar.log)."
    find /opt /root /docker -xdev \( -name node_modules -o -name .git -o -name "*venv*" -o -name site-packages \
         -o -name snap -o -name "*backup*" -o -name "bkp*" -o -name provas \) -prune -o \
         -type f \( -name "*.log" -o -name "*.out" \) -size +1M -printf '%h\n' 2>/dev/null | sort -u |
    while IFS= read -r d; do
      case "$d" in
        /root/orquestracao|/root/whatsapp-bora|/root/whatsapp-bora/*) continue ;;
        "$DADOS/guardafc/log"|/opt/omniroute/data/logs/application|"$DADOS/logs"|"$DADOS/logs/"*) continue ;;
        *[[:space:]\"]*) continue ;;
      esac
      # su root root: roda como root (copytruncate mantem o dono do ficheiro); evita o "insecure parent directory"
      printf '"%s"/*.log "%s"/*.out {\n    su root root\n    daily\n    maxsize 20M\n    rotate 3\n    compress\n    missingok\n    notifempty\n    copytruncate\n}\n' \
             "$d" "$d"
    done
  } > "$tmp" 2>/dev/null || return 1
  if logrotate -d "$tmp" 2>&1 | grep -q -i -E "^error"; then
    registar "logrotate gerado com erros; fica o anterior"
    return 1
  fi
  mv -f "$tmp" "$destino"
  registar "logrotate gerado: $(grep -c '^"' "$destino") pastas"
}

# ---------------------------------------------------------------- corrida
U0=$(uso); L0=$(livre_kb); DF0=$(df_linha)
somar c_corridas 1
[ -z "$(ler uso_min)" ] || [ "$U0" -lt "$(ler uso_min)" ] && marca uso_min "$U0"
[ -z "$(ler uso_max)" ] || [ "$U0" -gt "$(ler uso_max)" ] && marca uso_max "$U0"

# 1) reserva de emergencia: acima de 95% sai ja
if [ "$U0" -ge "$LIMITE_RESERVA" ] && [ -f "$RESERVA" ]; then
  rm -f "$RESERVA" && registar "uso ${U0}% >= ${LIMITE_RESERVA}%: reserva de emergencia apagada"
  somar c_reserva_apagada 1
fi

# 2) limpeza: urgente acima do limite, normal de hora a hora
#    Urgente: ja, quando o uso SOBE acima do da ultima limpeza; se nao sobe, no maximo de 30 em 30 min (com o disco
#    acima do limite por causa de dados verdadeiros, limpar de 10 em 10 min nao liberta nada e so gasta disco e CPU).
ULT=$(ler ultima_normal); ULT=${ULT:-0}
UL=$(ler uso_ultima_limpeza); UL=${UL:-0}
UA=$(uso)
TIPO=""
if [ "$MODO" = "urgente" ] || { [ "$UA" -gt "$LIMITE_URGENTE" ] && { [ "$UA" -gt "$UL" ] || [ $((AGORA - ULT)) -ge 1800 ]; }; }; then
  TIPO=urgente
elif [ "$MODO" = "normal" ] || [ $((AGORA - ULT)) -ge 3300 ]; then TIPO=normal
fi
if [ -n "$TIPO" ]; then
  antes=$(livre_kb)
  limpar
  depois=$(livre_kb)
  lib=$(( depois > antes ? depois - antes : 0 ))
  marca ultima_normal "$AGORA"
  marca uso_ultima_limpeza "$(uso)"
  somar "c_$TIPO" 1
  somar c_kb "$lib"
  registar "limpeza $TIPO (limite urgente ${LIMITE_URGENTE}%): libertou $((lib / 1024)) MB; uso $(uso)%"
fi

# 3) logrotate alargado: gera-se uma vez por dia
[ "$(ler logrotate_dia)" = "$HOJE" ] || { gerar_logrotate && marca logrotate_dia "$HOJE"; }

# 4) reserva: volta a criar-se quando ha folga
if [ ! -f "$RESERVA" ]; then
  T=$(total_kb); L=$(livre_kb)
  if [ $(( (T - L + RESERVA_KB) * 100 / T )) -le "$RESERVA_USO_MAX_DEPOIS" ]; then
    fallocate -l $((RESERVA_KB * 1024)) "$RESERVA" 2>/dev/null && chmod 600 "$RESERVA" &&
      registar "reserva de emergencia criada (2 GB); uso $(uso)%" && marca uso_ultima_limpeza "$(uso)"
  fi
fi

# 5) caixa das transferencias: so se mede; o PC puxa o que tiver mais de 3 dias
CAIXA_KB=$(du -sk "$CAIXA" 2>/dev/null | cut -f1); CAIXA_KB=${CAIXA_KB:-0}
CAIXA_VELHOS=$(find "$CAIXA" -type f -mmin +4320 2>/dev/null | wc -l)
if [ "$CAIXA_KB" -gt "$CAIXA_MAX_KB" ] && [ "$(ler aviso_caixa)" != "$HOJE" ] && marca aviso_caixa "$HOJE"; then
  "$GRITAR" "A caixa das transferencias da VPS ($CAIXA) tem $((CAIXA_KB / 1024)) MB, acima de 2 GB. Ficheiros com mais de 3 dias: $CAIXA_VELHOS. O PC puxa-os para a quarentena de hora a hora; se continuar a subir, alguem esta a mandar coisas grandes para la. Aviso unico de hoje." 2>/dev/null
  registar "aviso caixa: $((CAIXA_KB / 1024)) MB"
fi

# 6) aviso no Telegram so se, depois de limpar, continuar acima de 85% (uma vez por dia)
U1=$(uso)
if [ "$U1" -gt "$LIMITE_AVISO" ] && [ "$(ler aviso_disco)" != "$HOJE" ] && marca aviso_disco "$HOJE"; then
  top=$(timeout 600 du -xk --max-depth=2 / 2>/dev/null | awk -F/ 'NF==3 && $2!=""' | sort -rn | head -5 |
        awk '{printf "%s %.1f GB; ", $2, $1/1048576}')
  "$GRITAR" "O disco da VPS continua a ${U1}% depois da limpeza automatica ($(df_linha)). O que ocupa mais: ${top}Isto ja nao e lixo: precisa de decisao (arquivar dados ou aumentar o disco). Aviso unico de hoje." 2>/dev/null
  registar "aviso disco ${U1}%: $top"
fi

# 7) resumo de uma linha por dia no e2e_log (o do dia anterior, na primeira corrida do dia seguinte)
DIA=$(ler dia)
if [ -z "$DIA" ]; then
  marca dia "$HOJE"
elif [ "$DIA" != "$HOJE" ]; then
  txt="dia $DIA: $(ler c_corridas) corridas, $(ler c_normal) limpezas normais, $(ler c_urgente) urgentes, libertou $(( $(ler c_kb) / 1024 )) MB, uso entre $(ler uso_min)% e $(ler uso_max)%, reserva apagada $(ler c_reserva_apagada) vezes; agora $(df_linha); caixa $((CAIXA_KB / 1024)) MB ($CAIXA_VELHOS com mais de 3 dias)"
  if e2e faxineiro-vps resumo-diario ok "$txt"; then
    for k in c_corridas c_normal c_urgente c_kb c_reserva_apagada uso_min uso_max; do rm -f "$RUN/$k"; done
    marca dia "$HOJE"
  fi
fi

# 8) corrida registada a pedido (provas)
if [ "${FAXINEIRO_E2E:-0}" = "1" ]; then
  e2e faxineiro-vps corrida-manual ok "modo=$MODO tipo=${TIPO:-nenhuma} limite_urgente=${LIMITE_URGENTE}% | antes: $DF0 | depois: $(df_linha) | a limpeza libertou $(( ${lib:-0} / 1024 )) MB | reserva: $([ -f "$RESERVA" ] && echo existe || echo nao existe)"
fi
exit 0
