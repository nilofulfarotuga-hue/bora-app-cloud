# -*- coding: utf-8 -*-
"""triagem.py (20/12/2026, missao whatsapp-definitivo, A2) -- saber QUEM escreve antes de responder.

Caso que obrigou a isto: a Leonora (registada em `cleaners`) mandou um audio a falar do trabalho e o robo respondeu que
a mensagem era para outra pessoa e ofereceu-lhe a lista de espera de estafetas. A ficha so olhava para users, drivers e
restaurants.

Cinco casos:
  cliente / estafeta / parceiro -> devolve None: segue o caminho de sempre (vendas, apoio-estafeta, voz-cerebro);
  prestador (limpeza, lavagem, servicos, Casa) -> pessoa da equipa: uma frase a quem escreveu + Telegram. Se a mensagem
      for claramente uma compra, segue a venda como qualquer cliente;
  pessoal (marcado pessoal no painel, ou pede para falar com o Danilo por assunto dele) -> "vou passar a mensagem"
      uma vez + Telegram com o texto. Uma compra ou uma queixa sai sempre do silencio. (20/12 20:38, Claude.ai: um
      numero desconhecido guardado com nome ficou "pessoal" e calou "quero ovos" e "faltou uma coisa no meu pedido".
      Guardado com nome NAO e pessoal: o telemovel e o da Bora e guarda clientes);
  desconhecido, primeiro contacto, sem dizer ao que vem -> uma pergunta curta com os quatro caminhos.
"""
import re
import time
import unicodedata

from . import fichas, supa

# tabela -> o que se diz a equipa. A ordem e a prioridade.
PRESTADORES = (("cleaners", "limpeza"), ("washers", "lavagem de carros"),
               ("casa_profissionais", "Casa e Manutenção"), ("service_providers", "serviços com marcação"))

TXT_PERGUNTA = ("É para fazer um pedido, para trabalhar connosco, para pôr a sua loja na Bora, ou outro assunto?")
TXT_PRESTADOR = "Já passei a sua mensagem à equipa, que lhe responde por aqui."
TXT_PESSOAL = "Olá! Vou passar a mensagem."
REPETIR_PRESTADOR_S = 2 * 3600      # nao repetir a mesma frase a cada bolha
VALIDADE_PERGUNTA_S = 24 * 3600     # passado isto, "1" ja nao e resposta a pergunta da triagem


def _limpo(t):
    t = re.sub(r"\[áudio transcrito\]\s*", " ", t or "", flags=re.I)
    t = "".join(c for c in unicodedata.normalize("NFD", t) if unicodedata.category(c) != "Mn").lower()
    return re.sub(r"\s+", " ", t).strip()


RE_COMPRA = re.compile(r"\b(quero|queria|preciso|precisava|encomendar|encomenda|comprar|pedir|mandar vir|manda vir|mandem|fazer (um )?pedido|"
                       r"tem|vendem|quanto custa|entregam|entrega|menu|ementa)\b")
RE_TRABALHO = re.compile(r"\b(trabalh\w*|emprego|vagas?|estafetas?|entregador\w*|motoboy|rider|inscri\w*|candidat\w*|curriculo|servico[s]? de limpeza para fazer)\b")
RE_LOJA = re.compile(r"\b(minha (loja|empresa|marca)|meu (restaurante|negocio|cafe|bar|estabelecimento)|ser parceir\w*|parceria|por a (minha )?loja|"
                     r"sou (o|a) (dono|dona|gerente|responsavel))\b")
RE_PROBLEMA = re.compile(r"\b(pedido|reembolso|devolu\w*|reclam\w*|cobr\w*|fatura|problema|atras\w*|nao chegou|faltou|falta|app|aplicacao|conta|codigo|"
                         r"pagamento|paguei|mb ?way|cartao|horario|horas|aberto|fechad\w*|reserva\w*|limpeza|boleia|farmacia|mercado)\b")


# compra sem duvida nenhuma: e o que tira um prestador ou um contacto guardado do caminho humano ("preciso de saber a
# morada da limpeza" nao e uma compra; "quero encomendar uma pizza" e)
RE_COMPRA_CLARA = re.compile(r"\b(encomendar|comprar|mandar? vir|fazer (um |uma )?(pedido|encomenda|compras)|quero pedir|queria pedir|"
                             r"(quero|queria|mandem|manda) (\d+|uma?|dois|duas|tres)\b(?! (resposta|ajuda|informac|pergunta|favor)))")


