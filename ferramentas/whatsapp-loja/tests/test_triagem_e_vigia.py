# -*- coding: utf-8 -*-
"""Provas da missao whatsapp-definitivo-2026-12-20, fase A (A1 respostas perdidas, A2 triagem, A4 vigia dos 2 minutos).
Sem rede: Supabase, Telegram e Edge sao falsos.  python -m unittest discover -s ferramentas/whatsapp-loja/tests"""
import os
import sys
import time
import json
import unittest
from unittest import mock

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(AQUI))

import servidor_cerebro as S  # noqa: E402
from cerebro import agente, fichas, triagem  # noqa: E402

CLIENTE = "351912345678"
PREST = {"area": "limpeza", "areas": ["limpeza"], "nome": "Leonora Teste", "estado": "approved", "id": "c1"}
AUDIO_TRABALHO = "[áudio transcrito] E aí, boa tarde. Não me falou mais nada daquele trabalho lá, estou precisando"


class A2_Triagem(unittest.TestCase):
    def decidir(self, msg, quem="desconhecido", prestador=None, ficha=None, **k):
        self.f = ficha if ficha is not None else {"extra": {}}
        return triagem.decidir(CLIENTE, msg, self.f, {"papel": quem}, prestador, **k)

    def test_prestadora_com_assunto_de_trabalho_vai_para_a_equipa(self):
        t = self.decidir(AUDIO_TRABALHO, quem="cliente", prestador=PREST)
        self.assertEqual(t["tipo"], "prestador")
        self.assertIn("Leonora", t["textos"][0])
        self.assertIn("equipa", t["textos"][0])
        self.assertNotIn("lista", t["textos"][0].lower())
        self.assertIn("limpeza", t["telegram"])
        self.assertIn("daquele trabalho", t["telegram"])

    def test_prestadora_nao_ouve_a_mesma_frase_a_cada_bolha(self):
        self.decidir(AUDIO_TRABALHO, prestador=PREST)
        t = self.decidir("e a morada de amanhã?", prestador=PREST, ficha=self.f)
        self.assertEqual(t["textos"], [])
        self.assertTrue(t["telegram"], "a equipa continua a receber cada mensagem")

    def test_prestadora_a_comprar_e_cliente(self):
        self.assertIsNone(self.decidir("Olá, queria encomendar uma pizza", quem="cliente", prestador=PREST))
        self.assertIsNotNone(self.decidir("Preciso de saber a morada da limpeza", prestador=PREST))

    def test_conhecidos_seguem_o_caminho_de_sempre(self):
        for papel in ("cliente", "estafeta", "parceiro", "dono"):
            self.assertIsNone(self.decidir("Olá", quem=papel), papel)

    def test_desconhecido_que_so_cumprimenta_leva_a_pergunta(self):
        t = self.decidir("Olá boa tarde")
        self.assertEqual(t["tipo"], "pergunta")
        self.assertIn(triagem.TXT_PERGUNTA, t["textos"][0])
        self.assertLess(len(t["textos"][0]), 160)

    def test_desconhecido_que_ja_diz_ao_que_vem_nao_leva_pergunta(self):
        for m in ("Quero mandar vir kebabe", "quero trabalhar convosco", "tenho um problema com o pagamento",
                  "queria pôr a minha loja na Bora", "[imagem: cartaz de uma gráfica]"):
            self.assertIsNone(self.decidir(m), m)

    def test_resposta_a_pergunta_vira_frase_inteira(self):
        for resposta, frase in (("1", "compras"), ("para trabalhar", "trabalhar"), ("3", "loja"), ("outro assunto", "outro"), ("Fazer um pedido", "compras")):
            self.decidir("Olá")
            t = self.decidir(resposta, ficha=self.f)
            self.assertIn(frase, t["msg"], resposta)
        self.decidir("Olá")
        self.assertIsNone(self.decidir("Queria saber se entregam em Gouveia", ficha=self.f))

    def test_quem_ja_falou_connosco_nao_leva_a_pergunta(self):
        self.assertIsNone(self.decidir("Olá", ficha={"extra": {}, "ultima_resposta_bot_em": "2026-12-10T10:00:00+00:00"}))

    def test_pessoal_uma_frase_e_mais_nada(self):
        f = {"extra": {}, "papel": "pessoal"}
        t = self.decidir("Oi, vens jantar?", quem="amigo", ficha=f, nome_guardado="Ana")
        self.assertEqual(t["textos"], [triagem.TXT_PESSOAL])
        self.assertIn("vens jantar", t["telegram"])
        t2 = self.decidir("??", quem="amigo", ficha=f, nome_guardado="Ana")
        self.assertEqual(t2["textos"], [])
        self.assertIn("??", t2["telegram"])

    def test_contacto_guardado_que_quer_comprar_segue_para_a_venda(self):
        self.assertIsNone(self.decidir("quero encomendar 60 ovos", quem="amigo", nome_guardado="Maria Cliente"))

    def test_desconhecido_guardado_com_nome_nunca_e_pessoal(self):
        # 20/12 20:38: 351900000662 guardado como 'Cliente Ensaio' disse 'Olá' e ficou pessoal; tudo o resto calado
        t = self.decidir("Olá", quem="amigo", nome_guardado="Cliente Ensaio")
        self.assertEqual(t["tipo"], "pergunta")
        self.assertIn("pedido", t["textos"][0])

    def test_compra_ou_queixa_sai_do_silencio_mesmo_pessoal(self):
        f = {"extra": {}, "papel": "pessoal"}
        for m in ("quero ovos", "faltou uma coisa no meu pedido", "quero encomendar uma pizza"):
            self.assertIsNone(self.decidir(m, quem="amigo", ficha=f, nome_guardado="Ana"), m)

    def test_quem_pede_o_danilo_e_pessoal(self):
        t = self.decidir("Boa noite, queria falar com o Danilo")
        self.assertEqual(t["tipo"], "pessoal")

    def test_procura_compara_os_nove_digitos(self):
        pedidos = []

        def select(tabela, **p):
            pedidos.append((tabela, p["phone"]))
            return {"cleaners": [{"id": "x", "name": "Outra", "phone": "+351 999 345 678", "approval_status": "approved"}],
                    "washers": [{"id": "y", "name": "Certa", "phone": "912 345 678", "approval_status": "approved"}]}.get(tabela, [])
        with mock.patch.object(triagem.supa, "select", select):
            p = triagem.procurar_prestador(CLIENTE)
        self.assertEqual((p["nome"], p["areas"]), ("Certa", ["lavagem de carros"]))
        self.assertEqual(pedidos[0][1], "ilike.*912*345*678*")

    def test_base_em_baixo_nao_trava_o_atendimento(self):
        with mock.patch.object(agente.supa, "rpc", side_effect=RuntimeError("sem rede")):
            self.assertEqual(agente._triar(CLIENTE, "Olá", {}, {}, False, lambda o: None), ("Olá", None))


