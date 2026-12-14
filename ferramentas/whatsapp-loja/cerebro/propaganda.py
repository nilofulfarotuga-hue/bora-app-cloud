# -*- coding: utf-8 -*-
"""propaganda.py (14/12/2026, missao whatsapp-sempre-ligado, G) -- publicidade e vendas de terceiros.

Caso: a 13/12 um vendedor de motas do Fundao mandou 13 fotos e um texto de venda ao WhatsApp da Bora. O robo
respondeu "passei a lista de documentos para ser vista" (como se fosse um pedido) e o Danilo recebeu 13 fotos de
"amigo Brasileiros" (o nome de um grupo). Agora:
  - a pessoa recebe UMA resposta curta e educada, sem "passei a equipa" nem promessas;
  - o Danilo recebe UMA linha (nome verdadeiro ou o numero, o negocio, o numero) e no maximo 3 fotos, com "+N fotos".

So conta como propaganda quem NAO tem nada com a Bora (desconhecido, sem conta, nao e parceiro/estafeta/cliente) e
escreve claramente a vender, sem falar da Bora (quem quer entrar na Bora como loja manda fotos e precos, e isso NAO e
propaganda: vai ao cerebro como sempre).
"""
import base64
import os
import re

RESPOSTA = "Obrigado pela mensagem! Neste momento não estamos à procura disso. Bom trabalho e boas vendas!"
MAX_FOTOS = 3

RE_VENDA = re.compile(
    r"\b(vendo|vende-se|vendem-se|[àa] venda|para venda|venda de|promo[çc][ãa]o|promo\b|desconto|pre[çc]o especial|"
    r"oferta especial|campanha|stand|motas?|motos?|carros?|viaturas?|km\b|quil[oó]metros|financiamento|retoma|"
    r"cat[áa]logo|revenda|revendedor|grossista|por apenas|s[oó] hoje|[uú]ltimas unidades|entrega imediata|"
    r"\d+[.,]?\d*\s?(€|eur|euros)\b|€\s?\d+)", re.I)
# Fala da Bora ou de uma relacao com ela (cliente, parceiro, estafeta). "entrega" e "pedido" sozinhos nao contam:
# aparecem em quase todos os anuncios ("entrega imediata", "faca o seu pedido").
RE_BORA = re.compile(
    r"\b(bora|app|aplica[çc][ãa]o|parceir\w*|estafeta|meu pedido|minha encomenda|do pedido|pedido n\.?[ºo]?|"
    r"minha loja|nossa loja|loja n[ao]|aderir|registar|inscrever|vender (na|no|pela|pelo)|montar a loja|"
    r"card[áa]pio|menu|restaurante|reserva)\b", re.I)
PAPEIS_DE_FORA = ("desconhecido", "amigo", "", None)


def e_propaganda(texto, n_imagens=0, papel=None, ficha=None):
    """True se e venda/publicidade de alguem de fora da Bora."""
    if papel not in PAPEIS_DE_FORA:
        return False
    f = ficha or {}
    if f.get("supabase_user_id") or f.get("supabase_driver_id") or f.get("supabase_restaurant_id") or f.get("lead_id"):
        return False
    t = re.sub(r"\[(?:imagem|áudio transcrito)[^\]]*\]", " ", texto or "", flags=re.I)
    if RE_BORA.search(t):
        return False
    sinais = len(set(m.group(0).lower() for m in RE_VENDA.finditer(t)))
    return sinais >= 2 or (sinais >= 1 and n_imagens >= 3)


def nome_para_danilo(ficha, numero):
    """So um nome provado (dito pela pessoa, da conta Bora, do Danilo ou do contacto guardado confirmado); senao o numero."""
    f = ficha or {}
    if f.get("nome") and f.get("nome_fonte") in ("disse", "supabase", "danilo", "contacto_guardado"):
        return f["nome"]
    return numero


def negocio(texto):
    """Uma linha curta do que vende (a primeira linha com sinal de venda; senao a primeira linha)."""
    linhas = [ln.strip() for ln in re.sub(r"\[[^\]]*\]", " ", texto or "").splitlines() if ln.strip()]
    for ln in linhas:
        if RE_VENDA.search(ln):
            return ln[:90]
    return (linhas[0][:90] if linhas else "sem texto")


def linha_para_danilo(numero, ficha, texto, n_fotos):
    nome = nome_para_danilo(ficha, numero)
    quem = nome if nome == numero else "%s (%s)" % (nome, numero)
    mais = (" +%d fotos" % (n_fotos - MAX_FOTOS)) if n_fotos > MAX_FOTOS else ""
    return ("📣 WhatsApp da Bora — propaganda de fora: %s — %s. Respondi numa frase educada, sem promessas.%s"
            % (quem, negocio(texto), mais))


def anexos(imagens):
    out = []
    for caminho in (imagens or [])[:MAX_FOTOS]:
        try:
            with open(caminho, "rb") as fh:
                out.append({"nome": os.path.basename(caminho), "b64": base64.b64encode(fh.read()).decode()})
        except Exception:  # noqa: BLE001
            continue
    return out


def avisar_danilo(supa, numero, ficha, texto, imagens, teste=False, registar=None):
    """Uma linha no porteiro (porteiro_entrada, nivel RESULTADO) com ate 3 fotos. Se a coluna anexos ainda nao
    existir (migracao por aplicar), vai so o texto. Provas: nivel INFO (nao incomoda)."""
    registar = registar or (lambda o: None)
    linha = {"origem": "whatsapp-bora", "nivel": "INFO" if teste else "RESULTADO",
             "texto": linha_para_danilo(numero, ficha, texto, len(imagens or []))}
    an = anexos(imagens)
    try:
        supa.insert("porteiro_entrada", dict(linha, anexos=an) if an else linha, devolve=False)
        registar({"evento": "propaganda-danilo-avisado", "numero": numero, "fotos": len(an), "total_fotos": len(imagens or [])})
        return True
    except Exception as e:  # noqa: BLE001
        if an:
            try:
                supa.insert("porteiro_entrada", linha, devolve=False)
                registar({"evento": "propaganda-danilo-avisado", "numero": numero, "fotos": 0, "sem_anexos": str(e)[:120]})
                return True
            except Exception as e2:  # noqa: BLE001
                e = e2
        registar({"evento": "propaganda-aviso-erro", "numero": numero, "erro": str(e)[:160]})
        return False
