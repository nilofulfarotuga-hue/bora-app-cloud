# -*- coding: utf-8 -*-
"""voz_cerebro.py (08/12/2026, missao whatsapp-bora-sabe-tudo) -- a porta do PC passa a responder pelo cerebro unico.

Caso que obrigou a isto: a Rita (contacto das 2 farmacias parceiras) escreveu "Hoje ambas as farmacias estao
fechadas" e o caminho rapido (qwen pelo Motor Bora, SEM ferramentas) respondeu "Entregamos de farmacia na Guarda."
Agora TODA a mensagem individual vai para a Edge voz-cerebro (o mesmo cerebro do telefone e da VPS: Claude com as
ferramentas do Bora -- pedidos, conta, lojas abertas, produtos, livro, passar a equipa, e no WhatsApp tambem fechar
a loja de quem a representa, lista de espera de estafetas e parceiros novos). Sem respostas fixas.

A conversa vem de whatsapp_messages (ultimas 48 h deste numero) + a mensagem nova. Entra com a chave de servico que
o supa.py ja le (nunca se imprime). Se a Edge falhar: uma frase curta a dizer que a equipa responde aqui + Telegram.
"""
import datetime
import json
import re
import time
import urllib.error
import urllib.request

from . import propaganda, supa

TIMEOUT_S = 55   # ADENDO 3 (20/12): resposta em menos de 60 s
MAX_MENSAGENS = 16
_tenant = {"id": None, "t": 0.0}

FALHA_TEXTO = "Recebi a sua mensagem. A equipa responde-lhe aqui assim que possível."


_RE_INVOLUCRO = re.compile(r"^[\s\S]*?<response>|</response>[\s\S]*$", re.I)
_RE_MARCAS = re.compile(r"\bantml:[\w-]+|</?(?:response|thinking|answer)>", re.I)


def limpar(texto):
    """08/12 (prova 1): a resposta veio com marcas internas do modelo antes do texto ("...<response>Bom dia!...").
    Fica so o que esta dentro de <response>, e nenhuma marca sai para o cliente."""
    t = str(texto or "")
    if "<response>" in t.lower():
        t = _RE_INVOLUCRO.sub("", t)
    return _RE_MARCAS.sub("", t).strip()


def _tenant_bora():
    """id do tenant 'bora' (assistant_tenants): a conversa e '<tenant>:<numero>', como na VPS (links do painel)."""
    if _tenant["id"] and time.time() - _tenant["t"] < 3600:
        return _tenant["id"]
    try:
        t = supa.um("assistant_tenants", select="id", slug="eq.bora")
        _tenant.update(id=(t or {}).get("id"), t=time.time())
    except Exception:
        pass
    return _tenant["id"]


RE_NAO_SABE = re.compile(r"n[ãa]o tenho (essa|esta|a) informa|n[ãa]o sei\b|n[ãa]o consigo saber|n[ãa]o percebi|"
                         r"n[ãa]o tenho (a )?certeza|informa[çc][ãa]o confirmada|n[ãa]o tenho como saber|pode repetir", re.I)


def pedir_ao_agente(numero, pergunta, ja_disse, teste=False):
    """ADENDO 3 (20/12): o 3.o degrau. Poe a pergunta na fila wa_consultas_agente (o agente do PC, com livro, base so de
    leitura e pesquisa na web, responde na mesma conversa). Uma consulta aberta por conversa. Devolve True se ficou pedida."""
    if teste:
        return True
    try:
        conversa = "%s:%s" % (_tenant_bora(), numero)
        aberta = supa.select("wa_consultas_agente", select="id", conversa="eq." + conversa, estado="in.(pendente,a_tratar)",
                             prazo_ate="gt." + time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), limit="1")
        if aberta:
            return True
        supa.insert("wa_consultas_agente", {"canal": "whatsapp", "conversa": conversa, "numero": numero, "teste": False,
                                            "pergunta": (pergunta or "")[:1200] + "\n(o robô já tentou: %s)" % (ja_disse or "")[:600],
                                            "contexto": [{"de": "origem", "texto": "voz_cerebro.py: resposta sem certeza"}]},
                    devolve=False)
        return True
    except Exception:  # noqa: BLE001
        return False


def sem_nao_sei(textos):
    """Tira as frases "nao tenho essa informacao"/"nao sei". Devolve (textos_limpos, tinha_nao_sei)."""
    tinha, out = False, []
    for t in textos or []:
        frases = re.split(r"(?<=[.!?])\s+", t)
        boas = [f for f in frases if not RE_NAO_SABE.search(f)]
        tinha = tinha or len(boas) != len(frases)
        if boas:
            out.append(" ".join(boas))
    return out, tinha


