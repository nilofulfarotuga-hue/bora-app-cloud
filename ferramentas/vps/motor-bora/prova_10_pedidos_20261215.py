#!/usr/bin/env python3
# 10 pedidos reais pelo Motor Bora em motor "auto" (bloco 9 A), com o custo de cada um e o que teria custado no motor
# da regra antiga (04/12). Pedidos de trabalho interno inofensivo (sem dados de clientes). Lê o livro de gastos local.
import json, time, urllib.request

PEDIDOS = [
    ("perfil:claude-so-ronda", "Diz só OK."),
    ("perfil:claude-so-ronda", "Quantos dias tem dezembro?"),
    ("perfil:claude-agente", "Resume numa frase: o estafeta chega à loja, recolhe o pedido e entrega ao cliente."),
    ("perfil:claude-agente", "Traduz para inglês: bom dia, o seu pedido está a caminho."),
    ("perfil:claude-so-decisao", "Olá Hermes, está tudo bem?"),
    ("perfil:claude-so-decisao", "Escreve 3 linhas a explicar a um parceiro novo como funciona o painel de pedidos do Bora, " * 3),
    ("perfil:claude-agente", "Faz um diagnóstico: o cron decisor-varrer falhou 5 vezes em 30 minutos com timeout. " * 4 +
     " Quais são as 3 causas mais prováveis e como confirmar cada uma?"),
    ("perfil:claude-agente", "Um cliente fez uma reclamação: o pedido chegou frio. Escreve a resposta curta e educada. " * 4),
    ("perfil:claude-so-ronda", "Lista 5 frutas da época em Portugal no inverno."),
    ("perfil:claude-agente", "Explica a diferença entre parceiro e não-parceiro numa frase simples. " * 5),
]


def ultimas_linhas(n):
    with open("/opt/motor-bora/ia_gastos.jsonl", encoding="utf-8") as fh:
        return [json.loads(l) for l in fh.readlines()[-n:]]


tam0 = sum(1 for _ in open("/opt/motor-bora/ia_gastos.jsonl", encoding="utf-8"))
for modelo, texto in PEDIDOS:
    corpo = json.dumps({"model": modelo, "messages": [{"role": "user", "content": texto}], "max_tokens": 300}).encode()
    req = urllib.request.Request("http://127.0.0.1:8792/v1/chat/completions", data=corpo,
                                 headers={"Content-Type": "application/json", "X-Motor-Origem": "prova-motor-auto"})
    t0 = time.time()
    try:
        d = json.load(urllib.request.urlopen(req, timeout=180))
        m = (d.get("motor") or {})
        print("%-26s %-18s %-48s %4.1fs" % (modelo, m.get("modelo"), ((m.get("porteiro") or {}).get("porque") or "")[:48], time.time() - t0))
    except Exception as e:  # noqa: BLE001
        print(modelo, "ERRO", str(e)[:120])
novas = [json.loads(l) for l in open("/opt/motor-bora/ia_gastos.jsonl", encoding="utf-8").readlines()[tam0:]]
reais = [l for l in novas if l.get("robo") == "prova-motor-auto"]
classif = [l for l in novas if l.get("perfil") == "auto-classificar"]
custo = sum(l["custo_usd"] for l in reais) + sum(l["custo_usd"] for l in classif)
poupado = sum(l.get("poupado_usd") or 0 for l in reais)
print("pedidos=%d classificacoes=%d custo_real=%.5f USD (com o classificador) poupado_bruto=%.5f USD antes=%.5f USD" %
      (len(reais), len(classif), custo, poupado, custo - sum(l["custo_usd"] for l in classif) + poupado))
for l in reais:
    print("  %-20s %-18s degrau=%-6s custo=%.5f poupado=%.5f" % (l["perfil"], l["modelo"], l.get("auto_degrau"), l["custo_usd"], l.get("poupado_usd") or 0))
