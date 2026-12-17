#!/bin/bash
# Instala a porta fechada de serviços (bloco 1b) no anfitrião da VPS. Corre como root, a partir da pasta com os ficheiros.
# Tudo validado antes de recarregar: visudo -cf no sudoers, sshd -t na configuração. Reload (não restart) do sshd.
set -euo pipefail
cd "$(dirname "$0")"
PUB='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINB5HRqnkf/DGB6qdSXoWlyD1V+YajDKBGO78ZzFWi96 hermes-agent'
hoje=$(date +%Y%m%d)

install -o root -g root -m 0755 bora-servico-porta /usr/local/bin/bora-servico-porta
install -o root -g root -m 0440 sudoers-hermes-bora /etc/sudoers.d/hermes-bora
visudo -cf /etc/sudoers.d/hermes-bora
install -o root -g root -m 0644 70-hermes-exec.conf /etc/ssh/sshd_config.d/70-hermes-exec.conf
sshd -t
systemctl reload ssh 2>/dev/null || systemctl reload sshd
echo "sshd recarregado: $(systemctl is-active ssh 2>/dev/null || systemctl is-active sshd)"

# chave do contentor autorizada só para a porta
install -d -o hermes-exec -g hermes-exec -m 0700 /home/hermes-exec/.ssh
AK=/home/hermes-exec/.ssh/authorized_keys
[ -f "$AK" ] && cp -a "$AK" "$AK.bak-$hoje"
if ! grep -qF "$PUB" "$AK" 2>/dev/null; then
  printf 'restrict,command="/usr/local/bin/bora-servico-porta" %s\n' "$PUB" >> "$AK"
fi
chown hermes-exec:hermes-exec "$AK"; chmod 0600 "$AK"

# ferramenta do lado do contentor (/opt/data e partilhado)
install -o hermes-exec -g hermes-exec -m 0755 servico /opt/data/bin/servico

echo "--- sudo -l hermes-exec"; sudo -l -U hermes-exec | tail -n 12
echo "--- teste a partir do contentor: estado porteiro"
docker exec -u hermes hermes-agent-fvnc-hermes-agent-1 /opt/data/bin/servico estado porteiro | head -12
echo "--- teste: comando fora da lista tem de ser recusado"
docker exec -u hermes hermes-agent-fvnc-hermes-agent-1 sh -lc 'ssh -i /opt/data/.ssh/id_ed25519 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/opt/data/.ssh/known_hosts hermes-exec@172.16.1.1 "id; cat /etc/shadow" ; echo "codigo=$?"'