def _variantes(numero):
    n = "".join(c for c in str(numero or "") if c.isdigit())
    v9 = n[-9:]
    return sorted({n, v9, "351" + v9})


def historico(numero, horas=48, prova=False):
    """20/12: os ensaios (porta=prova) nao entram numa conversa real; num ensaio, o que la respondemos conta como dito --
    sem isso o cerebro via so as perguntas e voltava a responder a todas ("preso na resposta anterior").
    Mensagens anteriores (sem a nova), em papeis user/assistant, seguidas iguais juntas, a comecar num user."""
    desde = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=horas)).isoformat()
    try:
        rows = supa.select("whatsapp_messages", select="direcao,texto,transcricao,tipo,decisao,enviada,porta,created_at",
                           numero="in.(%s)" % ",".join(_variantes(numero)), created_at="gte." + desde,
                           order="created_at.desc", limit="60")
    except Exception:
        rows = []
    linhas = []
    for r in reversed(rows):
        dec = r.get("decisao") or ""
        e_prova = r.get("porta") == "prova"
        if e_prova and not prova:
            continue
        if dec in ("historico", "silencio-missao") or dec.startswith("cron:"):
            continue
        if r.get("direcao") == "entrada":
            t = (r.get("texto") or "").strip()
            if r.get("tipo") == "audio" and r.get("transcricao"):
                t = "🎤 " + r["transcricao"].strip()
            if t:
                linhas.append(["user", t])
        elif r.get("direcao") == "saida" and (r.get("enviada") or e_prova):
            t = (r.get("texto") or "").strip()
            if t:
                linhas.append(["assistant", t])
    juntas = []
    for papel, t in linhas:
        if juntas and juntas[-1][0] == papel:
            juntas[-1][1] += "\n" + t
        else:
            juntas.append([papel, t])
    while juntas and juntas[0][0] != "user":
        juntas.pop(0)
    return juntas


MAX_ECRA = 20
_MARCA_TIPO = {"audio": "[nota de voz]", "imagem": "[imagem]", "video": "[vídeo]", "documento": "[documento]",
               "chamada_perdida": "[chamada perdida]"}


def conversa_do_ecra(contexto, msg_ids=None):
    """14/12 (F): as ultimas mensagens VISIVEIS da conversa no WhatsApp (as duas direcoes, tambem o que o Danilo ou
    outra sessao mandaram a mao -- a 12/12 mandou-se um video de oferta a A3 e o robo, sem isso, perguntou "com quem
    estou a falar"). Devolve [[papel, texto]] a comecar num user; o que a Bora mandou ANTES da primeira mensagem da
    pessoa entra como nota no inicio, em vez de se perder. As mensagens desta vez (msg_ids) ficam de fora: vao em `msg`."""
    ids = set(msg_ids or [])
    linhas = []
    for m in (contexto or [])[-MAX_ECRA:]:
        if not isinstance(m, dict) or (m.get("id") and m.get("id") in ids):
            continue
        t = (m.get("texto") or "").strip()
        marca = _MARCA_TIPO.get(m.get("tipo") or "")
        if marca:
            t = (marca + " " + t).strip()
        if not t:
            continue
        papel = "assistant" if m.get("dir") in ("saida", "saida-danilo") else "user"
        linhas.append([papel, t[:1500]])
    juntas = []
    for papel, t in linhas:
        if juntas and juntas[-1][0] == papel:
            juntas[-1][1] += "\n" + t
        else:
            juntas.append([papel, t])
    antes = []
    while juntas and juntas[0][0] == "assistant":
        antes.append(juntas.pop(0)[1])
    if antes:
        nota = "[antes disto, a Bora tinha mandado a esta pessoa: " + " / ".join(antes)[:1500] + "]"
        if juntas:
            juntas[0][1] = nota + "\n" + juntas[0][1]
        else:
            juntas.append(["user", nota])
    return juntas


RE_QUEM_E = re.compile(r"[^.!?\n]*(com quem (estou|estamos) a falar|quem (é|fala|está a falar)\s*\?|de que loja (é|fala|está))[^.!?\n]*[.!?]?", re.I)


def conhecida(ficha, conversa):
    """Ja sabemos quem e: a ficha tem nome provado, notas ou papel, ou ja ha mensagens nossas na conversa."""
    f = ficha or {}
    if (f.get("nome") and f.get("nome_fonte") in ("disse", "supabase", "danilo", "contacto_guardado")) or f.get("notas"):
        return True
    if f.get("papel") not in (None, "", "desconhecido"):
        return True
    return any(p == "assistant" or str(t).startswith("[antes disto") for p, t in conversa or [])


