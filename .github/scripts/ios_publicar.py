# -*- coding: utf-8 -*-
"""Fecha o comboio do iPhone sozinho, depois do `altool --upload-app`.

Missao `ios-lancar-102-2026-09-23`. Porque existe: a 1.0.2 foi APROVADA pela
Apple a 22/09 e mesmo assim a App Store continuou a servir a 1.0 durante um dia
inteiro, porque a versao tinha sido criada com lancamento MANUAL e faltava
alguem carregar num botao. O Android ja se publica sozinho; o iPhone passa a
fazer o mesmo.

O que faz, por esta ordem, e tudo lido de volta (nada se da por bom por um 201):
  1. espera que a build acabada de enviar apareca e fique VALID;
  2. escolhe o nome da proxima versao (maior versionString existente + 1 no
     patch) e reaproveita a versao editavel se ja houver uma;
  3. cria/poe a versao com releaseType = AFTER_APPROVAL -- e' ISTO que faz a
     app ir para a loja sozinha assim que a Apple aprovar;
  4. liga a build a essa versao;
  5. escreve "O que ha de novo" em cada idioma que a ficha tiver, a partir de
     lojas/notas_de_versao/ (os mesmos ficheiros que vao para a Play); se a
     nota ja saiu numa versao anterior, escreve uma nota neutra e avisa, em vez
     de voltar a anunciar como novo o que ja e velho (nota-90 B4, 05/12/2026);
  6. submete para revisao (reviewSubmissions + item + submitted=true).

Pelo caminho mostra o retrato da ficha lido da Apple (idioma principal, idiomas
e nome em cada um) e avisa se nao for pt-PT com o nome combinado. So le.

Nao toca em preco, disponibilidade por pais, nem no estatuto de comerciante.
Se alguma coisa nao estiver como devia, sai com codigo != 0 e diz porque.

Variaveis: ASC_KEY_ID, ASC_ISSUER_ID, ASC_APP_ID, ASC_P8 (caminho do .p8),
BUILD_NUMBER, e opcionalmente SUBMETER_REVISAO=0 para so preparar.
"""
import json
import os
import sys
import time

import jwt
import requests

BASE = "https://api.appstoreconnect.apple.com"
KEY_ID = os.environ["ASC_KEY_ID"]
ISSUER = os.environ["ASC_ISSUER_ID"]
P8 = os.environ["ASC_P8"]
APP = os.environ.get("ASC_APP_ID", "6809954739")
BUILD_NUMBER = os.environ.get("BUILD_NUMBER", "")
SUBMETER = os.environ.get("SUBMETER_REVISAO", "1") != "0"
_RAIZ = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
# Notas de versao (nota-90 B4, 05/12/2026): UM ficheiro de texto por idioma,
# com o nome whatsnew-<idioma> (ex.: whatsnew-pt-PT), o mesmo para as duas lojas.
#   lojas/notas_de_versao/            -> Play (build_android.yml) e App Store
#   lojas/notas_de_versao_app_store/  -> so App Store (idiomas que a Play nao tem)
# Regras e limites em lojas/LEIA-ME.md.
PASTAS_NOTAS = [os.path.join(_RAIZ, "lojas", "notas_de_versao"),
                os.path.join(_RAIZ, "lojas", "notas_de_versao_app_store")]
# O que se escreve quando a nota do repo ja saiu numa versao anterior.
NOTA_DE_REDE = {
    "pt": "Correções e pequenas melhorias para a app ficar mais estável e mais rápida.",
    "en": "Bug fixes and small improvements to make the app more stable and faster.",
}
# O nome combinado para as duas lojas (ios/APP_STORE_COPY.md, 26 caracteres).
NOME_DA_FICHA = "Bora — entregas e serviços"

