#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
despachante.py — o Emerson deixa de responder a tudo sozinho e passa a saber a quem chamar.

Le o pedido, escolhe UM bot, invoca-o, recebe e devolve. Se nenhum servir, diz que responde
o proprio Emerson.

Regras duras (a VPS tem 1 core — uma rajada de bots poe-na de joelhos):
  - UM bot de cada vez. Nunca em paralelo.
  - No maximo 3 rondas por pedido.
  - Cada ronda tem tecto de tempo. Estourou, para e diz que estourou.

Como escolhe: le as listas "CHAMA-ME QUANDO" e "NAO ME CHAMES QUANDO" das almas
(/opt/data/profiles/<bot>/SOUL.md). Primeiro conta palavras (deterministico, sem gastar modelo);
so se ficar empatado e' que pergunta ao Motor Bora, perfil raciocinio.

  python3 despachante.py "texto do pedido"
  python3 despachante.py --so-escolher "texto"   -> diz o bot escolhido e porque, sem invocar
"""
import json
import os
import re
import subprocess
import sys
import unicodedata
import urllib.request

# --- decisor em sombra (noite-fecho-2026-09-24) ---------------------------
# A ferramenta vive em /opt/data/ferramentas/decidir.py. Se faltar, ou se a chave nao
# estiver no .env, `_sombra` fica None e tudo segue exactamente como seguia.
try:
    sys.path.insert(0, "/opt/data/ferramentas")
    from decidir import perguntar_em_sombra as _sombra
except Exception:  # noqa: BLE001
    _sombra = None


def _em_sombra(*a, **k):
    """Nunca rebenta quem chama: uma sombra que estraga trabalho nao e sombra."""
    if _sombra is None:
        return
    try:
        _sombra(*a, **k)
    except Exception:  # noqa: BLE001
        pass
# -----------------------------------------------------------------------------

PERFIS = "/opt/data/profiles"
def _bots():
    """Quem existe MESMO em disco. Lista fixa ja escondeu 20 agentes do despachante."""
    try:
        return tuple(sorted(
            d for d in os.listdir(PERFIS)
            if os.path.isfile(os.path.join(PERFIS, d, "SOUL.md"))))
    except Exception:
        return ("fiscal", "batedor", "escriba", "critico", "vendedor")


class _Bots(tuple):
    """Continua a ser iteravel como antes, mas le o disco a cada uso."""
    def __iter__(self):
        return iter(_bots())

    def __contains__(self, x):
        return x in _bots()

    def __len__(self):
        return len(_bots())


BOTS = _Bots()
CONTAINER = "hermes-agent-fvnc-hermes-agent-1"
# 23/10/2026 (missao omniroute-23-10): o modelo passa pelo OmniRoute (recuo automatico entre
# fornecedores, chave em /opt/data/.env). O Motor Bora antigo fica de reserva: se o OmniRoute
# nao responder, pedir_modelo() tenta la. Fica assim pelo menos ate 30/10.
MOTOR = os.environ.get("MOTOR_BORA_URL", "http://127.0.0.1:20128/v1")
MOTOR_RESERVA = "http://172.16.1.1:8792/v1"
TECTO_RONDA = 600           # segundos por ronda
MAX_RONDAS = 3
LOG = "/opt/data/rotinas/despachante.log.jsonl"


def sem_acentos(t):
    return "".join(c for c in unicodedata.normalize("NFD", (t or "").lower())
                   if unicodedata.category(c) != "Mn")


def registar(**o):
    import time
    o["ts"] = time.strftime("%Y-%m-%dT%H:%M:%S")
    try:
        with open(LOG, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(o, ensure_ascii=False, default=str) + "\n")
    except Exception:
        pass


# ── Supabase: e' daqui que o ecra "Motores e Agentes" do painel admin le ──
def _supa():
    e = {}
    for p in ("/opt/whatsapp-bora/.env", "/opt/data/.env"):
        try:
            for ln in open(p, encoding="utf-8"):
                ln = ln.strip()
                if ln and not ln.startswith("#") and "=" in ln:
                    k, v = ln.split("=", 1)
                    e.setdefault(k.strip(), v.strip().strip('"').strip("'"))
        except Exception:
            pass
    return (e.get("SUPABASE_URL") or "").rstrip("/"), e.get("SUPABASE_SERVICE_ROLE_KEY") or ""


def _rest(caminho, metodo="GET", corpo=None, prefer="return=minimal"):
    url, chave = _supa()
    if not url or not chave:
        return None
    h = {"apikey": chave, "Authorization": "Bearer " + chave,
         "Content-Type": "application/json", "Prefer": prefer}
    dados = json.dumps(corpo).encode() if corpo is not None else None
    req = urllib.request.Request(url + "/rest/v1/" + caminho, data=dados, headers=h, method=metodo)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            txt = r.read().decode() or "[]"
            return json.loads(txt) if txt.strip().startswith(("[", "{")) else []
    except Exception as e:
        registar(evento="supabase-falhou", caminho=caminho, erro=str(e)[:200])
        return None


_COLUNAS_NOVAS = [True]   # agentes_estado.arquivado/substituto (hermes-diretor-2026-11-20); False se ainda nao existem


def estado_agente(bot):
    """Tres estados (hermes-diretor-2026-11-20): 'ativo' (relogio ou a pedido: pode ser acordado para uma
    tarefa mesmo com o interruptor desligado), 'arquivado' (faz o substituto) e 'bloqueado' (so o Danilo
    liga). Devolve (estado, substituto). Se nao der para ler, deixa passar (nao travar por duvida)."""
    import re as _re
    r = None
    if _COLUNAS_NOVAS[0]:
        r = _rest("agentes_estado?select=ligado,nota,arquivado,substituto&agente=eq." + bot)
        if r is None:
            _COLUNAS_NOVAS[0] = False
    if r is None:
        r = _rest("agentes_estado?select=ligado,nota&agente=eq." + bot)
    if not r:
        return "ativo", None
    linha = r[0]
    nota = (linha.get("nota") or "").strip()
    if nota.upper().startswith("BLOQUEADO"):
        return "bloqueado", None
    if linha.get("arquivado") or nota.upper().startswith("ARQUIVADO"):
        m = _re.search(r"substituto\s*=\s*([a-z0-9-]+)", nota, _re.I)
        return "arquivado", (linha.get("substituto") or (m.group(1) if m else None))
    return "ativo", None


def esta_ligado(bot):
    """Compatibilidade: so NAO se invoca quem esta arquivado ou bloqueado (desligado acorda-se)."""
    return estado_agente(bot)[0] == "ativo"


# 23/12/2026 (predio-bora, bloco 2): a corrida passa a ter INICIO. `invocar` abre a linha em agentes_corridas
# (ok = null, resultado "a correr") antes de chamar o bot e guarda o id aqui; `guardar_corrida` fecha essa linha
# (PATCH) em vez de abrir outra. O painel /admin/predio le ok IS NULL e quando < 30 min como "a trabalhar".
# Se o processo morrer a meio, a linha fica aberta: o painel deixa de a contar passados 30 min (sem sinal).
_CORRIDA_ABERTA = {}   # bot -> id da linha aberta em agentes_corridas


def abrir_corrida(bot, origem, pedido, despacho_id=None, conversa_id=None, modelo="perfil:raciocinio"):
    """Regista o inicio: uma linha com ok=null. Devolve o id (ou None; nunca rebenta quem chama)."""
    linha = {"agente": bot, "origem": origem, "pedido": (pedido or "")[:2000], "ok": None,
             "resultado": "a correr", "modelo": modelo}
    if conversa_id:
        linha["conversa_id"] = conversa_id
    if despacho_id:
        try:
            linha["despacho_id"] = int(despacho_id)
        except (TypeError, ValueError):
            pass
    try:
        r = _rest("agentes_corridas?select=id", "POST", linha, prefer="return=representation")
        cid = (r or [{}])[0].get("id") if isinstance(r, list) else None
    except Exception:  # noqa: BLE001
        cid = None
    if cid:
        _CORRIDA_ABERTA[bot] = cid
    bater_vps()
    return cid


def bater_vps():
    """Batimento da VPS em maquinas (parado desde 07/09/2026): quem corre o despachante e a VPS, logo esta viva."""
    import datetime
    try:
        _rest("maquinas?nome=eq.vps", "PATCH",
              {"ultima_vez": datetime.datetime.now(datetime.timezone.utc).isoformat(),
               "nota": "Hostinger srv1786862 - sinal dado pelo despachante.py (abrir_corrida) e pelo gatilho das corridas"})
    except Exception:  # noqa: BLE001
        pass


def guardar_corrida(bot, origem, pedido, ok, ms, resultado, erro=None,
                    conversa_id=None, despacho_id=None, modelo="perfil:raciocinio"):
    linha = {"agente": bot, "origem": origem, "pedido": (pedido or "")[:2000], "ok": ok,
             "ms": ms, "resultado": (resultado or "")[:4000], "erro": (erro or None),
             "modelo": modelo}
    if conversa_id:
        linha["conversa_id"] = conversa_id
    if despacho_id:
        linha["despacho_id"] = despacho_id
    cid = _CORRIDA_ABERTA.pop(bot, None)
    if cid:
        # fecha a corrida aberta pelo invocar (mesma linha: inicio em `quando`, fim agora em ms)
        r = _rest("agentes_corridas?id=eq.%s" % cid, "PATCH", linha)
        if r is not None:
            return
    _rest("agentes_corridas", "POST", linha)


def _seccao(texto, titulo):
    """As linhas de uma seccao da alma, ate ao proximo cabecalho."""
    m = re.search(r"^##+\s*%s.*$" % titulo, texto, re.M | re.I)
    if not m:
        return []
    resto = texto[m.end():]
    fim = re.search(r"^##+\s", resto, re.M)
    bloco = resto[:fim.start()] if fim else resto
    return [l.strip("-* \t") for l in bloco.splitlines() if l.strip().startswith(("-", "*"))]


def cartazes():
    """{bot: (linhas de chama-me, linhas de nao-me-chames)}"""
    out = {}
    for b in BOTS:
        p = os.path.join(PERFIS, b, "SOUL.md")
        try:
            t = open(p, encoding="utf-8", errors="replace").read()
        except Exception:
            continue
        out[b] = (_seccao(t, "CHAMA-ME QUANDO"), _seccao(t, "NAO ME CHAMES"))
    return out


VAZIAS = set("""a o as os um uma de do da dos das em no na nos nas e ou que se por para com sem
ja nao sim isso isto aquilo ha he e' eu tu ele nos vos eles me te lhe seu sua meu minha ao aos
mais menos muito pouco quando onde como qual quais quem tudo todo toda esta este essa esse
ser estar ter fazer diz dizer vai vou ir e depois antes so' também tambem""".split())


