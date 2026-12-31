"""Vigia de pedidos atrasados do WhatsApp da loja (versao 04/12/2026, missao vps-disco-cheio-04-12).

Na VPS vive em /opt/whatsapp-bora/cerebro/vigia_atrasos.py e e chamado por servidor_cerebro._cron()
de 2 em 2 minutos (ver ../LIGACAO-servidor_cerebro.md). Substitui o bloco antigo, que:
  1) so excluia delivered/cancelled -> o pedido 879a702d, rejeitado a 17/11, foi vigiado ate 04/12;
  2) guardava o "ja avisado" num JSON no disco -> com o disco cheio o ficheiro ficou vazio e o mesmo
     aviso saiu 566 vezes (mensagem em fila para o cliente + Telegram do Danilo), de 40 em 40 s;
  3) punha mensagens na fila de uma porta (vps-baileys) que ninguem ve desde 02/10.

Regras desta versao:
  a) so pedidos EM ANDAMENTO: lista fechada dos estados do CHECK orders_status_canonical_check
     (rejected, cancelled e delivered ficam de fora, e qualquer estado novo tambem ate entrar aqui);
  b) pedidos com mais de 24 h ficam de fora (conta-se da hora marcada nos agendados);
  c) UM aviso por pedido, para o cliente e para o Telegram: a marca fica em
     public.whatsapp_avisos_atraso (chave primaria = order_id) e e gravada ANTES de avisar. Se o
     WhatsApp ou o Telegram falharem, nao se repete. Se o Supabase falhar, nao se avisa (nunca em laco);
  d) porta muda -> nada vai para a fila do cliente; o Telegram recebe um aviso unico a dizer que o
     cliente NAO foi avisado e porque.
"""
import datetime
import re

from cerebro import supa

EM_ANDAMENTO = ("created", "preparing", "readyForPickup", "callingDriver", "driverAccepted", "pickedUp", "onTheWay")
JANELA_H = 24               # pedidos mais velhos do que isto nao se vigiam
PORTA_VIVA_S = 600          # sem sinal da VPS ha mais de 10 min = porta muda
MARGEM_AGENDADO_MIN = 10    # agendado: atrasado so 10 min depois do FIM do horario escolhido
JANELA_AGENDADO_MIN = 30    # sem fim gravado, o horario que a app mostra e de 30 min (_sched_windows_core)
TABELA = "whatsapp_avisos_atraso"
MOTIVO = "cron:atraso-pedido"
TEXTO_CLIENTE = ("Olá! O seu pedido está a demorar mais do que o normal — peço desculpa. Estamos a tratar dele e "
                 "aviso-o assim que sair. Se preferir, é só dizer.")


def _agora():
    return datetime.datetime.now(datetime.timezone.utc)


def _data(v):
    if not v:
        return None
    try:
        t = datetime.datetime.fromisoformat(str(v).replace("Z", "+00:00"))
    except ValueError:
        return None
    return t if t.tzinfo else t.replace(tzinfo=datetime.timezone.utc)


def vps_viva(agora=None):
    """True se a porta da VPS carimbou whatsapp_settings.vps_visto_em ha menos de PORTA_VIVA_S."""
    t = _data(supa.definicao("vps_visto_em"))
    if t is None:
        return False
    return ((agora or _agora()) - t).total_seconds() < PORTA_VIVA_S

# 27/12/2026 (missao aviso-atraso-hora-prometida): o robo contava ~35 min desde que o pedido entrou (a media) e pedia
# desculpa por atraso a clientes ainda dentro da hora prometida na app (27/12: prometido ate 20:25, aviso as 20:01).
# Agora so ha atraso DEPOIS da hora: a prometida ao cliente (pedido_promessas) ou a hora de pronto da loja + a viagem,
# a que for mais tarde.
# Regra do Danilo (27/12/2026 20:16): so depois de o pedido ficar pronto e a ENTREGA passar da hora. Enquanto a loja
# prepara (ou nem aceitou) nunca se escreve ao cliente.
# O estafeta aceita muitas vezes antes de a comida estar pronta: callingDriver e driverAccepted tambem contam como
# "ainda na loja". So a recolha (ou a loja marcar pronto) prova que ficou pronto.
AINDA_NA_LOJA = ("created", "preparing", "callingDriver", "driverAccepted")
MARGEM_PROMESSA_MIN = 5     # tolerancia depois da hora prometida
VIAGEM_MIN = 20             # da loja ao cliente, depois de a comida estar pronta
SEM_HORA_MIN = 60           # sem promessa e sem minutos da loja: nunca antes de 1 h