class BaseVigia(unittest.TestCase):
    def setUp(self):
        self.reg, self.tg, self.emit = [], [], []
        self.ficha = {"numero": CLIENTE, "extra": {}, "bot_pausado": True}

        def emitir(numero, texto, motivo, *a, **k):
            self.emit.append((numero, texto, motivo))
            return "id-1"
        self.p = [mock.patch.object(S, "registar", self.reg.append),
                  mock.patch.object(S, "avisar", lambda t: self.tg.append(t) or True),
                  mock.patch.object(S, "envio_desligado", return_value=False),
                  mock.patch.object(S, "supa", mock.MagicMock()),
                  mock.patch.object(S, "emitir_e_registar", emitir),
                  mock.patch.object(S.fichas, "carregar", lambda n: self.ficha),
                  mock.patch.object(S.fichas, "guardar", lambda f: f),
                  mock.patch.object(S.threading, "Thread", FioJa)]
        for x in self.p:
            x.start()
        for d in (S._em_voo, S._espera, S._avisos_vigia, S._reenviados, S._ultima_entrada):
            d.clear()
        S._saida.clear()

    def tearDown(self):
        mock.patch.stopall()
        S._saida.clear()
        S._em_voo.clear()
        S._espera.clear()

    def chega(self, texto="Quero mandar vir kebabe", ha=0, **k):
        S.espera_entrada(CLIENTE, dict({"msg_id": "ABC", "tipo": "texto", "texto": texto}, **k))
        S._espera[CLIENTE]["desde"] -= ha


