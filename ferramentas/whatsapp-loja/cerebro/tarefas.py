# -*- coding: utf-8 -*-
"""tarefas.py — PROMESSA = TAREFA COM PRAZO. A invencao que resolve a Falha A.

O modelo esta proibido de terminar com "vou ver"/"ja lhe digo" sem uma tarefa com prazo <= 3 min.
Quem garante e a VIGIA (thread): ao vencer o prazo, ou ja saiu a resposta com o resultado (a
tarefa foi cumprida), ou sai "ainda estou a ver, dou-lhe resposta em X min" + aviso ao Danilo.
Nunca fica em silencio. Tambem aqui: o seguimento de 24 h aos prospects e o cron de atrasos de
pedidos (2 em 2 min).

As tarefas vivem no Supabase (partilhadas pelas duas portas) com um ficheiro local de reserva.
"""
import datetime
import json
import os
import threading
import time
import uuid

from . import supa

LOCAL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "_tarefas.json")
_lock = threading.Lock()


def _agora():
    return datetime.datetime.now(datetime.timezone.utc)


def _iso(dt):
    return dt.isoformat(timespec="seconds")


def _local_ler():
    try:
        return json.load(open(LOCAL, encoding="utf-8"))
    except Exception:
        return []


def _local_escrever(lst):
    try:
        json.dump(lst, open(LOCAL, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    except OSError:
        pass


def criar(numero, motivo, minutos=3, criada_por="agente"):
    """Devolve a tarefa (dict com id). Supabase; se falhar, fica local -- a vigia ve os dois."""
    t = {"id": str(uuid.uuid4()), "numero": numero, "motivo": (motivo or "")[:300],
         "prazo": _iso(_agora() + datetime.timedelta(minutes=minutos)), "estado": "aberta",
         "criada_por": criada_por}
    try:
        r = supa.insert("whatsapp_tasks", t)
        if r:
            return r[0] if isinstance(r, list) else r
    except Exception:
        pass
    with _lock:
        lst = _local_ler()
        lst.append(t)
        _local_escrever(lst)
    return t


def abertas(numero=None):
    out = []
    try:
        params = {"select": "*", "estado": "eq.aberta", "order": "prazo.asc"}
        if numero:
            params["numero"] = "eq." + numero
        out += supa.select("whatsapp_tasks", **params)
    except Exception:
        pass
    ids = {t["id"] for t in out}
    for t in _local_ler():
        if t.get("estado") == "aberta" and t["id"] not in ids and (not numero or t["numero"] == numero):
            out.append(t)
    return out


def vencidas():
    agora = _agora()
    out = []
    for t in abertas():
        try:
            prazo = datetime.datetime.fromisoformat(str(t["prazo"]).replace("Z", "+00:00"))
        except Exception:
            continue
        if prazo <= agora:
            out.append(t)
    return out


def fechar(tarefa_id, estado="cumprida", resultado=""):
    patch = {"estado": estado, "resultado": (resultado or "")[:300], "cumprida_em": _iso(_agora())}
    try:
        supa.update("whatsapp_tasks", patch, id="eq." + str(tarefa_id))
    except Exception:
        pass
    with _lock:
        lst = _local_ler()
        for t in lst:
            if t["id"] == tarefa_id:
                t.update(patch)
        _local_escrever(lst)


def cumprir_todas(numero, resultado="respondido"):
    """Quando sai uma resposta com resultado para este numero, as promessas abertas ficam cumpridas."""
    n = 0
    for t in abertas(numero):
        fechar(t["id"], "cumprida", resultado)
        n += 1
    return n


class Vigia(threading.Thread):
    """Corre no servidor. `emitir(numero, texto, motivo)` poe uma mensagem na fila de saida;
    `avisar(texto)` fala com o Danilo. Nunca decide sozinha o conteudo alem da frase de espera."""

    def __init__(self, emitir, avisar, registar, intervalo=20):
        super().__init__(daemon=True)
        self.emitir, self.avisar, self.registar, self.intervalo = emitir, avisar, registar, intervalo
        self._parar = threading.Event()

    def run(self):
        while not self._parar.is_set():
            try:
                self.tique()
            except Exception as e:  # noqa: BLE001
                self.registar({"evento": "vigia-erro", "erro": str(e)[:200]})
            self._parar.wait(self.intervalo)

    def tique(self):
        from . import fichas
        for t in vencidas():
            numero, motivo = t["numero"], t.get("motivo") or ""
            # FRASE DE ESPERA UMA VEZ SO por conversa (02/09 noite): a 02/09 10:57-11:07 saiu 4 vezes seguidas.
            f = fichas.carregar(numero); f.pop("_nova", None)
            extra = dict(f.get("extra") or {})
            ja = extra.get("socorro_em")
            recente = False
            try:
                recente = bool(ja) and (datetime.datetime.now(datetime.timezone.utc) - datetime.datetime.fromisoformat(ja)).total_seconds() < 86400
            except Exception:
                recente = False
            if (t.get("criada_por") or "").startswith("danilo-"):
                # o Danilo nao respondeu em 30 min -> volta-se a pessoa (uma vez)
                texto = "Ainda estou a tratar do seu assunto — não me esqueci. Assim que tiver novidade, digo-lhe aqui."
                fechar(t["id"], "expirada", "danilo sem resposta; cliente avisado" if not recente else "danilo sem resposta; cliente ja tinha a frase de espera")
                if not recente:
                    self.emitir(numero, texto, "vigia:danilo-sem-resposta")
                self.avisar("WhatsApp da loja — %s continua à espera de ti (%s). %s" % (numero, motivo[:100], "Já lhe disse que ainda estás a tratar." if not recente else "Não lhe mandei mais nada (já teve a frase de espera hoje)."))
            elif recente:
                texto = None
                fechar(t["id"], "expirada", "prazo venceu; sem 2a frase de espera; passou ao Danilo")
                self.avisar("WhatsApp da loja — prometi verificar a %s (%s) e não consegui a tempo; já teve a frase de espera hoje, não lhe mando outra. Responde-lhe por aqui." % (numero, motivo[:100]))
                criar(numero, "danilo: " + motivo, 30, "danilo-vigia")
            else:
                # 02/09 11:07: a "2a volta" de 5 min encadeava "dou-lhe resposta em 5 minutos" sem fim -- o Danilo
                # recebeu isso no numero de teste. Regra: uma promessa vencida NAO gera outra promessa. Diz-se a
                # verdade (o Danilo entra) e abre-se UMA tarefa do Danilo; se ele nao responder em 30 min, o ramo
                # de cima fala uma vez ("nao me esqueci") e acaba.
                texto = "Não consegui fechar isto sozinho — já passei ao responsável e respondemos-lhe por aqui."
                fechar(t["id"], "expirada", "prazo venceu; cliente avisado; passou ao Danilo")
                self.emitir(numero, texto, "vigia:prazo-vencido")
                self.avisar("WhatsApp da loja — prometi verificar a %s (%s) e não consegui a tempo. Responde-lhe por aqui." % (numero, motivo[:100]))
                criar(numero, "danilo: " + motivo, 30, "danilo-vigia")
            if texto:
                # a linha em whatsapp_messages e escrita por emitir_e_registar (servidor), com o id da fila
                extra["socorro_em"] = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
                f["extra"] = extra
                fichas.guardar(f)
            self.registar({"evento": "vigia", "tarefa": t["id"], "numero": numero, "motivo": motivo[:120], "frase_enviada": bool(texto)})

    def parar(self):
        self._parar.set()


# ---------------------------------------------------------------- seguimento 24 h e atrasos
def seguimentos_24h():
    """Prospects a meio ha >24 h sem resposta e sem lembrete -> UM lembrete, uma vez so."""
    out = []
    try:
        limite = _iso(_agora() - datetime.timedelta(hours=24))
        leads = supa.select("whatsapp_leads", select="id,numero,tipo,dados,updated_at",
                            estado="in.(novo,em_recolha)", lembrete_enviado_em="is.null", updated_at="lt." + limite)
    except Exception:
        leads = []
    for l in leads:
        out.append(l)
    return out


def marcar_lembrete(lead_id):
    try:
        supa.update("whatsapp_leads", {"lembrete_enviado_em": _iso(_agora())}, id="eq." + str(lead_id))
    except Exception:
        pass


AVISADOS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "_atrasos_avisados.json")


# 14/12/2026 (missao robo-agendado-sem-atraso): mesma regra da VPS (vps/whatsapp-bora/cerebro/vigia_atrasos.py,
# funcao escolher). Copiada e nao importada: o ficheiro da VPS nao vive nesta pasta e a janela la e de 24 h.
# Antes contava-se so desde created_at: a 14/12 as 12:28 quase saiu "esta a demorar" a uma cliente dos Ovos Fulfaro
# com o pedido agendado para 16/12 as 14:00.
EM_ANDAMENTO = ("created", "preparing", "readyForPickup", "callingDriver", "driverAccepted", "pickedUp", "onTheWay")
JANELA_ATRASOS_H = 6        # pedidos mais velhos do que isto nao se vigiam (conta-se da hora marcada nos agendados)
MARGEM_AGENDADO_MIN = 10    # agendado: atrasado so 10 min depois do FIM do horario escolhido
JANELA_AGENDADO_MIN = 30    # sem fim gravado, o horario que a app mostra e de 30 min (_sched_windows_core)


def _data(v):
    if not v:
        return None
    try:
        t = datetime.datetime.fromisoformat(str(v).replace("Z", "+00:00"))
    except ValueError:
        return None
    return t if t.tzinfo else t.replace(tzinfo=datetime.timezone.utc)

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


def escolher_atrasados(rows, media_min, agora):
    """Dos pedidos lidos, os que estao atrasados agora. Funcao pura (testada sem rede)."""
    out = []
    for o in rows or []:
        if o.get("status") not in EM_ANDAMENTO:
            continue
        criado = _data(o.get("created_at"))
        if criado is None or not o.get("id"):
            continue
        marcado = _data(o.get("scheduled_for"))
        referencia = marcado or criado
        if (agora - referencia).total_seconds() > JANELA_ATRASOS_H * 3600:
            continue
        if o.get("status") in AINDA_NA_LOJA:
            continue
        if agora > limite_do_pedido(o, media_min):
            o = dict(o)
            o["minutos"] = round((agora - referencia).total_seconds() / 60)
            out.append(o)
    return out


def pedidos_atrasados(media_min):
    """Pedidos em andamento que ja passaram da hora prometida ao cliente (ver limite_do_pedido)
    -> avisar o cliente (um aviso por pedido)."""
    try:
        avisados = set(json.load(open(AVISADOS, encoding="utf-8")))
    except Exception:
        avisados = set()
    agora = _agora()
    try:
        # 08/12/2026: so pedidos das ultimas 6 h e a andar (antes entravam pedidos rejeitados/parados de ha semanas e,
        # na VPS, o ficheiro de avisados perdia-se: 573 avisos em 30 dias, 9 seguidos ao mesmo numero a 04/12).
        # 14/12/2026: agendados entram pela hora marcada (feitos ha dias, com a hora a chegar agora).
        desde = (agora - datetime.timedelta(hours=JANELA_ATRASOS_H)).isoformat()
        rows = supa.select("orders", select="id,status,created_at,scheduled_for,accepted_at,prep_time_minutes,ready_at_promised,client_phone,vendor_name,assigned_driver_id",
                           status="in.(%s)" % ",".join(EM_ANDAMENTO), is_test_order="not.is.true",
                           order="created_at.asc", limit="50",
                           **{"or": "(created_at.gte.%s,scheduled_for.gte.%s)" % (desde, desde)})
        rows = juntar_promessas(rows)
    except Exception:
        rows = []
    out = []
    for o in escolher_atrasados(rows, media_min, agora):
        if o["id"] in avisados or not o.get("client_phone"):
            continue
        out.append(o)
        avisados.add(o["id"])
    try:
        json.dump(sorted(avisados), open(AVISADOS, "w", encoding="utf-8"))
    except OSError:
        pass
    return out


if __name__ == "__main__":
    t = criar("351000000000", "prova de tarefa", 0)
    print("criada:", t.get("id"), "| vencidas:", len(vencidas()))
    fechar(t["id"], "cumprida", "prova")
    print("abertas para o numero de prova:", len(abertas("351000000000")))
