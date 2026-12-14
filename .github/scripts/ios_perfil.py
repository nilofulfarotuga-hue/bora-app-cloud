# -*- coding: utf-8 -*-
"""Vai buscar o perfil de provisao "Bora App Store" a Apple e instala-o.

Porque existe (08/10/2026, C2 - notificacoes urgentes): ligar uma capacidade
no App ID invalida o perfil, e o segredo IOS_PROVISIONING_PROFILE_B64 ficava
com o perfil velho - o build passava a falhar na assinatura ate alguem trocar
o segredo a mao. Agora o CI pede o perfil ACTIVE a Apple em cada build.

Confere tambem que o perfil traz TODAS as chaves de ios/Runner/Runner.entitlements;
se faltar alguma (capacidade nao ligada no portal) falha aqui, com o nome da
chave, em vez de falhar 15 minutos depois no xcodebuild.

Usa a mesma chave de equipa do ios_publicar.py (ASC_KEY_ID, ASC_ISSUER_ID, ASC_P8).
Uso: python ios_perfil.py <destino.mobileprovision>
"""
import base64
import os
import plistlib
import re
import sys
import time

import jwt
import requests

BASE = "https://api.appstoreconnect.apple.com"
BUNDLE = "pt.boraapp.bora"
NOME = "Bora App Store"
ENTITLEMENTS = os.path.join(os.path.dirname(__file__), "..", "..", "ios", "Runner", "Runner.entitlements")


def _h():
    with open(os.environ["ASC_P8"], "r", encoding="utf-8") as f:
        chave = f.read()
    agora = int(time.time())
    tok = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": agora, "exp": agora + 1100,
                      "aud": "appstoreconnect-v1"}, chave, algorithm="ES256",
                     headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
    return {"Authorization": "Bearer " + tok}


def falhar(msg):
    print("::error::" + msg)
    sys.exit(1)


# Chaves do Runner.entitlements que o CI sabe ligar sozinho no App ID
# (14/12/2026, Universal Links do link do site do Guarda FC). Ligar uma
# capacidade invalida o perfil; o CI cria logo um novo com o mesmo nome.
CAPACIDADES = {
    "com.apple.developer.associated-domains": "ASSOCIATED_DOMAINS",
}
# Chaves que, se a Apple recusar, saem deste build (com aviso) em vez de
# travar a publicacao do iPhone inteiro: o link abre o Safari, como antes.
OPCIONAIS = {"com.apple.developer.associated-domains"}


def _bundle(h):
    r = requests.get(BASE + "/v1/bundleIds", headers=h, timeout=60,
                     params={"filter[identifier]": BUNDLE, "include": "profiles,bundleIdCapabilities",
                             "limit[profiles]": 50})
    if r.status_code != 200:
        falhar("Apple respondeu %s ao pedir o App ID: %s" % (r.status_code, r.text[:300]))
    j = r.json()
    dados = [d for d in j.get("data", []) if d["attributes"].get("identifier") == BUNDLE]
    if not dados:
        falhar("App ID %s nao existe na Apple." % BUNDLE)
    return dados[0]["id"], j.get("included", [])


def _entitlements_do_perfil(perfil):
    conteudo = base64.b64decode(perfil["attributes"]["profileContent"])
    xml = conteudo[conteudo.find(b"<?xml"):conteudo.find(b"</plist>") + len(b"</plist>")]
    return conteudo, xml, plistlib.loads(xml).get("Entitlements", {})


def _perfil_ativo(incluidos):
    perfis = [i for i in incluidos if i["type"] == "profiles"
              and i["attributes"]["name"] == NOME
              and i["attributes"]["profileType"] == "IOS_APP_STORE"
              and i["attributes"]["profileState"] == "ACTIVE"]
    return max(perfis, key=lambda p: p["attributes"]["expirationDate"]) if perfis else None


def _ligar_capacidades(h, bid, incluidos, chaves):
    ligadas = {i["attributes"].get("capabilityType") for i in incluidos if i["type"] == "bundleIdCapabilities"}
    mudou = False
    for chave in chaves:
        tipo = CAPACIDADES.get(chave)
        if not tipo or tipo in ligadas:
            continue
        r = requests.post(BASE + "/v1/bundleIdCapabilities", headers=h, timeout=60, json={"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": tipo},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}})
        if r.status_code not in (200, 201, 409):
            print("::warning::Apple recusou ligar %s (%s): %s" % (tipo, r.status_code, r.text[:300]))
            continue
        print("capacidade %s ligada no App ID" % tipo)
        mudou = True
    return mudou


def _certificados(h, incluidos):
    """Os certificados do perfil "Bora App Store" mais recente (mesmo invalido);
    senao todos os de distribuicao validos."""
    perfis = [i for i in incluidos if i["type"] == "profiles" and i["attributes"]["name"] == NOME
              and i["attributes"]["profileType"] == "IOS_APP_STORE"]
    for p in sorted(perfis, key=lambda p: p["attributes"]["expirationDate"], reverse=True):
        r = requests.get(BASE + "/v1/profiles/%s/certificates" % p["id"], headers=h, timeout=60)
        if r.status_code == 200 and r.json().get("data"):
            return [c["id"] for c in r.json()["data"]], perfis
    r = requests.get(BASE + "/v1/certificates", headers=h, timeout=60,
                     params={"filter[certificateType]": "DISTRIBUTION,IOS_DISTRIBUTION", "limit": 50})
    if r.status_code != 200:
        falhar("Apple respondeu %s ao pedir os certificados: %s" % (r.status_code, r.text[:300]))
    return [c["id"] for c in r.json().get("data", [])], perfis