# Estados em que a versao ainda se pode editar/submeter.
# READY_FOR_REVIEW (10/10/2026): a versao ja esta numa submissao aberta mas o
# "Submeter" nao chegou a passar (corrida 177: 500 da Apple). Sem este estado
# aqui, a corrida seguinte tentava criar a versao +1 e a Apple dava 409 ("You
# cannot create a new version of the App in the current state") - corrida 178.
EDITAVEL = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED",
            "METADATA_REJECTED", "INVALID_BINARY", "READY_FOR_REVIEW"}
# Estados em que ja ha uma versao entregue a Apple e nao se pode submeter outra.
EM_ANALISE = {"WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE",
              "PROCESSING_FOR_APP_STORE", "PENDING_APPLE_RELEASE"}


def _token():
    with open(P8, "r", encoding="utf-8") as f:
        chave = f.read()
    agora = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": agora, "exp": agora + 1100,
                       "aud": "appstoreconnect-v1"}, chave,
                      algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})


def _h():
    return {"Authorization": "Bearer " + _token(), "Content-Type": "application/json"}


def _resp(r):
    try:
        return r.status_code, r.json()
    except Exception:
        return r.status_code, {"raw": r.text[:500]}


# Corrida 48186990484 (09/12/2026): o IPA subiu, mas a Apple nao respondeu em
# 60 s ao primeiro GET de esperar_build() e a corrida morreu sem submeter. Um
# GET so le, por isso pode repetir-se sem medo: espera e tenta outra vez.
# (POST/PATCH nao se repetem aqui: um "sem resposta" pode ja ter criado algo.)
GET_TENTATIVAS = 4
GET_ESPERAS = (15, 30, 60)


def get(path, **params):
    for tentativa in range(1, GET_TENTATIVAS + 1):
        try:
            return _resp(requests.get(BASE + path, headers=_h(), params=params,
                                      timeout=90))
        except (requests.exceptions.Timeout,
                requests.exceptions.ConnectionError) as e:
            if tentativa == GET_TENTATIVAS:
                raise
            espera = GET_ESPERAS[min(tentativa, len(GET_ESPERAS)) - 1]
            print("::warning::a Apple nao respondeu a GET %s (%s, tentativa %d/%d);"
                  " volto a tentar daqui a %d s" % (path.split("?")[0],
                                                    type(e).__name__, tentativa,
                                                    GET_TENTATIVAS, espera))
            time.sleep(espera)


# A Apple da no maximo 200 linhas por pagina e a app ja passou das 40 versoes.
LIMITE_POR_PAGINA = "200"


def get_todas(path, **params):
    """Como o get(), mas pede paginas de 200 e segue `links.next` ate ao fim.
    Devolve (200, {"data": [todas as linhas]}); se uma pagina falhar devolve
    o (codigo, json) dessa pagina, para quem chama tratar como trata o get()."""
    c, j = get(path, **dict(params, limit=LIMITE_POR_PAGINA))
    linhas = []
    for _ in range(100):  # tecto de seguranca: 100 paginas = 20 000 linhas
        if c != 200:
            return c, j
        linhas.extend(j.get("data") or [])
        seguinte = (j.get("links") or {}).get("next") or ""
        # So se segue um endereco da propria Apple (o pedido leva a chave).
        if not seguinte.startswith(BASE + "/"):
            break
        c, j = get(seguinte[len(BASE):])
    return 200, {"data": linhas}


def post(path, data):
    return _resp(requests.post(BASE + path, headers=_h(),
                               data=json.dumps({"data": data}), timeout=60))


def patch(path, data):
    return _resp(requests.patch(BASE + path, headers=_h(),
                                data=json.dumps({"data": data}), timeout=60))


def morre(msg):
    print("::error::" + msg)
    sys.exit(1)


def erro_apple(j):
    return "; ".join("%s: %s" % (e.get("title"), e.get("detail"))
                     for e in j.get("errors", [])) or json.dumps(j)[:300]


