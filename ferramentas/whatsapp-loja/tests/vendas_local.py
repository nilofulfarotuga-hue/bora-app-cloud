# -*- coding: utf-8 -*-
"""vendas_local.py (20/12/2026): corre a Edge vendas-whatsapp DESTE ramo no PC (Deno, porta 8000), para o banco de
frases a testar antes de publicar. Usa a mesma base de producao (so numeros de ensaio) e a chave que o robo ja le
(cerebro/supa.py); a chave passa so para o processo filho, nunca se imprime. Sem ANTHROPIC_API_KEY o cerebro rapido
fica desligado: o vendedor corre so com as regras (ensaio mais duro do que o do ar).

Uso: python tests/vendas_local.py   (fica a correr; Ctrl+C para parar)
"""
import json
import os
import subprocess
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(AQUI)
sys.path.insert(0, RAIZ)
from cerebro import supa  # noqa: E402

FUNCAO = os.path.normpath(os.path.join(RAIZ, "..", "..", "supabase", "functions", "vendas-whatsapp"))
env = dict(os.environ)
env["SUPABASE_URL"] = supa.URL
env["SUPABASE_SECRET_KEYS"] = json.dumps({"default": supa.KEY})
env.pop("ANTHROPIC_API_KEY", None)
print("vendas-whatsapp local em http://127.0.0.1:8000 (pasta %s)" % FUNCAO, flush=True)
sys.exit(subprocess.call(["deno", "run", "-A", "--no-check", "index.ts"], cwd=FUNCAO, env=env))
