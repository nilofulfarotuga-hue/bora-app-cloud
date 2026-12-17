# -*- coding: utf-8 -*-
"""Remendo do servidor do WhatsApp da Bora no PC (missão equipa-reforco-2026-12-17, bloco 4).
Aplica-se à pasta VIVA (C:\\BoraLocal\\Desktop-PC-antigo\\ferramentas\\whatsapp-loja), com .bak-20261217 de cada ficheiro.
Idempotente: cada troca confere a âncora e salta se já estiver feita.
  a) OUVIR: a extensão já apanha a nota de voz (v9k/v10a); aqui fica o endpoint /transcrever e o diagnóstico.
  b) FALAR: a pessoa mandou áudio -> dec["voz"]=True -> a Edge escreve para ser ouvido (NOTA_DE_VOZ) -> voz_wa.sintetizar
     (VPS) -> item de áudio na fila da extensão; se a voz falhar, sai o texto.
  d) RESPONDE CERTO: a mesma pessoa a mandar coisas que "não abrem aqui" -> à 3.ª vez numa só mensagem passa à equipa e
     o robô cala-se (antes repetia 8 vezes ao 351933232885 em 14/12).
"""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja"
HOJE = "20261217"


def ler(p):
    return io.open(p, encoding="utf-8").read()


def gravar(p, s):
    bak = p + ".bak-" + HOJE
    if not os.path.exists(bak):
        shutil.copy2(p, bak)
    io.open(p, "w", encoding="utf-8", newline="\n").write(s)


def trocar(s, antigo, novo, nome):
    if novo in s:
        print("  ja feito:", nome)
        return s
    assert s.count(antigo) == 1, "ancora nao encontrada ou repetida: %s" % nome
    print("  aplicado:", nome)
    return s.replace(antigo, novo, 1)


# ───────────── servidor_cerebro.py ─────────────
p = os.path.join(BASE, "servidor_cerebro.py")
s = ler(p)
print(p)

s = trocar(s, '''def emitir(numero, texto, motivo):
    if not texto:
        return None''', '''def emitir(numero, texto, motivo, audio=None):
    """audio (17/12/2026, equipa-reforco 4b): {"b64","mime","caminho"} -> o item vai como nota de voz; o texto fica
    como legenda (e e o que sai se a extensao nao conseguir enviar o audio)."""
    if not texto:
        return None''', "emitir: parametro audio")

s = trocar(s, '''    item = {"id": str(uuid.uuid4()), "numero": numero, "texto": texto, "motivo": motivo,
            "criada": datetime.datetime.now().isoformat(timespec="seconds")}
    _motivos[item["id"]] = str(motivo or "")''', '''    item = {"id": str(uuid.uuid4()), "numero": numero, "texto": texto, "motivo": motivo,
            "criada": datetime.datetime.now().isoformat(timespec="seconds"), "tipo": "texto"}
    if audio and audio.get("b64"):
        item.update(tipo="audio", audio_b64=audio["b64"], mime=audio.get("mime") or "audio/ogg", audio_path=audio.get("caminho"))
    _motivos[item["id"]] = str(motivo or "")''', "emitir: item de audio")

s = trocar(s, '''    registar({"evento": "saida-em-fila", "numero": numero, "texto": texto[:300], "motivo": motivo})
    return item["id"]''', '''    registar({"evento": "saida-em-fila", "numero": numero, "texto": texto[:300], "motivo": motivo, "tipo": item["tipo"]})
    return item["id"]''', "emitir: registo com tipo")

# 4d: nao repetir "nao abre aqui"
s = trocar(s, '''def emitir_e_registar(numero, texto, motivo, modelo=None):''', '''# 17/12/2026 (equipa-reforco 4d): em 14/12 o robo disse 8 vezes ao mesmo numero "as notas de voz e os ficheiros nao abrem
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


def emitir_e_registar(numero, texto, motivo, modelo=None):''', "4d: _sem_repetir_nao_abre")

s = trocar(s, '''    ids = [emitir(numero, t, motivo) for t in (dec.get("textos") or [])] if dec.get("acao") in ("responder", "escalar") else []
    agente.registar_mensagens(evento, dec, enviada=False, porta=PORTA, ids_saida=ids)
    return dec''', '''    responde = dec.get("acao") in ("responder", "escalar")
    if responde and dec.get("textos") and not para_o_dono(numero):
        dec["textos"] = _sem_repetir_nao_abre(numero, dec["textos"])        # 17/12 (4d)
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
    agente.registar_mensagens(evento, dec, enviada=False, porta=PORTA, ids_saida=ids,
                              audios_saida=[a.get("caminho") if a else None for a in audios_saida])
    return dec''', "4b: voz na saida")