# -- 1. esperar a build ----------------------------------------------------
def esperar_build(minutos=40):
    """A Apple demora a processar o IPA. Sem VALID nao se liga nada."""
    limite = time.time() + minutos * 60
    visto = None
    while time.time() < limite:
        c, j = get("/v1/builds", **{"filter[app]": APP,
                                    "filter[version]": BUILD_NUMBER,
                                    "fields[builds]": "version,processingState,uploadedDate"})
        if c != 200:
            morre("nao consegui listar builds (%s): %s" % (c, erro_apple(j)))
        for b in j.get("data", []):
            estado = b["attributes"].get("processingState")
            if estado != visto:
                print("build %s: %s" % (BUILD_NUMBER, estado))
                visto = estado
            if estado == "VALID":
                return b["id"]
            if estado in ("INVALID", "FAILED"):
                morre("a build %s voltou %s da Apple - nao ha o que submeter."
                      % (BUILD_NUMBER, estado))
        if visto is None:
            print("build %s ainda nao apareceu no App Store Connect..." % BUILD_NUMBER)
        time.sleep(60)
    morre("passaram %d min e a build %s nao ficou VALID." % (minutos, BUILD_NUMBER))


# -- 2. que versao usar ----------------------------------------------------
def _chave_versao(v):
    """'1.0.10' -> (1, 0, 10), para ordenar versoes pelo numero e nao pelo texto."""
    partes = (v.split(".") + ["0", "0"])[:3]
    return tuple(int(p) if p.isdigit() else 0 for p in partes)


def proximo_nome(nomes):
    """Nome superior ao maior que ja existe - a Apple recusa repetir ou descer."""
    maior = max(nomes, key=_chave_versao) if nomes else "1.0.0"
    a, b, c = (list(_chave_versao(maior)) + [0, 0, 0])[:3]
    return "%d.%d.%d" % (a, b, c + 1)


def versao_alvo():
    c, j = get_todas("/v1/apps/%s/appStoreVersions" % APP,
                     **{"fields[appStoreVersions]": "versionString,appStoreState,releaseType"})
    if c != 200:
        morre("nao consegui listar as versoes (%s): %s" % (c, erro_apple(j)))
    todas = j.get("data", [])
    for d in todas:
        print("versao existente:", d["attributes"].get("versionString"),
              d["attributes"].get("appStoreState"), d["attributes"].get("releaseType"))

    # 30/09: ja ha uma versao na fila ou em analise da Apple? A Apple so deixa
    # uma de cada vez. Nao se cancela (voltava ao fim da fila): o IPA fica no
    # TestFlight e o proximo push depois da aprovacao leva tudo junto.
    for d in todas:
        if d["attributes"].get("appStoreState") in EM_ANALISE:
            print("::notice::versao %s esta %s na Apple - build %s fica no TestFlight; "
                  "o proximo push depois da aprovacao submete tudo junto."
                  % (d["attributes"].get("versionString"),
                     d["attributes"].get("appStoreState"), BUILD_NUMBER))
            return None, None

    # Ja ha uma versao editavel? Reaproveita-se - criar outra dava 409.
    for d in todas:
        if d["attributes"].get("appStoreState") in EDITAVEL:
            print("reaproveito a versao editavel", d["attributes"]["versionString"])
            return d["id"], d["attributes"]["versionString"]

    nome = proximo_nome([d["attributes"]["versionString"] for d in todas])
    c, j = post("/v1/appStoreVersions", {
        "type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": nome,
                       "releaseType": "AFTER_APPROVAL"},
        "relationships": {"app": {"data": {"type": "apps", "id": APP}}},
    })
    if c >= 300:
        morre("nao consegui criar a versao %s (%s): %s" % (nome, c, erro_apple(j)))
    print("versao %s criada" % nome)
    return j["data"]["id"], nome


