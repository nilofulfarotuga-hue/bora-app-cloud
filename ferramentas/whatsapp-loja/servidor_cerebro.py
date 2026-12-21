#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""servidor_cerebro.py v2 — o servidor local do cerebro do WhatsApp da loja (missao 02/09/2026).

A porta (extensao do Chrome no PC, ou o Baileys na VPS) entrega EVENTOS crus -- uma mensagem de
cada vez, com o id do WhatsApp, o tipo (texto/audio/imagem) e o nome guardado se houver -- e
vem buscar as respostas a fila de saida. O cerebro (cerebro/agente.py) decide com ferramentas.

O que mudou face ao v1 (ver provas/whatsapp-2026-09-02/diagnostico.md):
  - BUFFER de 9 s por pessoa: mensagens seguidas viram uma so; dedup por id de mensagem
    (local + tranca partilhada no Supabase, para as duas portas nunca responderem a mesma).
  - NUNCA SILENCIO: dinheiro/reclamacao/falta acusam recepcao e escalam; se o modelo cair,
    sai uma frase e uma tarefa; a VIGIA cumpre os prazos (promessa = tarefa).
  - Quem envia continua a ser a porta; aqui so se decide e se guarda TUDO (jsonl + Supabase).

ENVIO DESLIGADO (regra de arranque, Danilo 02/09): enquanto existir o ficheiro ENVIO_DESLIGADO
ao lado deste, nada sai por esta porta e nada se calcula para mensagens reais (so se regista).
Liga-se apagando o ficheiro E pondo whatsapp_settings.envio_ligado=true. Duas trancas, uma conta:
a porta so envia quando as duas dizem sim.

Endpoints (127.0.0.1:8790):
  GET  /saude        estado, cadeia de modelos, se ha censo pedido
  POST /evento       {numero,msg_id,tipo,texto,nome_guardado,grupo,audio_b64,imagem_b64,mime,ts,dir}
  GET  /pendentes    fila de saida -> [{id,numero,texto,motivo}]
  POST /enviado      {id,ok,erro}
  POST /prova        {numero,msg,audio_path?} -> decisao completa SEM enviar (provas da missao)
  POST /responder    compat v1 (sincrono) -> {acao,texto,aviso_danilo}
  POST /censo        {numero,nome_guardado,grupo,mensagens:[...]} -> ficha a partir do historico
  POST /correcao     {texto}   POST /pausar {numero,minutos,assumir}   POST /retomar {numero}
  GET  /lembretes    compat -> []