def nota_da_ficha(ficha):
    """Uma linha interna com o que a ficha sabe (nome provado, papel, notas). Vazia se nao sabe nada."""
    f = ficha or {}
    partes = []
    if f.get("nome") and f.get("nome_fonte") in ("disse", "supabase", "danilo", "contacto_guardado"):
        from . import fichas
        if fichas.nome_de_pessoa(f["nome"]):
            partes.append("nome: " + str(f["nome"])[:60])
    if f.get("papel") not in (None, "", "desconhecido"):
        partes.append("papel: " + str(f["papel"]))
    if f.get("notas"):
        partes.append("notas: " + re.sub(r"\s+", " ", str(f["notas"]))[:500])
    return ("[dados internos da ficha, nao sao da pessoa: " + "; ".join(partes) + "]") if partes else ""


def sem_pergunta_quem(texto):
    """Tira a pergunta "com quem estou a falar / de que loja e" de uma resposta a quem ja conhecemos."""
    t = RE_QUEM_E.sub("", texto or "").strip()
    return re.sub(r"\s{2,}", " ", t).strip()


_RE_LINK_LOJA = re.compile(r"[^.!?\n]*(?:https?://)?app\.boraguarda\.com/#/loja/[\w-]+[^.!?\n]*[.!?]?", re.I)
PEDE_AQUI = "Se quiseres pedir, escreve-me aqui o que queres e eu trato disso."


def vender_aqui(texto, msg):
    """20/12: com a venda pela conversa ligada, o link da loja nao sai como resposta (so a quem pede o link ou a app)."""
    if re.search(r"\b(link|app|aplica[cç][aã]o|site)\b", msg or "", re.I) or not _RE_LINK_LOJA.search(texto or ""):
        return texto
    t = _RE_LINK_LOJA.sub("", texto)
    return (re.sub(r"\n{3,}", "\n\n", t).strip() + "\n" + PEDE_AQUI).strip()


