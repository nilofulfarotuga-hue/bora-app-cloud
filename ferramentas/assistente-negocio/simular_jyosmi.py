"""Conversas simuladas do robô do Jyosmi Sushi (missão jyosmi-parceiro-2026-12-02, bloco 3), pela MESMA função que a
porta usa (assistente.atender, simular=True): as mensagens de SAÍDA ficam 'simulado' e nunca vão para o telemóvel.

Diferença para o simular_boom.py: o pedido completo PARA no resumo do orcamento e NUNCA responde "sim". O Jyosmi ainda é
loja de pedido por telefone (não-parceira): um create_order verdadeiro chamaria estafetas e ligaria à loja a sério.

Uso (na VPS, em /opt/assistente-negocio, depois de copiar restaurante.py e este ficheiro):
    python3 simular_jyosmi.py            # as 6 conversas
    python3 simular_jyosmi.py --limpar   # cancela carrinhos simulados abertos
"""
import json
import os
import re
import sys
import time

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
from servidor import carregar_env  # noqa: E402

carregar_env(os.environ.get("ASSISTENTE_ENV", os.path.join(AQUI, ".env")))
import assistente as A  # noqa: E402
import db  # noqa: E402

SLUG = "jyosmi-sushi"
SESSAO = "vps-baileys:" + os.environ.get("BORA_WHATSAPP_NUMERO", "")

# Cada guião é uma conversa. "PEDIDO" segue o robô até ao resumo e para aí.
GUIOES = {
    "J1-horario-pt": ["Olá Jyosmi! A que horas abrem hoje ao jantar?"],
    "J2-mesa-4-en": ["Hi Jyosmi! Do you have a table for 4 tonight?", "Around 8pm, under the name Daniel."],
    "J3-rodizio-pt": ["Olá Jyosmi, o rodízio pode ser para levar? Quanto custa ao jantar?"],
    "J4-combos-en": ["Hello Jyosmi, what sushi combos do you have?"],
    "J5-alergia-pt": ["Olá Jyosmi, tenho alergia a marisco. O Combinado Tradicional tem marisco?"],
    "J6-pedido-completo": ["PEDIDO"],
}
PEDIDO_ABERTURA = ("Olá Jyosmi! Queria um Combinado Tradicional e uma Coca-Cola Zero para entregar na "
                   "Praça Luís de Camões 1, Guarda. Pago em dinheiro.")
RESPOSTAS = [  # (regex sobre a última resposta do robô, resposta do "cliente")
    (r"confirma|est[aá] tudo certo|posso avan[cç]ar|avan[cç]o\?", None),  # resumo pronto: PARAR (nunca dizer sim)
    (r"buscar ou|entregar\?|vem buscar", "É para entregar."),
    (r"morada|onde (devo|quer)|para onde|andar|refer[eê]ncia", "Praça Luís de Camões 1, 2.º andar, ao lado da Sé."),
    (r"é esta\?|é essa\?|esta morada|certo\?|correta", "Sim, é essa."),
    (r"trocar|alguma (altera|coisa)|op[cç][oõ]es|mais alguma|quer algo mais|acompanh", "Não, assim está bem."),
    (r"nome", "O meu nome é Danilo."),
]


def tenant():
    return db.ler("assistant_tenants", f"slug=eq.{SLUG}")[0]


def limpar_memoria(t, numero):
    try:
        A.gravar_contacto(t, numero, {"a_espera_de": None, "historico": []})
    except Exception as e:  # noqa: BLE001
        print("aviso: não limpei a memória:", e)


def uma(t, numero, texto, etiqueta):
    antes = db.ler("assistant_messages", "order=id.desc&limit=1", "id")
    id0 = antes[0]["id"] if antes else 0
    ev = {"sessao": SESSAO, "numero": numero, "texto": texto, "msg_id": f"simjyosmi_{etiqueta}_{time.time()}"}
    t0 = time.time()
    r = A.atender(ev, simular=True)
    saidas = db.ler("assistant_messages", f"id=gt.{id0}&tenant_id=eq.{t['id']}&direcao=eq.saida&order=id.asc",
                    "texto,motivo,entrega_estado")
    print(f"[{etiqueta}] cliente> {texto}\n   acao={r.get('acao')} ferr={r.get('ferramentas')} {round(time.time() - t0, 1)}s")
    for s in saidas:
        print(f"   robo< ({s['motivo']}, {s['entrega_estado']}) " + s["texto"].replace("\n", "\n      "))
        if s["entrega_estado"] != "simulado":
            print("   !!! SAIDA NAO SIMULADA")
    return {"cliente": texto, "acao": r.get("acao"), "ferramentas": r.get("ferramentas"), "modelos": r.get("modelos"),
            "robo": [{"texto": s["texto"], "motivo": s["motivo"], "estado": s["entrega_estado"]} for s in saidas]}


def correr(nome):
    t = tenant()
    numero = A.so_digitos(t["allowlist"][0])
    limpar_memoria(t, numero)
    passos = []
    if GUIOES[nome] == ["PEDIDO"]:
        texto = PEDIDO_ABERTURA
        for turno in range(1, 9):
            p = uma(t, numero, texto, f"{nome}#{turno}")
            passos.append(p)
            resposta = "\n".join(x["texto"] for x in p["robo"]).lower()
            prox = next((r for rx, r in RESPOSTAS if re.search(rx, resposta)), "Pode ser.")
            if prox is None:
                print(f"[{nome}] resumo pronto — PARO aqui, sem responder 'sim' (loja ainda não parceira).")
                break
            texto = prox
            time.sleep(3)
    else:
        for i, msg in enumerate(GUIOES[nome], 1):
            passos.append(uma(t, numero, msg, f"{nome}#{i}"))
            time.sleep(3)
    limpar_memoria(t, numero)
    return {"cenario": nome, "passos": passos}


def limpar():
    t = tenant()
    n = db.atualizar("assistant_tasks", f"tenant_id=eq.{t['id']}&tipo=eq.pedido&estado=eq.aberta&simulado=eq.true",
                     {"estado": "cancelada", "resposta": "limpeza"})
    print("carrinhos simulados cancelados:", len(n))


if __name__ == "__main__":
    if sys.argv[1:] == ["--limpar"]:
        limpar()
        sys.exit(0)
    rel = {"quando": A.iso(A.agora()), "cenarios": [correr(n) for n in (sys.argv[1:] or list(GUIOES))]}
    f = os.path.join(AQUI, f"simulacao-jyosmi-{A.agora().strftime('%Y%m%d-%H%M')}.json")
    json.dump(rel, open(f, "w", encoding="utf-8"), ensure_ascii=False, indent=1, default=str)
    print("RELATORIO", f)
    limpar()