"""
import base64
import datetime
import json
import os
import re
import sys
import tempfile
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BASE)
from cerebro import agente, fichas, manual, modelos, supa, tarefas, telegram, verdades  # noqa: E402

LOG = os.path.join(BASE, "atendimento-log.jsonl")
AUDIOS = os.path.join(BASE, "audios")
IMAGENS = os.path.join(BASE, "imagens")
VERSAO = "v7-sem-repetir-2026-12-20"
# 14/12/2026 (whatsapp-sempre-ligado, H): o numero do proprio Danilo (o mesmo de cerebro/provas.TESTE). O que vai para
# ele (lembretes das 09:30, cartoes) nunca fica 'porta-muda': sai pela porta viva ou, se a extensao estiver calada,
# pelo Telegram. A trava do anonimato vale so para clientes (ordem dele de 12/11), nunca para o proprio dono.
DONO = "351931992662"
PORT = int(os.environ.get("CEREBRO_PORT", "8790"))
PORTA = os.environ.get("CEREBRO_PORTA", "pc-extensao")
FLAG_ENVIO_DESLIGADO = os.path.join(BASE, "ENVIO_DESLIGADO")
FLAG_CENSO = os.path.join(BASE, "PEDIR_CENSO")
JANELA_S = 4.0      # 02/09 11:20: eram 9 s; o Danilo quer resposta na hora e uma pessoa manda a 2a bolha em <4 s ou nao manda
# adendo 2 (08/12): a extensao leva ~5-8 s a captar cada nota de voz; duas notas seguidas chegavam com 6 s de intervalo
# e saiam DUAS respostas (prova c da Claude.ai). Com audio no buffer espera-se mais, para sair uma resposta so.
JANELA_AUDIO_S = 12.0
ESPACO_MIN_ENVIO_S = 4.0


def envio_desligado():
    """Duas trancas: o ficheiro local (esta porta) e o interruptor partilhado (painel admin)."""
    if os.path.exists(FLAG_ENVIO_DESLIGADO):
        return True
    ligado = supa.definicao("envio_ligado", None)
    if ligado is None:          # Supabase em baixo: o ficheiro decide sozinho
        return False
    return not bool(ligado)


# --- auditoria ------------------------------------------------------------
_loglock = threading.Lock()


def registar(obj):
    obj = dict(obj)
    obj["ts"] = datetime.datetime.now().isoformat(timespec="seconds")
    try:
        with _loglock:
            with open(LOG, "a", encoding="utf-8") as f:
                f.write(json.dumps(obj, ensure_ascii=False) + "\n")
    except OSError:
        pass


# --- fila de saida ----------------------------------------------------------
_saida = []
_saida_lock = threading.Lock()
_ultimo_envio = 0.0


def para_o_dono(numero):
    """True se o numero e o do proprio Danilo (com ou sem 351)."""
    n = re.sub(r"\D", "", str(numero or ""))
    return len(n) >= 9 and n[-9:] == DONO[-9:]


TXT_NAO_PERCEBI = "Acho que não te percebi bem 🙂 Diz-me por outras palavras, ou escreve \"falar com alguém\" e passo à equipa."
_ultima_saida = {}        # numero -> (texto normalizado, quando) da ultima mensagem que pusemos na fila


def _sem_repetir(numero, texto, motivo):
    """20/12 (ordem da Claude.ai): nunca a mesma frase duas vezes seguidas ao mesmo numero. Um reenvio passa: a extensao le
    as bolhas da conversa antes de escrever. Se a pessoa escreveu entretanto, recebe outra frase em vez de silencio."""
    if "reenvio" in str(motivo or ""):
        return texto
    agora, n = time.time(), _norm(texto)
    antes = _ultima_saida.get(numero)
    if antes is None:                                         # arranque: le a ultima saida da base
        try:
            r = supa.um("whatsapp_messages", select="texto,created_at", numero="eq." + numero, direcao="eq.saida", order="id.desc",
                        porta="neq.prova",            # um ensaio (/prova) nunca saiu: nao conta como dito
                        created_at="gte." + (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=1)).isoformat())
            antes = (_norm(r.get("texto")), datetime.datetime.fromisoformat(r["created_at"]).timestamp()) if r else ("", 0)
        except Exception:  # noqa: BLE001
            antes = ("", 0)
    if n and antes[0] == n and agora - antes[1] < 3600:
        registar({"evento": "repeticao-travada", "numero": numero, "motivo": motivo, "texto": texto[:160]})
        if _ultima_entrada.get(numero, 0) <= antes[1] or n == _norm(TXT_NAO_PERCEBI):
            _ultima_saida[numero] = antes
            if n == _norm(TXT_NAO_PERCEBI):
                _aviso_vigia("repete:" + numero, "WhatsApp da Bora — não estou a perceber o que %s quer e já lho disse. Vê tu a conversa." % numero)
            return None
        texto = TXT_NAO_PERCEBI
    _ultima_saida[numero] = (_norm(texto), agora)
    return texto


def emitir(numero, texto, motivo, audio=None):
    """audio (17/12/2026, equipa-reforco 4b): {"b64","mime","caminho"} -> o item vai como nota de voz; o texto fica
    como legenda (e e o que sai se a extensao nao conseguir enviar o audio)."""
    if not texto:
        return None
    # PORTA UNICA DO ANONIMATO (04/09): a vigia e os avisos proactivos NAO passavam pela
    # folha de verdades -- so o caminho do modelo passava. Foi por aqui que saiu, as 07:40,
    # "ja passei ao Danilo". Uma frase PRONTA com o nome do dono e um bug do codigo:
    # recusa-se e avisa-se, em vez de remendar o texto e criar frankensteins.
    # 14/12: para o proprio dono (lembretes) a trava nao vale -- a 11/12 um cartao do suporte para ele foi cancelado.
    if verdades.RE_DONO.search(texto or "") and not para_o_dono(numero):
        registar({"evento": "anonimato-bloqueou-saida", "numero": numero, "motivo": motivo,
                  "texto": texto[:300]})
        try:
            telegram.enviar("WhatsApp da loja — uma frase PRONTA tentou sair com o teu nome e foi travada. "
                            "Motivo: %s. Texto: %s" % (motivo, texto[:200]), registar)
        except Exception:
            pass
        return None
    if envio_desligado():
        registar({"evento": "saida-suprimida", "numero": numero, "texto": texto[:300], "motivo": motivo, "envio_desligado": True})
        return None
    if not numero_real(numero):
        # 08/12: as respostas a provas (351 900 000 xxx) iam para a fila e a extensao abria o numero falso no WhatsApp
        registar({"evento": "numero-de-prova-ignorado", "numero": numero, "motivo": motivo, "texto": texto[:300]})
        return None
    item = {"id": str(uuid.uuid4()), "numero": numero, "texto": texto, "motivo": motivo,
            "criada": datetime.datetime.now().isoformat(timespec="seconds"), "tipo": "texto"}
    if audio and audio.get("b64"):
        item.update(tipo="audio", audio_b64=audio["b64"], mime=audio.get("mime") or "audio/ogg", audio_path=audio.get("caminho"))
    _motivos[item["id"]] = str(motivo or "")
    if len(_motivos) > 2000:
        for k in list(_motivos)[:1000]:
            _motivos.pop(k, None)
    if item["tipo"] == "audio" and item.get("audio_path"):
        # 17/12 (4b): a nota de voz tenta primeiro a Baileys da VPS (PTT verdadeiro); so se falhar vai a extensao
        with _saida_lock:
            _emitidos.append((numero, _norm(texto)))
            del _emitidos[:-300]
        registar({"evento": "saida-voz-vps", "numero": numero, "texto": texto[:300], "motivo": motivo, "id": item["id"]})
        threading.Thread(target=_voz_pela_vps, args=(item,), daemon=True).start()
        return item["id"]
    with _saida_lock:
        _saida.append(item)
        _emitidos.append((numero, _norm(texto)))
        del _emitidos[:-300]
    registar({"evento": "saida-em-fila", "numero": numero, "texto": texto[:300], "motivo": motivo, "tipo": item["tipo"]})
    return item["id"]


def _voz_pela_vps(item):
    """17/12 (4b): fio a parte. ok -> /enviado deste servidor (mesmo registo que a extensao); senao -> fila da extensao."""
    from cerebro import voz_wa
    r = voz_wa.enviar_pela_vps(item["numero"], item["audio_path"], item["id"])
    registar({"evento": "voz-vps", "id": item["id"], "numero": item["numero"], "ok": bool(r.get("ok")),
              "erro": r.get("erro"), "msg_id": r.get("msg_id"), "estado_vps": r.get("ultimo") or r.get("estado")})
    if r.get("ok"):
        try:
            import urllib.request
            corpo = json.dumps({"id": item["id"], "numero": item["numero"], "ok": True, "estado": "a-caminho",
                                "msg_id": r.get("msg_id"), "tentativas": 1, "texto": item["texto"]}).encode()
            urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8790/enviado", data=corpo, method="POST",
                                                          headers={"Content-Type": "application/json"}), timeout=10).read()
        except Exception as e:  # noqa: BLE001
            registar({"evento": "voz-vps-registo-erro", "id": item["id"], "erro": str(e)[:160]})
        return
    # a extensao nao consegue mandar audio (v11g-v11j provadas): vai logo o texto, sem trazer a janela para a frente
    item = dict(item, tipo="texto")
    for k in ("audio_b64", "mime", "audio_path"):
        item.pop(k, None)
    with _saida_lock:
        _saida.append(item)
    registar({"evento": "saida-em-fila", "numero": item["numero"], "texto": item["texto"][:300],
              "motivo": "voz-vps-falhou:" + str(r.get("erro"))[:60], "tipo": item["tipo"]})


MARCA_AUDIO_SEM_SOM = "[a pessoa mandou uma nota de voz mas o som nao chegou: pede-lhe com naturalidade para repetir ou escrever]"
MARCA_AUDIO_DESLIGADO = "[a pessoa mandou uma nota de voz, mas as notas de voz estao desligadas: pede-lhe com naturalidade para escrever]"
MARCA_DESCONHECIDA = "[mensagem sem texto que nao consegui ler (nota de voz, ficheiro ou figurinha): pede-lhe com naturalidade para escrever]"
# 14/12: video e documento ja nao vao como "nao consegui ler" (13/12: o vendedor de motas mandou fotos e um video)
MARCA_VIDEO = "[a pessoa mandou um video (nao o consigo ver): responde ao resto da conversa; se o video for a pergunta, pede-lhe com naturalidade para escrever o que precisa]"
MARCA_DOCUMENTO = "[a pessoa mandou um documento/ficheiro: diz que o recebeste e, se for preciso, pede-lhe para escrever o que precisa]"


def nome_valido(nome):
    """14/12 (D): o nome guardado so entra se for de um CONTACTO. Nunca o titulo de um grupo, nunca o '~nome' do perfil
    de quem nao esta guardado, nunca so algarismos. A 13/12 o 351933232885 ficou 'Brasileiros na Guarda' (o grupo que
    estava aberto) e o Danilo recebeu 'amigo Brasileiros'."""
    n = (nome or "").strip()
    if not n or n.startswith("~") or not re.search(r"[A-Za-zÀ-ÿ]", n):
        return False
    return not RE_NOME_DE_GRUPO.search(n)


RE_NOME_DE_GRUPO = re.compile(r"\b(grupo|group|comunidade|community|condom[ií]nio|fam[ií]lia|amigos|brasileiros|portugueses|"
                              r"vizinhos|turma|equipa|team|clube|associa[çc][ãa]o|an[uú]ncios|classificados|vendas|compra e venda)\b", re.I)


def nome_do_evento(ev):
    """O nome guardado so vale se a extensao (v10+) o confirmou: titulo da linha = cabecalho da conversa aberta, nao e
    grupo. Extensoes antigas nao mandam `nome_confirmado` -> fica o numero."""
    nome = ev.get("nome_guardado")
    return nome.strip()[:80] if ev.get("nome_confirmado") and nome_valido(nome) else None
_motivos = {}                    # id da fila -> motivo (para saber se uma falha de entrega era de uma prova)


def versao_extensao_no_disco():
    """08/12: a extensao compara a sua VERSION com esta e, se for diferente, recarrega-se sozinha
    (chrome.runtime.reload + recarregar a pagina) -- nunca mais reiniciar o Chrome para mudar a extensao."""
    try:
        txt = open(os.path.join(BASE, "vigia-whatsapp-bora", "content.js"), encoding="utf-8").read(4000)
        m = re.search(r"const VERSION = '([^']+)'", txt)
        return m.group(1) if m else None
    except OSError:
        return None


PRAZO_AVISO_S = 45 * 60         # aviso automatico (cron:*): passado isto ja nao faz sentido (o pedido mudou)
PRAZO_RESPOSTA_S = 3 * 3600      # resposta a quem escreveu: ainda serve umas horas depois


def _expirou(item):
    try:
        criada = datetime.datetime.fromisoformat(item.get("criada"))
    except Exception:
        return False
    idade = (datetime.datetime.now() - criada).total_seconds()
    return idade > (PRAZO_AVISO_S if str(item.get("motivo") or "").startswith("cron:") else PRAZO_RESPOSTA_S)


def limpar_expirados():
    """Tira da fila o que passou do prazo e marca-o no banco (o painel mostra-o como preso, com Reenviar)."""
    with _saida_lock:
        velhos = [it for it in _saida if _expirou(it)]
        if velhos:
            _saida[:] = [it for it in _saida if not _expirou(it)]
    for it in velhos:
        registar({"evento": "saida-expirou", "numero": it.get("numero"), "motivo": it.get("motivo"), "criada": it.get("criada")})
        try:
            supa.update("whatsapp_messages", {"entrega_estado": "expirou",
                                              "entrega_erro": "a porta esteve muda e a mensagem passou do prazo; reenviar pelo painel se ainda fizer sentido"},
                        msg_id="eq." + str(it.get("id")))
        except Exception:
            pass


_ultimo_pendentes = 0.0   # quando a porta veio buscar a fila pela ultima vez (a extensao pede de 2 em 2 s)
_avisou_porta_muda = 0.0
_emitidos = []          # (numero, texto normalizado) das ultimas 300 saidas do proprio cerebro
# 08/12/2026 16:57: sem espaco nenhum -- a extensao le "app:\n\n• Parceiros" como "app:• Parceiros"; com espacos o texto
# do proprio bot nao era reconhecido, contava como "o Danilo respondeu a mao" e pausava o bot 2 h.
# 18/12 (ordem 32669 lento-e-calou): agora so letras e digitos -- o WhatsApp Web devolve o texto do bot sem emojis e
# sem quebras ("Ola Teste! 👋 ...?<nl>1 Mercado" volta como "Ola Teste!  ...?1 Mercado"), nao batia, pausou o bot 2 h
# e a 2.a mensagem ficou calada (silencio-pausado).
_norm = lambda t: re.sub(r"[\W_]+", "", (t or "").lower())[:200]


def com_indicativo(numero):
    """08/12/2026: os avisos do cron vinham de orders.client_phone sem o 351 ("966365308"); a extensao procurava
    "+966365308" (indicativo da Arabia Saudita) e falhava "nao consegui abrir a conversa". Movel PT de 9 digitos
    ganha o 351."""
    n = fichas.so_digitos(numero)
    if len(n) == 9 and n.startswith("9"):
        return "351" + n
    return n


def ja_avisado(numero, motivo, horas=6):
    """Segunda rede contra avisos repetidos (o ficheiro de avisados da VPS perdeu-se: 9 avisos seguidos a 04/12)."""
    desde = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=horas)).isoformat()
    n9 = fichas.so_digitos(numero)[-9:]
    try:
        return bool(supa.select("whatsapp_messages", select="id", numero="in.(%s,351%s)" % (n9, n9),
                                decisao="eq." + motivo, created_at="gte." + desde, limit="1"))
    except Exception:
        return False


# 17/12/2026 (equipa-reforco 4d): em 14/12 o robo disse 8 vezes ao mesmo numero "as notas de voz e os ficheiros nao abrem
# aqui, escreva". A 3.a vez em 24 h sai UMA frase a passar a equipa (e uma tarefa + aviso ao Telegram); depois silencio.
_RE_NAO_ABRE = re.compile(r"n[aã]o (consigo|consegui|conseguimos) (abrir|ouvir|ver)|n[aã]o abre[m]? aqui|tamb[eé]m n[aã]o abre", re.I)
_nao_abre = {}          # numero -> [time.time() de cada "nao abre" que saiu]
NAO_ABRE_TEXTO_EQUIPA = "Já passei as suas mensagens à equipa, que as vê no telemóvel e responde aqui assim que possível."


def _sem_repetir_nao_abre(numero, textos):
    if not any(_RE_NAO_ABRE.search(t or "") for t in textos):
        return textos
    agora = time.time()
    hist = [t for t in _nao_abre.get(numero, []) if agora - t < 24 * 3600]
    hist.append(agora)
    _nao_abre[numero] = hist
    if len(hist) <= 2:
        return textos
    registar({"evento": "nao-abre-repetido", "numero": numero, "vezes_24h": len(hist), "saida": "equipa" if len(hist) == 3 else "silencio"})
    if len(hist) == 3:
        try:
            tarefas.criar(numero, "danilo: 3 mensagens desta pessoa em 24 h nao abrem aqui (notas de voz/ficheiros): ve no telemovel e responde-lhe", 30, "media-repetida")
        except Exception:  # noqa: BLE001
            pass
        avisar("WhatsApp da loja — o %s mandou pela 3.ª vez em 24 h coisas que o robô não abre (notas de voz ou ficheiros). "
               "Disse-lhe que a equipa vê no telemóvel e responde aqui; não volto a repetir. Vê no WhatsApp." % numero)
        return [NAO_ABRE_TEXTO_EQUIPA]
    return []


def emitir_e_registar(numero, texto, motivo, modelo=None, audio=None):
    """Poe na fila E escreve a linha em whatsapp_messages com msg_id = id da fila: e por esse id que o
    /enviado marca a entrega (a v2 procurava pelo texto -- virgulas e parenteses partem o filtro).
    audio (17/12): {"b64","mime","caminho"} -> sai como nota de voz (o texto e a legenda/reserva)."""
    numero = com_indicativo(numero)
    if not numero_real(numero):
        registar({"evento": "numero-de-prova-ignorado", "numero": numero, "motivo": motivo})
        return None
    texto = _sem_repetir(numero, texto, motivo)
    mid = emitir(numero, texto, motivo, audio=audio)
    if mid:
        try:
            from cerebro import media_storage
            supa.insert("whatsapp_messages", {"msg_id": mid, "numero": numero, "direcao": "saida", "porta": PORTA,
                                              "tipo": "audio" if audio else "texto",
                                              "media_url": (media_storage.subir((audio or {}).get("caminho"), "audio/ogg") or (audio or {}).get("caminho")) if audio else None,
                                              "texto": texto, "decisao": motivo, "modelo": modelo or motivo.split(":")[0], "enviada": False}, devolve=False)
        except Exception as e:  # noqa: BLE001
            registar({"evento": "registo-saida-erro", "numero": numero, "erro": str(e)[:160]})
    return mid


_reenviados = {}          # (numero, texto normalizado) -> quando; uma segunda volta na fila, nunca mais
_ultima_entrada = {}      # numero -> time.time() da ultima mensagem recebida (08/12: reenvio velho nao sai se a pessoa ja escreveu outra vez)


def _entrega_falhou(numero, texto, erro, msg_id=None):
    """A extensao nao viu a bolha depois de 3 tentativas. Antes de desistir, volta UMA vez a fila 30 s
    depois (a 04/09 falhou porque a conversa nao abriu no momento certo, e 20 s depois abriu bem).
    Se voltar a falhar: o Danilo sabe, e se a VPS estiver emparelhada a mensagem sai por la."""
    chave = (numero, _norm(texto))
    agora = time.time()
    # 08/12 (ordem do Danilo 13:00): falhas de PROVAS (motivo com "prova") nao vao ao Telegram nem a VPS.
    prova = "prova" in _motivos.get(str(msg_id or ""), "")
    for k, q in list(_reenviados.items()):
        if agora - q > 600:
            _reenviados.pop(k, None)
    if chave not in _reenviados and not envio_desligado():
        _reenviados[chave] = agora
        registar({"evento": "entrega-falhou-1a-vez", "numero": numero, "texto": texto[:120], "erro": erro, "acao": "volta a fila em 30 s"})
        motivo = ("prova:" if prova else "") + "reenvio:" + str(erro or "sem bolha")[:40]
        def _reenviar(desde=agora):
            # 08/12 (Claude.ai 17:2x): se a pessoa escreveu outra vez depois da falha, a conversa seguiu: o que vale e a
            # resposta a ultima mensagem, nao a repeticao de uma resposta antiga.
            if _ultima_entrada.get(numero, 0) > desde:
                registar({"evento": "reenvio-cancelado", "numero": numero, "motivo": "a pessoa escreveu outra vez", "texto": texto[:120]})
                return
            if _confirmadas.get(chave, 0) > desde:
                registar({"evento": "reenvio-cancelado", "numero": numero, "motivo": "a bolha ja foi lida na conversa", "texto": texto[:120]})
                return
            emitir_e_registar(numero, texto, motivo)
        threading.Timer(30, _reenviar).start()
        return
    registar({"evento": "entrega-falhou", "numero": numero, "texto": texto[:200], "erro": erro, "msg_id": msg_id, "prova": prova})
    if prova:
        return
    if para_o_dono(numero):
        # 14/12 (H): para o Danilo, o texto inteiro vai pelo Telegram (e o lembrete fica dado como enviado)
        ao_dono_por_telegram(texto, _motivos.get(str(msg_id or ""), ""), msg_id)
        return
    vps = bool(supa.definicao("vps_emparelhada", False))
    if vps and PORTA != "vps-baileys":
        try:
            supa.insert("whatsapp_saida", {"numero": numero, "texto": texto, "porta_destino": "vps-baileys", "motivo": "entrega-falhou-" + PORTA,
                                           "origem": msg_id, "estado": "pendente"}, devolve=False)
            registar({"evento": "entrega-passou-a-vps", "numero": numero})
        except Exception as e:  # noqa: BLE001
            registar({"evento": "entrega-vps-erro", "numero": numero, "erro": str(e)[:160]})
    threading.Thread(target=avisar, args=("WhatsApp da loja — NÃO consegui entregar a %s a mensagem \"%s\" (%s)%s. Responde-lhe tu por aqui." % (
        numero, texto[:160], erro or "sem bolha", " — passei-a à VPS" if vps else ""),), daemon=True).start()


# --- comandos remotos para a extensao (auditoria sem 2a sessao do WhatsApp Web) ---
_comandos, _resultados, _cmd_lock = [], {}, threading.Lock()


def pedir_comando(tipo, **kw):
    c = dict(kw, id=str(uuid.uuid4()), tipo=tipo, criado=time.time())
    with _cmd_lock:
        _comandos.append(c)
    return c["id"]


def _e_texto_proprio(numero, texto):
    """Uma 'saida do Danilo' que e afinal texto do proprio bot (a extensao nem sempre reconhece o que ela
    propria enviou -- 02/09 11:07: a frase da Vigia pausou o bot 2 h no numero de teste). Memoria do
    processo primeiro; depois o banco, que sobrevive a reinicios."""
    n = _norm(texto)
    if not n:
        return False
    igual = lambda t: t == n or (len(n) > 50 and len(t) > 50 and (t.startswith(n[:50]) or n.startswith(t[:50])))
    if any(num == numero and igual(t) for num, t in _emitidos):
        return True
    try:
        rows = supa.select("whatsapp_messages", select="texto", numero="eq." + numero, direcao="eq.saida",
                           created_at="gte." + (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=48)).isoformat(),
                           order="created_at.desc", limit="40")
        return any(igual(_norm(r.get("texto"))) for r in rows)
    except Exception:
        return False


def avisar(texto):
    ok, det = telegram.enviar(texto, registar)
    return ok


# --- dedup e trancas --------------------------------------------------------
_vistos = set()
_vistos_lock = threading.Lock()


_ultimo_ponto = 0.0
_vps_visto = (0.0, False)
_pc_visto = (0.0, False)
VPS_MUDA_S = 300          # 5 minutos sem sinal da VPS
PC_MUDO_S = 300           # 18/12: 5 minutos sem sinal do PC = a VPS passa a iniciar conversa
ATRASO_VPS_S = 90         # 18/12: a VPS so pega numa mensagem de entrada 90 s depois, se o PC nao a tiver trancado


def bater_ponto():
    """A VPS carimba a hora no banco, no maximo de 30 em 30 s. E o unico sinal que o PC tem
    de que a porta principal esta viva -- ver `vps_a_servir`."""
    global _ultimo_ponto
    agora = time.time()
    if agora - _ultimo_ponto < 30:
        return
    _ultimo_ponto = agora
    try:
        supa.definir("vps_visto_em" if PORTA == "vps-baileys" else "pc_visto_em", datetime.datetime.now(datetime.timezone.utc).isoformat())
    except Exception:  # noqa: BLE001
        pass


def sou_a_porta_principal():
    """Quem pode INICIAR conversa. A VPS manda; o PC so fala sozinho quando a VPS esta calada ha
    mais de 5 minutos. Sem isto, as duas portas mandam o mesmo lembrete ao mesmo cliente."""
    # 18/12: PC primeiro, VPS de reserva (ordem do Danilo). A VPS so inicia conversa se o PC estiver calado ha 5 min.
    if PORTA == "pc-extensao":
        return True
    return not pc_a_servir()


def numero_real(numero):
    """Numeros de PROVA (351 900 000 xxx e afins) nunca existiram no WhatsApp: a extensao tenta,
    falha com 'nao consegui abrir a conversa', volta a tentar, e enche o banco de falhas que nao
    sao falhas nenhumas. Movel portugues e 351 9[1236]xxxxxxx."""
    n = re.sub(r"\D", "", str(numero or ""))
    if n.startswith("351"):
        return bool(re.match(r"^351 ?9[1236]\d{7}$", n))
    return len(n) >= 9


def vps_a_servir():
    """True se a VPS deu sinal ha menos de 5 minutos. Le do banco no maximo de 20 em 20 s."""
    global _vps_visto
    agora = time.time()
    if agora - _vps_visto[0] < 20:
        return _vps_visto[1]
    viva = _sinal_recente("vps_visto_em", VPS_MUDA_S)
    _vps_visto = (agora, viva)
    return viva


def pc_a_servir():
    """18/12: True se o PC (extensao a ir buscar a fila) deu sinal ha menos de 5 minutos."""
    global _pc_visto
    agora = time.time()
    if agora - _pc_visto[0] < 20:
        return _pc_visto[1]
    viva = _sinal_recente("pc_visto_em", PC_MUDO_S)
    _pc_visto = (agora, viva)
    return viva


def _sinal_recente(chave, limite_s):
    try:
        v = supa.definicao(chave)
        if v:
            t = datetime.datetime.fromisoformat(str(v).replace("Z", "+00:00"))
            return (datetime.datetime.now(datetime.timezone.utc) - t).total_seconds() < limite_s
    except Exception:  # noqa: BLE001
        pass
    return False


def tranca(msg_id):
    """True se esta porta ficou com a mensagem; False se ja foi vista (aqui ou pela outra porta)."""
    # 18/12: o PC e a porta principal e tranca logo; a VPS so chega aqui 90 s depois (ver `receber`). A tranca por
    # msg_id garante que so uma das duas responde.
    if not msg_id:
        return True
    with _vistos_lock:
        if msg_id in _vistos:
            return False
        _vistos.add(msg_id)
        if len(_vistos) > 5000:
            _vistos.clear()
    try:
        supa.insert("whatsapp_locks", {"msg_id": msg_id, "porta": PORTA}, devolve=False)
        return True
    except supa.SupaErro as e:
        if "23505" in str(e) or "409" in str(e) or "duplicate" in str(e).lower():
            registar({"evento": "tranca-outra-porta", "msg_id": msg_id})
            return False
        return True            # Supabase em baixo: nao se trava o atendimento
    except Exception:
        return True


# --- buffer de entrada (agrupa mensagens seguidas) --------------------------
_buffer = {}
_buffer_lock = threading.Lock()


def _guardar_media(b64, mime, pasta, prefixo):
    if not b64:
        return None
    os.makedirs(pasta, exist_ok=True)
    ext = {"audio/ogg": ".ogg", "audio/mpeg": ".mp3", "audio/mp4": ".m4a", "audio/webm": ".webm", "audio/wav": ".wav",
           "image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp"}.get((mime or "").split(";")[0], ".bin")
    # adendo 2 (08/12): nome unico -- duas notas de voz no mesmo segundo escreviam no MESMO ficheiro e a segunda
    # transcricao saia igual a primeira.
    caminho = os.path.join(pasta, "%s-%s-%s%s" % (prefixo, datetime.datetime.now().strftime("%Y%m%d-%H%M%S"),
                                                   uuid.uuid4().hex[:8], ext))
    try:
        open(caminho, "wb").write(base64.b64decode(b64))
        return caminho
    except Exception:
        return None


def receber(ev):
    numero = fichas.so_digitos(ev.get("numero"))
    msg_id = ev.get("msg_id")
    if ev.get("grupo") or "@g.us" in str(msg_id or ""):
        registar({"evento": "ignorar-grupo", "msg_id": msg_id})
        return {"ok": True, "acao": "ignorar-grupo"}
    if PORTA == "vps-baileys" and (ev.get("dir") or "entrada") != "saida-danilo" and not ev.get("_depois_da_espera")             and not str(msg_id or "").startswith("prova") and not ev.get("sem_espera"):
        # 18/12: PC primeiro. A VPS espera 90 s; se o PC tiver pegado na mensagem (tranca no banco) ja-vista, senao responde ela.
        registar({"evento": "vps-espera-pc", "numero": numero, "msg_id": msg_id, "segundos": ATRASO_VPS_S})
        t = threading.Timer(ATRASO_VPS_S, receber, args=(dict(ev, _depois_da_espera=True),))
        t.daemon = True
        t.start()
        return {"ok": True, "acao": "espera-pc", "segundos": ATRASO_VPS_S}
    if not tranca(msg_id):
        return {"ok": True, "acao": "ja-vista"}
    if (ev.get("dir") or "entrada") == "saida-danilo":
        if _e_texto_proprio(numero, ev.get("texto") or ""):
            registar({"evento": "saida-propria-ignorada", "numero": numero, "texto": (ev.get("texto") or "")[:120]})
            confirmar_pela_conversa(numero, ev.get("texto") or "", msg_id)
            return {"ok": True, "acao": "saida-propria"}
        return _danilo_respondeu(numero, ev.get("texto") or "")
    tipo = ev.get("tipo") or "texto"
    nome = nome_do_evento(ev)
    if ev.get("nome_guardado") and not nome:
        registar({"evento": "nome-recusado", "numero": numero, "nome": str(ev.get("nome_guardado"))[:80],
                  "confirmado": bool(ev.get("nome_confirmado"))})
    pedaco = {"msg_id": msg_id, "tipo": tipo, "texto": ev.get("texto") or "", "ts": ev.get("ts")}
    if tipo == "audio":
        # adendo 2 (08/12): interruptor "Responder audios" do painel (whatsapp_settings.wa_responder_audios)
        if supa.definicao("wa_responder_audios", True) is False:
            pedaco["desligado"] = True
        else:
            pedaco["audio"] = _guardar_media(ev.get("audio_b64"), ev.get("mime") or "audio/ogg", AUDIOS, numero)
    if tipo == "imagem":
        pedaco["imagem"] = _guardar_media(ev.get("imagem_b64"), ev.get("mime") or "image/jpeg", IMAGENS, numero)
    _ultima_entrada[numero] = time.time()
    registar({"evento": "entrada", "numero": numero, "msg_id": msg_id, "tipo": tipo, "texto": (ev.get("texto") or "")[:300],
              "nome_guardado": nome, "contexto": len(ev.get("contexto") or [])})
    if tipo != "chamada_perdida" and numero and numero != agente.OWN:
        espera_entrada(numero, pedaco)                          # 20/12 (A4): o relogio dos 2 minutos comeca aqui
    if envio_desligado():
        with _espera_lock:
            _espera.pop(numero, None)
        # regra de arranque: nao se calcula nada para mensagens reais; fica registado
        try:
            supa.insert("whatsapp_messages", {"msg_id": msg_id, "numero": numero, "direcao": "entrada", "porta": PORTA, "tipo": tipo,
                                              "texto": (ev.get("texto") or "")[:2000], "decisao": "silencio-missao"}, devolve=False)
        except Exception:
            pass
        return {"ok": True, "acao": "silencio-missao"}
    with _buffer_lock:
        b = _buffer.get(numero)
        if not b:
            b = {"pedacos": [], "nome_guardado": nome, "timer": None, "contexto": None}
            _buffer[numero] = b
        b["pedacos"].append(pedaco)
        if nome:
            b["nome_guardado"] = nome
        # 14/12 (F): as ultimas mensagens visiveis da conversa (as duas direcoes, tambem as que o Danilo ou outra
        # sessao mandaram a mao). Fica a mais recente.
        if isinstance(ev.get("contexto"), list) and ev["contexto"]:
            b["contexto"] = ev["contexto"][-20:]
        if b["timer"]:
            b["timer"].cancel()
        janela = JANELA_AUDIO_S if any(p.get("tipo") == "audio" for p in b["pedacos"]) else JANELA_S
        b["timer"] = threading.Timer(janela, _processar, args=(numero,))
        b["timer"].daemon = True
        b["timer"].start()
    return {"ok": True, "acao": "em-buffer", "janela_s": janela}


def _evento_de(numero, b):
    pedacos = b["pedacos"]
    if len(pedacos) > 3:
        # 02/09 10:13: a extensao entregou 5 mensagens de uma vez (4 delas historico mal lido) e o agente
        # respondeu ao muro de texto. Uma pessoa a escrever de verdade manda 1-3 bolhas em 9 s.
        registar({"evento": "buffer-cortado", "numero": numero, "recebidos": len(pedacos), "ficam": 3,
                  "descartados": [(p.get("texto") or "")[:60] for p in pedacos[:-3]]})
        pedacos = pedacos[-3:]
    # 08/12 (chamada-4): o aviso de chamada perdida vai como sinal proprio, nunca como "mensagem que nao consegui ler"
    chamadas = [p for p in pedacos if p["tipo"] == "chamada_perdida"]
    pedacos = [p for p in pedacos if p["tipo"] != "chamada_perdida"] or []
    return {"numero": numero, "porta": PORTA, "nome_guardado": b.get("nome_guardado"), "contexto": b.get("contexto"),
            "chamada_perdida": bool(chamadas), "msg_id_chamada": chamadas[-1]["msg_id"] if chamadas else None,
            "msg_ids": [p["msg_id"] for p in pedacos] or [p["msg_id"] for p in chamadas],
            # adendo 2 (08/12): nada e saltado em silencio. Nota de voz sem som captado e mensagem que a extensao nao
            # reconheceu chegam ao cerebro com uma marca (ele pede para repetir ou escrever).
            "textos": [p["texto"] for p in pedacos if p["tipo"] == "texto"]
                      + [MARCA_AUDIO_DESLIGADO if p.get("desligado") else MARCA_AUDIO_SEM_SOM
                         for p in pedacos if p["tipo"] == "audio" and not p.get("audio")]
                      + [MARCA_DESCONHECIDA for p in pedacos if p["tipo"] == "desconhecido"]
                      + [MARCA_VIDEO for p in pedacos if p["tipo"] == "video"]
                      + [MARCA_DOCUMENTO for p in pedacos if p["tipo"] == "documento"],
            "audios": [p["audio"] for p in pedacos if p.get("audio")],
            "imagens": [p["imagem"] for p in pedacos if p.get("imagem")],
            "ts": (pedacos or chamadas)[-1].get("ts")}


def _processar(numero):
    with _buffer_lock:
        b = _buffer.pop(numero, None)
    if not b:
        return
    return _decidir_e_enviar(numero, _evento_de(numero, b))


def _decidir_e_enviar(numero, evento):
    """O cerebro decide, a resposta vai para a fila e fica tudo registado. Separado de `_processar` a 20/12 para o vigia
    poder voltar a passar uma mensagem que ficou a espera (evento["repetida"])."""
    evento["vigiado"] = True                                    # o aviso da conversa assumida sai do vigia dos 2 minutos
    try:
        dec = agente.atender(evento, registar, emitir=emitir)
    except Exception as e:  # noqa: BLE001
        registar({"evento": "agente-erro", "numero": numero, "erro": "%s: %s" % (type(e).__name__, str(e)[:300])})
        t = tarefas.criar(numero, "danilo: erro do agente: " + str(e)[:80], 30, "danilo-erro")
        avisar("WhatsApp da loja — ERRO no cerebro com %s: %s — responde-lhe por aqui." % (numero, str(e)[:200]))
        # nunca "dou-lhe resposta em 3 minutos" (Danilo, 02/09): quem responde a seguir e o Danilo, e diz-se isso
        dec = {"acao": "responder", "textos": [agente.SEM_RESPOSTA_TEXTO], "motivo": "erro", "tarefas": [t["id"]]}
    registar({"evento": "decisao", "numero": numero, "acao": dec.get("acao"), "textos": dec.get("textos"), "modelo": dec.get("modelo"),
              "ferramentas": dec.get("ferramentas"), "tarefas": dec.get("tarefas"), "segundos": dec.get("segundos"), "erro": dec.get("erro")})
    # mensagens de prova (msg_id "prova-...") saem com motivo "prova:..." (falhas nao vao ao Telegram)
    prova = any(str(m or "").startswith("prova") for m in (evento.get("msg_ids") or []))
    motivo = ("prova:" if prova else "") + str(dec.get("acao"))
    # 15/12: uma resposta com o nome do dono era travada no emitir e a linha ficava "por enviar" para sempre, sem motivo
    if dec.get("textos") and not para_o_dono(numero):
        msg_dele, limpos = " ".join(evento.get("textos") or []), []
        for t in dec["textos"]:
            novo, porque = verdades.sem_nome_do_dono(msg_dele, t)
            if porque:
                registar({"evento": "anonimato-corrigiu-resposta", "numero": numero, "motivo": porque, "antes": t[:300], "depois": novo[:300]})
            limpos.append(novo)
        dec["textos"] = limpos
    if prova:
        dec["caminho"] = (dec.get("caminho") or "") + ":prova"   # fica na decisao da linha em whatsapp_messages
    responde = dec.get("acao") in ("responder", "escalar")
    if responde and dec.get("textos") and not para_o_dono(numero):
        dec["textos"] = _sem_repetir_nao_abre(numero, dec["textos"])        # 17/12 (4d)
    if responde and dec.get("textos") and numero_real(numero):
        dec["textos"] = [t for t in (_sem_repetir(numero, t, motivo) for t in dec["textos"]) if t]
    # 17/12 (equipa-reforco 4b): a pessoa mandou nota de voz -> a resposta sai em nota de voz (a Edge ja escreveu para
    # ser ouvida). Voz feita na VPS (voz_wa). Se falhar, sai o texto. Interruptor: whatsapp_settings.wa_responder_em_audio.
    audios_saida = [None] * len(dec.get("textos") or [])
    if responde and dec.get("voz") and dec.get("textos") and supa.definicao("wa_responder_em_audio", True) is not False:
        from cerebro import voz_wa
        for i, t in enumerate(dec["textos"]):
            dados, info = voz_wa.sintetizar(t)
            if dados:
                b64 = base64.b64encode(dados).decode()
                caminho = _guardar_media(b64, "audio/ogg", os.path.join(AUDIOS, "saida"), numero)
                audios_saida[i] = {"b64": b64, "mime": "audio/ogg", "caminho": caminho}
                registar({"evento": "voz-saida", "numero": numero, "nivel": info.get("nivel"), "bytes": len(dados),
                          "s": info.get("s"), "demorou_s": info.get("demorou_pc_s"), "ficheiro": caminho})
            else:
                registar({"evento": "voz-saida-falhou", "numero": numero, "erro": str(info)[:300], "sai": "texto"})
    ids = [emitir(numero, t, motivo, audio=audios_saida[i]) for i, t in enumerate(dec.get("textos") or [])] if responde else []
    espera_decidida(numero, dec, ids, evento)
    agente.registar_mensagens(evento, dec, enviada=False, porta=PORTA, ids_saida=ids,
                              audios_saida=[a.get("caminho") if a else None for a in audios_saida])
    return dec


def _danilo_respondeu(numero, texto):
    """O Danilo respondeu a mao: guarda o tom como exemplo e cala o bot 2 h neste contacto."""
    f = fichas.carregar(numero)
    f.pop("_nova", None)
    # 17/12/2026 (equipa-reforco, incidente 07:56 com o 351962727757): 2 h nao chegavam -- o cliente respondeu ao Danilo
    # as 23:06, a pausa acabou as 00:03 e o robo contradisse-o de manha. Passa a 24 h, e enquanto pausado a mensagem
    # da pessoa vai ao Danilo pelo Telegram (agente.atender).
    ate = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=24)).isoformat(timespec="seconds")
    f["bot_pausado"], f["bot_pausado_ate"], f["bot_pausado_por"] = True, ate, "danilo respondeu à mão"
    f["extra"] = dict(f.get("extra") or {}, mao={"texto": (texto or "")[:300], "em": time.time()})
    espera_respondida(numero, a_mao=True)
    fichas.guardar(f)
    if texto and len(texto) > 12:
        manual.registar_correcao("exemplo de tom do Danilo (para " + numero[-3:] + "): \"" + texto[:200] + "\"", "danilo-a-mao")
    tarefas.cumprir_todas(numero, "o Danilo respondeu à mão")
    registar({"evento": "danilo-respondeu", "numero": numero, "texto": texto[:200], "bot_pausado_ate": ate})
    # SOMBRA DO DANILO (02/09 noite): o cerebro compara o que ele disse com o que ele proprio teria dito e
    # guarda a diferenca como licao; a revisao diaria propoe 1 regra de tom. Em thread: nunca atrasa nada.
    threading.Thread(target=agente.sombra_do_danilo, args=(numero, texto, registar), daemon=True).start()
    return {"ok": True, "acao": "bot-pausado-2h"}


# --- VIGIA DOS 2 MINUTOS (20/12/2026, whatsapp-definitivo, A1 + A4) ------------------------------------------------
# Tres maneiras de perder uma resposta sem ninguem dar por isso, todas vistas no registo:
#   1. o /pendentes tirava a mensagem da fila e a extensao ja tinha desistido do pedido aos 6 s (16/12 20:21);
#   2. alguem respondia a mao e o robo calava-se 24 h, mesmo que a pessoa ficasse a espera (19/12, 6 mensagens);
#   3. a extensao nao conseguia ler o numero de um contacto guardado e saltava a conversa (20/12, um estafeta).
ALARME_S = 120            # ordem do Danilo: 2 minutos sem resposta enviada -> Telegram
ASSUMIR_S = 300           # conversa respondida a mao e ninguem volta -> o robo nao deixa a pessoa a falar sozinha
PRESO_S = 420             # o cerebro nao acabou (a soma dos prazos dele e < 5 min): tenta-se outra vez, uma vez
EM_VOO_S = 150            # entregue a extensao e sem /enviado: volta a fila (ela confirma no ecra antes de repetir)
CLIENTE_DESISTIU_S = 5.0  # a extensao larga o pedido aos 6 s; se demoramos isto, ja ninguem esta a ouvir
TXT_EQUIPA = "Obrigado pela mensagem. Já a passei à equipa, que lhe responde por aqui assim que possível."
RE_ABERTURA = re.compile(r"(em que|como) (te |o |a |lhe )?(posso|podemos|possa) ajudar|^\W*(ol[aá]|oi|bom dia|boa tarde|boa noite)\W*$|diga\W*$", re.I)
_em_voo = {}              # id -> {"item", "t"}: entregue a extensao, a espera do /enviado
_espera = {}              # numero -> {"desde", "estado", "texto", "b", "avisou", "tentou", "prova"}
_espera_lock = threading.Lock()
_confirmadas = {}         # (numero, texto normalizado) -> quando a bolha foi lida na conversa
_avisos_vigia = {}        # chave -> quando se avisou pelo Telegram
ACAO_SEM_ESPERA = ("ignorar", "ignorar-grupo", "silencio", "silencio-entregue", "silencio-missao")


def _aviso_vigia(chave, texto, cada_s=600, prova=False):
    agora = time.time()
    registar({"evento": "vigia-alarme", "chave": chave, "texto": texto[:400], "prova": bool(prova)})
    if prova or agora - _avisos_vigia.get(chave, 0) < cada_s:
        return False
    _avisos_vigia[chave] = agora
    threading.Thread(target=avisar, args=(texto,), daemon=True).start()
    return True


def espera_entrada(numero, pedaco):
    """Chegou mensagem de uma pessoa: o relogio comeca aqui e so para quando a resposta aparecer no ecra."""
    with _espera_lock:
        e = _espera.setdefault(numero, {"desde": time.time(), "avisou": False, "tentou": False})
        e["estado"] = "a-processar"
        e["prova"] = str(pedaco.get("msg_id") or "").startswith("prova")
        e["texto"] = ((pedaco.get("texto") or "") or "[%s]" % pedaco.get("tipo"))[:300]


def espera_decidida(numero, dec, ids, b):
    """O cerebro decidiu. `ids`: o que foi para a fila (None = travado a saida)."""
    acao = dec.get("acao") or ""
    with _espera_lock:
        e = _espera.get(numero)
        if not e:
            return
        if acao == "silencio-pausado":
            if all(agente.RE_ACK.match(t or "") for t in (b.get("textos") or ["x"])) and not b.get("audios") and not b.get("imagens"):
                _espera.pop(numero, None)            # "ok obrigado" numa conversa da equipa: nao ha nada por responder
            else:
                e.update(estado="pausado", b=b)
        elif acao in ACAO_SEM_ESPERA:
            _espera.pop(numero, None)
        elif acao == "aguardar":
            e.update(estado="agente")
        elif any(ids):
            e.update(estado="na-fila")
        elif any((b.get("msg_ids") or [])) and (not numero_real(numero) or envio_desligado()):
            _espera.pop(numero, None)                # numero de prova ou envio desligado: nao ha ecra onde confirmar
        else:
            e.update(estado="nao-saiu")


def espera_respondida(numero, a_mao=False):
    with _espera_lock:
        e = _espera.get(numero)
        if not e:
            return
        if e["estado"] == "a-processar" and not a_mao:
            e.update(desde=time.time(), avisou=False)          # saiu a resposta anterior; a pessoa ja escreveu outra vez
        else:
            _espera.pop(numero, None)


def confirmar_pela_conversa(numero, texto, msg_id=None):
    """20/12 19:48: a extensao disse "sem bolha em 5 s", a mensagem tinha saido, a pessoa ate respondeu, e na base ficou
    "falhou". A bolha lida mais tarde na conversa e a prova: marca-se como enviada e cancela-se o reenvio."""
    n, achou = _norm(texto), False
    try:
        desde = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=2)).isoformat()
        rows = supa.select("whatsapp_messages", select="msg_id,texto", numero="eq." + numero, direcao="eq.saida", enviada="is.false",
                           created_at="gte." + desde, order="created_at.desc", limit="10")
        for r in rows:
            t = _norm(r.get("texto"))
            if r.get("msg_id") and t and (t == n or (len(t) > 50 and len(n) > 50 and t[:50] == n[:50])):
                supa.update("whatsapp_messages", {"enviada": True, "enviada_em": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                                                  "entrega_estado": "visto", "entrega_erro": None, "msg_id_saida": msg_id}, msg_id="eq." + str(r["msg_id"]))
                _em_voo.pop(str(r["msg_id"]), None)
                _confirmadas[(numero, t)] = time.time()
                with _saida_lock:
                    _saida[:] = [x for x in _saida if not (x.get("numero") == numero and _norm(x.get("texto")) == t)]
                espera_respondida(numero)
                registar({"evento": "confirmada-pela-conversa", "id": r["msg_id"], "numero": numero})
                achou = True
    except Exception as e:  # noqa: BLE001
        registar({"evento": "confirmar-erro", "erro": str(e)[:160]})
    return achou


def conferir_em_voo(agora):
    """Mensagens que a extensao levou e nunca confirmou: voltam a fila como reenvio (ela procura o texto no ecra e so
    envia se la nao estiver). A segunda vez sem confirmacao conta como falha: Telegram."""
    for mid, v in list(_em_voo.items()):
        if agora - v["t"] < EM_VOO_S or _em_voo.pop(mid, None) is None:
            continue
        item = v["item"]
        if item.get("voltas"):
            registar({"evento": "em-voo-perdida", "id": mid, "numero": item["numero"]})
            try:
                supa.update("whatsapp_messages", {"entrega_estado": "falhou", "entrega_erro": "a extensao levou e nao confirmou (2 vezes)"}, msg_id="eq." + mid)
            except Exception:  # noqa: BLE001
                pass
            _reenviados[(item["numero"], _norm(item["texto"]))] = agora
            _entrega_falhou(item["numero"], item["texto"], "a extensão levou a mensagem duas vezes e não confirmou", mid)
            continue
        if _ultima_entrada.get(item["numero"], 0) > v["t"]:
            registar({"evento": "em-voo-ultrapassada", "id": mid, "numero": item["numero"]})     # ha mensagem nova: vale a resposta a essa
            continue
        _devolver_a_fila(item, "sem-confirmacao")


def _devolver_a_fila(item, porque):
    m = str(item.get("motivo") or "")
    if "reenvio" not in m:
        item["motivo"] = ("prova:" if "prova" in m else "") + "reenvio:" + porque
    item["voltas"] = int(item.get("voltas") or 0) + 1
    with _saida_lock:
        if not any(x.get("id") == item.get("id") for x in _saida):
            _saida.insert(0, item)
    registar({"evento": "volta-a-fila", "id": item.get("id"), "numero": item.get("numero"), "porque": porque})


def vigia_sem_resposta(agora):
    with _espera_lock:
        lista = [(n, dict(e)) for n, e in _espera.items()]
    for numero, e in lista:
        idade, estado = agora - e["desde"], e["estado"]
        limite = 600 if estado == "agente" else ALARME_S
        if idade < limite:
            continue
        minutos = max(2, round(idade / 60))
        if estado == "pausado":
            f = fichas.carregar(numero)
            so_dele = bool(f.get("assumido_por_danilo"))
            if not e["avisou"]:
                _aviso_vigia("espera:" + numero, "WhatsApp da Bora — %s está à espera de resposta há %d minutos numa conversa respondida à mão: \"%s\". %s" % (
                    numero, minutos, e.get("texto") or "", "Assumiste esta conversa, por isso o robô não responde." if so_dele
                    else "Se ninguém responder nos próximos minutos, respondo eu."), prova=e.get("prova"))
                _marcar(numero, avisou=True)
            if so_dele:
                if idade > 3600:
                    espera_respondida(numero, a_mao=True)
            elif idade > ASSUMIR_S:
                _assumir_conversa(numero, e, f)
            continue
        if not e["avisou"]:
            _aviso_vigia("espera:" + numero, "WhatsApp da Bora — %s está há %d minutos sem resposta (%s): \"%s\". Estou a tentar outra vez." % (
                numero, minutos, {"na-fila": "a resposta está escrita mas ainda não apareceu no ecrã", "agente": "o agente ainda não respondeu",
                                  "nao-saiu": "a resposta foi travada à saída"}.get(estado, "o cérebro ainda não decidiu"), e.get("texto") or ""), prova=e.get("prova"))
            _marcar(numero, avisou=True)
        if estado == "nao-saiu" and not e["tentou"]:
            _marcar(numero, tentou=True, estado="na-fila")
            emitir_e_registar(numero, TXT_EQUIPA, ("prova:" if e.get("prova") else "") + "vigia:resposta-travada")
        elif estado == "a-processar" and idade > PRESO_S and not e["tentou"]:
            _marcar(numero, tentou=True, estado="na-fila")
            emitir_e_registar(numero, TXT_EQUIPA, ("prova:" if e.get("prova") else "") + "vigia:cerebro-preso")
        elif idade > 1800:
            espera_respondida(numero, a_mao=True)              # ja avisado e tentado: nao fica eterno na memoria


def _marcar(numero, **k):
    with _espera_lock:
        if numero in _espera:
            _espera[numero].update(k)


def _assumir_conversa(numero, e, f):
    """Ninguem da equipa voltou. Se o que se escreveu a mao foi so um "em que posso ajudar?", o robo retoma a conversa
    inteira. Se foi um assunto tratado por uma pessoa, NAO o discute (17/12: contradisse a equipa sobre uma boleia):
    diz que a mensagem ficou entregue, uma vez, e continua calado."""
    extra = dict(f.get("extra") or {})
    mao = str((extra.get("mao") or {}).get("texto") or "")
    if e.get("b") and RE_ABERTURA.search(mao) and len(mao) < 90:
        f.update(bot_pausado=False, bot_pausado_ate=None, bot_pausado_por=None)
        f.pop("_nova", None)
        fichas.guardar(f)
        registar({"evento": "vigia-retoma", "numero": numero, "mao": mao[:120]})
        _marcar(numero, estado="a-processar", tentou=True)
        threading.Thread(target=_decidir_e_enviar, args=(numero, dict(e["b"], repetida=True)), daemon=True).start()
        return
    if time.time() - float(extra.get("vigia_neutro_em") or 0) < 6 * 3600:
        espera_respondida(numero, a_mao=True)                  # ja lhe dissemos hoje; o Danilo ja foi avisado outra vez
        return
    extra["vigia_neutro_em"] = time.time()
    f["extra"] = extra
    f.pop("_nova", None)
    fichas.guardar(f)
    _marcar(numero, estado="na-fila")
    emitir_e_registar(numero, TXT_EQUIPA, ("prova:" if e.get("prova") else "") + "vigia:conversa-da-equipa")


RE_SALTO = re.compile(r"sem (?:numero \(.*?\)|contexto), salto(?: 30 min)?\s+(.+)$")


def conversa_saltada(linha):
    """A extensao saltou uma conversa por ler porque nao conseguiu ler o numero. Grupos nao interessam; uma pessoa, sim."""
    m = RE_SALTO.search(linha or "")
    nome = (m.group(1).strip() if m else "")
    if not nome or RE_NOME_DE_GRUPO.search(nome) or re.match(r"(muse|meta|whatsapp)\b", nome, re.I) or nome.count(",") >= 2:
        return False
    _aviso_vigia("saltada:" + nome, "WhatsApp da Bora — há uma mensagem por ler de \"%s\" que o robô não consegue abrir (não lê o número "
                                    "desse contacto). Abre essa conversa no telemóvel e responde." % nome[:60], cada_s=6 * 3600)
    return True


def recuperar_ao_arrancar():
    """Reinicio do servidor: a fila vivia so na memoria. Volta a fila o que ficou escrito e por enviar na ultima meia hora,
    se for a ultima mensagem da conversa; e a entrada que ficou sem decisao passa outra vez pelo cerebro."""
    limite = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=30)).isoformat()
    n = 0
    try:
        rows = supa.select("whatsapp_messages", select="msg_id,numero,texto,tipo,decisao,direcao,enviada,entrega_estado,porta", created_at="gte." + limite,
                           order="created_at.desc", limit="200")
        vistos = set()
        for r in rows:
            if r["numero"] in vistos:
                continue
            vistos.add(r["numero"])
            if r.get("direcao") == "saida" and not r.get("enviada") and not r.get("entrega_estado") and r.get("porta") == PORTA \
                    and r.get("msg_id") and r.get("texto") and "prova" not in str(r.get("decisao") or "") and numero_real(r["numero"]):
                item = {"id": r["msg_id"], "numero": r["numero"], "texto": r["texto"], "motivo": "reenvio:arranque", "tipo": "texto",
                        "criada": datetime.datetime.now().isoformat(timespec="seconds")}
                _motivos[item["id"]] = item["motivo"]
                _devolver_a_fila(item, "arranque")
                n += 1
    except Exception as e:  # noqa: BLE001
        registar({"evento": "recuperar-erro", "erro": str(e)[:200]})
    por_decidir = {}
    try:
        with open(LOG, "rb") as fh:
            fh.seek(max(0, os.path.getsize(LOG) - 400000))
            linhas = fh.read().decode("utf-8", "replace").splitlines()[1:]
        corte = (datetime.datetime.now() - datetime.timedelta(minutes=10)).isoformat()
        for ln in linhas:
            if '"numero"' not in ln:
                continue
            try:
                d = json.loads(ln)
            except ValueError:
                continue
            if d.get("ts", "") < corte:
                continue
            if d.get("evento") == "entrada" and not str(d.get("msg_id") or "").startswith("prova"):
                por_decidir.setdefault(d["numero"], []).append(d)
            elif d.get("evento") in ("decisao", "danilo-respondeu", "agente-erro"):
                por_decidir.pop(d.get("numero"), None)
    except OSError:
        pass
    for numero, ents in por_decidir.items():
        for d in ents:
            p = {"msg_id": d.get("msg_id"), "tipo": d.get("tipo") or "texto", "texto": d.get("texto") or "", "ts": None}
            espera_entrada(numero, p)
            with _buffer_lock:
                _buffer.setdefault(numero, {"pedacos": [], "nome_guardado": d.get("nome_guardado"), "timer": None, "contexto": None})["pedacos"].append(p)
        threading.Timer(5, _processar, args=(numero,)).start()
    registar({"evento": "recuperado", "por_enviar": n, "por_decidir": len(por_decidir)})


# --- censo (fichas a partir do historico, sem responder) ---------------------
def censo(d):
    numero = fichas.so_digitos(d.get("numero"))
    if d.get("grupo") or not numero or numero == agente.OWN:
        return {"ok": True, "acao": "ignorado"}
    msgs = d.get("mensagens") or []
    registar({"evento": "censo-inicio", "numero": numero, "mensagens": len(msgs)})
    f = fichas.carregar(numero)
    f.pop("_nova", None)
    nome = nome_do_evento(d)
    if nome and not f.get("nome"):
        f["nome"], f["nome_fonte"] = nome, "contacto_guardado"
    fichas.cruzar_supabase(f)
    entradas = [m for m in msgs if (m.get("dir") == "entrada") and (m.get("texto") or "").strip()]
    for m in entradas[-6:]:
        fichas.anotar_pedido(f, m["texto"][:120])
    if msgs:
        f["primeira_msg_em"] = f.get("primeira_msg_em") or msgs[0].get("ts")
        f["ultima_msg_em"] = msgs[-1].get("ts") or f.get("ultima_msg_em")
    from cerebro import identidade
    ult = " ".join(m.get("texto") or "" for m in entradas[-5:])
    if ult:
        fichas.aprender_estilo(f, ult, identidade.lingua(ult, f.get("lingua")), identidade.registo(ult, f.get("registo")))
        identidade.decidir_tratamento(f, ult)
    sem_resposta = bool(entradas) and (msgs[-1].get("dir") == "entrada") and not agente.RE_ACK.match(msgs[-1].get("texto") or "")
    f["notas"] = ((f.get("notas") or "") + ("\n- censo 02/09: última mensagem deles sem resposta" if sem_resposta else "")).strip() or None
    fichas.guardar(f)
    n = 0
    linhas = [{"msg_id": m.get("id"), "numero": numero, "direcao": "saida" if m.get("dir") == "saida" else "entrada",
               "porta": "censo", "tipo": m.get("tipo") or "texto", "texto": (m.get("texto") or "")[:2000],
               "ts_whatsapp": m.get("ts"), "decisao": "historico"} for m in msgs[-150:] if m.get("id")]
    try:
        supa.upsert_muitos("whatsapp_messages", linhas, "msg_id")     # uma chamada, nao 150
        n = len(linhas)
    except Exception as e:  # noqa: BLE001
        registar({"evento": "censo-mensagens-erro", "numero": numero, "erro": str(e)[:200]})
    registar({"evento": "censo", "numero": numero, "mensagens": len(msgs), "guardadas": n, "sem_resposta": sem_resposta, "papel": f.get("papel")})
    return {"ok": True, "papel": f.get("papel"), "nome": f.get("nome"), "sem_resposta": sem_resposta}


# --- crons ----------------------------------------------------------------------
def _cron():
    ultimo_atrasos = ultimo_seguimentos = ultimo_revisao = ultimo_vaga = 0
    while True:
        try:
            agora = time.time()
            if agora - ultimo_atrasos > 120:
                ultimo_atrasos = agora
                if not envio_desligado():
                    from cerebro import ferramentas_bot as FB
                    media, n = FB._media_entrega_min()
                    for o in (tarefas.pedidos_atrasados(media if n >= 3 else 45) if sou_a_porta_principal() else []):
                        if ja_avisado(o["client_phone"], "cron:atraso-pedido"):
                            registar({"evento": "atraso-ja-avisado", "numero": o["client_phone"], "pedido": o["id"][:8]})
                            continue
                        emitir_e_registar(o["client_phone"],
                               "Olá! O seu pedido está a demorar mais do que o normal — peço desculpa. Estamos a tratar dele e "
                               "aviso-o assim que sair. Se preferir, é só dizer.", "cron:atraso-pedido")
                        avisar("WhatsApp da loja — pedido %s (%s) ha %s min, acima da media (%s). Avisei o cliente." % (
                            o["id"][:8], o.get("vendor_name"), o.get("minutos"), round(media)))
            if agora - ultimo_seguimentos > 600:
                ultimo_seguimentos = agora
                if not envio_desligado() and sou_a_porta_principal():
                    for l in tarefas.seguimentos_24h():
                        emitir_e_registar(l["numero"], "Olá! Continuo por aqui para montar a sua loja no Bora, sem pressa nenhuma. "
                                            "Quando quiser retomar, é só responder por aqui.", "cron:seguimento-24h")
                        tarefas.marcar_lembrete(l["id"])
            h = datetime.datetime.now()
            if h.hour == 6 and h.minute < 5 and agora - ultimo_revisao > 3600 * 20:
                ultimo_revisao = agora
                threading.Thread(target=auto_revisao, daemon=True).start()
            # FILA PARTILHADA (02/09 noite): o que a outra porta nao conseguiu entregar sai por esta
            if not envio_desligado():
                drenar_fila_partilhada()
            # PORTA MUDA (04/09): a extensao pede /pendentes de 2 em 2 s. Se ha mensagens na fila e ninguem
            # as vem buscar ha mais de 90 s, a porta morreu (o separador do WhatsApp Web fechou-se as 05:30 de
            # hoje e ninguem deu por isso). Isto e o mesmo buraco da falha F, visto do outro lado: o cerebro
            # decidiu, a mensagem ficou na fila e o cliente nunca soube.
            porta_muda(agora)
            vigia_extensao(agora)
            vigiar_entregas_falhadas(agora)
            conferir_em_voo(agora)
            vigia_sem_resposta(agora)
            # VAGA ABERTA (02/09 noite): o Danilo abre a vaga no painel; o bot avisa a lista de espera pela ordem
            if agora - ultimo_vaga > 300:
                ultimo_vaga = agora
                if not envio_desligado() and sou_a_porta_principal():
                    threading.Thread(target=avisar_lista_de_espera, daemon=True).start()
        except Exception as e:  # noqa: BLE001
            registar({"evento": "cron-erro", "erro": str(e)[:200]})
        time.sleep(20)


def porta_viva(agora=None):
    """A porta desta maquina veio buscar a fila ha menos de EXT_CALADA_S (a extensao no PC, o Baileys na VPS)."""
    return extensao_calada_s(agora) < EXT_CALADA_S


def _agora_iso():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def _reservar(linha):
    """Fica com a linha de whatsapp_saida so se ainda estiver pendente (as duas portas podem ler a mesma)."""
    try:
        return bool(supa.update("whatsapp_saida", {"estado": "a-enviar-" + PORTA}, id="eq." + str(linha["id"]), estado="eq.pendente"))
    except Exception:  # noqa: BLE001
        return False


def marcar_lembretes(motivo):
    """Lembrete das 09:30 entregue (motivo '...lembrete-danilo:...:ids=1,2'): os itens ficam enviados no painel, como
    a pista da VPS fazia -- senao o diario do dia seguinte repetia-os."""
    m = re.search(r"lembrete-danilo.*?ids=([0-9,]+)", str(motivo or ""))
    if not m:
        return False
    try:
        supa.update("lembretes_danilo", {"enviado_em": _agora_iso()}, id="in.(%s)" % m.group(1).strip(","), enviado_em="is.null")
        return True
    except Exception as e:  # noqa: BLE001
        registar({"evento": "lembretes-marcar-erro", "erro": str(e)[:160]})
        return False


def ao_dono_por_telegram(texto, motivo, msg_id=None):
    """H (14/12): o que era para o Danilo e a porta do WhatsApp nao pode entregar vai pelo Telegram, inteiro.
    Nunca fica 'porta-muda'. Devolve True se o Telegram aceitou."""
    ok = avisar("WhatsApp da Bora (a porta do WhatsApp esta parada, vai por aqui):\n\n" + (texto or "")[:3300])
    registar({"evento": "dono-por-telegram", "motivo": motivo, "ok": ok})
    if msg_id:
        try:
            supa.update("whatsapp_messages", {"entrega_estado": "telegram" if ok else "falhou",
                                              "entrega_erro": None if ok else "porta do WhatsApp parada e o Telegram falhou"},
                        msg_id="eq." + str(msg_id))
        except Exception:  # noqa: BLE001
            pass
    if ok:
        marcar_lembretes(motivo)
    return ok


def drenar_fila_partilhada():
    """whatsapp_saida -> fila desta porta.
    14/12 (H): com a VPS por emparelhar (whatsapp_settings.vps_emparelhada=false) o cerebro da VPS NAO pega em nada
    (a porta Baileys nao entrega: os lembretes de 09 a 13/12 morreram la como 'porta-muda') e o PC pega tambem nas
    linhas que nasceram para 'vps-baileys'. O que e para o Danilo, com a porta calada, vai pelo Telegram."""
    vps_ok = supa.definicao("vps_emparelhada", False) is True
    if PORTA == "vps-baileys" and not vps_ok:
        return 0
    portas = [PORTA] + (["vps-baileys"] if PORTA != "vps-baileys" and not vps_ok else [])
    if PORTA == "vps-baileys" and not pc_a_servir():
        portas.append("pc-extensao")       # 18/12: PC calado ha 5 min -> a VPS pega tambem no que era para o PC
    n = 0
    for porta in portas:
        for s in supa.select("whatsapp_saida", select="id,numero,texto,motivo", porta_destino="eq." + porta,
                             estado="eq.pendente", order="created_at.asc", limit="10"):
            if not _reservar(s):
                continue
            motivo = "fila-partilhada:" + (s.get("motivo") or "")
            if para_o_dono(s.get("numero")) and not porta_viva():
                ok = ao_dono_por_telegram(s.get("texto"), motivo)
                supa.update("whatsapp_saida", {"estado": "emitida-telegram" if ok else "pendente",
                                               "emitida_em": _agora_iso() if ok else None}, id="eq." + str(s["id"]))
                n += 1 if ok else 0
                continue
            mid = emitir_e_registar(s["numero"], s["texto"], motivo)
            # se a trava do anonimato a recusou, `emitir` devolve None. Marcar como `emitida`
            # era mentir ao registo -- fica `cancelada-anonimato`, com o motivo a' vista.
            supa.update("whatsapp_saida", {"estado": "emitida" if mid else "cancelada-anonimato", "emitida_em": _agora_iso()},
                        id="eq." + str(s["id"]))
            registar({"evento": "fila-partilhada-emitida" if mid else "fila-partilhada-travada",
                      "numero": s["numero"], "id": s["id"], "porta_destino": porta})
            n += 1 if mid else 0
    return n


_avisou_falhas = 0.0


def vigiar_entregas_falhadas(agora):
    """Falharam entregas nesta porta e ninguem deu por isso (05/09: 6 falhas durante a noite).
    Tres ou mais na ultima hora -> o Danilo sabe, uma vez por hora."""
    global _avisou_falhas
    if agora - _avisou_falhas < 3600:
        return
    limite = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=1)).isoformat()
    try:
        r = supa.select("whatsapp_messages", select="numero,texto,created_at,decisao", porta="eq." + PORTA,
                        direcao="eq.saida", entrega_estado="eq.falhou", created_at="gte." + limite, limit="20")
    except Exception:  # noqa: BLE001
        return
    r = [x for x in r if "prova" not in str(x.get("decisao") or "")]   # 08/12: falhas de provas nao contam
    if len(r) < 3:
        return
    _avisou_falhas = agora
    avisar("WhatsApp da loja — a porta %s tem %d mensagens que NAO foram entregues na ultima hora. "
           "Ultima para %s. Se esta porta e a reserva, isto e' ruido; se e' a principal, os clientes "
           "nao estao a receber." % (PORTA, len(r), (r[0] or {}).get("numero")))


_cfg_chamadas = {"t": 0.0, "v": None}


def chamadas_config():
    """whatsapp_settings.wa_chamadas_atender / wa_chamadas_atender_apos_s, 30 s em memoria. Nasce desligado."""
    if _cfg_chamadas["v"] is None or time.time() - _cfg_chamadas["t"] > 30:
        apos = supa.definicao("wa_chamadas_atender_apos_s", 1)
        _cfg_chamadas["v"] = {"atender": supa.definicao("wa_chamadas_atender", False) is True,
                              "apos_s": float(apos) if isinstance(apos, (int, float)) else 1.0,
                              "ponte": "ws://127.0.0.1:8791",
                              # chamadas de prova (WhatsApp pessoal de teste): atendidas mesmo com o interruptor desligado
                              # e registadas como teste
                              "numeros_teste": ["351931992662"]}
        _cfg_chamadas["t"] = time.time()
    return _cfg_chamadas["v"]


TXT_CHAMADA = {
    "video": "Olá! Por aqui não atendemos chamadas de vídeo. Pode ligar por chamada de voz ou escrever-nos aqui, que respondemos logo.",
    "ocupado": "Olá! Vimos a sua chamada, mas a linha estava ocupada. Pode escrever-nos aqui o que precisa ou ligar daqui a pouco.",
    "central-em-baixo": "Olá! Vimos a sua chamada, mas não a conseguimos atender agora. Escreva-nos aqui o que precisa, por favor.",
}


def chamada_evento(d):
    """Adendo 2 (08/12): a extensao nao atendeu uma chamada do WhatsApp (video, robo ocupado, central em baixo):
    mensagem escrita a quem ligou e, se foi falha nossa, aviso a equipa."""
    tipo = str(d.get("tipo") or "")
    numero = fichas.so_digitos(d.get("numero"))
    registar({"evento": "chamada-whatsapp", "tipo": tipo, "numero": numero, "nome_lido": bool(d.get("nome")), "erro": d.get("erro")})
    mid = None
    if tipo in TXT_CHAMADA and numero:
        mid = emitir_e_registar(numero, TXT_CHAMADA[tipo], "chamada:" + tipo)
    if tipo in ("ocupado", "central-em-baixo") and numero not in chamadas_config().get("numeros_teste", []):
        avisar("WhatsApp da loja — chamada de voz de %s não atendida pelo robô (%s)%s." % (
            numero or "número desconhecido", tipo, "" if mid else "; não consegui escrever-lhe, responde tu"))
    return {"ok": True, "mensagem": bool(mid)}


EXT_CALADA_S = 180
_arranque = time.time()
_ext_calada = {"desde": None, "avisou": 0.0}


def extensao_calada_s(agora=None):
    return round((agora or time.time()) - (_ultimo_pendentes or _arranque))


def vigia_extensao(agora):
    """08/12/2026 14:41: o Chrome descartou o separador do WhatsApp e a extensao ficou 7 min calada sem ninguem
    saber (a porta_muda so olha quando ha fila). Mais de 3 min sem vir buscar a fila = regista e avisa (1x/30 min)."""
    calada = extensao_calada_s(agora)
    if calada < EXT_CALADA_S:
        if _ext_calada["desde"]:
            registar({"evento": "extensao-voltou", "calada_s": round(agora - _ext_calada["desde"]) + EXT_CALADA_S})
            _ext_calada["desde"] = None
        return
    if not _ext_calada["desde"]:
        _ext_calada["desde"] = agora
        registar({"evento": "extensao-calada", "sem_pendentes_ha_s": calada, "porta": PORTA})
    if agora - _ext_calada["avisou"] > 1800 and PORTA != "vps-baileys":
        _ext_calada["avisou"] = agora
        avisar("WhatsApp da loja — a extensão do Chrome está calada há %d min: as mensagens novas não estão a ser lidas "
               "nem respondidas. Normalmente é o separador do WhatsApp Web fechado ou adormecido pelo Chrome." % (calada // 60))


def porta_muda(agora):
    """A fila tem mensagens e ninguem as vem buscar -> a porta esta morta. Marca no banco, avisa o Danilo
    (uma vez por 10 min) e passa o que esta em fila para a outra porta, se ela estiver emparelhada."""
    global _avisou_porta_muda
    limpar_expirados()
    with _saida_lock:
        n, item = len(_saida), (_saida[0] if _saida else None)
    if not n or envio_desligado():
        return
    # 14/12: sem a porta ter vindo uma unica vez desde o arranque conta-se desde o arranque (antes dava 1796808642 s)
    parada = agora - (_ultimo_pendentes or _arranque)
    if parada < 90:
        return
    registar({"evento": "porta-muda", "em_fila": n, "sem_pendentes_ha_s": round(parada), "porta": PORTA})
    # 14/12 (H): o que e para o proprio Danilo nunca fica 'porta-muda' -- sai ja pelo Telegram
    with _saida_lock:
        do_dono = [it for it in _saida if para_o_dono(it.get("numero"))]
        _saida[:] = [it for it in _saida if not para_o_dono(it.get("numero"))]
        n = len(_saida)
    for it in do_dono:
        ao_dono_por_telegram(it.get("texto"), _motivos.get(str(it.get("id")), it.get("motivo")), it.get("id"))
    if not n:
        return
    vps = bool(supa.definicao("vps_emparelhada", False)) and PORTA != "vps-baileys"
    # 08/12/2026: a fila ja nao se deita fora (a 06-07/12 tres avisos perderam-se assim). Se a VPS estiver
    # emparelhada passa para la; senao fica a espera que o separador volte, com o prazo de `_expirou`.
    with _saida_lock:
        if vps:
            presos, _saida[:] = list(_saida), []
        else:
            presos = [it for it in _saida if not it.get("porta_muda_marcada")]
            for it in presos:
                it["porta_muda_marcada"] = True
    for it in presos:
        try:
            supa.update("whatsapp_messages", {"entrega_estado": "porta-muda", "entrega_erro": "a porta nao veio buscar a fila ha %d s" % parada},
                        msg_id="eq." + str(it["id"]))
        except Exception:
            pass
        if vps:
            try:
                supa.insert("whatsapp_saida", {"numero": it["numero"], "texto": it["texto"], "porta_destino": "vps-baileys",
                                               "motivo": "porta-muda-" + PORTA, "origem": it["id"], "estado": "pendente"}, devolve=False)
            except Exception:
                pass
    with _saida_lock:
        so_provas = bool(_saida) and all("prova" in str(it.get("motivo") or "") for it in _saida)
    if so_provas:
        return                                    # 08/12: fila so com provas -> nao vai ao Telegram
    if agora - _avisou_porta_muda > 600:
        _avisou_porta_muda = agora
        avisar("WhatsApp da loja — A PORTA ESTÁ MUDA: %d mensagem(ns) ficaram na fila e ninguém as veio buscar há %d s. "
               "Normalmente é o separador do WhatsApp Web fechado no Chrome.%s" % (n, parada, " Passei-as à VPS." if vps else
               " A VPS não está emparelhada, por isso responde tu a: %s" % (item or {}).get("numero", "")))


def avisar_lista_de_espera():
    """`whatsapp_settings.vaga_estafeta` = {"aberta": true, "texto": "...", "max": 5}: avisa os leads de
    estafeta ainda nao avisados, pela ordem de chegada, `max` por ciclo; fecha a vaga quando a lista acabar."""
    vaga = supa.definicao("vaga_estafeta") or {}
    if not isinstance(vaga, dict) or not vaga.get("aberta"):
        return
    texto = vaga.get("texto") or ("Olá! Abriu uma vaga de estafeta no Bora e você está na nossa lista de espera. "
                                  "Ainda tem interesse? Responda por aqui e eu trato disso.")
    leads = supa.select("whatsapp_leads", select="id,numero,dados,created_at", tipo="eq.estafeta", estado="neq.fechado", order="created_at.asc", limit="100")
    por_avisar = [l for l in leads if not (l.get("dados") or {}).get("vaga_avisada_em")]
    for l in por_avisar[: int(vaga.get("max") or 5)]:
        emitir_e_registar(l["numero"], texto, "vaga:estafeta")
        dados = dict(l.get("dados") or {}, vaga_avisada_em=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"))
        supa.update("whatsapp_leads", {"dados": dados, "estado": "vaga_avisado"}, id="eq." + str(l["id"]))
        registar({"evento": "vaga-avisada", "numero": l["numero"], "lead": l["id"]})
    if len(por_avisar) <= int(vaga.get("max") or 5):
        supa.definir("vaga_estafeta", dict(vaga, aberta=False, fechada_em=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")))
        avisar("WhatsApp da loja — lista de espera de estafetas avisada (%d pessoas). A vaga fechou sozinha." % len(por_avisar))


def auto_revisao():
    """Revisao diaria do atendimento (06:00). Desde 30/10/2026 vive em cerebro/revisor.py: junta as
    respostas dos robos dos parceiros (assistant_messages), deixa de fora os lembretes ao Danilo e as
    conversas com parceiros e com o dono, e ja nao corta mensagens. O modulo recarrega-se a cada dia:
    mexer no revisor nao obriga a reiniciar o cerebro. As duas portas (VPS e PC) leem o mesmo banco e
    corriam as duas -> o Danilo recebia duas revisoes; a tranca deixa sair uma por dia."""
    dia = datetime.datetime.now(datetime.timezone.utc).date().isoformat()
    if not tranca("revisao-diaria-" + dia):
        registar({"evento": "auto-revisao-saltada", "motivo": "a outra porta ja fez a revisao de " + dia})
        return
    import importlib
    from cerebro import revisor
    try:
        importlib.reload(revisor).correr(avisar=avisar, registar=registar)
    except Exception as e:  # noqa: BLE001
        registar({"evento": "auto-revisao-erro", "erro": "%s: %s" % (type(e).__name__, str(e)[:300])})


# --- HTTP -------------------------------------------------------------------------
class H(BaseHTTPRequestHandler):
    def _json(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False, default=str).encode("utf-8")
        self.send_response(code)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _corpo(self):
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n) if n else b""
        try:
            return json.loads(raw.decode("utf-8") or "{}")
        except Exception:
            return {}

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "POST, GET, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        if self.path.startswith("/saude"):
            pedir = os.path.exists(FLAG_CENSO)
            return self._json(200, {"ok": True, "servico": "cerebro-whatsapp", "versao": VERSAO, "porta": PORTA,
                                    "envio_desligado": envio_desligado(), "envio_ligado_supabase": supa.definicao("envio_ligado"),
                                    "cadeia": modelos.estado(), "ollama": modelos.ollama_vivo(), "pedir_censo": pedir,
                                    "em_buffer": len(_buffer), "em_fila": len(_saida), "em_voo": len(_em_voo), "a_espera": len(_espera),
                                    "extensao_versao": versao_extensao_no_disco(), "extensao_calada_s": extensao_calada_s()})
        if self.path.startswith("/chamadas_config"):
            # adendo 2 (08/12): o que a extensao precisa para atender as chamadas de voz do WhatsApp
            return self._json(200, chamadas_config())
        if self.path.startswith("/pendentes"):
            global _ultimo_envio, _ultimo_pendentes
            _ultimo_pendentes = chegou = time.time() # a porta esta viva: e ela que vem buscar a fila
            threading.Thread(target=bater_ponto, daemon=True).start()   # 18/12: cada porta carimba o seu sinal (20/12: sem a fazer esperar)
            if envio_desligado():
                with _saida_lock:
                    _saida.clear()
                return self._json(200, {"mensagens": []})
            limpar_expirados()
            with _saida_lock:
                if not _saida or time.time() - _ultimo_envio < ESPACO_MIN_ENVIO_S:
                    item = None
                else:
                    item = _saida.pop(0)
                    _ultimo_envio = time.time()
            if item is None:
                return self._json(200, {"mensagens": []})
            # TRAVA DO ANONIMATO NO MOMENTO DO ENVIO (04/09, remate 3). A trava do `emitir()` corre
            # na CRIACAO; uma mensagem escrita antes da correccao ja estava na fila e passava por
            # baixo dela. Aqui e' a ultima porta antes de sair mesmo. Nao se apaga nem se marca como
            # enviada: fica `cancelada-anonimato` com o motivo, para se poder auditar.
            if verdades.RE_DONO.search(item.get("texto") or "") and not para_o_dono(item.get("numero")):
                registar({"evento": "anonimato-travou-no-envio", "numero": item.get("numero"),
                          "motivo": item.get("motivo"), "texto": (item.get("texto") or "")[:300]})
                try:
                    supa.update("whatsapp_messages",
                                {"entrega_estado": "cancelada-anonimato",
                                 "entrega_erro": "travada a saida: frase pronta com o nome do dono"},
                                msg_id="eq." + str(item.get("id")))
                except Exception:
                    pass
                try:
                    telegram.enviar("WhatsApp da loja — uma mensagem que JA estava na fila trazia o teu nome "
                                    "e foi travada a' saida (%s, para %s). Nao foi enviada."
                                    % (item.get("motivo"), item.get("numero")), registar)
                except Exception:
                    pass
                return self._json(200, {"mensagens": []})
            # 20/12 (A1): a extensao desiste do pedido aos 6 s. Se ja la vamos, a mensagem caia no vazio: fica na fila.
            if time.time() - chegou > CLIENTE_DESISTIU_S:
                with _saida_lock:
                    _saida.insert(0, item)
                registar({"evento": "pedido-desistido", "id": item.get("id"), "numero": item.get("numero"), "s": round(time.time() - chegou, 1)})
                return self._json(200, {"mensagens": []})
            _em_voo[item["id"]] = {"item": item, "t": time.time()}
            return self._json(200, {"mensagens": [item]})
        if self.path.startswith("/lembretes"):
            return self._json(200, {"lembretes": []})
        if self.path.startswith("/comandos"):
            with _cmd_lock:
                cs, _comandos[:] = list(_comandos), []
            return self._json(200, {"comandos": cs})
        if self.path.startswith("/comando/"):
            cid = self.path.split("/comando/", 1)[1].split("?")[0]
            with _cmd_lock:
                r = _resultados.get(cid)
            return self._json(200, r or {"pendente": True, "id": cid})
        if self.path.startswith("/estado"):
            return self._json(200, {"tarefas_abertas": len(tarefas.abertas()), "em_fila": len(_saida), "cadeia": modelos.estado()})
        return self._json(404, {"erro": "nao encontrado"})

    def do_POST(self):
        d = self._corpo()
        try:
            if self.path.startswith("/evento"):
                return self._json(200, receber(d))
            if self.path.startswith("/enviado"):
                # v9 (02/09 noite): ok SO quando a extensao viu a BOLHA nesta conversa. enviada=true nunca
                # mais e "mandei para a extensao" -- e "esta no WhatsApp, com visto".
                numero = fichas.so_digitos(d.get("numero"))
                ok = bool(d.get("ok"))
                registar({"evento": "enviado" if ok else "entrega-falhou-extensao", "id": d.get("id"), "numero": numero, "estado": d.get("estado"),
                          "tentativas": d.get("tentativas"), "msg_id": d.get("msg_id"), "erro": d.get("erro")})
                patch = {"entrega_estado": (d.get("estado") or "visto") if ok else (d.get("estado") or "falhou"), "entrega_tentativas": int(d.get("tentativas") or 0),
                         "entrega_erro": None if ok else str(d.get("erro") or "sem bolha")[:200], "msg_id_saida": d.get("msg_id")}
                if ok:
                    patch.update({"enviada": True, "enviada_em": datetime.datetime.now(datetime.timezone.utc).isoformat()})
                try:
                    if d.get("id"):
                        supa.update("whatsapp_messages", patch, msg_id="eq." + str(d.get("id")))
                    else:
                        supa.update("whatsapp_messages", patch, numero="eq." + numero, texto="eq." + (d.get("texto") or ""), enviada="is.false", direcao="eq.saida")
                except Exception as e:  # noqa: BLE001
                    registar({"evento": "enviado-registo-erro", "erro": str(e)[:160]})
                if d.get("id"):
                    _em_voo.pop(str(d.get("id")), None)
                    if ok:
                        with _saida_lock:                       # confirmou tarde e ja tinha voltado a fila: nao se repete
                            _saida[:] = [x for x in _saida if x.get("id") != d.get("id")]
                if ok:
                    espera_respondida(numero)
                    if d.get("ja_estava") and d.get("texto"):      # o reenvio encontrou a 1.a no ecra: essa tambem saiu
                        confirmar_pela_conversa(numero, d["texto"], d.get("msg_id"))
                if not ok:
                    _entrega_falhou(numero, d.get("texto") or "", d.get("erro"), d.get("id"))
                else:
                    marcar_lembretes(_motivos.get(str(d.get("id") or ""), ""))
                return self._json(200, {"ok": True})
            if self.path.startswith("/comando_resultado"):
                with _cmd_lock:
                    _resultados[str(d.get("id"))] = dict(d, recebido=time.time())
                return self._json(200, {"ok": True})
            if self.path.startswith("/comando"):
                cid = pedir_comando(d.get("tipo") or "estado", **{k: v for k, v in d.items() if k in ("titulo", "numero", "n")})
                return self._json(200, {"ok": True, "id": cid})
            if self.path.startswith("/chamada_evento"):
                return self._json(200, chamada_evento(d))
            if self.path.startswith("/emitir"):
                # so local (127.0.0.1): uma mensagem para a fila desta porta, com registo e entrega confirmada.
                # Serve a prova 2 (envio forcado a falhar) e o painel admin.
                numero = fichas.so_digitos(d.get("numero"))
                if not numero or not (d.get("texto") or "").strip():
                    return self._json(400, {"erro": "numero e texto obrigatorios"})
                audio = None
                if d.get("voz"):
                    # 17/12 (equipa-reforco 4b): prova da nota de voz de resposta sem esperar por um audio de cliente
                    from cerebro import voz_wa
                    dados, info = voz_wa.sintetizar(d["texto"].strip())
                    if dados:
                        b64 = base64.b64encode(dados).decode()
                        audio = {"b64": b64, "mime": "audio/ogg", "caminho": _guardar_media(b64, "audio/ogg", os.path.join(AUDIOS, "saida"), numero), "info": info}
                        registar({"evento": "voz-saida", "numero": numero, "nivel": info.get("nivel"), "bytes": len(dados), "s": info.get("s"), "manual": True})
                    else:
                        registar({"evento": "voz-saida-falhou", "numero": numero, "erro": str(info)[:300], "manual": True})
                mid = emitir_e_registar(numero, d["texto"].strip(), "manual:" + str(d.get("motivo") or "admin"), audio=audio)
                return self._json(200, {"ok": bool(mid), "id": mid, "voz": bool(audio), "voz_info": (audio or {}).get("info")})
            if self.path.startswith("/e2e"):
                # 14/12 (A): o guardiao do Chrome (PowerShell, sem chave do Supabase) regista aqui o que fez
                linha = {"fluxo": "whatsapp-sempre-ligado", "passo": str(d.get("passo") or "pc")[:60],
                         "estado": str(d.get("estado") or "ok")[:30], "detalhe": str(d.get("detalhe") or "")[:1000], "device": "pc"}
                registar(dict(linha, evento="e2e"))
                try:
                    supa.insert("e2e_log", linha, devolve=False)
                    return self._json(200, {"ok": True})
                except Exception as e:  # noqa: BLE001
                    return self._json(200, {"ok": False, "erro": str(e)[:160]})
            if self.path.startswith("/transcrever"):
                # 17/12 (equipa-reforco 4a): so local. {audio_b64, mime} -> {texto, motor, erros}. Nada vai ao cerebro.
                from cerebro import transcricao
                caminho = _guardar_media(d.get("audio_b64"), d.get("mime") or "audio/ogg", os.path.join(AUDIOS, "prova"), "transcrever")
                if not caminho:
                    return self._json(400, {"erro": "audio_b64 em falta"})
                txt, motor, erros = transcricao.transcrever(caminho)
                registar({"evento": "transcrever-local", "ficheiro": caminho, "motor": motor, "chars": len(txt or ""), "erros": erros})
                return self._json(200, {"texto": txt, "motor": motor, "erros": erros, "ficheiro": caminho})
            if self.path.startswith("/emparelhada"):
                supa.definir("vps_emparelhada", bool(d.get("ligada")))
                registar({"evento": "vps-emparelhada", "ligada": bool(d.get("ligada")), "porta": d.get("porta"), "motivo": d.get("motivo")})
                return self._json(200, {"ok": True})
            if self.path.startswith("/prova"):
                numero = fichas.so_digitos(d.get("numero"))
                ev = {"numero": numero, "porta": "prova", "nome_guardado": d.get("nome_guardado"), "grupo": bool(d.get("grupo")),
                      "msg_ids": [d.get("msg_id") or "prova_" + str(uuid.uuid4())],
                      "textos": [d.get("msg")] if d.get("msg") else [],
                      "audios": [d["audio_path"]] if d.get("audio_path") else [], "imagens": [d["imagem_path"]] if d.get("imagem_path") else []}
                if d.get("audio_b64"):
                    ev["audios"].append(_guardar_media(d["audio_b64"], d.get("mime") or "audio/ogg", AUDIOS, "prova-" + numero))
                from cerebro import ferramentas_bot as FB
                FB.ATRASO_PROVA = float(d.get("atraso_ferramenta_s") or 0)
                try:
                    dec = agente.atender(ev, registar, modo_prova=True)
                finally:
                    FB.ATRASO_PROVA = 0.0
                    telegram.SILENCIO = False
                registar({"evento": "prova", "numero": numero, "msg": d.get("msg"), "acao": dec.get("acao"), "textos": dec.get("textos"),
                          "modelo": dec.get("modelo"), "ferramentas": dec.get("ferramentas"), "segundos": dec.get("segundos")})
                agente.registar_mensagens(ev, dec, enviada=False, porta="prova")
                return self._json(200, dec)
            if self.path.startswith("/responder"):
                # compat v1: sincrono, nunca envia daqui; se o envio esta desligado devolve silencio sem calcular
                if envio_desligado():
                    registar({"evento": "responder", "numero": d.get("numero"), "msg": (d.get("msg") or "")[:300], "acao": "silencio-missao", "envio_desligado": True})
                    return self._json(200, {"acao": "silencio-missao", "texto": "", "aviso_danilo": ""})
                numero = fichas.so_digitos(d.get("numero"))
                ev = {"numero": numero, "porta": PORTA, "msg_ids": [d.get("msg_id")] if d.get("msg_id") else [], "textos": [d.get("msg") or ""], "grupo": bool(d.get("grupo"))}
                dec = agente.atender(ev, registar)
                agente.registar_mensagens(ev, dec, enviada=False, porta=PORTA)
                acao = {"responder": "responder-sozinho", "escalar": "responder-sozinho"}.get(dec.get("acao"), dec.get("acao"))
                return self._json(200, {"acao": acao, "texto": "\n\n".join(dec.get("textos") or []), "aviso_danilo": ""})
            if self.path.startswith("/censo"):
                return self._json(200, censo(d))
            if self.path.startswith("/avisar"):
                # aviso ao Danilo a partir DESTE processo (o que a tarefa agendada arranca, sem o PATH do
                # utilizador): e a prova de que o Telegram sai do cerebro e nao so da minha shell.
                ok, det = telegram.enviar(str(d.get("texto") or "")[:500], registar)
                return self._json(200, {"ok": ok, "detalhe": det})
            if self.path.startswith("/log"):
                # a extensao manda para aqui o que escreve na consola: a consola do browser nao se ve
                # daqui, e um erro de arranque da vigia ficava invisivel (02/09).
                registar({"evento": "extensao", "versao": d.get("versao"), "linha": str(d.get("linha") or "")[:300]})
                conversa_saltada(str(d.get("linha") or ""))
                return self._json(200, {"ok": True})
            if self.path.startswith("/correcao"):
                ok = manual.registar_correcao((d.get("texto") or "").strip())
                registar({"evento": "correcao", "texto": d.get("texto"), "ok": ok})
                return self._json(200, {"ok": bool(ok)})
            if self.path.startswith("/pausar") or self.path.startswith("/retomar"):
                numero = fichas.so_digitos(d.get("numero"))
                f = fichas.carregar(numero)
                f.pop("_nova", None)
                if self.path.startswith("/pausar"):
                    minutos = d.get("minutos")
                    f["bot_pausado"] = True
                    f["bot_pausado_ate"] = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=int(minutos))).isoformat(timespec="seconds") if minutos else None
                    f["bot_pausado_por"] = d.get("por") or "admin"
                    f["assumido_por_danilo"] = bool(d.get("assumir"))
                else:
                    f["bot_pausado"], f["bot_pausado_ate"], f["assumido_por_danilo"] = False, None, False
                fichas.guardar(f)
                registar({"evento": "pausa" if self.path.startswith("/pausar") else "retomar", "numero": numero})
                return self._json(200, {"ok": True})
            return self._json(404, {"erro": "nao encontrado"})
        except Exception as e:  # noqa: BLE001
            registar({"evento": "http-erro", "caminho": self.path, "erro": "%s: %s" % (type(e).__name__, str(e)[:300])})
            return self._json(500, {"erro": str(e)[:300]})

    def log_message(self, *a):
        pass


def aquecedor():
    """Mantem o qwen quente E com o prefixo do prompt real em cache.

    O prompt do agente (regras + indice do manual + ferramentas) anda nos 3 mil tokens; avalia-lo
    a frio num 7b em CPU leva mais de um minuto. O Ollama guarda o prefixo do ultimo prompt: se o
    aquecedor mandar o MESMO system prompt e as MESMAS ferramentas de 4 em 4 min, a chamada real
    so tem de avaliar a mensagem do cliente -- segundos, nao minutos."""
    from cerebro import ferramentas_bot as FB
    while True:
        try:
            if modelos.ollama_vivo():
                if agente.RAPIDO:
                    # caminho rapido (02/09): o prompt real e o _sistema_rapido, SEM ferramentas
                    sis = agente._sistema_rapido(fichas.nova("351000000000"), "neutro", "pt-PT", "voce")
                    modelos._chamar_ollama([{"role": "system", "content": sis}, {"role": "user", "content": "ok"}], None, 1, 0, 240)
                else:
                    sis = agente._sistema(fichas.nova("351000000000"), "neutro", "pt-PT", "voce", PORTA)
                    modelos._chamar_ollama([{"role": "system", "content": sis}, {"role": "user", "content": "ok"}],
                                           FB.DEFINICOES, 1, 0, 240)
        except Exception as e:  # noqa: BLE001
            registar({"evento": "aquecedor-erro", "erro": str(e)[:120]})
        time.sleep(240)


def main():
    try:
        srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    except OSError:
        print("PORTA_%d_OCUPADA — ja ha um cerebro a correr, saio." % PORT, flush=True)
        return
    registar({"evento": "arranque", "porta": PORT, "versao": VERSAO, "envio_desligado": envio_desligado()})
    # 17/09/2026 (ordem do Danilo, continuacao uma-porta): o aquecedor fica DESLIGADO por defeito. Mantinha o
    # qwen2.5:7b quente (4,3 GB) o tempo todo num PC com pouca RAM, e o Ollama e so o 5.o nivel da cadeia com o
    # envio pausado. Agora o modelo carrega quando for chamado e sai da memoria quando parado (keep_alive das
    # chamadas reais). Para voltar a aquecer: variavel de ambiente CEREBRO_AQUECEDOR=1 na tarefa agendada.
    if os.environ.get("CEREBRO_AQUECEDOR", "0") == "1":
        threading.Thread(target=aquecedor, daemon=True).start()
    else:
        registar({"evento": "aquecedor-desligado", "motivo": "ordem do Danilo 17/09: modelo so carrega quando chamado"})
    recuperar_ao_arrancar()
    threading.Thread(target=_cron, daemon=True).start()
    tarefas.Vigia(emitir_e_registar, avisar, registar).start()
    # fase B (20/12): mensagens que chegam pela API oficial da Meta -> o mesmo cerebro
    from cerebro import cloud_api
    threading.Thread(target=cloud_api.fio, args=(registar,), daemon=True).start()
    print("CEREBRO_ONLINE v2 http://127.0.0.1:%d" % PORT, flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