class FioJa:
    """threading.Thread que corre logo, para as provas nao dependerem do relogio."""

    def __init__(self, target=None, args=(), daemon=None, **k):
        self.t, self.a = target, args

    def start(self):
        self.t(*self.a)


class A4_Vigia(BaseVigia):
    def test_respondida_no_ecra_nao_ha_alarme(self):
        self.chega(ha=300)
        S.espera_decidida(CLIENTE, {"acao": "responder"}, ["x"], {"textos": ["oi"]})
        S.espera_respondida(CLIENTE)
        S.vigia_sem_resposta(time.time())
        self.assertEqual((self.tg, S._espera), ([], {}))

    def test_dois_minutos_na_fila_da_um_alarme_so(self):
        self.chega(ha=119)
        S.espera_decidida(CLIENTE, {"acao": "responder"}, ["x"], {"textos": ["oi"]})
        S.vigia_sem_resposta(time.time())
        self.assertEqual(self.tg, [])
        S.vigia_sem_resposta(time.time() + 5)
        S.vigia_sem_resposta(time.time() + 25)
        self.assertEqual(len(self.tg), 1)
        self.assertIn("kebabe", self.tg[0])

    def test_caso_de_19_12_abertura_a_mao_e_ninguem_volta(self):
        """962111490: 'Sim em que posso ajudar?' a mao, a cliente pede kebabe e ficou 24 h sem resposta."""
        self.ficha["extra"] = {"mao": {"texto": "Olá! Sim em que posso ajudar?"}}
        self.chega()
        b = {"textos": ["Quero mandar vir kebabe"], "msg_ids": ["ABC"]}
        S.espera_decidida(CLIENTE, {"acao": "silencio-pausado"}, [], b)
        with mock.patch.object(S, "_decidir_e_enviar") as dec:
            S.vigia_sem_resposta(time.time() + 130)
            self.assertEqual(len(self.tg), 1)
            dec.assert_not_called()
            S.vigia_sem_resposta(time.time() + 310)
            dec.assert_called_once()
            self.assertTrue(dec.call_args[0][1]["repetida"])
        self.assertFalse(self.ficha["bot_pausado"])

    def test_caso_de_17_12_assunto_da_equipa_nao_se_contradiz(self):
        self.ficha["extra"] = {"mao": {"texto": "Às 9:00 eu não consigo, vou estar disponível a partir das 9:15"}}
        self.chega("Dá certo?")
        S.espera_decidida(CLIENTE, {"acao": "silencio-pausado"}, [], {"textos": ["Dá certo?"]})
        with mock.patch.object(S, "_decidir_e_enviar") as dec:
            S.vigia_sem_resposta(time.time() + 310)
            dec.assert_not_called()
        self.assertEqual([e[1] for e in self.emit], [S.TXT_EQUIPA])
        self.assertTrue(self.ficha["bot_pausado"], "a conversa continua a ser da equipa")

    def test_conversa_assumida_so_avisa(self):
        self.ficha["assumido_por_danilo"] = True
        self.chega(ha=400)
        S.espera_decidida(CLIENTE, {"acao": "silencio-pausado"}, [], {"textos": ["oi, preciso de falar"]})
        S.vigia_sem_resposta(time.time())
        self.assertEqual((len(self.tg), self.emit), (1, []))

    def test_ok_obrigado_numa_conversa_da_equipa_nao_toca(self):
        self.chega("Ok obrigado", ha=400)
        S.espera_decidida(CLIENTE, {"acao": "silencio-pausado"}, [], {"textos": ["Ok obrigado"]})
        self.assertEqual(S._espera, {})

    def test_resposta_travada_a_saida_nao_deixa_a_pessoa_sem_nada(self):
        self.chega(ha=130)
        S.espera_decidida(CLIENTE, {"acao": "responder"}, [None], {"textos": ["oi"], "msg_ids": ["ABC"]})
        S.vigia_sem_resposta(time.time())
        self.assertEqual([e[1] for e in self.emit], [S.TXT_EQUIPA])

    def test_prova_nao_incomoda_o_dono(self):
        self.chega(ha=130, msg_id="prova-1")
        S.vigia_sem_resposta(time.time())
        self.assertEqual(self.tg, [])
        self.assertTrue(any(r.get("evento") == "vigia-alarme" for r in self.reg))

    def test_conversa_saltada_de_pessoa_avisa_e_de_grupo_nao(self):
        base = "sem numero (grupo ou contacto sem numero legivel), salto 30 min "
        self.assertTrue(S.conversa_saltada(base + "Claudio Estafeta A"))
        self.assertEqual(len(self.tg), 1)
        for n in ("Brasileiros na Guarda", "Muse", "Meta for Business", "Comunidade Africana na Guarda", "Marketing, vendas e propaganda Guarda"):
            self.assertFalse(S.conversa_saltada(base + n), n)
        S.conversa_saltada(base + "Claudio Estafeta A")
        self.assertEqual(len(self.tg), 1, "uma vez por 6 horas")