# -- 3. lancamento automatico ----------------------------------------------
def por_automatica(vid):
    c, j = get("/v1/appStoreVersions/" + vid,
               **{"fields[appStoreVersions]": "releaseType"})
    if (j.get("data") or {}).get("attributes", {}).get("releaseType") == "AFTER_APPROVAL":
        print("releaseType ja e AFTER_APPROVAL")
        return
    c, j = patch("/v1/appStoreVersions/" + vid,
                 {"type": "appStoreVersions", "id": vid,
                  "attributes": {"releaseType": "AFTER_APPROVAL"}})
    if c >= 300:
        morre("nao consegui por releaseType=AFTER_APPROVAL (%s): %s" % (c, erro_apple(j)))
    c, j = get("/v1/appStoreVersions/" + vid,
               **{"fields[appStoreVersions]": "versionString,appStoreState,releaseType"})
    lido = j.get("data", {}).get("attributes", {})
    print("lido de volta:", json.dumps(lido, ensure_ascii=False))
    if lido.get("releaseType") != "AFTER_APPROVAL":
        morre("a Apple ficou com releaseType=%s - a app NAO se lancaria sozinha."
              % lido.get("releaseType"))


# -- 4. ligar a build ------------------------------------------------------
def tirar_da_submissao_aberta(vid):
    """(10/10) A versao ficou numa submissao que nao chegou a ser enviada:
    tira-se o item dela para a versao voltar a ser editavel. A submissao fica
    aberta e o submeter() volta a usa-la."""
    c, j = get("/v1/reviewSubmissions", **{"filter[app]": APP,
                                           "filter[state]": "READY_FOR_REVIEW",
                                           "fields[reviewSubmissions]": "state"})
    for s in (j.get("data") or []) if c == 200 else []:
        c2, j2 = get("/v1/reviewSubmissions/%s/items" % s["id"],
                     **{"include": "appStoreVersion"})
        for it in j2.get("data", []) if c2 == 200 else []:
            alvo = ((it.get("relationships") or {}).get("appStoreVersion") or {}).get("data") or {}
            if alvo.get("id") == vid:
                r = requests.delete(BASE + "/v1/reviewSubmissionItems/" + it["id"],
                                    headers=_h(), timeout=60)
                print("tirei a versao da submissao %s (%s)" % (s["id"], r.status_code))
                return r.status_code < 300
    return False


def ligar_build(vid, bid):
    c, j = patch("/v1/appStoreVersions/%s/relationships/build" % vid,
                 {"type": "builds", "id": bid})
    if c >= 300 and tirar_da_submissao_aberta(vid):
        c, j = patch("/v1/appStoreVersions/%s/relationships/build" % vid,
                     {"type": "builds", "id": bid})
    if c >= 300:
        morre("nao consegui ligar a build (%s): %s" % (c, erro_apple(j)))
    c, j = get("/v1/appStoreVersions/%s/build" % vid, **{"fields[builds]": "version"})
    lido = (j.get("data") or {}).get("attributes", {}).get("version")
    print("build ligada a versao:", lido)
    if lido != BUILD_NUMBER:
        morre("liguei a build mas a Apple devolveu %s em vez de %s."
              % (lido, BUILD_NUMBER))


# -- 5. "O que ha de novo" -------------------------------------------------
def ler_notas(pastas=None):
    """{idioma: texto} a partir dos ficheiros whatsnew-<idioma> das pastas de
    notas. A primeira pasta manda se o idioma se repetir; ficheiro vazio ou
    pasta em falta nao contam (e nao rebentam)."""
    notas = {}
    for pasta in (PASTAS_NOTAS if pastas is None else pastas):
        try:
            nomes = sorted(os.listdir(pasta))
        except OSError:
            continue
        for nome in nomes:
            if not nome.startswith("whatsnew-"):
                continue
            idioma = nome[len("whatsnew-"):]
            with open(os.path.join(pasta, nome), "r", encoding="utf-8") as f:
                texto = f.read().strip()
            if idioma and texto and idioma not in notas:
                notas[idioma] = texto
    return notas


