import sys
sys.path.insert(0, "/root/teste-04-12")       # versoes novas primeiro
import despachante as D, emerson as E
assert "EMERSON_MODELO" in open(D.__file__).read(), D.__file__
posts, avisos, fiscal_resp = [], [], {"t": "AUDITORIA: FALHOU\nnao refiz a prova"}
tarefas = {}
def rest(c, m="GET", corpo=None, prefer=None):
    if m == "POST" and c == "despacho": posts.append(corpo); return [corpo]
    if m == "PATCH" and c.startswith("despacho?id=eq."):
        tarefas.setdefault(int(c.split("eq.")[1]), {}).update(corpo or {}); return []
    return []
E.rest = rest
E.avisar = lambda t: avisos.append(t) or True
E.agentes_vivos = lambda: ["redes"]
E.onde_corre = lambda a: "vps"
E.prefixo_departamento = lambda a: "DIRECAO"
E._em_sombra = lambda *a, **k: None
D.estado_agente = lambda a: ("ativo", None)
D.guardar_corrida = lambda *a, **k: None
D.invocar = lambda bot, pedido, tecto=0: (True, fiscal_resp["t"] if bot == "fiscal" else "feito", 0)
lin = {"id": 900001, "tipo": "tarefa", "titulo": "Fiscal: a tarefa 899999 falhou a conferencia 3 vezes", "origem": "evento",
       "para": "redes", "tarefa": "TESTE claude-mes-todo B3: tarefa que falha de proposito"}
r1 = E.tratar(dict(lin)); t2 = tarefas[900001]["tarefa"]
print("1.a volta:", r1, "| marca:", t2.splitlines()[-1][:20], "| posts:", len(posts), "| avisos:", len(avisos), "| modelo:", __import__("os").environ["EMERSON_MODELO"])
r2 = E.tratar(dict(lin, tarefa=t2))
print("2.a volta:", tarefas[900001].get("estado"), "| tarefas novas:", len(posts), "| avisos:", len(avisos), avisos[-1][:90] if avisos else "")
# tarefa normal: 3.a falha cria UMA tarefa evento (profundidade 1)
posts.clear(); avisos.clear(); n = {"id": 900002, "tipo": "tarefa", "titulo": "Publicar o post", "origem": "claude-ai", "para": "redes", "tarefa": "publica o post no servidor"}
t = n["tarefa"]
for i in range(3):
    r = E.tratar(dict(n, tarefa=t)); t = tarefas[900002].get("tarefa", t)
print("normal 3 voltas:", tarefas[900002].get("estado"), "| tarefas novas:", len(posts), [p["titulo"] for p in posts], "| modelo:", __import__("os").environ["EMERSON_MODELO"])
