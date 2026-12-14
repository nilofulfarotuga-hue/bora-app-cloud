# -*- coding: utf-8 -*-
"""nucleo.py — o coração do robô da página "Bora App Guarda" (missão robo-facebook-2026-12-14).

Comum às duas portas:
  - a VPS (robo_vps.py), pela API da Meta, 24 h: comentários nas publicações da página, Messenger e Instagram
    quando o token deixar;
  - o PC (servidor_facebook.py + extensão vigia-facebook-bora), pelo Business Suite no Chrome: comentários nos
    grupos (a API de Grupos acabou em 2024) e o que a API não deixar.

O ciclo de cada mensagem/comentário que entra:
  1. registar a entrada em redes_bora_mensagens (chave única canal+direcao+id_externo: nunca duas vezes);
  2. portões sem modelo: robô desligado, canal desligado, teto por hora, texto vazio, spam óbvio;
  3. perguntar ao cérebro voz-cerebro (canal "facebook": o mesmo cérebro e as mesmas ferramentas do WhatsApp, Haiku
     no simples e Sonnet no complexo, pelo crédito da API);
  4. "IGNORAR" -> ignorado; texto -> uma SAÍDA 'pendente-envio' para a porta certa; passou à equipa -> escalado
     (a saída leva a frase de espera e o Telegram já leva a resposta pronta);
  5. a porta envia e só marca 'confirmado' depois de ver a resposta publicada (ler de volta na API ou no ecrã).

Só biblioteca padrão. A chave de serviço vem do ambiente ou de um .env (nunca do repositório, nunca se imprime).
"""
import datetime
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request

AQUI = os.path.dirname(os.path.abspath(__file__))
FLUXO = "robo-facebook-2026-12-14"
CANAIS = ("facebook_messenger", "facebook_comentario", "facebook_comentario_grupo", "instagram_dm", "instagram_comentario")
TABELA = "redes_bora_mensagens"
TIMEOUT_CEREBRO_S = 90
MAX_HISTORICO = 14

ENV_PATHS = [
    os.path.join(AQUI, ".env"),
    os.path.join(AQUI, "..", "whatsapp-loja", "cerebro", ".env"),
    r"C:\BoraLocal\projetosflutter\bora_app\backend\.env",
    "/opt/robo-facebook/.env",
    "/opt/whatsapp-bora/.env",
    "/opt/data/.env",
]
COFRE_SUPABASE = "/opt/data/cofre/supabase.json"

# Spam óbvio sem gastar modelo (o resto o cérebro decide com "IGNORAR").
RE_SPAM = re.compile(
    r"(ganh[ea]r?|fa[cç]a|lucr\w+)\s.{0,20}(dinheiro|€|euros?)\s.{0,30}(casa|dia|semana)|bitcoin|cripto|forex|"
    r"investimento garantido|clique (no|neste) link|whatsapp\s*\+?\d{6,}|t\.me/|bit\.ly|onlyfans|"
    r"(sorteio|giveaway).{0,40}(clica|clique|link)", re.I)
RE_LINK_ALHEIO = re.compile(r"https?://(?!([\w-]+\.)*(boraguarda\.com|facebook\.com|fb\.com|instagram\.com|wa\.me/351937501673))\S+", re.I)
RE_SO_MARCACAO = re.compile(r"^(\s*@?[\wÀ-ÿ.'-]+(\s[\wÀ-ÿ.'-]+){0,3}\s*)$")


def agora():
    return datetime.datetime.now(datetime.timezone.utc)


def agora_iso():
    return agora().isoformat(timespec="seconds")


# --------------------------------------------------------------------------- Supabase
def _ler_env():
    d = {}
    for p in ENV_PATHS:
        if not os.path.exists(p):
            continue
        try:
            linhas = open(p, encoding="utf-8", errors="replace").read().splitlines()
        except OSError:
            continue
        for ln in linhas:
            m = re.match(r"^\s*(?:export\s+)?([A-Z0-9_]+)\s*=\s*(.*)$", ln.strip())
            if m and m.group(1) not in d:
                d[m.group(1)] = m.group(2).strip().strip('"').strip("'")
    if os.path.exists(COFRE_SUPABASE):
        try:
            c = json.load(open(COFRE_SUPABASE, encoding="utf-8"))
            d.setdefault("SUPABASE_URL", c.get("url", ""))
            d.setdefault("SUPABASE_SERVICE_ROLE_KEY", c.get("service_key", ""))
        except (OSError, ValueError):
            pass
    return d


