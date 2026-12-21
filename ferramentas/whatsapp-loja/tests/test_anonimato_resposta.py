# -*- coding: utf-8 -*-
"""15/12/2026: a resposta a um parceiro com o nome do dono era travada em silencio e nunca saia."""
import os
import sys
import unittest
from unittest import mock

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(AQUI))

import servidor_cerebro as S  # noqa: E402
from cerebro import verdades  # noqa: E402

CASO = ("Bom dia! Claro, não há pressa nenhuma: pense com calma e depois das festas voltamos a falar. "
        "Já deixei a sua mensagem ao Danilo 😊")


class SemNomeDoDono(unittest.TestCase):
    def test_tira_so_a_frase(self):
        t, m = verdades.sem_nome_do_dono("Vou pensar, obrigada", CASO)
        self.assertEqual(t, "Bom dia! Claro, não há pressa nenhuma: pense com calma e depois das festas voltamos a falar.")
        self.assertEqual(m, "nome-do-dono:frase-tirada")

    def test_sem_nome_fica_igual(self):
        self.assertEqual(verdades.sem_nome_do_dono("oi", "Bom dia!\n\n• A\n• B"), ("Bom dia!\n\n• A\n• B", None))

    def test_so_sobra_saudacao_ou_pergunta_pelo_dono(self):
        for msg, texto in (("ok", "Bom dia! O Danilo já lhe liga."), ("Quem é o dono?", "Boa pergunta, conto-lhe tudo já a seguir. O dono é o Danilo.")):
            t, m = verdades.sem_nome_do_dono(msg, texto)
            self.assertTrue(t and m)
            self.assertIsNone(verdades.RE_DONO.search(t), t)

    def _processar(self, numero):
        saidas, linhas = [], []
        with mock.patch.object(S, "_buffer", {numero: {"x": 1}}), \
             mock.patch.object(S, "_evento_de", return_value={"numero": numero, "textos": ["obrigada"], "msg_ids": ["x"]}), \
             mock.patch.object(S.agente, "atender", return_value={"acao": "responder", "textos": [CASO]}), \
             mock.patch.object(S.agente, "registar_mensagens", side_effect=lambda e, d, **k: linhas.append((d["textos"], k["ids_saida"]))), \
             mock.patch.object(S, "registar"), \
             mock.patch.object(S, "emitir", side_effect=lambda n, t, m, audio=None: saidas.append(t) or "id1"):
            S._processar(numero)
        return saidas, linhas

    def test_processar_envia_e_regista_o_texto_limpo(self):
        saidas, linhas = self._processar("351912345678")
        self.assertEqual(len(saidas), 1)
        self.assertNotIn("Danilo", saidas[0])
        self.assertEqual(linhas, [([saidas[0]], ["id1"])])

    def test_para_o_proprio_dono_nao_se_mexe(self):
        saidas, _ = self._processar(S.DONO)
        self.assertEqual(saidas, [CASO])


if __name__ == "__main__":
    unittest.main()
