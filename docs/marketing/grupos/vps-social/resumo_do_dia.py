#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""resumo_do_dia.py -- os quatro numeros do dia, em texto corrido, no Telegram.

Ordem do Danilo, 2026-09-06: "manda-me todos os dias no Telegram, em texto
corrido: quantos grupos na fila, quantas publicacoes sairam na pagina, quantas
nos grupos, e quantas visitas o site recebeu por origem."

TEXTO CORRIDO, de proposito: sem tabelas e sem emojis, porque isto e' para ser
ouvido em voz alta.

DE ONDE VEM CADA NUMERO
  fila     grupos_contagem.py -- a mesma contagem que o relatorio e o plano usam
  grupos   grupos/registo.json, so o que ficou mesmo em estado feito ou pendente
  pagina   log.md, as linhas de publicacao do proprio dia
  visitas  a tabela site_visits no Supabase, agrupada por origem
"""
import datetime
import json
import os
import re
import sys
import urllib.parse
import urllib.request

RAIZ = "/opt/data/social"
if RAIZ not in sys.path:
    sys.path.insert(0, RAIZ)

import grupos_contagem as gc                                      # noqa: E402

LOG = os.path.join(RAIZ, "log.md")
REGISTO = os.path.join(RAIZ, "grupos", "registo.json")
AVISO = os.path.join(RAIZ, ".aviso.conf")
ENV = "/opt/data/.env"
SUPA = ("https://ojykpzwqrtusfeakzrna.supabase.co/rest/v1/rpc/visitas_por_origem")

# O que conta como publicacao da pagina, e o nome que se lhe da em voz alta.
FORMATOS = [
    (r"IG REEL OK|FB VIDEO OK", "o reel"),
    (r"IG STORY: \d|FB STORY: ok", "o story"),
    (r"instagram=https://www\.instagram\.com/p/", "uma peca no feed"),
]


def ler_env(chave, ficheiros=(AVISO, ENV)):
    for f in ficheiros:
        if not os.path.isfile(f):
            continue
        try:
            for linha in open(f, encoding="utf-8", errors="ignore"):
                if linha.startswith(chave + "="):
                    return linha.split("=", 1)[1].strip().strip('"').strip("'")
        except OSError:
            continue
    return ""


def numero(n, singular, plural):
    return "%d %s" % (n, singular if n == 1 else plural)


def visitas_por_origem(hoje):
    """As visitas do site de hoje, agrupadas por origem."""
    chave = ler_env("SUPABASE_ANON_KEY", (ENV,))
    if not chave:
        return None, "nao consegui ler a chave do Supabase"
    corpo = json.dumps({"dia_pedido": hoje}).encode()
    req = urllib.request.Request(SUPA, data=corpo, headers={
        "apikey": chave, "Authorization": "Bearer " + chave,
        "Content-Type": "application/json"})
    try:
        linhas = json.load(urllib.request.urlopen(req, timeout=30))
    except Exception as e:                                        # noqa: BLE001
        return None, "o Supabase nao respondeu (%s)" % str(e)[:60]
    return {r["origem"]: r["total"] for r in linhas}, ""


def pessoas_e_robos(hoje):
    """Visitas de PESSOAS e de ROBOS, separadas, a partir de link_clicks.

    2026-09-07: o contador antigo (site_visits) guarda so a origem e o dia. Sem
    agente conta como visita tudo o que abre a pagina, e mediu-se nesse dia que
    a maior parte era o renderizador de pre-visualizacao das redes -- rajadas de
    tres e quatro no MESMO segundo a seguir a cada publicacao. 47 das 64 visitas
    reportadas ate esse dia (73 por cento) tinham essa forma.

    A tabela link_clicks guarda agente, referrer e IP truncado, e a funcao
    visitas_pessoas_e_robos classifica na leitura. Enquanto o site novo nao
    estiver publicado esta tabela vem vazia -- e nesse caso diz-se isso, em vez
    de apresentar zero pessoas como se fosse uma medicao.
    """
    chave = ler_env("SUPABASE_ANON_KEY", (ENV,))
    if not chave:
        return None, "nao consegui ler a chave do Supabase"
    url = SUPA.replace("visitas_por_origem", "visitas_pessoas_e_robos")
    corpo = json.dumps({"dia_pedido": hoje}).encode()
    req = urllib.request.Request(url, data=corpo, headers={
        "apikey": chave, "Authorization": "Bearer " + chave,
        "Content-Type": "application/json"})
    try:
        linhas = json.load(urllib.request.urlopen(req, timeout=30))
    except Exception as e:                                        # noqa: BLE001
        return None, "o Supabase nao respondeu (%s)" % str(e)[:60]
    if not linhas:
        return None, "ainda nao ha nenhuma visita com agente registado"
    return linhas, ""


def publicacoes_da_pagina(hoje):
    """Quantas PECAS a pagina publicou hoje, nao quantas linhas o log escreveu.

    Uma peca sai no Facebook E no Instagram e deixa duas linhas; contar linhas
    dava "o reel, o reel, o story, o story". O reel e o story sao um por dia; as
    pecas de feed (carrossel, formato extra, loja do dia) contam-se pelos
    enderecos distintos do Instagram.
    """
    if not os.path.isfile(LOG):
        return []
    fora, feed = [], set()
    tem_reel = tem_story = False
    for linha in open(LOG, encoding="utf-8", errors="ignore"):
        if hoje not in linha:
            continue
        if re.search(r"IG REEL OK|FB VIDEO OK", linha):
            tem_reel = True
        if re.search(r"IG STORY: \d|FB STORY: ok", linha):
            tem_story = True
        for m in re.finditer(r"https://www\.instagram\.com/p/[A-Za-z0-9_-]+", linha):
            feed.add(m.group(0))
    if tem_reel:
        fora.append("o reel")
    if tem_story:
        fora.append("o story")
    for _ in range(len(feed)):
        fora.append("uma peca no feed")
    return fora


# --- CONTAGEM POR SLOT (2026-09-07, cadencia nova) --------------------------
# Antes contavam-se FORMATOS ("o reel", "uma peca no feed"). Isso diz o que saiu
# mas nao diz o que FALTOU: se o story da manha nunca correu, o resumo ficava
# calado na mesma. Agora olha-se para a guarda de cada slot, que e o unico sinal
# que nao mente -- so e' criada depois de a publicacao ter mesmo saido.
SLOTS = [
    # (guarda, nome em voz alta, dias da semana em que e' esperado; None = todos)
    (".story-manha-feita-%s", "o story da manha", None),
    (".loja-feita-%s", "a loja do dia", None),
    (".extra-feito-%s", "o formato extra", None),
    (".reel-feito-%s", "o reel", (0, 2, 4)),
    (".carrossel-feito-%s", "o carrossel", (1, 3, 5)),
    (".story-feita-%s", "o story da noite", None),
    (".semana-feita-%s", "a grelha da semana", (6,)),
]


def slots_em_falta(hoje):
    """Devolve (feitos, faltaram) pelos ficheiros de guarda de hoje."""
    import datetime as _dt
    dia = _dt.date.fromisoformat(hoje).weekday()   # 0=segunda
    feitos, faltaram = [], []
    for molde, nome, dias in SLOTS:
        if dias is not None and dia not in dias:
            continue
        if os.path.isfile(os.path.join(RAIZ, molde % hoje)):
            feitos.append(nome)
        else:
            faltaram.append(nome)
    return feitos, faltaram


CAMPANHA = os.path.join(RAIZ, "campanha-pago-fastfood.json")


def campanha_paga(hoje):
    """As 3 linhas da campanha paga (missao guarda-primeiro-2026-10-26).

    Ordem de 25/10/2026: todos os dias, durante a campanha, gasto, cliques e 1.os pedidos.
    Regra de parar: dia 5 sem nenhum 1.o pedido -> nao renovar.
    O gasto e os cliques da Meta so se leem com uma chave com permissao de anuncios
    (META_ADS_TOKEN); a chave da pagina nao a tem, e isso diz-se em vez de inventar.
    A app nao le a origem da instalacao: os 1.os pedidos sao de TODAS as origens.
    """
    if not os.path.isfile(CAMPANHA):
        return []
    try:
        cfg = json.load(open(CAMPANHA, encoding="utf-8"))
    except Exception:                                             # noqa: BLE001
        return ["A campanha paga tem o ficheiro de configuracao estragado."]
    if cfg.get("estado") == "a_espera_de_fundos":
        return ["A campanha paga dos hamburgueres e supermercado esta pronta mas nao arrancou: "
                "a conta de anuncios da Meta tem 0 euros e nenhum metodo de pagamento. "
                "Pondo 25 euros na conta, publica-se no mesmo dia."]
    ini = datetime.date.fromisoformat(cfg["inicio"])
    fim = datetime.date.fromisoformat(cfg["fim"])
    dia = datetime.date.fromisoformat(hoje)
    if dia < ini or dia > fim + datetime.timedelta(days=1):
        return []
    n_dia = (dia - ini).days + 1
    n_tot = (fim - ini).days + 1
    origem = cfg.get("origem", "pago-fastfood")
    linhas = []

    gasto = None
    tok = ler_env("META_ADS_TOKEN", (ENV,))
    cid = cfg.get("campanha_id")
    if tok and cid:
        try:
            q = urllib.parse.urlencode({
                "fields": "spend,clicks,inline_link_clicks,actions",
                "time_range": json.dumps({"since": cfg["inicio"], "until": hoje}),
                "access_token": tok})
            r = json.load(urllib.request.urlopen(
                "https://graph.facebook.com/v21.0/%s/insights?%s" % (cid, q), timeout=30))
            d = (r.get("data") or [{}])[0]
            gasto = (float(d.get("spend") or 0), int(d.get("inline_link_clicks") or d.get("clicks") or 0))
        except Exception as e:                                    # noqa: BLE001
            gasto = str(e)[:60]
    if isinstance(gasto, tuple):
        linhas.append("Campanha paga dos hamburgueres e supermercado, dia %d de %d: gastou %.2f euros desde o "
                      "inicio, com teto de %s euros por dia, e a Meta conta %s no link."
                      % (n_dia, n_tot, gasto[0], cfg.get("orcamento_dia_eur", 5),
                         numero(gasto[1], "clique", "cliques")))
    else:
        linhas.append("Campanha paga dos hamburgueres e supermercado, dia %d de %d: o gasto e os cliques da "
                      "Meta nao os consigo ler daqui, %s; o teto e %s euros por dia, %s no total."
                      % (n_dia, n_tot,
                         "porque a chave da pagina nao tem permissao de anuncios" if gasto is None
                         else "porque a Meta respondeu com erro (%s)" % gasto,
                         cfg.get("orcamento_dia_eur", 5), cfg.get("orcamento_total_eur", 25)))

    chave = ler_env("HERMES_DECISOR_KEY", (ENV,))
    anon = ler_env("SUPABASE_ANON_KEY", (ENV,))
    num = None
    if chave and anon:
        corpo = json.dumps({"p_chave": chave, "p_origem": origem, "p_inicio": cfg["inicio"],
                            "p_dia": hoje}).encode()
        req = urllib.request.Request(SUPA.replace("visitas_por_origem", "campanha_pago_resumo"),
                                     data=corpo, headers={
                                         "apikey": anon, "Authorization": "Bearer " + anon,
                                         "Content-Type": "application/json"})
        try:
            num = json.load(urllib.request.urlopen(req, timeout=30))
        except Exception as e:                                    # noqa: BLE001
            linhas.append("Os numeros da campanha no Supabase nao vieram hoje (%s)." % str(e)[:60])
    if num:
        linhas.append("Pelo link do anuncio abriram a pagina de descarregar %s hoje e %s desde o inicio."
                      % (numero(num["visitas_dia"], "pessoa", "pessoas"),
                         numero(num["visitas_total"], "pessoa", "pessoas")))
        linhas.append("Primeiros pedidos pagos e entregues: %s hoje e %s desde o inicio; entraram %s "
                      "desde o inicio. A app nao diz de que anuncio veio cada cliente, por isto conta "
                      "todas as origens."
                      % (numero(num["primeiros_dia"], "cliente", "clientes"),
                         numero(num["primeiros_total"], "cliente", "clientes"),
                         numero(num["contas_total"], "conta nova", "contas novas")))
        if dia >= fim:
            if num["primeiros_total"] == 0:
                linhas.append("Regra de parar: chegou ao dia %d sem nenhum primeiro pedido, por isso a "
                              "campanha nao se renova." % n_tot)
            else:
                linhas.append("A campanha acaba hoje sozinha; renovar ou nao e decisao tua.")
    return linhas


def main():
    hoje = datetime.date.today().isoformat()
    contas = gc.resumo(gc.carregar())

    reg = json.load(open(REGISTO, encoding="utf-8")) if os.path.isfile(REGISTO) else {}
    grupos_hoje = [p for p in reg.get("publicacoes", [])
                   if p.get("data") == hoje and p.get("estado") in ("feito", "pendente")]

    pagina = publicacoes_da_pagina(hoje)
    visitas, porque = visitas_por_origem(hoje)

    partes = []
    partes.append(
        "Resumo do dia %s. Na fila dos grupos estao %s, mais %s por confirmar e "
        "%s a espera de resposta. O alvo continua a ser trinta."
        % (hoje,
           numero(contas["elegiveis"], "grupo elegivel", "grupos elegiveis"),
           numero(contas["por_confirmar"], "grupo", "grupos"),
           numero(contas["pedidos_a_espera"], "pedido de adesao",
                  "pedidos de adesao")))

    if pagina:
        partes.append("Na pagina sairam %s: %s."
                      % (numero(len(pagina), "publicacao", "publicacoes"),
                         ", ".join(pagina)))
    else:
        partes.append("Na pagina nao saiu nada hoje, e isso e' para corrigir.")

    feitos_slot, faltaram_slot = slots_em_falta(hoje)
    if faltaram_slot:
        partes.append("Do relogio do dia faltou %s."
                      % ", ".join(faltaram_slot))
    else:
        partes.append("O relogio do dia cumpriu-se todo: %s."
                      % ", ".join(feitos_slot))

    # 04/12/2026 (grupos-e-video-04-12): so conta como NO AR o que esta visivel no
    # grupo (estado feito); o que ficou no administrador diz-se a parte, por nome.
    if grupos_hoje:
        no_ar = [p.get("grupo_nome") or p.get("grupo") for p in grupos_hoje if p.get("estado") == "feito"]
        pend = [p.get("grupo_nome") or p.get("grupo") for p in grupos_hoje if p.get("estado") == "pendente"]
        frase = "Nos grupos ficaram no ar %s" % numero(len(no_ar), "publicacao", "publicacoes")
        frase += (": %s." % ", ".join(no_ar)) if no_ar else "."
        if pend:
            frase += " Ficaram %s a espera do administrador: %s." % (
                numero(len(pend), "publicacao", "publicacoes"), ", ".join(pend))
        partes.append(frase)
    else:
        partes.append("Nos grupos nao saiu nenhuma publicacao hoje.")

    linhas_pr, porque_pr = pessoas_e_robos(hoje)
    if linhas_pr:
        tot_p = sum(r["pessoas"] for r in linhas_pr)
        tot_r = sum(r["robos"] for r in linhas_pr)
        det = ", ".join(
            "%s por %s" % (numero(r["pessoas"], "pessoa", "pessoas"), r["origem"])
            for r in linhas_pr if r["pessoas"])
        partes.append(
            "Ao site chegaram %s e %s. %s"
            % (numero(tot_p, "pessoa", "pessoas"),
               numero(tot_r, "visita de robo", "visitas de robos"),
               ("Das pessoas: %s." % det) if det else
               "Nenhuma pessoa, so robos de pre-visualizacao."))
    else:
        partes.append("Pessoas e robos ainda nao os consigo separar hoje, porque %s."
                      % porque_pr)

    if visitas is None:
        partes.append("As visitas do site nao as consigo dizer hoje, porque %s."
                      % porque)
    elif not visitas:
        partes.append("O site nao recebeu visitas marcadas hoje.")
    else:
        ordenado = sorted(visitas.items(), key=lambda x: -x[1])
        detalhe = ", ".join("%s pela origem %s" % (numero(n, "visita", "visitas"), o)
                            for o, n in ordenado)
        partes.append("O contador antigo, que mistura pessoas e robos, marcou %s: %s."
                      % (numero(sum(visitas.values()), "visita", "visitas"), detalhe))

    partes.extend(campanha_paga(hoje))

    texto = " ".join(partes)
    print(texto)

    if os.environ.get("RESUMO_SEM_ENVIAR") == "1":
        print("SEM ENVIAR (ensaio)")
        return 0

    token = ler_env("TELEGRAM_BOT_TOKEN")
    chat = ler_env("TELEGRAM_HOME_CHANNEL")
    if not token or not chat:
        print("SEM CANAL: nao ha token nem chat para enviar", file=sys.stderr)
        return 1
    dados = urllib.parse.urlencode({"chat_id": chat, "text": texto}).encode()
    try:
        urllib.request.urlopen(
            "http://172.16.1.1:8796/o/resumo_do_dia/bot%s/sendMessage" % token, dados, timeout=30)
        import subprocess as _sp
        _sp.Popen(["bash", "/opt/data/voz/audio-add.sh", texto], env=dict(os.environ, AUDIO_CHAT=str(chat)))  # voz-audio-add
    except Exception as e:                                        # noqa: BLE001
        print("FALHOU o envio: %s" % str(e)[:100], file=sys.stderr)
        return 1
    print("enviado ao Telegram")
    return 0


if __name__ == "__main__":
    sys.exit(main())