class PerfilRecusado(Exception):
    pass


def _criar_perfil(h, bid, incluidos):
    """Cria um perfil "Bora App Store" novo. So apaga os antigos que ja estao
    invalidos (ligar a capacidade invalida-os); o ACTIVE, se existir, fica ate o
    novo estar criado - nunca se fica sem perfil."""
    certs, antigos = _certificados(h, incluidos)
    if not certs:
        raise PerfilRecusado("nenhum certificado de distribuicao")
    for p in antigos:
        if p["attributes"]["profileState"] != "ACTIVE":
            requests.delete(BASE + "/v1/profiles/%s" % p["id"], headers=h, timeout=60)
    r = requests.post(BASE + "/v1/profiles", headers=h, timeout=60, json={"data": {
        "type": "profiles",
        "attributes": {"name": NOME, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bid}},
            "certificates": {"data": [{"type": "certificates", "id": c} for c in certs]}}}})
    if r.status_code not in (200, 201):
        raise PerfilRecusado("%s: %s" % (r.status_code, r.text[:300]))
    novo = r.json()["data"]
    for p in antigos:
        if p["attributes"]["profileState"] == "ACTIVE" and p["id"] != novo["id"]:
            requests.delete(BASE + "/v1/profiles/%s" % p["id"], headers=h, timeout=60)
    print("perfil %s criado de novo (%d certificado(s))" % (NOME, len(certs)))
    return novo


def _tirar_do_build(chaves):
    """Tira chaves opcionais do Runner.entitlements DESTE build (o ficheiro do
    repo nao muda)."""
    with open(ENTITLEMENTS, "rb") as f:
        pedidas = plistlib.load(f)
    for k in chaves:
        pedidas.pop(k, None)
        print("::warning::%s fica FORA deste build (o perfil da Apple nao a traz): "
              "o link abre o Safari em vez da app." % k)
    with open(ENTITLEMENTS, "wb") as f:
        plistlib.dump(pedidas, f)


def main(destino):
    h = _h()
    with open(ENTITLEMENTS, "rb") as f:
        pedidas = plistlib.load(f)
    bid, incluidos = _bundle(h)
    perfil = _perfil_ativo(incluidos)
    dentro = _entitlements_do_perfil(perfil)[2] if perfil else {}
    faltam = [k for k in pedidas if k not in dentro]

    if faltam and all(k in CAPACIDADES for k in faltam):
        _ligar_capacidades(h, bid, incluidos, faltam)
        bid, incluidos = _bundle(_h())
        ligadas = {i["attributes"].get("capabilityType") for i in incluidos
                   if i["type"] == "bundleIdCapabilities"}
        perfil = _perfil_ativo(incluidos)
        dentro = _entitlements_do_perfil(perfil)[2] if perfil else {}
        # Perfil novo so se as capacidades ficaram mesmo ligadas (senao o
        # perfil novo vinha igual e perdia-se o que esta ACTIVE).
        tudo_ligado = all(CAPACIDADES[k] in ligadas for k in faltam)
        if tudo_ligado and (not perfil or any(k not in dentro for k in faltam)):
            try:
                perfil = _criar_perfil(_h(), bid, incluidos)
            except PerfilRecusado as e:
                print("::warning::Apple recusou criar o perfil %s (%s); fica o que houver." % (NOME, e))
                perfil = _perfil_ativo(_bundle(_h())[1])
        dentro = _entitlements_do_perfil(perfil)[2] if perfil else {}
        faltam = [k for k in pedidas if k not in dentro]

    if not perfil:
        falhar('Nenhum perfil "%s" ACTIVE para %s na Apple.' % (NOME, BUNDLE))
    opcionais = [k for k in faltam if k in OPCIONAIS]
    if opcionais:
        _tirar_do_build(opcionais)
        faltam = [k for k in faltam if k not in OPCIONAIS]
    if faltam:
        falhar("O perfil da Apple nao traz: %s - ligar a capacidade no App ID." % ", ".join(faltam))

    conteudo, xml, _ = _entitlements_do_perfil(perfil)
    with open(destino, "wb") as f:
        f.write(conteudo)
    uuid = re.search(rb"<key>UUID</key>\s*<string>([^<]+)</string>", xml)
    with open(ENTITLEMENTS, "rb") as f:
        conferidas = plistlib.load(f)
    print("perfil %s (%s) instalado; expira %s; chaves conferidas: %s" % (
        NOME, uuid.group(1).decode() if uuid else "?", perfil["attributes"]["expirationDate"],
        ", ".join(conferidas)))


if __name__ == "__main__":
    main(sys.argv[1])
