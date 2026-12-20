# -*- coding: utf-8 -*-
"""Fase B (20/12/2026): o fio da API oficial junta as mensagens seguidas, usa o mesmo cerebro e marca as entradas."""
import os
import sys
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from cerebro import cloud_api  # noqa: E402


def _iso(seg_atras):
    import datetime
    return (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=seg_atras)).isoformat()


class PorPessoa(unittest.TestCase):
    def test_so_passa_quem_ja_se_calou(self):
        linhas = [{"id": 2, "numero": "351900000001", "created_at": _iso(10)},
                  {"id": 1, "numero": "351900000001", "created_at": _iso(12)},
                  {"id": 3, "numero": "351900000002", "created_at": _iso(1)}]   # ainda a escrever
        p = cloud_api._por_pessoa(linhas)
        self.assertEqual(list(p), ["351900000001"])
        self.assertEqual([l["id"] for l in p["351900000001"]], [1, 2])          # por ordem de chegada


class TratarPessoa(unittest.TestCase):
    def test_mesmo_cerebro_interino_e_resposta(self):
        enviados, updates = [], []

        def fake_atender(ev, registar, emitir=None):
            self.assertEqual(ev["porta"], "cloud-api")
            self.assertEqual(ev["textos"], ["olá", "quero ovos"])
            emitir(ev["numero"], "Um momento, vou confirmar isso 🙂", "interino-escada")
            return {"acao": "responder", "caminho": "vendas-whatsapp:mais", "textos": ["Juntei 1x Ovos"], "modelo": "regras"}

        def fake_enviar(numero, textos, decisao=None, modelo=None, teste=False):
            enviados.append((numero, textos, decisao))
            return True, {"ok": True}

        with mock.patch.object(cloud_api.agente, "atender", fake_atender), \
                mock.patch.object(cloud_api.supa, "update", lambda t, patch, **f: updates.append((patch, f))):
            linhas = [{"id": 7, "msg_id": "wamid.1", "texto": "olá"}, {"id": 8, "msg_id": "wamid.2", "texto": "quero ovos"}]
            dec, ok = cloud_api.tratar_pessoa("351900000001", linhas, lambda o: None, enviar_fn=fake_enviar)
        self.assertTrue(ok)
        self.assertEqual(enviados[0][1], ["Um momento, vou confirmar isso 🙂"])
        self.assertEqual(enviados[1], ("351900000001", ["Juntei 1x Ovos"], "responder:vendas-whatsapp:mais"))
        # 1.o reclama so as por_responder, 2.o marca tratadas
        self.assertEqual(updates[0], ({"entrega_estado": "a_tratar"}, {"id": "in.(7,8)", "entrega_estado": "eq.por_responder"}))
        self.assertEqual(updates[1][0]["entrega_estado"], "tratada")

    def test_envio_falhado_fica_marcado(self):
        updates = []
        with mock.patch.object(cloud_api.agente, "atender", lambda ev, r, emitir=None: {"acao": "responder", "textos": ["x"]}), \
                mock.patch.object(cloud_api.supa, "update", lambda t, patch, **f: updates.append(patch)):
            _, ok = cloud_api.tratar_pessoa("351900000001", [{"id": 1, "texto": "oi"}], lambda o: None,
                                            enviar_fn=lambda *a, **k: (False, {"erro": "502 janela fechada"}))
        self.assertFalse(ok)
        self.assertEqual(updates[-1]["entrega_estado"], "falhou")
        self.assertIn("janela", updates[-1]["entrega_erro"])


if __name__ == "__main__":
    unittest.main()
