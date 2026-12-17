# -*- coding: utf-8 -*-
"""Liga o apoio-estafeta ao servidor do WhatsApp do PC (bloco 3): antes da venda e do cérebro geral, se quem escreve é um
estafeta, a resposta vem do perfil apoio-estafeta do Hermes (VPS). Copia cerebro/apoio_estafeta.py para a pasta viva."""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja"
p = os.path.join(BASE, "cerebro", "agente.py")
s = io.open(p, encoding="utf-8").read()
antigo = '''        from . import vendas
        rv = vendas.tratar(numero, msg, f.get("papel"), evento.get("nome_guardado"), teste=prova, registar=registar)
        if rv:'''
novo = '''        # 17/12/2026 (equipa-reforco, bloco 3): estafeta a escrever ou a mandar audio -> apoio-estafeta (perfil do Hermes,
        # Haiku, chefe Emerson), nunca o atendimento normal. Se o apoio nao responder, segue o caminho de sempre.
        from . import apoio_estafeta
        ra = apoio_estafeta.tratar(numero, msg, f, voz=bool(dec.get("voz")), teste=prova, registar=registar)
        if ra:
            fio.anotar_troca(f, "entrada", msg)
            fio.anotar_troca(f, "saida", " ".join(ra["textos"]))
            fichas.marcar_cumprimento(f)
            f["ultima_resposta_bot_em"] = fichas.agora()
            fichas.guardar(f)
            dec.update({k: v for k, v in ra.items() if k != "factos"})
            return dec
        from . import vendas
        rv = vendas.tratar(numero, msg, f.get("papel"), evento.get("nome_guardado"), teste=prova, registar=registar)
        if rv:'''
if novo in s:
    print("ja feito")
else:
    assert s.count(antigo) == 1, "ancora"
    bak = p + ".bak-20261217-apoio"
    if not os.path.exists(bak):
        shutil.copy2(p, bak)
    io.open(p, "w", encoding="utf-8", newline="\n").write(s.replace(antigo, novo, 1))
    print("hook aplicado")
origem = os.path.join(os.path.dirname(os.path.abspath(__file__)), "apoio_estafeta.py")
shutil.copy2(origem, os.path.join(BASE, "cerebro", "apoio_estafeta.py"))
print("apoio_estafeta.py copiado")
