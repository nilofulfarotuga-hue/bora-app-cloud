# -*- coding: utf-8 -*-
"""Testes de cerebro.tarefas.pedidos_atrasados (missao robo-agendado-sem-atraso, 14/12/2026).

Sem rede: o Supabase e o relogio sao trocados por falsos. Correr (PC ou nuvem), dentro de ferramentas/whatsapp-loja:
    python -m unittest -v tests.test_pedidos_atrasados
"""
import datetime
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from cerebro import tarefas  # noqa: E402

AGORA = datetime.datetime(2026, 12, 14, 12, 28, tzinfo=datetime.timezone.utc)


def _ha(minutos):
    return (AGORA - datetime.timedelta(minutes=minutos)).isoformat()


class PedidosAtrasadosTest(unittest.TestCase):
    def setUp(self):
        fd, self.avisados = tempfile.mkstemp(suffix=".json")
        os.close(fd)
        os.remove(self.avisados)

    def tearDown(self):
        if os.path.exists(self.avisados):
            os.remove(self.avisados)

    def _correr(self, rows, media_min=45):
        with mock.patch.object(tarefas, "AVISADOS", self.avisados), \
                mock.patch.object(tarefas, "_agora", return_value=AGORA), \
                mock.patch.object(tarefas.supa, "select", return_value=rows) as sel:
            out = tarefas.pedidos_atrasados(media_min)
        params = sel.call_args.kwargs
        self.assertIn("scheduled_for", params["select"])
        self.assertIn("scheduled_for.gte.", params["or"])
        return [o["id"] for o in out]

    def test_agendado_para_daqui_a_2_dias_nao_avisa(self):
        # o caso da Ines (9feddd0d, Ovos Fulfaro): feito ha 3 h, marcado para 16/12 as 14:00
        rows = [{"id": "9feddd0d-agendado", "status": "created", "created_at": _ha(180),
                 "scheduled_for": "2026-12-16T14:00:00+00:00", "client_phone": "351910000001",
                 "vendor_name": "Ovos Fulfaro"}]
        self.assertEqual(self._correr(rows), [])

    def test_agendado_dentro_da_janela_nao_avisa(self):
        # 23/12/2026: scheduled_for e o inicio da janela (14-16h); 15 min depois ainda esta dentro dela.
        rows = [{"id": "agendado-na-janela", "status": "created", "created_at": _ha(2 * 24 * 60),
                 "scheduled_for": _ha(15), "client_phone": "351910000002", "vendor_name": "Ovos Fulfaro"}]
        self.assertEqual(self._correr(rows), [])

    def test_agendado_depois_do_fim_da_janela_avisa(self):
        rows = [{"id": "agendado-passou", "status": "created", "created_at": _ha(2 * 24 * 60),
                 "scheduled_for": _ha(135), "client_phone": "351910000002", "vendor_name": "Ovos Fulfaro"}]
        self.assertEqual(self._correr(rows), ["agendado-passou"])

    def test_pedido_normal_acima_da_media_avisa(self):
        rows = [{"id": "normal-atrasado", "status": "preparing", "created_at": _ha(60),
                 "client_phone": "351910000003", "vendor_name": "Loja"}]
        self.assertEqual(self._correr(rows), ["normal-atrasado"])


if __name__ == "__main__":
    unittest.main()