class A1_EmVoo(BaseVigia):
    def item(self, **k):
        return dict({"id": "m1", "numero": CLIENTE, "texto": "Boa noite!", "motivo": "responder", "tipo": "texto"}, **k)

    def test_sem_confirmacao_volta_a_fila_uma_vez_como_reenvio(self):
        S._em_voo["m1"] = {"item": self.item(), "t": time.time() - 200}
        S.conferir_em_voo(time.time())
        self.assertEqual([(x["id"], x["motivo"]) for x in S._saida], [("m1", "reenvio:sem-confirmacao")])
        it = S._saida.pop()
        S._em_voo["m1"] = {"item": it, "t": time.time() - 200}
        S.conferir_em_voo(time.time())
        self.assertEqual(S._saida, [])
        self.assertEqual(len(self.tg), 1, "a segunda vez e alarme")

    def test_ainda_a_tempo_nao_mexe(self):
        S._em_voo["m1"] = {"item": self.item(), "t": time.time() - 20}
        S.conferir_em_voo(time.time())
        self.assertEqual((S._saida, list(S._em_voo)), ([], ["m1"]))

    def test_se_a_pessoa_ja_escreveu_outra_vez_nao_repete(self):
        S._em_voo["m1"] = {"item": self.item(), "t": time.time() - 200}
        S._ultima_entrada[CLIENTE] = time.time() - 10
        S.conferir_em_voo(time.time())
        self.assertEqual(S._saida, [])


class A1_FalhouFalso(BaseVigia):
    def test_bolha_lida_mais_tarde_vale_como_enviada(self):
        S.supa.select.return_value = [{"msg_id": "m7", "texto": "Olá Teste! 👋 O que precisas?\n1 Mercado"}]
        self.assertTrue(S.confirmar_pela_conversa(CLIENTE, "Olá Teste!  O que precisas?1 Mercado", "WA1"))
        patch = S.supa.update.call_args[0][1]
        self.assertEqual((patch["enviada"], patch["entrega_estado"], patch["msg_id_saida"]), (True, "visto", "WA1"))
        S.supa.update.reset_mock()
        self.assertFalse(S.confirmar_pela_conversa(CLIENTE, "Outra coisa qualquer", "WA2"))
        S.supa.update.assert_not_called()


class A1_Decisao(unittest.TestCase):
    def test_linha_de_entrada_diz_o_que_se_decidiu(self):
        linhas = []
        with mock.patch.object(agente.supa, "insert", lambda t, ln, devolve=True: linhas.append(ln)):
            agente.registar_mensagens({"numero": CLIENTE, "textos": ["oi"], "msg_ids": ["A"]}, {"acao": "silencio-pausado"})
            agente.registar_mensagens({"numero": CLIENTE, "textos": ["oi"], "msg_ids": ["A"], "repetida": True},
                                      {"acao": "responder", "caminho": "voz-cerebro", "textos": ["Olá"]}, ids_saida=["s1"])
        self.assertEqual(linhas[0]["decisao"], "silencio-pausado")
        self.assertEqual([ln["direcao"] for ln in linhas], ["entrada", "saida"])