def limite_do_pedido(o, media_min):
    """Hora a partir da qual o pedido esta mesmo atrasado."""
    minutos = lambda n: datetime.timedelta(minutes=n)  # noqa: E731
    marcado = _data(o.get("scheduled_for"))
    if marcado:
        # Danilo, 30/12/2026 (caso Sonia, ovos 18h-20h, aviso as 18:11): scheduled_for e o INICIO do horario; so ha
        # atraso depois do FIM. Vale para todas as lojas.
        fim = _data(o.get("janela_fim"))
        if fim is None or fim < marcado:
            fim = marcado + minutos(JANELA_AGENDADO_MIN)
        return fim + minutos(MARGEM_AGENDADO_MIN)
    horas = []
    prometido = _data(o.get("prometido_ate"))
    if prometido:
        horas.append(prometido + minutos(MARGEM_PROMESSA_MIN))
    pronto = _data(o.get("ready_at_promised"))
    aceite = _data(o.get("accepted_at"))
    if pronto is None and aceite and o.get("prep_time_minutes"):
        pronto = aceite + minutos(int(o["prep_time_minutes"]))
    if pronto:
        horas.append(pronto + minutos(VIAGEM_MIN + MARGEM_PROMESSA_MIN))
    if horas:
        return max(horas)
    return _data(o["created_at"]) + minutos(max(SEM_HORA_MIN, media_min * 1.5))


def juntar_promessas(rows):
    """Poe em cada pedido a hora prometida que o cliente ve na app. Se a leitura falhar, o erro sobe: sem saber a
    hora prometida nao se avisa ninguem nesta volta."""
    ids = [str(o["id"]) for o in rows or [] if o.get("id")]
    if not ids:
        return rows or []
    linhas = supa.select("pedido_promessas", select="order_id,prometido_ate_mostrado,prometido_ate",
                         order_id="in.(%s)" % ",".join(ids))
    horas = {str(p["order_id"]): p.get("prometido_ate_mostrado") or p.get("prometido_ate") for p in linhas or []}
    janelas = supa.select("pedido_entrega_semanal", select="order_id,fim", order_id="in.(%s)" % ",".join(ids))
    fins = {str(j["order_id"]): j.get("fim") for j in janelas or []}
    return [dict(o, prometido_ate=horas.get(str(o["id"])), janela_fim=fins.get(str(o["id"]))) for o in rows]


def escolher(rows, media_min, agora):
    """Dos pedidos lidos, os que estao atrasados agora. Funcao pura (testada sem rede)."""
    out = []
    for o in rows or []:
        if o.get("status") not in EM_ANDAMENTO:          # segunda tranca, alem do filtro da consulta
            continue
        criado = _data(o.get("created_at"))
        if criado is None or not o.get("id"):
            continue
        marcado = _data(o.get("scheduled_for"))
        referencia = marcado or criado
        if (agora - referencia).total_seconds() > JANELA_H * 3600:
            continue
        if o.get("status") in AINDA_NA_LOJA:
            continue
        if agora > limite_do_pedido(o, media_min):
            o = dict(o)
            o["minutos"] = round((agora - referencia).total_seconds() / 60)
            out.append(o)
    return out


def candidatos(media_min, agora=None):
    agora = agora or _agora()
    rows = supa.select("orders", select="id,status,created_at,scheduled_for,accepted_at,prep_time_minutes,ready_at_promised,client_phone,vendor_name",
                       status="in.(%s)" % ",".join(EM_ANDAMENTO), is_test_order="not.is.true",
                       order="created_at.asc", limit="100")
    return escolher(juntar_promessas(rows), media_min, agora)