class Supa:
    """REST do Supabase com a chave de serviço. `transporte` pode ser trocado nos testes."""

    def __init__(self, url=None, chave=None, transporte=None):
        env = _ler_env() if (url is None or chave is None) else {}
        self.url = (url or os.environ.get("SUPABASE_URL") or env.get("SUPABASE_URL") or "").rstrip("/")
        self.chave = chave or os.environ.get("SUPABASE_SERVICE_ROLE_KEY") or env.get("SUPABASE_SERVICE_ROLE_KEY") or ""
        self._t = transporte or self._http

    def _http(self, metodo, caminho, corpo=None, cab=None, timeout=20):
        if not self.url or not self.chave:
            raise RuntimeError("sem SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY")
        h = {"apikey": self.chave, "Authorization": "Bearer " + self.chave, "Content-Type": "application/json"}
        h.update(cab or {})
        data = json.dumps(corpo, ensure_ascii=False).encode("utf-8") if corpo is not None else None
        req = urllib.request.Request(self.url + caminho, data=data, method=metodo, headers=h)
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                raw = r.read()
                return r.status, (json.loads(raw.decode("utf-8")) if raw else None)
        except urllib.error.HTTPError as e:
            return e.code, e.read()[:500].decode("utf-8", "replace")

    def get(self, tabela, params):
        st, r = self._t("GET", "/rest/v1/%s?%s" % (tabela, urllib.parse.urlencode(params, safe="*.,()")))
        if st != 200:
            raise RuntimeError("GET %s HTTP %s: %s" % (tabela, st, str(r)[:200]))
        return r or []

    def inserir(self, tabela, linhas, ignorar_duplicados=False):
        prefer = "return=representation" + (",resolution=ignore-duplicates" if ignorar_duplicados else "")
        st, r = self._t("POST", "/rest/v1/%s" % tabela, linhas, {"Prefer": prefer})
        if st not in (200, 201):
            if ignorar_duplicados and st == 409:
                return []
            raise RuntimeError("POST %s HTTP %s: %s" % (tabela, st, str(r)[:200]))
        return r or []

    def mudar(self, tabela, filtro, valores):
        st, r = self._t("PATCH", "/rest/v1/%s?%s" % (tabela, urllib.parse.urlencode(filtro, safe="*.,()")), valores,
                        {"Prefer": "return=representation"})
        if st not in (200, 204):
            raise RuntimeError("PATCH %s HTTP %s: %s" % (tabela, st, str(r)[:200]))
        return r or []

    def cerebro(self, corpo, timeout=TIMEOUT_CEREBRO_S):
        return self._t("POST", "/functions/v1/voz-cerebro", corpo, None, timeout)


# --------------------------------------------------------------------------- registo e avisos
def e2e(sb, passo, estado, detalhe, device="robo-facebook"):
    try:
        sb.inserir("e2e_log", [{"fluxo": FLUXO, "passo": passo, "estado": estado, "detalhe": str(detalhe)[:3500],
                                "device": device}])
    except Exception:  # noqa: BLE001 -- o registo nunca pode parar o robô
        pass


def avisar(sb, texto, nivel="URGENTE"):
    """Telegram do Danilo pelo porteiro (a mesma entrada que o WhatsApp e o telefone usam)."""
    try:
        sb.inserir("porteiro_entrada", [{"origem": "robo-facebook", "nivel": nivel, "texto": texto[:3900]}])
        return True
    except Exception:  # noqa: BLE001
        return False


def definicoes(sb):
    d = {"ligado": True, "canais": {c: True for c in CANAIS}, "teto_hora": 20}
    try:
        for r in sb.get("voz_definicoes", {"select": "key,value", "key": "like.voz_redes_*"}):
            k, v = r.get("key"), r.get("value")
            if k == "voz_redes_robo_ligado":
                d["ligado"] = bool(v)
            elif k == "voz_redes_canais" and isinstance(v, dict):
                d["canais"].update({c: bool(x) for c, x in v.items() if c in CANAIS})
            elif k == "voz_redes_teto_hora":
                try:
                    d["teto_hora"] = max(1, int(v))
                except (TypeError, ValueError):
                    pass
    except Exception:  # noqa: BLE001 -- sem Supabase: fica o que está por defeito (o próximo passo falha e regista)
        pass
    return d