def quer_comprar(msg):
    t = _limpo(msg)
    return bool(RE_COMPRA_CLARA.search(t)) and not RE_TRABALHO.search(t) and not RE_LOJA.search(t)


# 20/12 (banco de frases): "o link não abre", "a que horas fecham?" ja trazem o assunto
RE_ASSUNTO = re.compile(r"\b(link|pag\w*|pago|morada|hor[aá]rio|que horas|entreg\w*|pre[cç]o|quanto (custa|e|fica)|abert[oa]|fecha\w*|"
                        r"estacionamento|onde (fica|ficam|e que)|app|conta|fatura|robo|rob[oô]|humano|pessoa|espera|pedido|encomenda|partid\w*|errad\w*)\b")


def diz_ao_que_vem(msg):
    """True se a mensagem ja traz o assunto: perguntar outra vez seria parvo. Um texto comprido tambem vai ao cerebro."""
    t = _limpo(msg)
    if not t or t.startswith("["):            # marcas do servidor (audio sem som, ficheiro): o cerebro sabe pedir
        return bool(t)
    return len(t) > 120 or any(r.search(t) for r in (RE_COMPRA, RE_TRABALHO, RE_LOJA, RE_PROBLEMA, RE_ASSUNTO))


def escolha(msg):
    """Resposta a pergunta da triagem -> 'pedido' | 'trabalho' | 'loja' | 'outro' | None (None = traz assunto proprio)."""
    t = re.sub(r"[.!?,;:)]+$", "", _limpo(msg)).strip()
    if re.fullmatch(r"(o |a |opcao )?(1|um|primeir[oa])|(e )?(para )?(fazer )?(um )?pedidos?|encomend\w*|comprar|pedir", t):
        return "pedido"
    if re.fullmatch(r"(o |a |opcao )?(2|dois|segund[oa])|(e )?(para )?(trabalh\w*|trabalho)( convosco| com voces| ai)?", t):
        return "trabalho"
    if re.fullmatch(r"(o |a |opcao )?(3|tres|terceir[oa])|(e )?(para )?(por |a )?(a )?(minha )?loja( na bora)?|parceir\w*|parceria", t):
        return "loja"
    if re.fullmatch(r"(o |a |opcao )?(4|quatro|quart[oa])|(e )?(para )?(um )?outr[oa]s?( assunto| coisa)?", t):
        return "outro"
    return None


FRASE_DA_ESCOLHA = {"pedido": "Quero fazer compras", "trabalho": "Quero trabalhar com a Bora",
                    "loja": "Quero pôr a minha loja na Bora", "outro": "É outro assunto, quero falar com a equipa"}


def procurar_prestador(numero):
    """{area, nome, estado, id} se o numero for de um prestador registado. Compara os 9 digitos, nunca so o fim."""
    n9 = re.sub(r"\D", "", str(numero or ""))[-9:]
    if len(n9) < 9:
        return None
    gosto = "*%s*%s*%s*" % (n9[:3], n9[3:6], n9[6:])          # aceita "925 213 942" e "925213942"
    achados = []
    for tabela, area in PRESTADORES:
        rows = supa.select(tabela, select="id,name,phone,approval_status", phone="ilike." + gosto, limit="5") or []
        for r in rows:
            if re.sub(r"\D", "", str(r.get("phone") or ""))[-9:] == n9:
                achados.append({"area": area, "tabela": tabela, "nome": (r.get("name") or "").strip(),
                                "estado": r.get("approval_status"), "id": r.get("id")})
                break
    if not achados:
        return None
    p = dict(achados[0])
    p["areas"] = [a["area"] for a in achados]
    return p


def e_pessoal(quem, ficha):
    """'sim' so quando esta marcado pessoal no painel (lista de contactos pessoais). Guardado com nome nao chega."""
    if (quem or {}).get("papel") not in ("amigo", "desconhecido", None):
        return ""
    f = ficha or {}
    return "sim" if (f.get("papel") == "pessoal" or f.get("tipo_conversa") == "pessoal-danilo") else ""


