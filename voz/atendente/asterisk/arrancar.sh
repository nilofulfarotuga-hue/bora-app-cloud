#!/bin/sh
# Gera a configuração do Asterisk a partir dos modelos + ambiente (a senha SIP nunca fica no git) e arranca.
# 07/12/2026 (chamadas de saída): a conta SIP da Zadarma vem de /etc/asterisk-bora-segredos/zadarma
# (pasta segredos/ ao lado do docker-compose, fora do git). Sem esse ficheiro a central só ATENDE;
# com ele, junta-se a linha de saída (pjsip-saida.conf) e fica a marca /var/voz/.saida-ligada que a
# central lê para começar a ligar.
set -e
mkdir -p /etc/asterisk /var/voz
if [ -f /etc/asterisk-bora-segredos/zadarma ]; then
  # shellcheck disable=SC1091
  . /etc/asterisk-bora-segredos/zadarma
fi
esc() { printf '%s' "$1" | sed -e 's/[\\|&]/\\&/g'; }
U=$(esc "${ZADARMA_SIP_USER:-}"); S=$(esc "${ZADARMA_SIP_SENHA:-}"); V=$(esc "${VOZ_SENHA:-}")
for f in pjsip.conf extensions.conf rtp.conf modules.conf manager.conf pjsip-saida.conf; do
  [ -f "/etc/asterisk-bora/$f" ] || continue
  sed -e "s|@ZADARMA_SIP_USER@|${U}|g" \
      -e "s|@ZADARMA_SIP_SENHA@|${S}|g" \
      -e "s|@VOZ_SENHA@|${V}|g" \
      -e "s|@IP_PUBLICO@|${IP_PUBLICO}|g" \
      "/etc/asterisk-bora/$f" > "/etc/asterisk/$f"
done
if [ -n "${ZADARMA_SIP_USER:-}" ] && [ -n "${ZADARMA_SIP_SENHA:-}" ]; then
  cat /etc/asterisk/pjsip-saida.conf >> /etc/asterisk/pjsip.conf
  date -u +%FT%TZ > /var/voz/.saida-ligada
else
  rm -f /var/voz/.saida-ligada
fi
rm -f /etc/asterisk/pjsip-saida.conf
chmod 600 /etc/asterisk/pjsip.conf /etc/asterisk/manager.conf
exec asterisk -f -vvv