def fio_de(canal, conversa=None, publicacao=None, autor=None):
    """A chave da conversa: Messenger/DM pelo fio da Meta; comentários pela publicação + autor."""
    if canal in ("facebook_messenger", "instagram_dm"):
        return "%s:%s" % (canal, conversa or autor or "?")
    return "%s:%s:%s" % (canal, publicacao or "?", (autor or "?")[:80])


def assinatura(*partes):
    """Id estável para o que vem do ecrã sem id da Meta (autor + texto + publicação)."""
    import hashlib
    base = "|".join(re.sub(r"\s+", " ", str(p or "")).strip().lower() for p in partes)
    return "ecra:" + hashlib.sha1(base.encode("utf-8")).hexdigest()[:24]


def e_spam(texto):
    t = (texto or "").strip()
    if not t:
        return False
    return bool(RE_SPAM.search(t) or RE_LINK_ALHEIO.search(t))


# --------------------------------------------------------------------------- entradas
def registar_entrada(sb, item, porta, estado="novo"):
    """item: {canal, id_externo, fio, autor, autor_id, texto, link, grupo, publicacao, recebido_em, teste}.
    Devolve a linha criada, ou None se já existia (nunca se trata a mesma mensagem duas vezes)."""
    canal = item["canal"]
    if canal not in CANAIS:
        raise ValueError("canal desconhecido: %s" % canal)
    linha = {
        "canal": canal, "direcao": "entrada", "fio": item["fio"][:400], "id_externo": item.get("id_externo"),
        "autor": (item.get("autor") or "")[:120] or None, "autor_id": item.get("autor_id"),
        "texto": (item.get("texto") or "")[:8000], "link": item.get("link"), "grupo": item.get("grupo"),
        "publicacao": (item.get("publicacao") or "")[:600] or None, "recebido_em": item.get("recebido_em"),
        "quem": "cliente", "porta": porta, "estado": estado, "teste": bool(item.get("teste")),
        "detalhe": item.get("detalhe") or {},
    }
    r = sb.inserir(TABELA, [linha], ignorar_duplicados=True)
    return r[0] if r else None


def ja_conhecidos(sb, canal, ids):
    """Dos ids da Meta/ecrã, quais já estão na tabela (entrada ou saída)."""
    ids = [i for i in ids if i]
    if not ids:
        return set()
    out = set()
    for i in range(0, len(ids), 40):
        lote = ids[i:i + 40]
        lista = ",".join('"%s"' % x.replace('"', "") for x in lote)
        for r in sb.get(TABELA, {"select": "id_externo", "canal": "eq." + canal, "id_externo": "in.(%s)" % lista}):
            out.add(r["id_externo"])
    return out


def respostas_ultima_hora(sb, canal):
    desde = (agora() - datetime.timedelta(hours=1)).isoformat(timespec="seconds")
    try:
        return len(sb.get(TABELA, {"select": "id", "canal": "eq." + canal, "direcao": "eq.saida", "quem": "eq.robo",
                                   "criado_em": "gte." + desde}))
    except Exception:  # noqa: BLE001
        return 0


def historico(sb, fio, sem_id=None):
    """A conversa até aqui (papéis user/assistant, seguidas iguais juntas, a começar num user)."""
    try:
        rows = sb.get(TABELA, {"select": "id,direcao,texto,estado", "fio": "eq." + fio, "order": "criado_em.desc",
                               "limit": "40"})
    except Exception:  # noqa: BLE001
        rows = []
    linhas = []
    for r in reversed(rows):
        if r.get("id") == sem_id or not (r.get("texto") or "").strip():
            continue
        if r["direcao"] == "entrada":
            linhas.append(["user", r["texto"].strip()])
        elif r.get("estado") in ("confirmado", "enviado"):
            linhas.append(["assistant", r["texto"].strip()])
    juntas = []
    for papel, t in linhas:
        if juntas and juntas[-1][0] == papel:
            juntas[-1][1] += "\n" + t
        else:
            juntas.append([papel, t])
    while juntas and juntas[0][0] != "user":
        juntas.pop(0)
    return juntas[-MAX_HISTORICO:]