def texto_para(loc, notas):
    """A nota para o idioma da ficha: o proprio idioma; senao a mesma lingua de
    outro pais (pt-BR usa a de pt-PT, en-GB a de en-US); senao nada."""
    alvo = loc.lower()
    for idioma, texto in notas.items():
        if idioma.lower() == alvo:
            return texto
    lingua = alvo.split("-")[0]
    for idioma, texto in sorted(notas.items()):
        if idioma.lower().split("-")[0] == lingua:
            return texto
    return None


def sem_espacos(texto):
    """Para comparar duas notas sem tropecar em espacos, linhas ou maiusculas."""
    return " ".join((texto or "").split()).lower()


def escolher_nota(loc, notas, ja_usadas):
    """(texto, motivo). 'nova' = vai a nota do repo; 'repetida' = essa nota ja
    saiu numa versao anterior, vai a nota de rede; 'emprestada' = nao ha
    ficheiro para este idioma, vai a nota em ingles (ou a de rede).

    Nunca devolve vazio: a Apple recusa a submissao se um idioma da ficha
    ficar sem "O que ha de novo" (ate 05/12/2026 o ingles servia todos os
    idiomas que nao fossem portugues; mantem-se)."""
    portugues = loc.lower().startswith("pt")
    rede = NOTA_DE_REDE["pt" if portugues else "en"]
    texto, motivo = texto_para(loc, notas), "nova"
    if not texto:
        texto, motivo = (None if portugues else texto_para("en", notas)), "emprestada"
        if not texto:
            return rede, motivo
    if sem_espacos(texto) in ja_usadas.get(loc, set()):
        return rede, "repetida"
    return texto, motivo


def notas_ja_publicadas(vid_atual, quantas=5):
    """{idioma: {notas}} das `quantas` versoes mais recentes ja entregues a
    Apple (a que se esta a preparar nao conta). So le; se a Apple falhar
    (resposta de erro OU rede a cair/demorar), avisa e devolve o que
    conseguiu - as notas escrevem-se na mesma."""
    usadas = {}
    try:
        c, j = get_todas("/v1/apps/%s/appStoreVersions" % APP,
                         **{"fields[appStoreVersions]": "versionString,appStoreState"})
        if c != 200:
            print("::warning::nao consegui ver as notas das versoes anteriores (%s): %s"
                  % (c, erro_apple(j)))
            return usadas
        outras = [d for d in j.get("data", [])
                  if d["id"] != vid_atual and d["attributes"].get("appStoreState") not in EDITAVEL]
        outras.sort(key=lambda d: _chave_versao(d["attributes"].get("versionString") or ""),
                    reverse=True)
        for d in outras[:quantas]:
            c, r = get("/v1/appStoreVersions/%s/appStoreVersionLocalizations" % d["id"],
                       **{"fields[appStoreVersionLocalizations]": "locale,whatsNew"})
            if c != 200:
                print("::warning::nao li as notas da versao %s (%s)"
                      % (d["attributes"].get("versionString"), c))
                continue
            for loc in r.get("data", []):
                texto = sem_espacos(loc["attributes"].get("whatsNew"))
                if texto:
                    usadas.setdefault(loc["attributes"]["locale"], set()).add(texto)
    except Exception as e:  # leitura de cortesia: nunca trava a publicacao
        print("::warning::nao consegui ver as notas das versoes anteriores (%s: %s) - "
              "sigo com o que ja li." % (type(e).__name__, e))
    return usadas