def palavras(t):
    return {w for w in re.findall(r"[a-z0-9]{3,}", sem_acentos(t)) if w not in VAZIAS}


def escolher(pedido):
    """Devolve (bot, porque, pontuacoes). bot=None quando nenhum serve."""
    pp = palavras(pedido)
    cart, pontos = cartazes(), {}
    for b, (chama, nao) in cart.items():
        a = sum(len(pp & palavras(l)) for l in chama)
        c = sum(len(pp & palavras(l)) for l in nao)
        pontos[b] = a - c
    melhor = max(pontos, key=lambda k: pontos[k]) if pontos else None
    if melhor and pontos[melhor] >= 2:
        segundos = sorted(pontos.values(), reverse=True)
        if len(segundos) < 2 or segundos[0] > segundos[1]:
            return melhor, "escolhido pelas listas da alma (pontos: %s)" % pontos, pontos
    # empate ou sinal fraco -> perguntar ao Motor Bora, perfil raciocinio
    b, porque = _escolher_com_modelo(pedido, cart)
    # SOMBRA: o decisor concorda com o agente escolhido? So grava; a escolha e a de cima.
    _em_sombra(
        "hermes-despachante",
        "Is the chosen agent the right one to answer this request?",
        {"pedido": (pedido or "")[:600], "agente_escolhido": b, "porque": porque,
         "pontos": {k: v for k, v in (pontos or {}).items()}},
        {"true": "Yes, this agent fits the request",
         "false": "No, another agent (or Emerson himself) would answer better"})
    return b, porque, pontos