# --------------------------------------------------------------------------- decidir
_RE_MARCAS = re.compile(r"</?(?:response|thinking|answer)>|\bantml:[\w-]+", re.I)


def limpar(texto):
    t = str(texto or "")
    if "<response>" in t.lower():
        t = re.sub(r"^[\s\S]*?<response>|</response>[\s\S]*$", "", t, flags=re.I)
    return _RE_MARCAS.sub("", t).strip()


def e_ignorar(texto):
    return bool(re.fullmatch(r"\W*IGNORAR\W*", (texto or "").strip(), re.I))


def decidir(sb, entrada, porta, defs=None, contexto_ecra=None):
    """Decide a resposta a UMA entrada já registada. Devolve {estado, saida?, motivo}.
    contexto_ecra: [[papel, texto]] lido do ecrã (o navegador vê também o que foi respondido à mão)."""
    defs = defs or definicoes(sb)
    canal = entrada["canal"]
    eid = entrada["id"]

    def marca(estado, motivo, **extra):
        valores = {"estado": estado, "detalhe": {**(entrada.get("detalhe") or {}), "motivo": motivo, **extra}}
        try:
            sb.mudar(TABELA, {"id": "eq.%s" % eid}, valores)
        except Exception:  # noqa: BLE001
            pass
        return {"estado": estado, "motivo": motivo}

    texto = (entrada.get("texto") or "").strip()
    if not defs.get("ligado"):
        return marca("novo", "robo-desligado")
    if not defs["canais"].get(canal, False):
        return marca("novo", "canal-desligado")
    if not texto:
        return marca("ignorado", "sem-texto")
    if e_spam(texto):
        return marca("spam", "spam-obvio")
    if respostas_ultima_hora(sb, canal) >= defs.get("teto_hora", 20):
        return marca("novo", "teto-por-hora")

    marca("a-responder", "a-pensar")
    conversa = [list(x) for x in (contexto_ecra or historico(sb, entrada["fio"], sem_id=eid))]
    if conversa and conversa[-1][0] == "user":
        if texto not in conversa[-1][1]:
            conversa[-1][1] += "\n" + texto
    else:
        conversa.append(["user", texto])
    while conversa and conversa[0][0] != "user":
        conversa.pop(0)
    dados = {
        "canal": "facebook", "canal_rede": canal, "conversa": entrada["fio"], "autor": entrada.get("autor"),
        "autor_id": entrada.get("autor_id"), "link": entrada.get("link"), "grupo": entrada.get("grupo"),
        "publicacao": entrada.get("publicacao"), "mensagem_id": str(eid), "teste": bool(entrada.get("teste")),
        "mensagens": [{"role": p, "content": t} for p, t in conversa[-MAX_HISTORICO:]],
    }
    t0 = time.time()
    try:
        st, j = sb.cerebro({"op": "responder", "dados": dados})
    except Exception as e:  # noqa: BLE001
        st, j = 0, "%s: %s" % (type(e).__name__, str(e)[:200])
    if st != 200 or not isinstance(j, dict):
        avisar(sb, "📘 Robô do Facebook: o cérebro não respondeu (%s). Ficou sem resposta: %s — «%s»%s" % (
            st, entrada.get("autor") or "sem nome", texto[:300], ("\nOnde: " + entrada["link"]) if entrada.get("link") else ""))
        return marca("erro", "cerebro-falhou", erro=str(j)[:300])
    resposta = limpar(j.get("texto"))
    motor = "voz-cerebro:" + str(j.get("motor") or "")
    segundos = round(time.time() - t0, 1)
    if e_ignorar(resposta):
        return marca("ignorado", "cerebro-disse-ignorar", motor=motor, segundos=segundos)
    if not resposta:
        avisar(sb, "📘 Robô do Facebook: resposta vazia do cérebro para %s — «%s»%s" % (
            entrada.get("autor") or "sem nome", texto[:300], ("\nOnde: " + entrada["link"]) if entrada.get("link") else ""))
        return marca("erro", "resposta-vazia", motor=motor, erro=str(j.get("erro") or "")[:300])
    escalado = bool(j.get("escalado"))
    saida = sb.inserir(TABELA, [{
        "canal": canal, "direcao": "saida", "fio": entrada["fio"], "texto": resposta[:8000], "link": entrada.get("link"),
        "grupo": entrada.get("grupo"), "autor": entrada.get("autor"), "autor_id": entrada.get("autor_id"),
        "resposta_a": eid, "quem": "robo", "porta": porta, "motor": motor, "estado": "pendente-envio",
        "teste": bool(entrada.get("teste")),
        "detalhe": {"escalado": escalado, "custo_usd": j.get("custo_usd"), "segundos": segundos,
                    "id_externo_entrada": entrada.get("id_externo")},
    }])[0]
    marca("escalado" if escalado else "a-responder", "resposta-pronta", motor=motor, saida=saida["id"])
    return {"estado": "escalado" if escalado else "a-responder", "saida": saida, "motivo": "resposta-pronta"}


