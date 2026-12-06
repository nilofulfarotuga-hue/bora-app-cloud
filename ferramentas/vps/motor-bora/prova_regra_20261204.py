import sys, os, tempfile, json
sys.path.insert(0, os.path.dirname(__file__))
from motor_bora import porteiro as P
falhas = {"n": 0}
chamadas = []
def http(corpo, t):
    chamadas.append(corpo["model"])
    if falhas["n"] > 0:
        falhas["n"] -= 1
        return 529, {"error": {"type": "overloaded"}}, {}
    return 200, {"content": [{"type": "text", "text": "ok"}], "stop_reason": "end_turn",
                 "usage": {"input_tokens": 1000, "output_tokens": 100}}, {}
class Supa:
    def rpc(self, fn, a): return {"racao_hoje_usd": 6.5, "gasto_hoje_usd": 1.2, "resta_usd": 200}
    def select(self, *a, **k): return []
avisos = []
d = tempfile.mkdtemp()
p = P.Porteiro({"CLAUDE_ROBOS_API_KEY": "x"}, d, registar=lambda o: None, supa=Supa(), http=http)
p.avisar = avisos.append
p.ler_racao()
for perf in ["claude-cliente", "claude-so-decisao", "claude-so-ronda", "claude-decisao", "claude-agente", "claude-dipsy", "claude-opus", "claude-classificar"]:
    print(perf, p.decidir(perf)[:3])
m = [{"role": "user", "content": "oi"}]
r, info = p.tentar("claude-so-ronda", m); print("ronda normal:", chamadas, info["modelo"]); chamadas.clear()
falhas["n"] = 2; r, info = p.tentar("claude-so-ronda", m); print("haiku falha 2x:", chamadas, info["modelo"], info["porque"], "ok" if r else "falhou"); chamadas.clear()
falhas["n"] = 1; r, info = p.tentar("claude-so-ronda", m); print("haiku falha 1x:", chamadas, info["modelo"]); chamadas.clear()
r, info = p.tentar("claude-so-decisao", m); print("conversa:", chamadas, info["modelo"]); chamadas.clear()
p.simular["gasto_hoje_extra_usd"] = 6.0
print("racao passada:", p.racao(), p.decidir("claude-so-ronda")[1], "|", p.decidir("claude-opus")[2], "|", p.decidir("claude-cliente")[2])
falhas["n"] = 2; r, info = p.tentar("claude-agente", m); print("racao passada + haiku falha:", chamadas, "ok" if r else "->gratis"); chamadas.clear(); p.castigo_ate = 0
p.simular["gasto_hoje_extra_usd"] = 0
p.simular["hora_sonnet_extra"] = 40
print("travao:", p.decidir("claude-agente")[1]); print("travao conversa?", p.decidir("claude-so-decisao")[2])
p.simular["hora_sonnet_extra"] = 0; p.simular["hora_interno_usd_extra"] = 0; p.hora_avisada = None
p.hora_interno_usd = 1.01
print("travao real:", p.decidir("claude-agente")[1]); import time; time.sleep(0.3); print("avisos:", avisos)
p.decidir("claude-agente"); time.sleep(0.2); print("avisos depois (1 por hora):", len(avisos))
p.hora_conversa_usd = 3.2; print("conversa travada:", p.decidir("claude-so-decisao")[1:3])
e = p.estado(); print("estado keys ok:", "travao_hora" in e and "racao_dia" in e)
