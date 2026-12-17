# -*- coding: utf-8 -*-
"""apoio_estafeta.py — o apoio ao estafeta no WhatsApp da Bora (tipo Jhow do iFood). Missão equipa-reforco-2026-12-17, bloco 3.

Quando quem escreve é um ESTAFETA (wa_quem_fala -> papel 'estafeta'), a mensagem vai ao perfil "apoio-estafeta" do Hermes
(VPS, Haiku; chefe Emerson) e não ao atendimento normal. O PC junta os FACTOS por SQL (pedido ativo, ganhos de hoje e da
semana, documentos em falta) e o agente só escreve a resposta, em português de Portugal, a perceber gíria e português do
Brasil. Áudio: o servidor já transcreveu antes; se veio áudio, a resposta sai em voz (dec.voz, voz_wa).
Nunca aprova, nunca bane, nunca promete pagamentos nem valores além dos que o SQL deu. O que não sabe -> PASSAR-A-EQUIPA
(tarefa + Telegram; a Claude.ai responde pela caixa hermes_perguntar). Interruptor: whatsapp_settings.wa_apoio_estafeta_ligado.
"""
import base64
import datetime
import os
import re
import subprocess
import time

from . import supa, tarefas, telegram

VPS = "root@srv1786862.hstgr.cloud"
CHAVE = os.path.join(os.path.expanduser("~"), ".ssh", "id_ed25519_vps")
SSH = [p for p in (r"C:\Windows\System32\OpenSSH\ssh.exe", "ssh") if p == "ssh" or os.path.isfile(p)][0]
_SEM_JANELA = getattr(subprocess, "CREATE_NO_WINDOW", 0)
PERFIL = "apoio-estafeta"
TIMEOUT_S = 150
ESTADOS_ATIVOS = ("callingDriver", "driverAccepted", "pickedUp", "onTheWay")
# regra de 14/12 (lembretes ao Danilo): falta a carta de condução e a foto da mochila térmica; o seguro já não é obrigatório
DOCS_OBRIGATORIOS = (("carta_conducao", "carta de condução"), ("mochila_termica", "foto da mochila térmica"))
RE_PASSAR = re.compile(r"^\W{0,6}PASSAR[- _]A[- _]EQUIPA\s*:?\s*(.*)$", re.I | re.M)
CAIXAS = "\u2502\u256d\u2570\u2500\u256e\u256f"   # caracteres do painel de arranque do hermes (│ ╭ ╰ ─ ╮ ╯)


def _eur(cents):
    return ("%.2f" % ((cents or 0) / 100.0)).replace(".", ",") + " \u20ac"


def _segunda_lisboa():
    hoje = datetime.datetime.now(datetime.timezone.utc).date()
    return hoje - datetime.timedelta(days=hoje.weekday())


def factos(numero):
    """Tudo o que o agente pode dizer com certeza. Devolve None se o número não for de um estafeta."""
    tel9 = re.sub(r"\D", "", numero or "")[-9:]
    if len(tel9) < 9:
        return None
    quem = supa.rpc("wa_quem_fala", {"p_tel": numero}) or {}
    if (quem.get("papel") or "") != "estafeta":
        return None
    drv = (supa.select("drivers", select="user_id,name,approval_status,is_online,vehicle_type,document_photo_url,is_banned",
                       phone="ilike.*%s" % tel9, limit=1) or [None])[0]
    if not drv or not drv.get("user_id"):
        return None
    uid = drv["user_id"]
    pedidos = supa.select("orders", select="id,status,vendor_name,customer_name,dropoff_address,cash_total_due,total,created_at",
                          assigned_driver_id="eq.%s" % uid, status="in.(%s)" % ",".join(ESTADOS_ATIVOS),
                          order="created_at.desc", limit=3) or []
    seg = _segunda_lisboa()
    trab = supa.rpc("_prestador_trabalhos", {"p_uid": uid, "p_de": seg.isoformat() + "T00:00:00+00:00"}) or []
    hoje = datetime.date.today().isoformat()
    ganhos_semana = sum(int(t.get("ganhou_cents") or 0) for t in trab)
    em_mao = sum(int(t.get("recebeu_em_mao_cents") or 0) for t in trab)
    ganhos_hoje = sum(int(t.get("ganhou_cents") or 0) for t in trab if str(t.get("quando") or "")[:10] == hoje)
    docs = supa.select("prestador_documentos", select="tipo,estado,motivo", user_id="eq.%s" % uid) or []
    estado_doc = {}
    for d in docs:
        if d.get("estado") == "substituido":
            continue
        estado_doc[d["tipo"]] = d.get("estado")
    faltam, em_analise, recusados = [], [], []
    for tipo, nome in DOCS_OBRIGATORIOS:
        e = estado_doc.get(tipo)
        if e in ("aprovado", "valido", "validado"):
            continue
        if e in ("em_analise", "pendente"):
            em_analise.append(nome)
        elif e in ("recusado", "rejeitado"):
            recusados.append(nome)
        else:
            faltam.append(nome)
    if not drv.get("document_photo_url"):
        faltam.append("documento de identificação")
    pa = None
    if pedidos:
        p0 = pedidos[0]
        pa = {"id": p0["id"], "estado": p0["status"], "loja": p0.get("vendor_name"),
              "cliente": (p0.get("customer_name") or "").split(" ")[0], "morada": p0.get("dropoff_address"),
              "a_cobrar_em_dinheiro": _eur(round(float(p0["cash_total_due"]) * 100)) if p0.get("cash_total_due") else None}
    return {
        "user_id": uid, "nome": (drv.get("name") or "").split(" ")[0] or "estafeta",
        "conta": drv.get("approval_status") or "?", "online": bool(drv.get("is_online")), "banido": bool(drv.get("is_banned")),
        "pedido_ativo": pa,
        "semana_desde": seg.strftime("%d/%m"), "ganhos_semana": _eur(ganhos_semana), "trabalhos_semana": len(trab),
        "recebido_em_mao_semana": _eur(em_mao), "ganhos_hoje": _eur(ganhos_hoje),
        "docs_em_falta": faltam, "docs_em_analise": em_analise, "docs_recusados": recusados,
    }


