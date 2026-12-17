#!/bin/bash
# Instala o vigia de email (bloco 5) no anfitrião da VPS: script + systemd service/timer de 2 em 2 minutos. Corre como root.
set -euo pipefail
cd "$(dirname "$0")"
install -o root -g root -m 0755 vigia_email.py /usr/local/bin/vigia_email.py
mkdir -p /opt/data/vigia-email && chown hermes-exec:hermes-exec /opt/data/vigia-email
cat > /etc/systemd/system/vigia-email.service <<'UNIT'
[Unit]
Description=Vigia de email da Bora (sem IA): email novo -> tarefa no despacho (equipa-reforco 17/12/2026)
After=network-online.target

[Service]
Type=oneshot
User=root
ExecStart=/usr/bin/python3 -I /usr/local/bin/vigia_email.py
TimeoutStartSec=90
UNIT
cat > /etc/systemd/system/vigia-email.timer <<'UNIT'
[Unit]
Description=Vigia de email da Bora de 2 em 2 minutos

[Timer]
OnBootSec=90
OnUnitActiveSec=2min
AccuracySec=20s

[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
# primeira corrida: marca o UID atual (não acorda ninguém com o passado)
/usr/bin/python3 -I /usr/local/bin/vigia_email.py
systemctl enable --now vigia-email.timer
systemctl list-timers --no-pager --no-legend | grep vigia-email
tail -n 2 /opt/data/vigia-email/vigia.log.jsonl