def _chave_omniroute():
    try:
        for ln in open("/opt/data/.env", encoding="utf-8"):
            if ln.startswith("OMNIROUTE_API_KEY="):
                return ln.split("=", 1)[1].strip()
    except Exception:
        pass
    return ""


def pedir_modelo(corpo, origem, timeout):
    """POST /chat/completions no OmniRoute; se falhar, tenta o Motor Bora (reserva). Devolve o JSON."""
    ultimo = None
    for base in (MOTOR, MOTOR_RESERVA):
        h = {"Content-Type": "application/json", "X-Motor-Origem": origem}
        if base == MOTOR:
            h["Authorization"] = "Bearer " + _chave_omniroute()
        try:
            req = urllib.request.Request(base + "/chat/completions", data=corpo, headers=h)
            return json.loads(urllib.request.urlopen(req, timeout=timeout).read().decode())
        except Exception as e:
            ultimo = e
            registar(evento="modelo-falhou", base=base, origem=origem, erro=str(e)[:200])
    raise ultimo


def _escolher_com_modelo(pedido, cart):
    resumo = "\n".join(
        "%s -> chama-me: %s || nao me chames: %s" % (b, "; ".join(c[:4]), "; ".join(n[:3]))
        for b, (c, n) in cart.items())
    msg = ("Escolhe UM bot para tratar deste pedido, ou responde NENHUM se nenhum servir.\n"
           "Responde SO com o nome, em minusculas, sem mais nada.\n\n"
           "Bots:\n%s\n\nPedido: %s" % (resumo, pedido[:1500]))
    corpo = json.dumps({"model": "perfil:raciocinio",
                        "messages": [{"role": "user", "content": msg}],
                        "max_tokens": 12, "temperature": 0}).encode()
    try:
        d = pedir_modelo(corpo, "despachante", 120)
        r = sem_acentos(d["choices"][0]["message"]["content"]).strip()
        # Nome mais longo primeiro: "vendedor" e' subcadeia de "vendedor-servicos" e,
        # por ordem alfabetica, o curto ganhava sempre o longo. Custou uma escolha errada.
        for b in sorted(BOTS, key=len, reverse=True):
            if b == r or b in r:
                return b, "escolhido pelo modelo (perfil raciocinio)"
        return None, "o modelo disse que nenhum bot serve"
    except Exception as e:
        return None, "nao consegui perguntar ao modelo: %s" % str(e)[:120]