def reclamar(o, porta):
    """Grava a marca do pedido. True so na PRIMEIRA vez (a chave primaria recusa a segunda,
    venha ela desta porta ou da outra)."""
    linha = {"order_id": o["id"], "porta": porta, "minutos": o.get("minutos")}
    r = supa._req("POST", TABELA, body=linha, params={"on_conflict": "order_id"},
                  prefer="resolution=ignore-duplicates,return=representation")
    return bool(r)


def correr(media_min, porta, porta_viva, emitir_e_registar, avisar, registar, numero_real=lambda n: True, agora=None):
    """Uma volta do vigia. Devolve a lista do que fez (para o log e para as provas)."""
    feitos = []
    try:
        lista = candidatos(media_min, agora)
    except Exception as e:  # noqa: BLE001
        registar({"evento": "vigia-atrasos-erro", "fase": "ler-pedidos", "erro": str(e)[:200]})
        return feitos
    for o in lista:
        try:
            if not reclamar(o, porta):
                continue                                 # ja avisado (por esta ou pela outra porta)
        except Exception as e:  # noqa: BLE001
            registar({"evento": "vigia-atrasos-erro", "fase": "marca", "pedido": o["id"], "erro": str(e)[:200]})
            continue                                     # sem marca nao se avisa: nunca em laco
        numero = re.sub(r"\D", "", o.get("client_phone") or "")
        cliente, motivo = False, ""
        if not numero:
            motivo = "pedido sem telefone"
        elif not porta_viva:
            motivo = "a porta do WhatsApp (%s) esta muda" % porta
        elif not numero_real(numero):
            motivo = "numero de prova"
        else:
            try:
                cliente = bool(emitir_e_registar(numero, TEXTO_CLIENTE, MOTIVO))
            except Exception as e:  # noqa: BLE001
                motivo = "erro ao pôr na fila: %s" % str(e)[:120]
            if not cliente and not motivo:
                motivo = "envio desligado ou travado"
        texto = "WhatsApp da loja — pedido %s (%s) ha %s min, acima da media (%s). " % (
            o["id"][:8], o.get("vendor_name") or "?", o.get("minutos"), round(media_min))
        texto += ("Avisei o cliente." if cliente else "NAO avisei o cliente: %s." % motivo) + " Aviso unico, nao se repete."
        try:
            tg = bool(avisar(texto))
        except Exception:  # noqa: BLE001
            tg = False
        try:
            supa.update(TABELA, {"cliente_avisado": cliente, "telegram_ok": tg, "detalhe": motivo or "cliente avisado"},
                        order_id="eq." + o["id"])
        except Exception:  # noqa: BLE001
            pass
        feito = {"evento": "vigia-atrasos-aviso", "pedido": o["id"], "cliente_avisado": cliente,
                 "telegram_ok": tg, "motivo": motivo}
        registar(feito)
        feitos.append(feito)
    return feitos


def _provas_sem_rede():
    agora = datetime.datetime(2026, 12, 4, 12, 0, tzinfo=datetime.timezone.utc)
    h = lambda m: (agora - datetime.timedelta(minutes=m)).isoformat()
    rows = [
        {"id": "a-atrasado", "status": "onTheWay", "created_at": h(70)},
        {"id": "b-a-tempo", "status": "onTheWay", "created_at": h(20)},
        {"id": "c-rejeitado", "status": "rejected", "created_at": h(60)},
        {"id": "d-entregue", "status": "delivered", "created_at": h(60)},
        {"id": "e-cancelado", "status": "cancelled", "created_at": h(60)},
        {"id": "f-velho", "status": "preparing", "created_at": h(25 * 60)},
        {"id": "g-agendado-futuro", "status": "created", "created_at": h(180), "scheduled_for": h(-30)},
        {"id": "h-agendado-passou", "status": "onTheWay", "created_at": h(180), "scheduled_for": h(45)},
        {"id": "i-estado-novo", "status": "inventado", "created_at": h(60)},
    ]
    ids = [o["id"] for o in escolher(rows, 45, agora)]
    assert ids == ["a-atrasado", "h-agendado-passou"], ids
    return ids


if __name__ == "__main__":
    print("provas sem rede ok:", _provas_sem_rede())
