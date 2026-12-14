# -*- coding: utf-8 -*-
"""Provas da missao whatsapp-sempre-ligado-2026-12-14 (servidor, cerebro e porteiro). Sem rede, sem Supabase:
o Supabase, o Telegram e a Edge sao falsos. Correr:  python -m unittest discover -s ferramentas/whatsapp-loja/tests
"""
import base64
import io
import json
import os
import sys
import tempfile
import time
import unittest
from unittest import mock

AQUI = os.path.dirname(os.path.abspath(__file__))
LOJA = os.path.dirname(AQUI)
sys.path.insert(0, LOJA)
sys.path.insert(0, os.path.join(LOJA, "..", "vps", "porteiro-telegram"))

import servidor_cerebro as S  # noqa: E402
from cerebro import propaganda, transcricao, voz_cerebro  # noqa: E402

DONO = "351931992662"
CLIENTE = "351912345678"


class SupaFalso:
    """Guarda o que se escreve e devolve linhas pre-carregadas por tabela/porta."""

    def __init__(self, saida=None, definicoes=None):
        self.saida = list(saida or [])      # linhas de whatsapp_saida
        self.defs = dict(definicoes or {})
        self.updates, self.inserts, self.selects = [], [], []

    def definicao(self, k, por_defeito=None):
        return self.defs.get(k, por_defeito)

    def select(self, tabela, **p):
        self.selects.append((tabela, p))
        if tabela == "whatsapp_saida":
            porta = p.get("porta_destino", "eq.").split("eq.", 1)[1]
            return [dict(r) for r in self.saida if r["porta_destino"] == porta and r["estado"] == "pendente"]
        return []

    def update(self, tabela, patch, **f):
        self.updates.append((tabela, patch, f))
        if tabela == "whatsapp_saida" and f.get("estado") == "eq.pendente":
            rid = f["id"].split("eq.", 1)[1]
            for r in self.saida:
                if str(r["id"]) == rid and r["estado"] == "pendente":
                    r["estado"] = patch["estado"]
                    return [r]
            return []
        return [patch]

    def insert(self, tabela, linha, devolve=True):
        self.inserts.append((tabela, linha))
        return [linha]


class BaseServidor(unittest.TestCase):
    def setUp(self):
        self.reg = []
        self.tg = []
        self.p = [mock.patch.object(S, "registar", side_effect=self.reg.append),
                  mock.patch.object(S, "avisar", side_effect=lambda t: self.tg.append(t) or True),
                  mock.patch.object(S, "envio_desligado", return_value=False)]
        for x in self.p:
            x.start()
        with S._saida_lock:
            S._saida.clear()
        S._emitidos.clear()

    def tearDown(self):
        for x in self.p:
            x.stop()
        with S._saida_lock:
            S._saida.clear()