# endpoint /transcrever (so local): transcreve um audio em base64 (prova e diagnostico; as notas do Danilo)
s = trocar(s, '''            if self.path.startswith("/emparelhada"):''', '''            if self.path.startswith("/transcrever"):
                # 17/12 (equipa-reforco 4a): so local. {audio_b64, mime} -> {texto, motor, erros}. Nada vai ao cerebro.
                from cerebro import transcricao
                caminho = _guardar_media(d.get("audio_b64"), d.get("mime") or "audio/ogg", os.path.join(AUDIOS, "prova"), "transcrever")
                if not caminho:
                    return self._json(400, {"erro": "audio_b64 em falta"})
                txt, motor, erros = transcricao.transcrever(caminho)
                registar({"evento": "transcrever-local", "ficheiro": caminho, "motor": motor, "chars": len(txt or ""), "erros": erros})
                return self._json(200, {"texto": txt, "motor": motor, "erros": erros, "ficheiro": caminho})
            if self.path.startswith("/emparelhada"):''', "endpoint /transcrever")

gravar(p, s)

# ───────────── cerebro/agente.py ─────────────
p = os.path.join(BASE, "cerebro", "agente.py")
s = ler(p)
print(p)
s = trocar(s, '''    msg = "\\n".join(textos).strip()
    if not msg:
        dec.update(acao="ignorar", motivo="sem conteudo")
        return dec''', '''    msg = "\\n".join(textos).strip()
    if not msg:
        dec.update(acao="ignorar", motivo="sem conteudo")
        return dec
    # 17/12/2026 (equipa-reforco 4b): mandou nota de voz -> a resposta sai em nota de voz (o servidor sintetiza)
    dec["voz"] = bool(evento.get("audios"))''', "agente: dec.voz")

s = trocar(s, '''        r = voz_cerebro.responder(numero, msg, evento.get("nome_guardado"), teste=prova, registar=registar,
                                  contexto=evento.get("contexto"), ficha=f, msg_ids=evento.get("msg_ids"),
                                  imagens=evento.get("imagens"))''', '''        r = voz_cerebro.responder(numero, msg, evento.get("nome_guardado"), teste=prova, registar=registar,
                                  contexto=evento.get("contexto"), ficha=f, msg_ids=evento.get("msg_ids"),
                                  imagens=evento.get("imagens"), voz=bool(dec.get("voz")))''', "agente: voz para a Edge")

s = trocar(s, '''def registar_mensagens(evento, dec, enviada=False, porta="pc-extensao", ids_saida=None):''',
           '''def registar_mensagens(evento, dec, enviada=False, porta="pc-extensao", ids_saida=None, audios_saida=None):''',
           "registar_mensagens: audios_saida")
s = trocar(s, '''    for i, t in enumerate(dec.get("textos") or []):
        linhas.append({"msg_id": ids_saida[i] if i < len(ids_saida) and ids_saida[i] else None,
                       "numero": numero, "direcao": "saida", "porta": porta, "tipo": "texto", "texto": t, "modelo": dec.get("modelo"),''',
           '''    audios_saida = audios_saida or []
    for i, t in enumerate(dec.get("textos") or []):
        audio_i = audios_saida[i] if i < len(audios_saida) else None
        linhas.append({"msg_id": ids_saida[i] if i < len(ids_saida) and ids_saida[i] else None,
                       "numero": numero, "direcao": "saida", "porta": porta, "tipo": "audio" if audio_i else "texto",
                       "media_url": audio_i, "texto": t, "modelo": dec.get("modelo"),''', "registar_mensagens: tipo audio na saida")
gravar(p, s)

# ───────────── cerebro/voz_cerebro.py ─────────────
p = os.path.join(BASE, "cerebro", "voz_cerebro.py")
s = ler(p)
print(p)
s = trocar(s, '''def responder(numero, msg, nome_guardado=None, teste=False, registar=None, contexto=None, ficha=None, msg_ids=None,
              imagens=None):''', '''def responder(numero, msg, nome_guardado=None, teste=False, registar=None, contexto=None, ficha=None, msg_ids=None,
              imagens=None, voz=False):''', "voz_cerebro: parametro voz")
s = trocar(s, '''    if nome_guardado:
        dados["push_name"] = nome_guardado''', '''    if nome_guardado:
        dados["push_name"] = nome_guardado
    if voz:
        dados["voz"] = True          # 17/12 (4b): a Edge escreve para ser OUVIDO (bloco NOTA_DE_VOZ)''', "voz_cerebro: dados.voz")
gravar(p, s)

# ───────────── cerebro/voz_wa.py (novo) ─────────────
origem = os.path.join(os.path.dirname(os.path.abspath(__file__)), "voz_wa.py")
destino = os.path.join(BASE, "cerebro", "voz_wa.py")
shutil.copy2(origem, destino)
print(destino, "copiado")
print("OK")
