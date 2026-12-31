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

    def _correr(self, rows, media_min=45, promessas=(), janelas=()):
        with mock.patch.object(tarefas, "AVISADOS", self.avisados), \
                mock.patch.object(tarefas, "_agora", return_value=AGORA), \
                mock.patch.object(tarefas.supa, "select",
                                  side_effect=lambda t, **k: {"orders": rows, "pedido_entrega_semanal": list(janelas)}.get(
                                      t, list(promessas))) as sel:
            out = tarefas.pedidos_atrasados(media_min)
        params = sel.call_args_list[0].kwargs
        self.assertIn("scheduled_for", params["select"])
        self.assertIn("scheduled_for.gte.", params["or"])
        return [o["id"] for o in out]

    def test_agendado_para_daqui_a_2_dias_nao_avisa(self):
        # o caso da Ines (9feddd0d, Ovos Fulfaro): feito ha 3 h, marcado para 16/12 as 14:00
        rows = [{"id": "9feddd0d-agendado", "status": "created", "created_at": _ha(180),
                 "scheduled_for": "2026-12-16T14:00:00+00:00", "client_phone": "351910000001",
                 "vendor_name": "Ovos Fulfaro"}]
        self.assertEqual(self._correr(rows), [])

    def test_agendado_sem_fim_gravado_conta_meia_hora_de_horario(self):
        rows = [{"id": "agendado-passou", "status": "onTheWay", "created_at": _ha(2 * 24 * 60),
                 "scheduled_for": _ha(39), "client_phone": "351910000002", "vendor_name": "Restaurante"}]
        self.assertEqual(self._correr(rows), [])
        rows[0]["scheduled_for"] = _ha(41)
        self.assertEqual(self._correr(rows), ["agendado-passou"])

    def test_dentro_do_horario_escolhido_nunca_avisa(self):
        # caso da Sonia, 30/12: ovos das 18h as 20h, a caminho as 18:10, aviso errado as 18:11
        def ovos(inicio, fim):
            p = {"id": "ovos", "status": "onTheWay", "created_at": _ha(240), "scheduled_for": _ha(inicio),
                 "client_phone": "351910000005", "vendor_name": "Ovos Fulfaro"}
            return self._correr([p], janelas=[{"order_id": "ovos", "fim": _ha(fim)}])
        self.assertEqual(ovos(11, -109), [])
        self.assertEqual(ovos(119, -1), [])
        self.assertEqual(ovos(129, 9), [])
        self.assertEqual(ovos(131, 11), ["ovos"])

    def test_sem_hora_nenhuma_so_depois_de_uma_hora(self):
        rows = [{"id": "normal-atrasado", "status": "onTheWay", "created_at": _ha(70),
                 "client_phone": "351910000003", "vendor_name": "Loja"}]
        self.assertEqual(self._correr(rows), ["normal-atrasado"])

    def _pedido(self, **k):
        return dict({"id": "p", "status": "preparing", "created_at": _ha(40), "accepted_at": _ha(39),
                     "client_phone": "351910000004", "vendor_name": "Loja"}, **k)

    def test_dentro_da_hora_prometida_nao_avisa(self):
        # 27/12: feito ha 40 min, loja com 30 de preparo, prometido ate 65 min
        p = self._pedido(prep_time_minutes=30, status="onTheWay")
        self.assertEqual(self._correr([p], 35, [{"order_id": "p", "prometido_ate_mostrado": _ha(-25)}]), [])

    def test_passou_da_hora_prometida_avisa(self):
        p = self._pedido(created_at=_ha(75), accepted_at=_ha(74), prep_time_minutes=30, status="onTheWay")
        self.assertEqual(self._correr([p], 35, [{"order_id": "p", "prometido_ate_mostrado": _ha(6)}]), ["p"])

    def test_loja_pediu_mais_tempo_do_que_a_promessa(self):
        # 19/12: loja marcou 60 min e o aviso saia aos 38
        p = self._pedido(prep_time_minutes=60, status="onTheWay")
        self.assertEqual(self._correr([p], 35), [])

    def test_enquanto_a_loja_prepara_nunca_avisa(self):
        # regra do Danilo, 27/12 20:16: "e so se depois que ficou pronto o pedido e atrasar o tempo de entrega"
        for estado in ("created", "preparing", "callingDriver", "driverAccepted"):
            p = self._pedido(created_at=_ha(200), accepted_at=_ha(199), prep_time_minutes=30, status=estado)
            self.assertEqual(self._correr([p], 35, [{"order_id": "p", "prometido_ate_mostrado": _ha(100)}]), [])

    def test_sem_ler_promessas_nao_avisa(self):
        def falha(t, **k):
            if t == "orders":
                return [self._pedido(created_at=_ha(200), accepted_at=_ha(199), status="onTheWay")]
            raise RuntimeError("sem rede")
        with mock.patch.object(tarefas, "AVISADOS", self.avisados), \
                mock.patch.object(tarefas, "_agora", return_value=AGORA), \
                mock.patch.object(tarefas.supa, "select", side_effect=falha):
            self.assertEqual(tarefas.pedidos_atrasados(45), [])


if __name__ == "__main__":
    unittest.main()