class H_SaidasParaODanilo(BaseServidor):
    """H: os lembretes das 09:30 nunca ficam 'porta-muda'."""

    LEMBRETE = {"id": "l1", "numero": DONO, "texto": "Lembretes de hoje, segunda 14/12:\n• Ligar ao Danilo da grafica",
                "motivo": "lembrete-danilo:diario:2026-12-14:ids=22,24", "porta_destino": "vps-baileys", "estado": "pendente"}

    def test_vps_sem_emparelhar_nao_pega_em_nada(self):
        supa = SupaFalso([dict(self.LEMBRETE)], {"vps_emparelhada": False})
        with mock.patch.object(S, "supa", supa), mock.patch.object(S, "PORTA", "vps-baileys"):
            self.assertEqual(S.drenar_fila_partilhada(), 0)
        self.assertEqual(supa.selects, [], "a VPS sem Baileys emparelhado nao le a fila (era ai que morriam)")

    def test_lembrete_sai_pela_porta_viva_do_pc(self):
        supa = SupaFalso([dict(self.LEMBRETE)], {"vps_emparelhada": False})
        with mock.patch.object(S, "supa", supa), mock.patch.object(S, "PORTA", "pc-extensao"), \
                mock.patch.object(S, "_ultimo_pendentes", time.time()):
            self.assertEqual(S.drenar_fila_partilhada(), 1)
        with S._saida_lock:
            fila = list(S._saida)
        self.assertEqual(len(fila), 1, "o lembrete entrou na fila da extensao (porta viva)")
        self.assertEqual(fila[0]["numero"], DONO)
        self.assertIn("lembrete-danilo", fila[0]["motivo"])
        self.assertIn("Danilo", fila[0]["texto"], "a trava do anonimato nao vale para o proprio dono")
        estados = [u[1].get("estado") for u in supa.updates if u[0] == "whatsapp_saida"]
        self.assertIn("emitida", estados)
        self.assertEqual(self.tg, [], "porta viva: nada pelo Telegram")
        # entrega confirmada pela extensao -> itens do painel dados como enviados
        mid = fila[0]["id"]
        with mock.patch.object(S, "supa", supa):
            self.assertTrue(S.marcar_lembretes(S._motivos[mid]))
        self.assertIn(("lembretes_danilo", "id=in.(22,24)"), [(u[0], "id=" + u[2].get("id", "")) for u in supa.updates])

    def test_lembrete_com_extensao_calada_vai_pelo_telegram(self):
        supa = SupaFalso([dict(self.LEMBRETE)], {"vps_emparelhada": False})
        with mock.patch.object(S, "supa", supa), mock.patch.object(S, "PORTA", "pc-extensao"), \
                mock.patch.object(S, "_ultimo_pendentes", time.time() - 600):
            S.drenar_fila_partilhada()
        self.assertEqual(len(self.tg), 1)
        self.assertIn("Lembretes de hoje", self.tg[0])
        estados = [u[1].get("estado") for u in supa.updates if u[0] == "whatsapp_saida"]
        self.assertIn("emitida-telegram", estados)
        with S._saida_lock:
            self.assertEqual(S._saida, [])

    def test_porta_muda_nunca_para_o_dono(self):
        supa = SupaFalso([], {"vps_emparelhada": False})
        with mock.patch.object(S, "supa", supa), mock.patch.object(S, "_ultimo_pendentes", time.time() - 300):
            mid = S.emitir(DONO, "Lembretes de hoje: ligar a A3", "fila-partilhada:lembrete-danilo:diario:x:ids=7")
            S.porta_muda(time.time())
        self.assertTrue(mid)
        self.assertEqual(len(self.tg), 1, "foi pelo Telegram")
        self.assertNotIn("porta-muda", json.dumps([u[1] for u in supa.updates]), "nunca 'porta-muda' para o dono")
        self.assertIn("telegram", json.dumps([u[1] for u in supa.updates]))

    def test_cliente_continua_com_a_trava_do_anonimato(self):
        with mock.patch.object(S, "supa", SupaFalso()):
            self.assertIsNone(S.emitir(CLIENTE, "O Danilo responde-lhe ja", "responder"))


class D_Nome(unittest.TestCase):
    def test_nome_de_grupo_recusado(self):
        self.assertFalse(S.nome_valido("Brasileiros na Guarda"))
        self.assertFalse(S.nome_valido("~Eduardo"))
        self.assertFalse(S.nome_valido("+351 933 232 885"))
        self.assertTrue(S.nome_valido("Eduardo Mello"))

    def test_so_com_confirmacao_da_extensao(self):
        self.assertIsNone(S.nome_do_evento({"nome_guardado": "Eduardo Mello"}), "extensao antiga: fica o numero")
        self.assertIsNone(S.nome_do_evento({"nome_guardado": "Brasileiros na Guarda", "nome_confirmado": True}))
        self.assertEqual(S.nome_do_evento({"nome_guardado": "Eduardo Mello", "nome_confirmado": True}), "Eduardo Mello")


class FalsaEdge:
    """Substitui urllib.request.urlopen da voz_cerebro: guarda o corpo e devolve uma resposta escolhida."""

    def __init__(self, texto):
        self.texto, self.corpos = texto, []

    def __call__(self, req, timeout=None):
        self.corpos.append(json.loads(req.data.decode("utf-8")))
        return io.BytesIO(json.dumps({"texto": self.texto, "motor": "falso"}).encode("utf-8"))


class SupaVoz:
    URL, KEY = "https://x.supabase.co", "k"

    def __init__(self, quem=None):
        self.quem, self.inserts = quem or {"papel": "desconhecido"}, []

    def rpc(self, fn, args=None):
        return self.quem

    def um(self, *a, **k):
        return None

    def select(self, *a, **k):
        return []

    def insert(self, tabela, linha, devolve=True):
        self.inserts.append((tabela, linha))