FALHAS_DISFARCADAS = (
    "api call failed", "todos os fornecedores falharam", "http 429", "http 5",
    "rate limit", "quota", "traceback (most recent call last)", "permissionerror",
    "connection refused", "timed out", "no such file",
)


def falhou_por_dentro(saida):
    """Um exit 0 nao prova nada: o erro vem no texto. Devolve True se a saida e' erro."""
    s = (saida or "").strip().lower()
    if not s:
        return True
    cabeca = s[:400]
    return any(m in cabeca for m in FALHAS_DISFARCADAS)


def invocar(bot, pedido, tecto=TECTO_RONDA):
    """UM bot, UMA ronda. Argumentos por posicao — nada de interpolar texto dentro de aspas."""
    # 23/10: sem -m — cada perfil usa o modelo do seu config.yaml (agentes; a torre usa `privado`,
    # que so passa por quem nao treina com os dados). Os perfis ainda no Motor Bora continuam no
    # perfil:raciocinio de sempre, que e o default deles.
    if bot == "emerson":
        # o diretor em pessoa (perfil principal): quando nenhum agente serve, faz ele, a serio.
        # 04/12/2026 (claude-mes-todo): trabalho da fila no combo "ronda" (Claude Haiku); o emerson.py poe
        # EMERSON_MODELO=agentes (Sonnet) so nas tarefas complexas pedidas pelo Danilo ou pela Claude.ai.
        guiao = 'cd /opt/data && exec hermes -m "${EMERSON_MODELO:-ronda}" -z "$2"'
    else:
        guiao = 'cd /opt/data && exec hermes -p "$1" --provider custom -z "$2"'
    cmd = ["docker", "exec", "-u", "hermes", "-e", "HOME=/opt/data",
           "-e", "EMERSON_MODELO=" + (os.environ.get("EMERSON_MODELO") or "ronda"), CONTAINER,
           "sh", "-lc", guiao, "_", bot, pedido]
    # 23/12 (predio-bora): o inicio fica registado antes de o bot correr (ok=null); guardar_corrida fecha-o.
    abrir_corrida(bot, os.environ.get("EMERSON_ORIGEM") or "despachante", pedido,
                  despacho_id=os.environ.get("EMERSON_DESPACHO_ID") or None,
                  conversa_id=os.environ.get("EMERSON_CONVERSA_ID") or None)
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=tecto)
        saida = (r.stdout or "").strip() or (r.stderr or "").strip()
        # O hermes sai com codigo 0 mesmo quando o modelo falhou e escreve o erro
        # na saida. Confiar no codigo de saida grava "ok" por cima de uma falha:
        # ja aconteceu com o redes a 2026-09-07 (HTTP 503) e ficou ok=true.
        # Olha-se o efeito, nao o involucro.
        return (r.returncode == 0 and bool(saida) and not falhou_por_dentro(saida)), saida[:6000], r.returncode
    except subprocess.TimeoutExpired:
        return False, "o bot %s passou dos %d segundos e foi parado" % (bot, tecto), -1
    except Exception as e:
        return False, "%s: %s" % (type(e).__name__, str(e)[:200]), -1


