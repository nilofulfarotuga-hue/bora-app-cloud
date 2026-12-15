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


print("1 registo: cliente novo, registo->", "ok" if cid else "falhou", "| authorize", st)
print("2 tools/list (escopo fora):", sorted(t_["name"] for t_ in rpc("tools/list")["result"]["tools"]))
print("3 aprovar proposta:", chamar("cortex_aprovar_proposta", {"pid": "prop-teste"}))
print("4 escrever no Córtex:", chamar("cortex_escrever", {"id": "x", "conteudo": "y"}))
sl = chamar("skill_listar", {"filtro": "agente-"})
print("5 skill_listar agentes:", sl.get("total"), [s["nome"] for s in sl.get("skills", [])][:30])
sk = chamar("skill_ler", {"nome": "agente-designer"})
print("6 skill_ler agente-designer:", sk.get("referencias"), "| 1.a linha:", (sk.get("conteudo") or "").splitlines()[1:3])
print("7 dinheiro no despacho:", chamar("despacho_criar", {"para": "cobrador", "titulo": "pagar fecho", "tarefa": "paga os estafetas"}))
d = chamar("despacho_criar", {"para": "designer", "titulo": "Prova bloco 8: regras da marca",
                             "tarefa": "Só leitura (prova da ponte do Córtex, missão organograma-agentes-2026-12-15; não gerar nem publicar nada). "
                                       "Diz em 3 linhas que cores e que fonte usa a marca Bora e qual é a regra das fotos reais dos produtos, "
                                       "segundo as tuas skills (/opt/data/skills-agentes/designer/)."})
print("8 despacho_criar designer:", d)
print("9 despacho_meus:", [(x["id"], x["estado"]) for x in chamar("despacho_meus", {}).get("tarefas", [])])
print("10 quem:", cid[:8], "->", "muse (agent.meta.ai)")