class F_Contexto(unittest.TestCase):
    """F: o cerebro le as ultimas mensagens visiveis e nunca pergunta "com quem estou a falar" a quem ja conhece."""

    A3 = "351927822458"
    CONTEXTO = [
        {"id": "s1", "dir": "saida", "tipo": "video", "texto": "Boa tarde! Segue o vídeo da proposta da Bora para a A3.", "ts": "2026-12-12T17:38:00"},
        {"id": "e1", "dir": "entrada", "tipo": "texto", "texto": "consegue pôr o logo?", "ts": "2026-12-14T07:40:00"},
    ]

    def test_conversa_do_ecra_guarda_o_video_mandado_antes(self):
        conv = voz_cerebro.conversa_do_ecra(self.CONTEXTO, msg_ids=["e1"])
        self.assertEqual(conv[0][0], "user")
        self.assertIn("vídeo da proposta", conv[0][1])
        self.assertIn("[antes disto, a Bora tinha mandado", conv[0][1])

    def test_logo_responde_ao_assunto_sem_perguntar_quem_e(self):
        edge = FalsaEdge("Consigo sim! Mande-me o logo em boa qualidade e eu ponho-o no vídeo. Com quem estou a falar?")
        supa = SupaVoz({"papel": "desconhecido"})
        with mock.patch.object(voz_cerebro, "supa", supa), mock.patch.object(voz_cerebro.urllib.request, "urlopen", edge):
            r = voz_cerebro.responder(self.A3, "consegue pôr o logo?", contexto=self.CONTEXTO, msg_ids=["e1"],
                                      ficha={"papel": "desconhecido", "notas": "Grafica A3 da Guarda, ja em conversa (video 12/12)."})
        enviado = edge.corpos[0]["dados"]["mensagens"]
        tudo = " ".join(m["content"] for m in enviado)
        self.assertIn("vídeo da proposta", tudo, "a Edge recebeu o video mandado antes")
        self.assertIn("Grafica A3", tudo, "e as notas da ficha")
        self.assertIn("nao perguntes com quem estas a falar", tudo)
        self.assertEqual(enviado[-1]["role"], "user")
        self.assertIn("consegue pôr o logo?", enviado[-1]["content"])
        self.assertLess(enviado[-1]["content"].index("vídeo da proposta"), enviado[-1]["content"].index("consegue pôr o logo?"))
        self.assertEqual(r["acao"], "responder")
        self.assertIn("logo", r["textos"][0])
        self.assertNotIn("com quem estou a falar", r["textos"][0].lower())

    def test_desconhecido_sem_historia_pode_ser_perguntado(self):
        edge = FalsaEdge("Olá! Com quem estou a falar?")
        with mock.patch.object(voz_cerebro, "supa", SupaVoz()), mock.patch.object(voz_cerebro.urllib.request, "urlopen", edge), \
                mock.patch.object(voz_cerebro, "historico", return_value=[]):
            r = voz_cerebro.responder("351961111111", "olá", ficha={"papel": "desconhecido"})
        self.assertIn("Com quem estou a falar", r["textos"][0])


