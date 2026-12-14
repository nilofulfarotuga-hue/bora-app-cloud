# -*- coding: utf-8 -*-
"""Impressao digital (SHA-256) da chave com que a Play assina a app.

Porque existe (14/12/2026, link do site do Guarda FC): os App Links do Android
so abrem a app se https://app.boraguarda.com/.well-known/assetlinks.json tiver
o SHA-256 do certificado com que a app instalada foi assinada. Com a
assinatura da Play (App Signing) esse certificado e o da Google, nao o da
nossa chave de upload, e so aparece no Play Console. A API da Play da-o em
generatedApks (certificateSha256Hash), com a conta de servico que o CI ja usa
para publicar.

So le: abre um edit para saber o ultimo versionCode publicado e apaga-o logo
(nada fica alterado na Play). Imprime as impressoes digitais (sao publicas,
vao no assetlinks.json) e o assetlinks.json pronto.

Uso: GOOGLE_PLAY_SERVICE_ACCOUNT_JSON='...' python android_chave_play.py [impressao_upload]
"""
import base64
import binascii
import json
import os
import sys
import time

import jwt
import requests

PACOTE = "pt.boraapp.bora"
API = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/" + PACOTE


def token():
    sa = json.loads(os.environ["GOOGLE_PLAY_SERVICE_ACCOUNT_JSON"])
    agora = int(time.time())
    afirmacao = jwt.encode({
        "iss": sa["client_email"],
        "scope": "https://www.googleapis.com/auth/androidpublisher",
        "aud": sa.get("token_uri", "https://oauth2.googleapis.com/token"),
        "iat": agora,
        "exp": agora + 1800,
    }, sa["private_key"], algorithm="RS256")
    r = requests.post(sa.get("token_uri", "https://oauth2.googleapis.com/token"), timeout=60, data={
        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
        "assertion": afirmacao,
    })
    r.raise_for_status()
    return r.json()["access_token"]


def com_dois_pontos(h):
    """'ab12...' (hex) ou base64 -> 'AB:12:...'."""
    h = (h or "").strip()
    try:
        bruto = bytes.fromhex(h.replace(":", ""))
    except ValueError:
        bruto = base64.b64decode(h + "=" * (-len(h) % 4))
    if len(bruto) != 32:
        raise ValueError("impressao com %d bytes: %r" % (len(bruto), h))
    return ":".join("%02X" % b for b in bruto)


def ultimo_version_code(cab):
    r = requests.post(API + "/edits", headers=cab, timeout=60)
    r.raise_for_status()
    edit = r.json()["id"]
    try:
        r = requests.get(API + "/edits/%s/tracks" % edit, headers=cab, timeout=60)
        r.raise_for_status()
        codigos = [int(c) for t in r.json().get("tracks", [])
                   for rel in t.get("releases", []) for c in rel.get("versionCodes", [])]
    finally:
        requests.delete(API + "/edits/%s" % edit, headers=cab, timeout=60)
    if not codigos:
        raise SystemExit("::error::nenhum versionCode publicado na Play")
    return max(codigos)


def main():
    cab = {"Authorization": "Bearer " + token()}
    vc = ultimo_version_code(cab)
    r = requests.get(API + "/generatedApks/%d" % vc, headers=cab, timeout=60)
    if r.status_code != 200:
        raise SystemExit("::error::generatedApks %d respondeu %s: %s" % (vc, r.status_code, r.text[:300]))
    impressoes = []
    for g in r.json().get("generatedApks", []):
        h = g.get("certificateSha256Hash")
        if h:
            impressoes.append(com_dois_pontos(h))
    if len(sys.argv) > 1 and sys.argv[1].strip():
        impressoes.append(sys.argv[1].strip().upper())
    impressoes = list(dict.fromkeys(impressoes))
    if not impressoes:
        raise SystemExit("::error::a Play nao devolveu certificateSha256Hash para %d" % vc)
    print("versionCode %d" % vc)
    for i in impressoes:
        print("SHA256 " + i)
    assetlinks = [{
        "relation": ["delegate_permission/common.handle_all_urls"],
        "target": {"namespace": "android_app", "package_name": PACOTE,
                   "sha256_cert_fingerprints": impressoes},
    }]
    texto = json.dumps(assetlinks, indent=2)
    print("ASSETLINKS_JSON_INICIO\n" + texto + "\nASSETLINKS_JSON_FIM")
    resumo = os.environ.get("GITHUB_STEP_SUMMARY")
    if resumo:
        with open(resumo, "a", encoding="utf-8") as f:
            f.write("### assetlinks.json (versionCode %d)\n\n```json\n%s\n```\n" % (vc, texto))


if __name__ == "__main__":
    main()