def despachar(pedido, rondas=1, origem="despachante"):
    import time
    rondas = max(1, min(int(rondas or 1), MAX_RONDAS))
    bot, porque, pontos = escolher(pedido)
    registar(evento="escolha", bot=bot, porque=porque, pontos=pontos, pedido=pedido[:200])
    if bot:
        est, subst = estado_agente(bot)
        if est == "bloqueado":
            return {"bot": bot, "porque": porque, "desligado": True,
                    "resposta": "O %s esta BLOQUEADO: so o Danilo o liga. Nao o invoquei." % bot}
        if est == "arquivado":
            registar(evento="arquivado", bot=bot, substituto=subst)
            tem_perfil = bool(subst) and os.path.isfile(os.path.join(PERFIS, subst, "SOUL.md"))
            bot = subst if (tem_perfil and subst != "emerson") else None
    if not bot:
        # ninguem serve (ou o substituto e o diretor): faz o proprio Hermes, a serio (hermes-diretor-2026-11-20)
        bot = "emerson"
        porque = ((porque or "") + " | sem agente: faz o diretor").strip(" |")
    saida = ""
    for i in range(rondas):
        t0 = time.time()
        ok, saida, rc = invocar(bot, pedido)
        ms = int((time.time() - t0) * 1000)
        registar(evento="invocacao", bot=bot, ronda=i + 1, ok=ok, rc=rc, ms=ms, bytes=len(saida))
        guardar_corrida(bot, origem, pedido, ok, ms, saida if ok else "", None if ok else saida[:1000])
        if ok:
            return {"bot": bot, "porque": porque, "ronda": i + 1, "ms": ms, "resposta": saida}
    return {"bot": bot, "porque": porque, "ronda": rondas,
            "resposta": "O %s nao respondeu em %d ronda(s). Ultimo erro: %s" % (bot, rondas, saida[:400])}


def main():
    args = [a for a in sys.argv[1:] if a != "--so-escolher"]
    if not args:
        print(__doc__)
        return 1
    pedido = " ".join(args)
    if "--so-escolher" in sys.argv:
        bot, porque, pontos = escolher(pedido)
        print(json.dumps({"bot": bot, "porque": porque, "pontos": pontos}, ensure_ascii=False))
        return 0
    print(json.dumps(despachar(pedido), ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
