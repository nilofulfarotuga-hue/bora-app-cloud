# -*- coding: utf-8 -*-
"""prova_economia_20261129.py — prova local do patch_economia_20261129.py (sem rede, sem chave verdadeira).

Uso: python3 prova_economia_20261129.py <pasta com motor_bora/porteiro.py JA com o patch>
Imprime as decisoes por perfil e o resgate do Emerson com a cadeia gratis a falhar. Sai com 1 se algo falhar.
"""
import os
import sys
import tempfile

sys.path.insert(0, sys.argv[1])
os.environ["CLAUDE_ROBOS_API_KEY"] = "falsa-so-para-a-prova"
from motor_bora import porteiro as P  # noqa: E402

pasta = tempfile.mkdtemp()
po = P.Porteiro({"CLAUDE_ROBOS_API_KEY": "falsa-so-para-a-prova"}, pasta)
po.cfg.update({"credito_usd": 108.37, "proximo_credito": "2026-12-29", "ligado": True, "racao": False})
falhas = 0

def ver(cond, texto):
    global falhas
    print(("OK   " if cond else "FALHA") + " " + texto)
    falhas += 0 if cond else 1

for perfil in P.PERFIS_CLAUDE:
    pode, motivo, modelo, pr = po.decidir(perfil)
    esperado = perfil in P.PERFIS_COM_CLAUDE_2911
    ver(bool(pode) == esperado, "%-20s pode=%s modelo=%s (%s)" % (perfil, pode, modelo, motivo))

# racao do Jai acabada: gasto de hoje do claude-opus acima de metade da parte do dia
c0 = po.contas
po.contas = lambda: dict(c0(), por_robo_hoje_usd={"claude-opus": 99.0}, gasto_hoje_usd=99.0)
pode, motivo, _, _ = po.decidir("claude-opus")
ver(pode is False and "espera" in motivo, "claude-opus com racao gasta -> %s (%s)" % (pode, motivo))
ver(po.decidir("claude-cliente")[0] is True, "claude-cliente com racao gasta continua no Claude")
po.contas = c0

# resgate: tentar() falso para nao chamar a API
chamadas = []
def tentar_falso(perfil, mensagens, tools=None, max_tokens=None, origem="", modelo_pedido=None):
    pode, motivo, modelo, pr = po.decidir(perfil, modelo_pedido)
    chamadas.append((perfil, pode, modelo, motivo))
    return ({"choices": [{"message": {"content": "ok do haiku"}}]} if pode else None), {"porque": motivo}
po.tentar = tentar_falso

class RotFalso:
    def __init__(self):
        self.porteiro = po
    def chamar(self, modelo_pedido, mensagens, tools=None, max_tokens=None, temperatura=0.2, timeout=None, origem=""):
        return {"error": {"message": "todos os fornecedores falharam para %s" % modelo_pedido}}

rot = RotFalso()
P.instalar_resgate_2911(rot)
r = rot.chamar("perfil:claude-decisao", [{"role": "user", "content": "ola"}])
ver(isinstance(r, dict) and "choices" in r, "Emerson com a cadeia gratis toda em baixo -> Haiku: %s" % chamadas[-1:])
r2 = rot.chamar("perfil:claude-agente", [{"role": "user", "content": "ola"}])
ver(isinstance(r2, dict) and "error" in r2, "agente com a cadeia em baixo continua sem Claude (erro devolvido)")
ver(po.decidir("claude-decisao")[0] is False, "depois do resgate o Emerson volta a 'so gratis'")
po.contas = lambda: dict(c0(), por_robo_hoje_usd={"claude-decisao": 0.51})
r3 = rot.chamar("perfil:claude-decisao", [{"role": "user", "content": "ola"}])
ver("error" in r3 and "teto" in str(r3["error"].get("resgate")), "teto de 0,50 USD atingido -> sem resgate (%s)" % r3["error"].get("resgate"))
print("FALHAS=%d" % falhas)
sys.exit(1 if falhas else 0)