def _prompt(f, msg, voz):
    pa = f["pedido_ativo"]
    if pa:
        pedido = "tem um pedido ativo: %s, estado %s, loja %s, cliente %s, morada %s%s" % (
            pa["id"][:8], pa["estado"], pa.get("loja") or "?", pa.get("cliente") or "?", pa.get("morada") or "?",
            (", a cobrar em dinheiro " + pa["a_cobrar_em_dinheiro"]) if pa.get("a_cobrar_em_dinheiro") else "")
    else:
        pedido = "nao tem nenhum pedido ativo agora"
    docs = []
    if f["docs_em_falta"]:
        docs.append("faltam: " + ", ".join(f["docs_em_falta"]))
    if f["docs_em_analise"]:
        docs.append("em analise pela equipa: " + ", ".join(f["docs_em_analise"]))
    if f["docs_recusados"]:
        docs.append("recusados (tem de enviar de novo): " + ", ".join(f["docs_recusados"]))
    docs_txt = "; ".join(docs) if docs else "documentos todos em ordem"
    linhas = [
        "Es o apoio-estafeta da Bora, a responder no WhatsApp da Bora a um estafeta. Portugues de Portugal, tom de colega, "
        "curto (2 a 4 frases). Percebes girias e portugues do Brasil. Nunca dizes quem e o dono da Bora. "
        "Nunca aprovas, nunca banes, nunca prometes pagamentos, bonus, valores ou prazos que nao estejam nos FACTOS. "
        "Se a pergunta for sobre dinheiro que nao esta nos factos, correcao de ganhos, aprovacao da conta, ou algo que nao saibas: "
        "a PRIMEIRA linha e exatamente PASSAR-A-EQUIPA: <motivo curto> e a segunda linha e uma frase simpatica a dizer que a equipa ve e responde aqui.",
        "Nao uses ferramentas nem procures nada: responde so com os FACTOS abaixo.",
    ]
    if voz:
        linhas.append("ESTA RESPOSTA VAI EM NOTA DE VOZ: escreve como se fala, sem links, sem listas, sem simbolos, numeros por extenso.")
    linhas += [
        "",
        "FACTOS (so estes):",
        "- Estafeta: %s. Conta: %s. %s" % (f["nome"], f["conta"], "Esta online." if f["online"] else "Esta offline."),
        "- Pedido: %s." % pedido,
        "- Ganhos: hoje %s; esta semana (desde segunda %s) %s em %d trabalho(s), dos quais %s recebidos em mao dos clientes. "
        "O pagamento e semanal (fecho de contas da semana; tudo ate a semana passada esta pago)." % (
            f["ganhos_hoje"], f["semana_desde"], f["ganhos_semana"], f["trabalhos_semana"], f["recebido_em_mao_semana"]),
        "- Documentos: %s. (Regra: para a conta ficar pronta faltam carta de conducao e foto da mochila termica; o seguro ja nao e obrigatorio.)" % docs_txt,
        "- Como se usa a app (resumo): ligar o botao Online para receber ofertas; aceitar a oferta; na loja recolher e confirmar; "
        "no cliente entregar e confirmar com o codigo; em mercados nao-parceiros o talao e o peso escrevem-se na app; "
        "os ganhos veem no ecra Ganhos e o fecho e semanal.",
        "",
        "MENSAGEM DO ESTAFETA: \"%s\"" % (msg or "").strip()[:800],
        "RESPOSTA:",
    ]
    return "\n".join(linhas)