def por_decidir(sb, porta, horas=2, limite=8):
    """Entradas desta porta que ainda esperam decisão (novas, ou travadas pelo teto/robô desligado há pouco).
    Mais de 2 h depois já não se responde sozinho: fica para a equipa no painel."""
    desde = (agora() - datetime.timedelta(hours=horas)).isoformat(timespec="seconds")
    return sb.get(TABELA, {"select": "*", "direcao": "eq.entrada", "porta": "eq." + porta, "estado": "eq.novo",
                           "criado_em": "gte." + desde, "order": "criado_em.asc", "limit": str(limite)})


# --------------------------------------------------------------------------- saídas
def saidas_pendentes(sb, porta, limite=10):
    return sb.get(TABELA, {"select": "*", "direcao": "eq.saida", "porta": "eq." + porta,
                           "estado": "in.(pendente-envio)", "order": "criado_em.asc", "limit": str(limite)})


def entrada_de(sb, saida):
    if not saida.get("resposta_a"):
        return None
    r = sb.get(TABELA, {"select": "*", "id": "eq.%s" % saida["resposta_a"]})
    return r[0] if r else None


def saida_enviada(sb, saida, confirmado, id_externo=None, erro=None):
    """A porta diz o que aconteceu. Só 'confirmado' (visto publicado) fecha a entrada como respondida."""
    agora_ = agora_iso()
    if erro:
        tent = int(saida.get("tentativas") or 0) + 1
        final = tent >= 3
        sb.mudar(TABELA, {"id": "eq.%s" % saida["id"]},
                 {"estado": "erro" if final else "pendente-envio", "tentativas": tent, "erro": str(erro)[:500]})
        if final:
            avisar(sb, "📘 Robô do Facebook: não consegui publicar a resposta (3 tentativas) para %s.\nResposta: %s\nErro: %s%s" % (
                saida.get("autor") or "sem nome", (saida.get("texto") or "")[:600], str(erro)[:200],
                ("\nOnde: " + saida["link"]) if saida.get("link") else ""))
        return "erro" if final else "pendente-envio"
    valores = {"estado": "confirmado" if confirmado else "enviado", "enviado_em": saida.get("enviado_em") or agora_}
    if confirmado:
        valores["confirmado_em"] = agora_
    if id_externo:
        valores["id_externo"] = id_externo
    sb.mudar(TABELA, {"id": "eq.%s" % saida["id"]}, valores)
    if confirmado and saida.get("resposta_a"):
        try:
            ent = entrada_de(sb, saida)
            # A resposta do robô fecha o que estava a responder; a da equipa (painel) fecha também o que foi
            # passado à equipa (escalado), que fica à espera dela.
            fecha = ("a-responder", "novo", "escalado") if saida.get("quem") == "equipa" else ("a-responder", "novo")
            if ent and ent.get("estado") in fecha:
                sb.mudar(TABELA, {"id": "eq.%s" % ent["id"]}, {"estado": "respondido"})
        except Exception:  # noqa: BLE001
            pass
    return valores["estado"]