class A1_NuncaRepetir(BaseVigia):
    def setUp(self):
        super().setUp()
        S._ultima_saida.clear()
        S._ultima_entrada.clear()
        S.supa.um.return_value = None

    def test_mesma_frase_sem_a_pessoa_escrever_nao_sai(self):
        self.assertEqual(S._sem_repetir(CLIENTE, "Juntei 1x Ovos ✅", "responder"), "Juntei 1x Ovos ✅")
        self.assertIsNone(S._sem_repetir(CLIENTE, "Juntei 1x Ovos ✅", "responder"))

    def test_se_a_pessoa_escreveu_recebe_outra_frase(self):
        t = "Não encontrei isso na Ovos Fulfaro."
        S._sem_repetir(CLIENTE, t, "responder")
        S._ultima_entrada[CLIENTE] = S.time.time() + 1
        self.assertEqual(S._sem_repetir(CLIENTE, t, "responder"), S.TXT_NAO_PERCEBI)
        S._ultima_entrada[CLIENTE] = S.time.time() + 2
        self.assertEqual(S._sem_repetir(CLIENTE, "Outra coisa", "responder"), "Outra coisa")
        self.assertEqual(S._sem_repetir(CLIENTE, t, "responder"), t)

    def test_depois_de_reiniciar_le_a_ultima_da_base(self):
        S.supa.um.return_value = {"texto": "Olá! O que precisas?", "created_at": S.datetime.datetime.now(S.datetime.timezone.utc).isoformat()}
        self.assertIsNone(S._sem_repetir(CLIENTE, "Olá! O que precisas?", "responder"))
        self.assertEqual(S.supa.um.call_args.kwargs["porta"], "neq.prova")   # os ensaios nao contam

    def test_reenvio_passa_porque_a_extensao_confere_no_ecra(self):
        S._sem_repetir(CLIENTE, "Olá", "responder")
        self.assertEqual(S._sem_repetir(CLIENTE, "Olá", "reenvio:sem bolha"), "Olá")


class A3_QueixaEHistorico(unittest.TestCase):
    def test_queixa_vai_para_a_equipa(self):
        from cerebro import vendas
        for t in ("o meu pedido de ontem veio errado", "faltou a bebida", "cobraram-me duas vezes", "isto é uma vergonha", "quero o reembolso"):
            self.assertTrue(vendas.queixa("351900000001", t), t)
        for t in ("vocês têm estacionamento?", "é tudo", "Duplicou", "a entrega é até que horas?", "quero café frio", "a loja está aberta?"):
            self.assertFalse(vendas.queixa("351900000001", t), t)

    def test_ensaios_fora_da_conversa_real_e_contam_no_ensaio(self):
        from unittest import mock
        from cerebro import voz_cerebro as v
        linhas = [{"direcao": "saida", "texto": "Até às 20h", "enviada": False, "porta": "prova"},
                  {"direcao": "entrada", "texto": "até que horas?", "porta": "prova"},
                  {"direcao": "entrada", "texto": "Olá", "porta": "pc-extensao"}]
        with mock.patch.object(v.supa, "select", return_value=linhas):
            self.assertEqual(v.historico("351900000001"), [["user", "Olá"]])
            self.assertEqual(v.historico("351900000001", prova=True), [["user", "Olá\naté que horas?"], ["assistant", "Até às 20h"]])


class A3_VendeAqui(unittest.TestCase):
    def test_link_da_loja_nao_sai(self):
        from cerebro import voz_cerebro as v
        r = "A entrega é até às 20:00.\n\nPara encomendar, faça o pedido na app: https://app.boraguarda.com/#/loja/ovos-frescos-guarda"
        t = v.vender_aqui(r, "a entrega é até que horas?")
        self.assertNotIn("boraguarda", t)
        self.assertIn("até às 20:00", t)
        self.assertIn(v.PEDE_AQUI, t)
        self.assertEqual(v.vender_aqui(r, "manda-me o link da loja"), r)
        self.assertEqual(v.vender_aqui("Até às 20:00.", "que horas?"), "Até às 20:00.")


class A2_Nome(unittest.TestCase):
    def test_so_nome_de_pessoa(self):
        from cerebro import fichas
        for n in ("Teste Bora", "teste", "Cliente", "user123", "351931992662", "", None):
            self.assertIsNone(fichas.nome_de_pessoa(n), n)
        for n in ("Fátima Ricardo", "Danilo", "José"):
            self.assertEqual(fichas.nome_de_pessoa(n), n)


if __name__ == "__main__":
    unittest.main()
