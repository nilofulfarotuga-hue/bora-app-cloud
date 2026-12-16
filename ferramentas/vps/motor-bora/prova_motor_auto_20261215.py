# Prova sem gastar do motor automatico (15/12, blocos 9 A e C): base e API falsas.
import json, os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from motor_bora import porteiro as P  # noqa: E402


class SupaFalsa:
    def __init__(self, motores):
        self.motores = motores
        self.inseridos = []

    def select(self, tabela, **k):
        return [{"alvo": a, "motor": m} for a, m in self.motores.items()]

    def rpc(self, *a, **k):
        return {}

    def insert(self, tabela, linhas, devolve=True):
        if len({tuple(sorted(l)) for l in linhas}) > 1:
            raise Exception("PGRST102 All object keys must match")
        if self.sem_colunas and any("poupado_usd" in l for l in linhas):
            raise Exception("PGRST204 Could not find the 'poupado_usd' column")
        self.inseridos += linhas

    sem_colunas = True


def http_falso(respostas):
    pedidos = []

    def f(corpo, timeout):
        pedidos.append(corpo)
        if corpo.get("max_tokens") == 5:                     # classificador
            return 200, {"content": [{"type": "text", "text": respostas.get("classe", "baixo")}],
                         "usage": {"input_tokens": 50, "output_tokens": 1}}, {}
        if corpo["model"] in respostas.get("falha", ()):
            return 500, {"error": {"message": "falha simulada"}}, {}
        return 200, {"content": [{"type": "text", "text": "ok"}], "stop_reason": "end_turn",
                     "usage": {"input_tokens": 1000, "output_tokens": 200}}, {}
    return f, pedidos


def porteiro(motores, respostas):
    d = tempfile.mkdtemp()
    s = SupaFalsa(motores)
    f, pedidos = http_falso(respostas)
    p = P.Porteiro({"ANTHROPIC_API_KEY_ROBOS": "x", "ANTHROPIC_API_KEY": "x"}, d, supa=s, http=f)
    p.chave = lambda: "x"
    p.contexto_comum = lambda *a, **k: ""
    return p, s, pedidos


def pedir(p, texto, perfil="claude-agente"):
    return p.tentar(perfil, [{"role": "user", "content": texto}], origem="prova")


ok = True
def conf(nome, cond, extra=""):
    global ok
    ok &= bool(cond)
    print(("OK   " if cond else "FALHA"), nome, extra)


# 1 motor fixo sonnet para o hermes
p, s, ped = porteiro({"hermes": "sonnet"}, {})
r, info = pedir(p, "lista as lojas")
conf("fixo sonnet", info["modelo"] == P.SONNET and "motor escolhido" in info["porque"], info["porque"])
# 2 auto, pedido curto e simples -> micro (Haiku, sem classificador)
p, s, ped = porteiro({"hermes": "auto"}, {})
r, info = pedir(p, "que horas sao?")
conf("auto micro", info["modelo"] == P.HAIKU and not any(c.get("max_tokens") == 5 for c in ped), info["porque"])
# 3 auto, pedido dificil -> pelo menos medio (Sonnet)
p, s, ped = porteiro({"hermes": "auto"}, {"classe": "baixo"})
r, info = pedir(p, "o cliente fez uma reclamacao do reembolso: " + "x" * 400)
conf("auto dificil -> medio", info["modelo"] == P.SONNET, info["porque"])
# 4 auto alto, o Opus falha -> nao ha degrau acima: fica a falha; medio que falha sobe a Opus (um degrau)
p, s, ped = porteiro({"hermes": "auto"}, {"classe": "medio", "falha": (P.SONNET,)})
r, info = pedir(p, "y" * 500)
conf("falha sobe um degrau", info["modelo"] == P.OPUS and [c["model"] for c in ped if c.get("max_tokens") != 5] == [P.SONNET, P.OPUS], info["porque"])
# 5 teto do Opus em auto
p, s, ped = porteiro({"hermes": "auto"}, {"classe": "alto"})
p.por_modelo_hoje[P.OPUS] = 0.6
r, info = pedir(p, "z" * 500)
conf("teto do opus -> sonnet", info["modelo"] == P.SONNET, info["porque"])
# 6 pessoas nao mudam (atendimento segue a regra propria)
p, s, ped = porteiro({"robos": "opus"}, {})
r, info = pedir(p, "ola", perfil="claude-cliente")
conf("pessoas intocadas", info["modelo"] != P.OPUS, info["porque"])
# 7 poupado no livro e sync sem as colunas
p, s, ped = porteiro({"hermes": "auto"}, {})
pedir(p, "que horas sao?", perfil="claude-so-decisao")      # conversa: antes Sonnet, agora Haiku -> poupa
linhas = [json.loads(l) for l in open(p.livro_path, encoding="utf-8")]
pou = [l for l in linhas if "poupado_usd" in l]
n = p.sincronizar()
conf("poupado gravado e sync sem colunas", pou and pou[0]["poupado_usd"] > 0 and n == len(linhas) and s.inseridos,
     "poupado=%s, sincronizadas=%s" % (pou and pou[0]["poupado_usd"], n))
# 8 lote misto (linha auto + linha sem auto + classificacao), com as colunas ja criadas: tem de sincronizar tudo
p, s, ped = porteiro({"hermes": "auto"}, {"classe": "medio"})
s.sem_colunas = False
pedir(p, "que horas sao?", perfil="claude-so-decisao")
pedir(p, "o cliente fez uma reclamacao: " + "x" * 400)
pedir(p, "ola", perfil="claude-cliente")
n_linhas = sum(1 for _ in open(p.livro_path, encoding="utf-8"))
n = p.sincronizar()
conf("lote misto sincroniza (PGRST102)", n == n_linhas and len(s.inseridos) == n_linhas and
     len({tuple(sorted(l)) for l in s.inseridos}) == 1 and any(l.get("poupado_usd") is not None for l in s.inseridos),
     "linhas=%d sincronizadas=%d" % (n_linhas, n))
# 9 bloco 12: perfil claude-muse segue o alvo muse; "cortex-muse|sonnet" pede Sonnet so neste pedido; livro com robo limpo
p, s, ped = porteiro({"muse": "auto", "hermes": "opus"}, {})
r, info = p.tentar("claude-muse", [{"role": "user", "content": "ola"}], origem="cortex-muse")
r2, info2 = p.tentar("claude-muse", [{"role": "user", "content": "ola"}], origem="cortex-muse|sonnet")
robos = [json.loads(l).get("robo") for l in open(p.livro_path, encoding="utf-8")]
conf("muse: auto pela tabela e motor por pedido", info["modelo"] == P.HAIKU and "auto (muse)" in info["porque"] and
     info2["modelo"] == P.SONNET and set(robos) == {"cortex-muse"}, "%s | %s | %s" % (info["porque"], info2["porque"], set(robos)))
print("TUDO OK" if ok else "HA FALHAS")