def escrever_notas(vid, nome):
    notas = ler_notas()
    if not notas:
        print("::warning::sem ficheiros whatsnew-<idioma> em lojas/notas_de_versao - "
              "nao escrevo nada.")
        return
    c, j = get("/v1/appStoreVersions/%s/appStoreVersionLocalizations" % vid,
               **{"fields[appStoreVersionLocalizations]": "locale,whatsNew"})
    if c != 200:
        morre("nao consegui ler as localizacoes (%s): %s" % (c, erro_apple(j)))
    locs = j.get("data", [])
    if not locs:
        print("::warning::a versao nao tem nenhum idioma - nada para escrever.")
        return
    ja_usadas = notas_ja_publicadas(vid)
    for d in locs:
        loc = d["attributes"]["locale"]
        # {versao} troca-se ANTES de comparar: e' o texto final que conta.
        candidatas = {k: v.replace("{versao}", nome) for k, v in notas.items()}
        texto, motivo = escolher_nota(loc, candidatas, ja_usadas)
        if motivo == "emprestada":
            print("::warning::nao ha ficheiro whatsnew para o idioma %s - escrevi a nota "
                  "em ingles ou a neutra (a Apple recusa a submissao com o campo vazio). "
                  "Para ter texto proprio: lojas/notas_de_versao_app_store/whatsnew-%s."
                  % (loc, loc))
        if motivo == "repetida":
            print("::warning::as notas de versao em %s sao iguais as de uma versao que ja "
                  "saiu - escrevi a nota neutra. Para dizer o que mudou de facto, atualiza "
                  "lojas/notas_de_versao/whatsnew-pt-PT (a Play usa o mesmo ficheiro)." % loc)
        c, r = patch("/v1/appStoreVersionLocalizations/" + d["id"],
                     {"type": "appStoreVersionLocalizations", "id": d["id"],
                      "attributes": {"whatsNew": texto}})
        if c >= 300:
            morre("nao consegui escrever as notas em %s (%s): %s"
                  % (loc, c, erro_apple(r)))
    c, j = get("/v1/appStoreVersions/%s/appStoreVersionLocalizations" % vid,
               **{"fields[appStoreVersionLocalizations]": "locale,whatsNew"})
    for d in j.get("data", []):
        at = d["attributes"]
        print("notas %s -> %r" % (at["locale"], (at.get("whatsNew") or "")[:70]))


# -- 5b. retrato da ficha (so leitura) --------------------------------------
def retrato_da_ficha():
    """(nota-90 B4, 05/12/2026) Mostra no registo da corrida, LIDO DA APPLE, o
    idioma principal da ficha, os idiomas que ela tem e o nome em cada um.
    Avisa (sem rebentar e sem mudar nada) se a ficha nao tiver pt-PT ou se o
    nome em pt-PT nao for o combinado para as duas lojas. Devolve True se
    estiver tudo como combinado.

    O "Idiomas" que a App Store mostra na pagina da app NAO vem daqui: vem do
    binario (ios/Runner/pt-PT.lproj + CFBundleLocalizations no Info.plist)."""
    try:
        c, j = get("/v1/apps/" + APP, **{"fields[apps]": "name,primaryLocale,bundleId"})
        if c != 200:
            print("::warning::retrato da ficha: nao li a app (%s): %s" % (c, erro_apple(j)))
            return False
        principal = (j.get("data") or {}).get("attributes", {}).get("primaryLocale")
        print("idioma principal da ficha: %s" % principal)

        c, j = get("/v1/apps/%s/appInfos" % APP,
                   **{"include": "appInfoLocalizations",
                      "fields[appInfoLocalizations]": "locale,name,subtitle"})
        if c != 200:
            print("::warning::retrato da ficha: nao li os textos (%s): %s"
                  % (c, erro_apple(j)))
            return False
        vistos = set()
        nomes_pt = set()
        for inc in j.get("included", []):
            if inc.get("type") != "appInfoLocalizations":
                continue
            at = inc.get("attributes", {})
            linha = (at.get("locale"), at.get("name"), at.get("subtitle"))
            if linha in vistos:
                continue
            vistos.add(linha)
            print("ficha %s: nome='%s' subtitulo='%s'" % linha)
            if (at.get("locale") or "").lower() == "pt-pt":
                nomes_pt.add(at.get("name"))

        certo = True
        if not nomes_pt:
            certo = False
            print("::warning::a ficha da App Store NAO tem pt-PT (idiomas: %s). Criar em "
                  "App Store Connect > Distribuicao > Informacoes da app > idioma."
                  % ", ".join(sorted(str(v[0]) for v in vistos)))
        for nome in sorted(str(n) for n in nomes_pt if n != NOME_DA_FICHA):
            certo = False
            print("::warning::o nome da ficha em pt-PT e' '%s' e o combinado para as duas "
                  "lojas e' '%s'." % (nome, NOME_DA_FICHA))
        if principal != "pt-PT":
            certo = False
            print("::warning::o idioma principal da ficha e' %s, nao pt-PT." % principal)
        return certo
    except Exception as e:  # leitura de cortesia: nunca trava a publicacao
        print("::warning::retrato da ficha falhou (%s) - sigo." % e)
        return False