def responder(numero, msg, nome_guardado=None, teste=False, registar=None, contexto=None, ficha=None, msg_ids=None,
              imagens=None, voz=False, venda=None):
    """Devolve a decisao no formato do agente: {acao, textos, modelo, ferramentas, caminho, segundos, escalado}.
    None se a Edge nao respondeu (quem chama decide o que dizer)."""
    registar = registar or (lambda o: None)
    t0 = time.time()
    ecra = conversa_do_ecra(contexto, msg_ids)
    conversa = ecra or historico(numero, prova=teste)
    ja_conhecida = conhecida(ficha, conversa)
    extra = nota_da_ficha(ficha)
    if ja_conhecida:
        extra = (extra + "\n" if extra else "") + ("[ja conhecemos esta pessoa (ficha ou conversa acima): responde ao assunto e "
                                                   "nao perguntes com quem estas a falar nem de que loja e]")
    novo = (msg + ("\n" + extra if extra else "")).strip()
    if conversa and conversa[-1][0] == "user":
        conversa[-1][1] += "\n" + novo
    else:
        conversa.append(["user", novo])
    conversa = conversa[-MAX_MENSAGENS:]
    while conversa and conversa[0][0] != "user":
        conversa.pop(0)
    tenant = _tenant_bora()
    dados = {"canal": "whatsapp", "telefone": numero, "mensagens": [{"role": p, "content": t} for p, t in conversa],
             "conversa": ("%s:%s" % (tenant, numero)) if tenant else numero, "teste": bool(teste)}
    from . import fichas
    if fichas.nome_de_pessoa(nome_guardado):
        dados["push_name"] = nome_guardado
    if venda:
        dados["venda_aqui"] = venda  # 20/12: os pedidos fazem-se nesta conversa (bloco VENDA_NO_WHATSAPP da Edge)
    if voz:
        dados["voz"] = True          # 17/12 (4b): a Edge escreve para ser OUVIDO (bloco NOTA_DE_VOZ)
    # Adendo 1 (08/12): quem fala. O nome guardado no telemovel so chega por aqui (a base nao o tem): guardado com
    # nome e sem conta Bora = amigo / contacto pessoal do dono (conversa humana, nao vende, nao mexe em contas).
    try:
        quem = supa.rpc("wa_quem_fala", {"p_tel": numero}) or {}
        # 20/12 20:38 (Claude.ai): guardado com nome NAO chega para ser pessoal; so a ficha marcada pessoal no painel.
        f_ = ficha or {}
        if nome_guardado and quem.get("papel") == "desconhecido" and (f_.get("papel") == "pessoal" or f_.get("tipo_conversa") == "pessoal-danilo"):
            quem = {"papel": "amigo", "nome": nome_guardado.split()[0],
                    "nota": "Contacto guardado no telemovel de quem gere o numero, sem conta Bora: contacto pessoal. "
                            "Conversa humana e curta, nao vendes, nao mexes em contas, e a equipa e avisada."}
        if quem:
            if quem.get("nome") and not fichas.nome_de_pessoa(quem["nome"]):
                quem = {k: v for k, v in quem.items() if k != "nome"}
            dados["quem"] = quem
    except Exception as e:  # noqa: BLE001 -- sem isto a Edge identifica sozinha
        registar({"evento": "wa-quem-fala-erro", "numero": numero, "erro": str(e)[:160]})
        quem = {}
    # 14/12 (G): venda/publicidade de alguem de fora da Bora -> uma frase educada e uma linha ao Danilo (ate 3 fotos)
    papel = (quem or {}).get("papel") or ((ficha or {}).get("papel") if ficha else None)
    if propaganda.e_propaganda(msg, len(imagens or []), papel, ficha):
        propaganda.avisar_danilo(supa, numero, ficha, msg, imagens, teste=teste, registar=registar)
        registar({"evento": "propaganda", "numero": numero, "fotos": len(imagens or [])})
        return {"acao": "responder", "textos": [propaganda.RESPOSTA], "modelo": "propaganda", "ferramentas": [],
                "caminho": "propaganda", "segundos": round(time.time() - t0, 1), "escalado": False}
    if ecra:
        registar({"evento": "contexto-do-ecra", "numero": numero, "mensagens": len(ecra), "conhecida": ja_conhecida})
    corpo = json.dumps({"op": "responder", "dados": dados}, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(supa.URL + "/functions/v1/voz-cerebro", data=corpo, method="POST", headers={
        "Content-Type": "application/json", "Authorization": "Bearer " + supa.KEY, "apikey": supa.KEY})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT_S) as r:
            j = json.loads(r.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as e:
        registar({"evento": "voz-cerebro-erro", "numero": numero, "http": e.code, "erro": e.read()[:200].decode("utf-8", "replace")})
        return None
    except Exception as e:  # noqa: BLE001
        registar({"evento": "voz-cerebro-erro", "numero": numero, "erro": "%s: %s" % (type(e).__name__, str(e)[:200])})
        return None
    if j.get("agente_assumiu"):
        # 08/12 (adendo 1, escada c): o agente (Claude Code do PC, agente_consultas.py) tem esta conversa. A mensagem
        # ja foi para a fila wa_consultas_agente e a resposta dele sai pela whatsapp_saida: daqui nao sai nada.
        registar({"evento": "agente-tem-a-conversa", "numero": numero})
        return {"acao": "aguardar", "textos": [], "modelo": "agente", "ferramentas": [], "caminho": "agente-assumiu",
                "segundos": round(time.time() - t0, 1), "escalado": False}
    texto = limpar(j.get("texto") or "")
    if ja_conhecida and RE_QUEM_E.search(texto):
        # 14/12 (F): a A3 (grafica ja em conversa, video mandado a 12/12) ouviu "Com quem estou a falar?"
        registar({"evento": "pergunta-quem-tirada", "numero": numero, "texto": texto[:200]})
        texto = sem_pergunta_quem(texto) or "Diga-me, por favor, em que posso ajudar."
    if venda:
        texto = vender_aqui(texto, msg)
    if not texto:
        registar({"evento": "voz-cerebro-vazio", "numero": numero, "resposta": str(j)[:300]})
        return None
    ferramentas = []
    for m in j.get("novas_mensagens") or []:
        if m.get("role") != "assistant" or not isinstance(m.get("content"), list):
            continue
        for b in m["content"]:
            if isinstance(b, dict) and b.get("type") == "tool_use":
                ferramentas.append({"nome": b.get("name"), "args": b.get("input")})
    return {"acao": "responder", "textos": [texto], "modelo": "voz-cerebro:" + str(j.get("motor") or ""),
            "ferramentas": ferramentas, "caminho": "voz-cerebro", "segundos": round(time.time() - t0, 1),
            "escalado": bool(j.get("escalado")), "custo_usd": j.get("custo_usd"), "erro": j.get("erro")}