RE_DONO = re.compile(r"\b(falar|conversar|mensagem|recado) (com|para|ao) (o )?danilo\b|\b(e|es|sou) (o|a) (amig[oa]|irm[aã]o?|prim[oa]|mae|pai|tio|tia) do danilo\b|\bdanilo,? (sou|e) eu\b")
RE_QUEIXA = re.compile(r"reclam|reembols|devolvam|cobraram|enganaram|pessim|horrivel|vergonha|inadmiss|"
                       r"\b(veio|vieram|chegou|chegaram|entregaram|mandaram|trouxeram|pedido)\b.*\b(errad|trocad|fri[oa]|abert|estragad|partid|incomplet)|"
                       r"(estou|ainda estou|ja estou) a espera|a espera (ha|desde)|demor\w* (tanto|muito)|tanto tempo|\b(falt(ou|aram|a)|nao (chegou|veio|vieram)|nunca chegou)\b")


def sai_do_silencio(msg):
    """Compra ou queixa: nunca fica calada, nem num contacto pessoal."""
    t = _limpo(msg)
    return quer_comprar(msg) or bool(RE_QUEIXA.search(t)) or bool(re.search(r"\b(quero|queria|preciso) (de )?(\w+ )?(ovos|comida|pizza|mercado|farmacia|entrega)\b", t))


def decidir(numero, msg, ficha, quem, prestador, nome_guardado=None, agora=None):
    """Devolve {tipo, textos, telegram, msg} ou None (segue o caminho de sempre). Mexe em ficha['extra']['triagem'].
    `msg` na resposta substitui a mensagem (a escolha "2" vira "Quero trabalhar com a Bora")."""
    agora = agora or time.time()
    quem = quem or {}
    papel = quem.get("papel") or "desconhecido"
    extra = dict(ficha.get("extra") or {})
    tri = dict(extra.get("triagem") or {})

    def guardar(**k):
        tri.update(k)
        extra["triagem"] = tri
        ficha["extra"] = extra

    if papel in ("dono", "estafeta", "parceiro"):
        return None

    if prestador and not quer_comprar(msg):
        # nos servicos com marcacao o nome e o do negocio ("BeUnique"), nao o da pessoa
        primeiro = (ficha.get("nome") or "" if prestador.get("tabela") == "service_providers" else prestador.get("nome") or ficha.get("nome") or "").split(" ")[0]
        primeiro = primeiro if fichas.nome_de_pessoa(primeiro) else ""
        calar = agora - float(tri.get("prestador_em") or 0) < REPETIR_PRESTADOR_S
        if not calar:
            guardar(prestador_em=agora)
        return {"tipo": "prestador", "textos": [] if calar else [("Olá%s! " % ((", " + primeiro) if primeiro else "")) + TXT_PRESTADOR],
                "telegram": "WhatsApp da Bora — %s, prestador(a) de %s (%s, conta %s), escreveu: \"%s\". Respondi que a equipa "
                            "fala com ela/ele por aqui; a resposta é tua." % (
                                prestador.get("nome") or numero, " e ".join(prestador.get("areas") or [prestador.get("area") or "?"]),
                                numero, prestador.get("estado") or "?", _para_telegram(msg))}

    pessoal = e_pessoal(quem, ficha) or ("dono" if RE_DONO.search(_limpo(msg)) else "")
    if pessoal and not sai_do_silencio(msg):
        ja = bool(tri.get("pessoal_em"))
        if not ja:
            guardar(pessoal_em=agora)
        return {"tipo": "pessoal", "textos": [] if ja else [TXT_PESSOAL],
                "telegram": "WhatsApp da Bora — mensagem pessoal para ti, de %s (%s): \"%s\"" % (
                    nome_guardado or ficha.get("nome") or "um contacto teu", numero, _para_telegram(msg))}

    if papel not in ("desconhecido", "amigo") or prestador:
        return None

    perguntado = float(tri.get("perguntado_em") or 0)
    if perguntado and not tri.get("escolha") and agora - perguntado < VALIDADE_PERGUNTA_S:
        e = escolha(msg)
        guardar(escolha=e or "livre")
        return {"tipo": "escolha:" + e, "textos": [], "telegram": None, "msg": FRASE_DA_ESCOLHA[e]} if e else None

    primeiro_contacto = not perguntado and not ficha.get("ultima_resposta_bot_em")
    if primeiro_contacto and not diz_ao_que_vem(msg) and not sai_do_silencio(msg):
        guardar(perguntado_em=agora)
        return {"tipo": "pergunta", "textos": ["Olá! Aqui é a Bora.\n" + TXT_PERGUNTA], "telegram": None}
    return None


def _para_telegram(msg):
    return re.sub(r"\s+", " ", (msg or "").replace("[áudio transcrito]", "🎤")).strip()[:600]
