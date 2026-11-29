#!/bin/bash
# Missao economia-api-2026-11-29, B1/B2 no porteiro do Motor Bora (root no HOST da VPS).
# Antes: copiar para /root/economia-2026-11-29/ os ficheiros patch_economia_20261129.py,
# prova_economia_20261129.py e ver_porteiro.py (desta pasta do repo).
# Faz: patch (com copias *.bak-economia-20261129) -> prova local -> reinicia o motor-bora -> confirma /saude e as
# decisoes do porteiro. Se o motor nao responder em 20 s, repoe os originais e reinicia.
set -u
ST=/root/economia-2026-11-29
M=/opt/motor-bora
SUF=bak-economia-20261129
cd $ST || exit 1
sed -i 's/\r$//' patch_economia_20261129.py prova_economia_20261129.py ver_porteiro.py
python3 $ST/patch_economia_20261129.py $M || exit 2
python3 $ST/prova_economia_20261129.py $M || { echo "PROVA_FALHOU: a repor"; cp -p $M/motor_bora/porteiro.py.$SUF $M/motor_bora/porteiro.py; cp -p $M/servidor_motor.py.$SUF $M/servidor_motor.py; exit 3; }
systemctl restart motor-bora
ok=0
for i in 1 2 3 4 5 6 7 8 9 10; do
  sleep 2
  if curl -s -m 3 http://127.0.0.1:8792/saude | grep -q '"ok": true'; then ok=1; break; fi
done
if [ $ok -ne 1 ]; then
  echo "MOTOR_NAO_RESPONDE: a repor"
  cp -p $M/motor_bora/porteiro.py.$SUF $M/motor_bora/porteiro.py
  cp -p $M/servidor_motor.py.$SUF $M/servidor_motor.py
  systemctl restart motor-bora
  journalctl -u motor-bora -n 30 --no-pager
  exit 4
fi
echo "MOTOR_OK"
python3 $ST/ver_porteiro.py
