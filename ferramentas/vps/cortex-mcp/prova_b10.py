#!/usr/bin/env python3
# Prova do bloco 8 (organograma-agentes-2026-12-15): um cliente OAuth "muse" de teste faz o login completo no Córtex,
# lista as ferramentas, tenta aprovar (tem de ser recusado), lê skills e cria UMA tarefa real para o designer.
# Nunca imprime a senha nem as chaves.
import base64, hashlib, json, os, secrets, urllib.parse, urllib.request

B = "https://cortex.srv1786862.hstgr.cloud"
SENHA = open("/root/cortex-mcp/.senha").read().strip()


class SemRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


def post(url, dados, tipo="json", cab=None):
    corpo = json.dumps(dados).encode() if tipo == "json" else urllib.parse.urlencode(dados).encode()
    h = {"Content-Type": "application/json" if tipo == "json" else "application/x-www-form-urlencoded"}
    h.update(cab or {})
    op = urllib.request.build_opener(SemRedirect)
    try:
        r = op.open(urllib.request.Request(url, data=corpo, headers=h, method="POST"), timeout=60)
        return r.status, r.headers, r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.headers, e.read().decode()


redir = "https://agent.meta.ai/prova-organograma"
_, _, t = post(B + "/register", {"redirect_uris": [redir], "client_name": "prova-organograma-muse"})
cid = json.loads(t)["client_id"]
ver = secrets.token_urlsafe(48)
ch = base64.urlsafe_b64encode(hashlib.sha256(ver.encode()).digest()).decode().rstrip("=")
st, hd, _ = post(B + "/authorize", {"client_id": cid, "redirect_uri": redir, "response_type": "code", "code_challenge": ch,
                                     "code_challenge_method": "S256", "state": "x", "segredo": SENHA}, "form")
code = urllib.parse.parse_qs(urllib.parse.urlparse(hd["location"]).query)["code"][0]
_, _, t = post(B + "/token", {"grant_type": "authorization_code", "code": code, "redirect_uri": redir, "code_verifier": ver,
                              "client_id": cid}, "form")
tok = json.loads(t)["access_token"]
AUT = {"Authorization": "Bearer " + tok}
n = [0]


def rpc(metodo, params=None):
    n[0] += 1
    _, _, t = post(B + "/", {"jsonrpc": "2.0", "id": n[0], "method": metodo, "params": params or {}}, cab=AUT)
    return json.loads(t)


def chamar(nome, args):
    r = rpc("tools/call", {"name": nome, "arguments": args})
    return json.loads(r["result"]["content"][0]["text"])


# ---- bloco 10: origem = o cliente; motor_mudar no Córtex ----
d = chamar("despacho_criar", {"para": "designer", "titulo": "Prova b10: origem muse",
                             "tarefa": "Só leitura (prova da missão organograma-agentes-2026-12-15, não gerar nem publicar nada). "
                                       "Diz numa linha qual é a fonte da marca Bora, segundo as tuas skills."})
print("b10-1 despacho_criar:", d)
print("b10-2 motor_ver antes:", chamar("motor_ver", {}))
print("b10-3 motor_mudar muse=sonnet:", chamar("motor_mudar", {"alvo": "muse", "motor": "sonnet"}))
print("b10-4 motor_mudar muse=auto (repor):", chamar("motor_mudar", {"alvo": "muse", "motor": "auto"}))
print("b10-5 motor_mudar invalido:", chamar("motor_mudar", {"alvo": "banco", "motor": "opus"}))
