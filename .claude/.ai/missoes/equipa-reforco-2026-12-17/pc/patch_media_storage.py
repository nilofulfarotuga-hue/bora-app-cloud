# -*- coding: utf-8 -*-
"""Liga o media_storage ao servidor do WhatsApp do PC (bloco 7): notas de voz recebidas (transcrições) e enviadas ficam no
Storage e media_url passa a 'storage:...'. Copia cerebro/media_storage.py para a pasta viva."""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja"


def trocar(p, antigo, novo, nome):
    s = io.open(p, encoding="utf-8").read()
    if novo in s:
        print("ja feito", nome)
        return
    assert s.count(antigo) == 1, nome
    io.open(p, "w", encoding="utf-8", newline="\n").write(s.replace(antigo, novo, 1))
    print("aplicado", nome)


p = os.path.join(BASE, "cerebro", "agente.py")
trocar(p, '''    for tr in dec.get("transcricoes") or []:
        linhas.append({"numero": numero, "direcao": "entrada", "porta": porta, "tipo": "audio", "transcricao": tr.get("texto"),
                       "modelo": tr.get("motor"), "media_url": tr.get("ficheiro")})''',
'''    from . import media_storage
    for tr in dec.get("transcricoes") or []:
        # 17/12 (equipa-reforco 7): a nota de voz vai para o Storage para o painel a ouvir; sem Storage fica o caminho local
        linhas.append({"numero": numero, "direcao": "entrada", "porta": porta, "tipo": "audio", "transcricao": tr.get("texto"),
                       "modelo": tr.get("motor"), "media_url": media_storage.subir(tr.get("ficheiro"), "audio/ogg") or tr.get("ficheiro")})''',
       "agente: entrada no storage")
trocar(p, '''                       "numero": numero, "direcao": "saida", "porta": porta, "tipo": "audio" if audio_i else "texto",
                       "media_url": audio_i, "texto": t, "modelo": dec.get("modelo"),''',
'''                       "numero": numero, "direcao": "saida", "porta": porta, "tipo": "audio" if audio_i else "texto",
                       "media_url": (media_storage.subir(audio_i, "audio/ogg") or audio_i) if audio_i else None, "texto": t, "modelo": dec.get("modelo"),''',
       "agente: saida no storage")

p = os.path.join(BASE, "servidor_cerebro.py")
trocar(p, '''            supa.insert("whatsapp_messages", {"msg_id": mid, "numero": numero, "direcao": "saida", "porta": PORTA,
                                              "tipo": "audio" if audio else "texto", "media_url": (audio or {}).get("caminho"),''',
'''            from cerebro import media_storage
            supa.insert("whatsapp_messages", {"msg_id": mid, "numero": numero, "direcao": "saida", "porta": PORTA,
                                              "tipo": "audio" if audio else "texto",
                                              "media_url": (media_storage.subir((audio or {}).get("caminho"), "audio/ogg") or (audio or {}).get("caminho")) if audio else None,''',
       "servidor: emitir_e_registar no storage")

origem = os.path.join(os.path.dirname(os.path.abspath(__file__)), "media_storage.py")
shutil.copy2(origem, os.path.join(BASE, "cerebro", "media_storage.py"))
print("media_storage.py copiado")
