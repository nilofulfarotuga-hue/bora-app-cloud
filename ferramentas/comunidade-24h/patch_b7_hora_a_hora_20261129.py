# -*- coding: utf-8 -*-
"""patch_b7_hora_a_hora_20261129.py — missao economia-api-2026-11-29, bloco B7.

O ronda.py corre de 30 em 30 minutos (crontab do host: minutos 7 e 37) e, enquanto nenhuma personagem
tem token no cofre (meta/<conta>.json ou youtube/<conta>.json), so escreve "sem token" no e2e_log.
Este patch poe no inicio do main() uma guarda: sem nenhum token, a volta das :37 sai logo e calada;
a das :07 corre (fica de hora a hora). Basta um token aparecer para voltar sozinho ao ritmo de sempre.
Nao mexe no crontab (e do root do host). Copia de seguranca ronda.py.bak-b7-20261129. Idempotente.

Uso (dentro do contentor, como hermes): python3 patch_b7_hora_a_hora_20261129.py /opt/data/ferramentas/comunidade-24h/ronda.py
"""
import py_compile
import shutil
import sys

ALVO = sys.argv[1] if len(sys.argv) > 1 else "/opt/data/ferramentas/comunidade-24h/ronda.py"
MARCA = "economia-api B7"
GUARDA = '''    # 29/11/2026 (economia-api B7): sem nenhum token no cofre, so a volta das :07 corre (de hora a hora).
    if not a.ensaio and not a.conta and time.gmtime().tm_min >= 30:
        def _tem_token(c):
            for p in ("meta/%s.json" % c["conta"], "youtube/%s.json" % c["conta"]):
                try:
                    ler_cofre(p)
                    return True
                except Exception:  # noqa: BLE001
                    pass
            return False
        if not any(_tem_token(c) for c in lista):
            print("sem token em nenhuma conta: so de hora a hora (economia-api B7)")
            return
'''

src = open(ALVO, encoding="utf-8").read()
if MARCA in src:
    print("JA_APLICADO")
    sys.exit(0)
ancora = "    lista = contas()\n"
if src.count(ancora) != 1 or "def main():" not in src:
    print("ANCORA_NAO_ENCONTRADA (nada mudou)")
    sys.exit(2)
shutil.copy2(ALVO, ALVO + ".bak-b7-20261129")
novo = src.replace(ancora, ancora + GUARDA, 1)
open(ALVO, "w", encoding="utf-8").write(novo)
try:
    py_compile.compile(ALVO, doraise=True)
except py_compile.PyCompileError as e:
    shutil.copy2(ALVO + ".bak-b7-20261129", ALVO)
    print("NAO_COMPILA: reposto o original", str(e)[:200])
    sys.exit(3)
print("APLICADO")