class G_Propaganda(unittest.TestCase):
    MOTAS = ("Bom dia! Vendo motas usadas e novas no Fundão, preços desde 1500€, financiamento e retoma. "
             "Temos entrega imediata.")

    def test_reconhece_venda_de_fora(self):
        self.assertTrue(propaganda.e_propaganda(self.MOTAS, 13, "desconhecido", {}))

    def test_quem_quer_entrar_na_bora_nao_e_propaganda(self):
        self.assertFalse(propaganda.e_propaganda("Quero pôr o meu restaurante na Bora, envio o menu com preços 8€", 5, "desconhecido", {}))
        self.assertFalse(propaganda.e_propaganda(self.MOTAS, 13, "parceiro", {}))
        self.assertFalse(propaganda.e_propaganda(self.MOTAS, 13, "desconhecido", {"supabase_user_id": "u1"}))

    def test_resposta_curta_e_danilo_com_3_fotos(self):
        pasta = tempfile.mkdtemp()
        fotos = []
        for i in range(13):
            p = os.path.join(pasta, "f%02d.jpg" % i)
            open(p, "wb").write(b"\xff\xd8foto" + bytes([i]))
            fotos.append(p)
        edge = FalsaEdge("nao devia ser chamada")
        supa = SupaVoz({"papel": "desconhecido"})
        ficha = {"papel": "desconhecido", "nome": "Eduardo Mello", "nome_fonte": "danilo"}
        with mock.patch.object(voz_cerebro, "supa", supa), mock.patch.object(voz_cerebro.urllib.request, "urlopen", edge):
            r = voz_cerebro.responder("351933232885", self.MOTAS, ficha=ficha, imagens=fotos, contexto=[])
        self.assertEqual(edge.corpos, [], "propaganda nao gasta o cerebro")
        self.assertEqual(r["textos"], [propaganda.RESPOSTA])
        self.assertLess(len(r["textos"][0]), 120)
        self.assertNotIn("equipa", r["textos"][0].lower())
        (tabela, linha), = supa.inserts
        self.assertEqual(tabela, "porteiro_entrada")
        self.assertEqual(len(linha["anexos"]), 3)
        self.assertIn("+10 fotos", linha["texto"])
        self.assertIn("Eduardo Mello (351933232885)", linha["texto"])
        self.assertNotIn("Brasileiros", linha["texto"])
        self.assertEqual(linha["texto"].count("\n"), 0, "uma linha so")


class E_Imagem(unittest.TestCase):
    def test_descricao_cortada_fica_em_frases_completas(self):
        self.assertEqual(transcricao.limpar_descricao("É uma foto de uma mota azul. A imagem é uma **"), "É uma foto de uma mota azul.")
        self.assertNotIn("*", transcricao.limpar_descricao("**Talão** do Continente com total de 12,40 €."))

    def test_pede_tokens_que_chegam(self):
        corpo = {}

        def falso(req, timeout=None):
            corpo.update(json.loads(req.data.decode("utf-8")))
            return io.BytesIO(json.dumps({"candidates": [{"finishReason": "STOP", "content": {"parts": [
                {"text": "pensei", "thought": True}, {"text": "Foto de uma mota azul à venda num stand."}]}}]}).encode())
        p = tempfile.mktemp(suffix=".jpg")
        open(p, "wb").write(b"\xff\xd8x")
        with mock.patch.dict(transcricao.supa.ENV, {"GEMINI_API_KEY": "k"}), mock.patch.object(transcricao.urllib.request, "urlopen", falso):
            desc, erro = transcricao.ver_imagem(p)
        self.assertGreaterEqual(corpo["generationConfig"]["maxOutputTokens"], 1024)
        self.assertEqual(desc, "Foto de uma mota azul à venda num stand.")
        self.assertIsNone(erro)


class G_Porteiro(unittest.TestCase):
    def test_no_maximo_3_fotos(self):
        import porteiro
        fich = [("f%d.jpg" % i, b"x") for i in range(13)]
        texto, f2, cru = porteiro.limitar_fotos("Propaganda de fora: Eduardo Mello", fich, ("sendMediaGroup", "x", b""))
        self.assertEqual(len(f2), 3)
        self.assertIn("+10 fotos", texto)
        self.assertIsNone(cru, "o grupo de 13 ja nao vai cru")
        t, f3, c3 = porteiro.limitar_fotos("so texto", [("a.jpg", b"x")], None)
        self.assertEqual((t, len(f3)), ("so texto", 1))

    def test_ensaio_com_13_fotos(self):
        import porteiro
        with mock.patch.object(porteiro, "registar"):
            r = porteiro.telegram_danilo("Propaganda de fora", "RESULTADO", "whatsapp-bora",
                                         ficheiros=[("f%d.jpg" % i, b"x") for i in range(13)], ensaio=True)
        self.assertEqual(r["anexos"], 3)


class Base64(unittest.TestCase):
    def test_anexos_lidos(self):
        p = tempfile.mktemp(suffix=".jpg")
        open(p, "wb").write(b"abc")
        self.assertEqual(propaganda.anexos([p])[0]["b64"], base64.b64encode(b"abc").decode())


if __name__ == "__main__":
    unittest.main()