# -- 6. submeter para revisao ----------------------------------------------
def submeter(vid):
    """reviewSubmissions e' a via actual; appStoreVersionSubmissions e' a velha."""
    c, j = get("/v1/reviewSubmissions", **{"filter[app]": APP,
                                           "filter[state]": "READY_FOR_REVIEW",
                                           "fields[reviewSubmissions]": "state,platform"})
    aberta = (j.get("data") or [None])[0] if c == 200 else None
    if aberta:
        sid = aberta["id"]
        print("reaproveito a submissao aberta", sid)
    else:
        c, j = post("/v1/reviewSubmissions", {
            "type": "reviewSubmissions",
            "attributes": {"platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}},
        })
        if c >= 300:
            morre("nao consegui abrir a submissao (%s): %s" % (c, erro_apple(j)))
        sid = j["data"]["id"]
        print("submissao aberta:", sid)

    c, j = post("/v1/reviewSubmissionItems", {
        "type": "reviewSubmissionItems",
        "relationships": {
            "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
            "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}},
        },
    })
    if c >= 300 and "already" not in json.dumps(j).lower():
        morre("nao consegui por a versao na submissao (%s): %s" % (c, erro_apple(j)))
    print("versao metida na submissao")

    c, j = patch("/v1/reviewSubmissions/" + sid,
                 {"type": "reviewSubmissions", "id": sid,
                  "attributes": {"submitted": True}})
    if c >= 300:
        morre("nao consegui carregar em Submeter (%s): %s" % (c, erro_apple(j)))

    c, j = get("/v1/reviewSubmissions/" + sid,
               **{"fields[reviewSubmissions]": "state,submittedDate"})
    estado = j.get("data", {}).get("attributes", {})
    print("submissao lida de volta:", json.dumps(estado, ensure_ascii=False))
    if estado.get("state") in ("READY_FOR_REVIEW", None):
        morre("a submissao ficou em %s - NAO foi submetida." % estado.get("state"))


def nome_para_a_build():
    """(30/09) O nome (CFBundleShortVersionString) com que o IPA tem de ser
    construido, pela MESMA regra de versao_alvo(): a versao editavel se houver;
    senao, maior versao existente + 1. Sem isto o IPA saia com o nome do pubspec
    (1.0.4) quando a 1.0.4 ja estava na Apple, e o altool recusava (comboio
    fechado, corrida build-ios 145 / 36718861056)."""
    c, j = get_todas("/v1/apps/%s/appStoreVersions" % APP,
                     **{"fields[appStoreVersions]": "versionString,appStoreState"})
    if c != 200:
        morre("nao consegui listar as versoes (%s): %s" % (c, erro_apple(j)))
    todas = j.get("data", [])
    for d in todas:
        if d["attributes"].get("appStoreState") in EDITAVEL:
            return d["attributes"]["versionString"]
    return proximo_nome([d["attributes"]["versionString"] for d in todas])


def aviso_versao_a_venda():
    """(11/11/2026) Liga o aviso de "versao nova" nos iPhones SO quando a Apple
    ja publicou. Antes, o build_ios.yml gravava app_latest_version_code_ios logo
    a seguir ao envio (10/11 e 11/11: aviso ligado com a versao ainda em
    revisao, corrigido a mao para 247). Agora: le a versao READY_FOR_SALE na
    App Store Connect, tira o numero da build (CFBundleVersion, o mesmo que o
    AppUpdateService compara) e grava-o so se for MAIOR do que o que esta em
    platform_settings. Nunca baixa o numero. Desde 26/12/2026 nao usa chave do
    servidor: grava pela funcao ci-versao-publicada, com a identidade que o GitHub
    assina em cada corrida (o workflow precisa de `id-token: write`)."""
    c, j = get("/v1/apps/%s/appStoreVersions" % APP, **{
        "fields[appStoreVersions]": "versionString,appStoreState,build",
        "include": "build", "fields[builds]": "version", "limit": "20"})
    if c != 200:
        morre("nao consegui listar as versoes (%s): %s" % (c, erro_apple(j)))
    builds = {b["id"]: b["attributes"].get("version") for b in j.get("included", [])
              if b.get("type") == "builds"}
    a_venda = []
    for d in j.get("data", []):
        if d["attributes"].get("appStoreState") != "READY_FOR_SALE":
            continue
        rel = ((d.get("relationships") or {}).get("build") or {}).get("data") or {}
        v = builds.get(rel.get("id"))
        if v and str(v).isdigit():
            a_venda.append((int(v), d["attributes"]["versionString"]))
    if not a_venda:
        print("nenhuma versao READY_FOR_SALE com build - nada a fazer")
        return 0
    build, nome = max(a_venda)
    print("a venda: %s build %s" % (nome, build))
    pedido, chave = (os.environ.get("ACTIONS_ID_TOKEN_REQUEST_" + n, "") for n in ("URL", "TOKEN"))
    if not pedido or not chave:
        morre("falta a identidade do GitHub (id-token: write no workflow)")
    r = requests.get(pedido + "&audience=bora-versao-publicada",
                     headers={"Authorization": "Bearer " + chave}, timeout=30)
    if r.status_code != 200:
        morre("o GitHub nao deu a identidade (%s)" % r.status_code)
    r = requests.post("https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/ci-versao-publicada",
                      headers={"Authorization": "Bearer " + r.json()["value"]},
                      json={"plataforma": "ios", "build": build}, timeout=30)
    # Num ramo de teste a funcao TEM de recusar (403): e' a prova de que so' a producao grava.
    if os.environ.get("GITHUB_REF") not in ("refs/heads/main", "refs/heads/autonomous-night-2026-04-29"):
        if r.status_code != 403:
            morre("ramo de teste devia ser recusado e deu %s: %s" % (r.status_code, r.text[:200]))
        print("ramo de teste: identidade aceite e gravacao recusada, como deve ser")
        return 0
    if r.status_code != 200:
        morre("a gravacao nao ficou (%s): %s" % (r.status_code, r.text[:200]))
    print("app_latest_version_code_ios: %s" % r.text[:200])
    return 0


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--nome":
        print(nome_para_a_build())
        return 0
    if len(sys.argv) > 1 and sys.argv[1] == "--aviso":
        return aviso_versao_a_venda()
    bid = esperar_build()
    print("build VALID:", bid)
    retrato_da_ficha()
    vid, nome = versao_alvo()
    if vid is None:
        return 0
    por_automatica(vid)
    ligar_build(vid, bid)
    escrever_notas(vid, nome)
    if not SUBMETER:
        print("SUBMETER_REVISAO=0 - versao %s pronta, mas nao submetida." % nome)
        return 0
    submeter(vid)
    print("")
    print("Versao %s submetida com lancamento automatico apos aprovacao." % nome)
    print("Quando a Apple aprovar, a App Store serve-a sozinha.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
