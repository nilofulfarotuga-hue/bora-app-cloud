# -*- coding: utf-8 -*-
"""porta_emparelhada.py — o vigia_porta.py só trabalha com a VPS emparelhada (15/12/2026).

Porquê: o /root/whatsapp-bora/vigia_porta.py reiniciava a porta do WhatsApp de 30 em 30 minutos e mandava
um aviso ao Telegram, mas a VPS não está emparelhada desde 02/10 (whatsapp_settings.vps_emparelhada=false):
a porta nunca liga, por isso cada volta era um reinício inútil e um aviso falso.

Regra: enquanto vps_emparelhada não for true, o vigia não reinicia nada e não avisa ninguém.
Se não for possível ler a definição (sem .env, sem rede), o vigia também se cala nessa volta: é preferível
saltar uma volta de 30 minutos a voltar a encher o Telegram de avisos falsos. Cada decisão fica numa linha
em /root/whatsapp-bora/vigia_calado.log (sem chaves).

A chave lê-se do .env da VPS (o mesmo do cérebro do WhatsApp), nunca do código.
Para ensaios: PORTA_EMPARELHADA_FORCAR=true|false salta a leitura.
"""
import json
import os
import re
import time
import urllib.parse
import urllib.request

ENV_PATHS = ["/opt/whatsapp-bora/.env", "/root/whatsapp-bora/.env"]
REGISTO = os.environ.get("VIGIA_CALADO_LOG", "/root/whatsapp-bora/vigia_calado.log")


def _ler_env(paths=None):
    d = {}
    for p in paths or ENV_PATHS:
        if not os.path.exists(p):
            continue
        with open(p, encoding="utf-8", errors="replace") as fh:
            for ln in fh:
                m = re.match(r"^\s*([A-Z0-9_]+)\s*=\s*(.*)$", ln.strip())
                if m and m.group(1) not in d:
                    d[m.group(1)] = m.group(2).strip().strip('"').strip("'")
    return d


def valor_verdadeiro(valor):
    """O value de whatsapp_settings é jsonb: true, "true" ou 1 contam como ligado; o resto não."""
    if isinstance(valor, bool):
        return valor
    if isinstance(valor, (int, float)):
        return valor == 1
    if isinstance(valor, str):
        return valor.strip().strip('"').lower() in ("true", "1", "sim")
    return False


def _registar(linha):
    try:
        with open(REGISTO, "a", encoding="utf-8") as fh:
            fh.write(time.strftime("%Y-%m-%d %H:%M:%S ") + linha + "\n")
    except OSError:
        pass


def ler_emparelhada(env=None, abrir=urllib.request.urlopen):
    """True/False conforme a definição; None se não deu para ler."""
    env = _ler_env() if env is None else env
    url = (env.get("SUPABASE_URL") or "").rstrip("/")
    chave = env.get("SUPABASE_SERVICE_ROLE_KEY") or ""
    if not url or not chave:
        return None
    q = urllib.parse.urlencode({"select": "value", "key": "eq.vps_emparelhada"})
    pedido = urllib.request.Request(
        f"{url}/rest/v1/whatsapp_settings?{q}",
        headers={"apikey": chave, "Authorization": f"Bearer {chave}", "Accept": "application/json"},
    )
    try:
        with abrir(pedido, timeout=15) as r:
            linhas = json.loads(r.read().decode("utf-8") or "[]")
    except Exception:
        return None
    if not linhas:
        return False  # sem a chave na tabela = nunca foi emparelhada
    return valor_verdadeiro(linhas[0].get("value"))


def emparelhada():
    """O vigia pode trabalhar? Só com a VPS emparelhada."""
    forcar = os.environ.get("PORTA_EMPARELHADA_FORCAR")
    if forcar is not None:
        return valor_verdadeiro(forcar)
    estado = ler_emparelhada()
    if estado is True:
        return True
    _registar("calado: vps_emparelhada=" + ("false" if estado is False else "ilegivel") + " (sem reiniciar, sem aviso)")
    return False