def _perguntar_ao_perfil(prompt):
    """Igual ao despachante.py da VPS: o pedido vai como ARGUMENTO posicional ($2), nunca interpolado nem pelo stdin
    (com o stdin o hermes desenhava o painel de arranque na saida, 17/12 09:03)."""
    b64 = base64.b64encode(prompt.encode("utf-8")).decode()
    guiao = 'cd /opt/data && exec hermes -p "$1" --provider custom -z "$2"'
    remoto = ("P=$(echo %s | base64 -d); docker exec -u hermes -e HOME=/opt/data hermes-agent-fvnc-hermes-agent-1 "
              "sh -lc '%s' _ %s \"$P\"" % (b64, guiao, PERFIL))
    r = subprocess.run([SSH, "-i", CHAVE, "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", "-o", "StrictHostKeyChecking=accept-new", VPS, remoto],
                       capture_output=True, timeout=TIMEOUT_S, creationflags=_SEM_JANELA)
    out = (r.stdout or b"").decode("utf-8", "replace").strip()
    err = (r.stderr or b"").decode("utf-8", "replace").strip()
    if any(c in out for c in CAIXAS):
        # defesa: se vier o painel de arranque do hermes, fica so o texto fora das caixas
        out = "\n".join(l for l in out.splitlines() if not any(c in l for c in CAIXAS)).strip()
    return out, err, r.returncode


def tratar(numero, msg, ficha=None, voz=False, teste=False, registar=None):
    """Devolve a decisao {acao, textos, modelo, ferramentas, caminho, segundos} ou None (nao e estafeta / desligado / falhou)."""
    registar = registar or (lambda o: None)
    if supa.definicao("wa_apoio_estafeta_ligado", True) is False:
        return None
    t0 = time.time()
    try:
        f = factos(numero)
    except Exception as e:  # noqa: BLE001
        registar({"evento": "apoio-estafeta-factos-erro", "numero": numero, "erro": str(e)[:200]})
        return None
    if not f:
        return None
    if f.get("banido"):
        registar({"evento": "apoio-estafeta-banido", "numero": numero})
        return None   # conta banida: segue o atendimento normal (que passa a equipa)
    prompt = _prompt(f, msg, voz)
    try:
        out, err, rc = _perguntar_ao_perfil(prompt)
    except Exception as e:  # noqa: BLE001
        registar({"evento": "apoio-estafeta-erro", "numero": numero, "erro": str(e)[:200]})
        return None
    if rc != 0 or not out or "rejected your API key" in out or "Your request was not processed" in out:
        registar({"evento": "apoio-estafeta-falhou", "numero": numero, "rc": rc, "saida": out[:200], "erro": err[-200:]})
        return None   # o atendimento normal responde
    texto = out.strip()
    passar = RE_PASSAR.match(texto)
    if passar:
        motivo = (passar.group(1) or "").strip()[:200]
        resto = RE_PASSAR.sub("", texto, count=1).strip() or "A equipa da Bora v\u00ea a tua mensagem e responde-te aqui."
        texto = resto
        if not teste:
            try:
                tarefas.criar(numero, "estafeta %s pede algo que o apoio nao decide: %s | mensagem: %s" % (f["nome"], motivo, (msg or "")[:140]), 30, "apoio-estafeta")
            except Exception:  # noqa: BLE001
                pass
            try:
                telegram.enviar("WhatsApp da loja \u2014 estafeta %s (%s): %s. Mensagem: \"%s\". O apoio-estafeta disse-lhe que a equipa responde aqui."
                                % (f["nome"], numero[-3:], motivo, (msg or "")[:200]), registar)
            except Exception:  # noqa: BLE001
                pass
    seg = round(time.time() - t0, 1)
    try:
        supa.insert("ajuda_estafeta_conversas", {"driver_user_id": f["user_id"], "order_id": (f["pedido_ativo"] or {}).get("id"),
                                                 "pergunta": (msg or "").strip()[:600] or "(nota de voz sem texto)", "resposta": texto[:2000],
                                                 "tema": "whatsapp" + ("-audio" if voz else ""),
                                                 # CHECK da tabela: motor em (claude, regras, sem_regra, limite); o perfil fica no modelo
                                                 "motor": "claude", "modelo": "hermes:" + PERFIL + ":haiku", "passou_humano": bool(passar)}, devolve=False)
    except Exception as e:  # noqa: BLE001
        registar({"evento": "apoio-estafeta-registo-erro", "erro": str(e)[:160]})
    resumo = {k: f[k] for k in ("conta", "ganhos_hoje", "ganhos_semana", "docs_em_falta", "docs_em_analise")}
    resumo["pedido"] = bool(f["pedido_ativo"])
    registar({"evento": "apoio-estafeta", "numero": numero, "estafeta": f["nome"], "segundos": seg, "passou_equipa": bool(passar),
              "voz": bool(voz), "resposta": texto[:300], "factos": resumo})
    return {"acao": "responder", "textos": [texto], "modelo": "apoio-estafeta:haiku", "ferramentas": [], "caminho": "apoio-estafeta",
            "segundos": seg, "escalado": bool(passar), "factos": f}
