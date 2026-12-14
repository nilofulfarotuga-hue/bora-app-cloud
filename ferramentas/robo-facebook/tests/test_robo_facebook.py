# -*- coding: utf-8 -*-
"""Testes do robô da página (missão robo-facebook-2026-12-14). Nada sai da máquina: Supabase e Meta de brincar.

    python3 -m pytest ferramentas/robo-facebook/tests -q
"""
import json
import os
import sys
import tempfile
import urllib.parse

import pytest

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(AQUI))
import nucleo as N  # noqa: E402
import robo_vps as V  # noqa: E402

PAGINA = V.PAGINA_ID


# ----------------------------------------------------------------------------- Supabase de brincar
class SupaFalsa:
    """PostgREST em memória: chega para os filtros que o robô usa."""

    def __init__(self, cerebro=None, defs=None):
        self.t = {"redes_bora_mensagens": [], "e2e_log": [], "porteiro_entrada": [], "voz_definicoes": defs or []}
        self.seq = 0
        self.cerebro_resp = cerebro or (lambda dados: (200, {"texto": "Olá! Encomendas aqui: https://app.boraguarda.com/#/loja/ovos-frescos-guarda", "motor": "claude-haiku-5-5"}))
        self.cerebro_chamadas = []

    @staticmethod
    def _bate(linha, k, v):
        if k in ("select", "order", "limit"):
            return True
        val = linha.get(k)
        if v.startswith("eq."):
            return str(val) == v[3:] if not isinstance(val, bool) else str(val).lower() == v[3:]
        if v.startswith("in.("):
            itens = [x.strip('"') for x in v[4:-1].split(",")]
            return str(val) in itens
        if v.startswith("gte."):
            return val is not None and str(val) >= v[4:]
        if v.startswith("like."):
            return val is not None and str(val).startswith(v[5:].rstrip("*"))
        raise AssertionError("filtro não suportado %s=%s" % (k, v))

    def transporte(self, metodo, caminho, corpo=None, cab=None, timeout=20):
        if caminho.startswith("/functions/v1/voz-cerebro"):
            self.cerebro_chamadas.append(corpo)
            return self.cerebro_resp(corpo["dados"])
        tabela, _, q = caminho[len("/rest/v1/"):].partition("?")
        params = dict(urllib.parse.parse_qsl(q))
        linhas = self.t[tabela]
        if metodo == "GET":
            r = [x for x in linhas if all(self._bate(x, k, v) for k, v in params.items())]
            if params.get("order", "").endswith(".desc"):
                r = list(reversed(r))
            if "limit" in params:
                r = r[: int(params["limit"])]
            return 200, [dict(x) for x in r]
        if metodo == "POST":
            out = []
            for l in corpo:
                l = dict(l)
                if tabela == "redes_bora_mensagens":
                    if l.get("id_externo") and any(x["canal"] == l["canal"] and x["direcao"] == l["direcao"]
                                                   and x.get("id_externo") == l["id_externo"] for x in linhas):
                        if "ignore-duplicates" in (cab or {}).get("Prefer", ""):
                            continue
                        return 409, "duplicado"
                    self.seq += 1
                    l.setdefault("estado", "novo")
                    l.setdefault("tentativas", 0)
                    l.update(id=self.seq, criado_em=N.agora_iso() + "#%06d" % self.seq)
                linhas.append(l)
                out.append(dict(l))
            return 201, out
        if metodo == "PATCH":
            r = []
            for x in linhas:
                if all(self._bate(x, k, v) for k, v in params.items()):
                    x.update(corpo)
                    r.append(dict(x))
            return 200, r
        raise AssertionError(metodo)

    def sb(self):
        return N.Supa(url="http://x", chave="k", transporte=self.transporte)

    def msgs(self, **f):
        return [x for x in self.t["redes_bora_mensagens"] if all(x.get(k) == v for k, v in f.items())]


# ----------------------------------------------------------------------------- Meta de brincar
class MetaFalsa:
    def __init__(self):
        self.comentarios = []      # {id, from, message, created_time, respostas:[{from,message,id}]}
        self.publicados = {}       # id -> texto
        self.erro_seguinte = []    # lista de (status, corpo) a devolver nas próximas chamadas
        self.falhar_publicar = 0   # quantas publicações seguintes a Meta recusa
        self.chamadas = []
        self.conversas_erro = {"error": {"code": 10, "message": "Requires pages_messaging permission"}}

    def transporte(self, metodo, url, dados=None, timeout=25):
        self.chamadas.append((metodo, url))
        if self.erro_seguinte:
            return self.erro_seguinte.pop(0)
        caminho = url.split(V.GRAPH + "/", 1)[1].split("?")[0]
        if caminho == "debug_token":
            return 200, {"data": {"type": "PAGE", "app_id": "1598568711343805", "is_valid": True,
                                  "scopes": ["pages_read_engagement", "pages_manage_engagement", "pages_show_list"]}}
        if caminho == PAGINA:
            return 200, {"id": PAGINA, "name": "Bora App Guarda"}
        if caminho == PAGINA + "/feed":
            com = [{"id": c["id"], "from": c["from"], "message": c["message"], "created_time": c["created_time"],
                    "permalink_url": "https://facebook.com/c/" + c["id"],
                    "comments": {"data": [{"from": r["from"]} for r in c.get("respostas", [])]}}
                   for c in self.comentarios]
            return 200, {"data": [{"id": PAGINA + "_1", "message": "Ovos frescos da Guarda", "permalink_url": "https://facebook.com/p/1",
                                   "comments": {"data": com}}]}
        if caminho == PAGINA + "/conversations":
            return 400, self.conversas_erro
        if caminho.endswith("/comments") and metodo == "POST" and self.falhar_publicar:
            self.falhar_publicar -= 1
            return 400, {"error": {"code": 100, "message": "comentário apagado"}}
        if caminho.endswith("/comments") and metodo == "POST":
            cid = caminho.split("/")[0]
            novo = "r_" + cid
            self.publicados[novo] = dados["message"]
            for c in self.comentarios:
                if c["id"] == cid:
                    c.setdefault("respostas", []).append({"from": {"id": PAGINA}, "message": dados["message"], "id": novo})
            return 200, {"id": novo}
        if caminho in self.publicados:
            return 200, {"id": caminho, "message": self.publicados[caminho]}
        return 404, {"error": {"code": 100, "message": "não existe " + caminho}}


def _comentario(cid, texto, autor="Luis Guerrinha", aid="u1", horas_atras=0.1):
    import datetime
    t = (N.agora() - datetime.timedelta(hours=horas_atras)).strftime("%Y-%m-%dT%H:%M:%S+0000")
    return {"id": cid, "from": {"id": aid, "name": autor}, "message": texto, "created_time": t}


@pytest.fixture(autouse=True)
def sem_pausas(monkeypatch):
    monkeypatch.setattr(V.time, "sleep", lambda s: None)


def montar(cerebro=None, defs=None):
    s = SupaFalsa(cerebro=cerebro, defs=defs)
    m = MetaFalsa()
    estado = {"base_feita": "ja", "diagnostico_em": "ja"}
    sb = s.sb()
    g = V.Graph("TOKEN", V.Travao(estado, sb), transporte=m.transporte)
    return s, m, sb, g, estado


# ----------------------------------------------------------------------------- testes
def test_comentario_novo_e_respondido_e_lido_de_volta():
    s, m, sb, g, estado = montar()
    m.comentarios.append(_comentario("c1", "Como posso encomendar"))
    r = V.ronda(sb, g, estado)
    assert r["novos"] == 1 and r["enviados"] == 1, r
    ent = s.msgs(direcao="entrada")[0]
    sai = s.msgs(direcao="saida")[0]
    assert ent["canal"] == "facebook_comentario" and ent["estado"] == "respondido"
    assert sai["estado"] == "confirmado" and sai["id_externo"] == "r_c1" and sai["quem"] == "robo"
    assert "ovos-frescos-guarda" in sai["texto"]
    # O cérebro recebeu o canal facebook e o sub-canal certo.
    d = s.cerebro_chamadas[0]["dados"]
    assert d["canal"] == "facebook" and d["canal_rede"] == "facebook_comentario" and d["publicacao"].startswith("Ovos")
    # Segunda ronda: já tem resposta da página, não responde outra vez.
    r2 = V.ronda(sb, g, estado)
    assert r2["novos"] == 0 and len(s.msgs(direcao="saida")) == 1


def test_nao_responde_a_propria_pagina_nem_ao_que_ja_foi_respondido_a_mao():
    s, m, sb, g, estado = montar()
    m.comentarios.append(_comentario("c2", "Publicação nossa", autor="Bora App Guarda", aid=PAGINA))
    c = _comentario("c3", "É de onde", autor="ProficientPineapple8812", aid="u3")
    c["respostas"] = [{"from": {"id": PAGINA}, "message": "Somos da Guarda!", "id": "x"}]
    m.comentarios.append(c)
    r = V.ronda(sb, g, estado)
    assert r["lidos"] == 0 and not s.cerebro_chamadas


def test_primeiro_arranque_nao_responde_ao_historico():
    s, m, sb, g, estado = montar()
    estado.pop("base_feita")
    m.comentarios.append(_comentario("antigo", "Boas", horas_atras=30))
    m.comentarios.append(_comentario("novo", "Têm ovos?", aid="u9", horas_atras=0.2))
    r = V.ronda(sb, g, estado)
    assert r["base"] == 1 and r["novos"] == 1
    assert s.msgs(id_externo="antigo")[0]["estado"] == "base"
    assert len(s.cerebro_chamadas) == 1


def test_ignorar_e_spam_nao_publicam_nada():
    s, m, sb, g, estado = montar(cerebro=lambda d: (200, {"texto": "IGNORAR", "motor": "claude-haiku-5-5"}))
    m.comentarios.append(_comentario("c4", "😂"))
    m.comentarios.append(_comentario("c5", "Ganhe dinheiro em casa por dia! clique no link bit.ly/xx", aid="u5"))
    V.ronda(sb, g, estado)
    assert s.msgs(id_externo="c4")[0]["estado"] == "ignorado"
    assert s.msgs(id_externo="c5")[0]["estado"] == "spam"
    assert len(s.cerebro_chamadas) == 1          # o spam óbvio nem chega ao modelo
    assert not s.msgs(direcao="saida") and not m.publicados


def test_pergunta_de_dinheiro_fica_escalada_com_frase_de_espera():
    def cerebro(d):
        return 200, {"texto": "Vamos ver isso e mandamos-te mensagem privada.", "motor": "claude-sonnet-5-5", "escalado": True}
    s, m, sb, g, estado = montar(cerebro=cerebro)
    m.comentarios.append(_comentario("c6", "Paguei duas vezes e quero o reembolso"))
    V.ronda(sb, g, estado)
    ent = s.msgs(id_externo="c6")[0]
    assert ent["detalhe"]["motivo"] == "resposta-pronta"
    sai = s.msgs(direcao="saida")[0]
    assert sai["detalhe"]["escalado"] is True and sai["estado"] == "confirmado"
    # A entrada fica escalada (não "respondido"): a equipa ainda tem de tratar.
    assert ent["estado"] == "escalado"


def test_robo_desligado_regista_mas_nao_responde():
    defs = [{"key": "voz_redes_robo_ligado", "value": False}]
    s, m, sb, g, estado = montar(defs=defs)
    m.comentarios.append(_comentario("c7", "Olá"))
    V.ronda(sb, g, estado)
    assert s.msgs(id_externo="c7")[0]["estado"] == "novo" and not s.cerebro_chamadas


def test_canal_desligado_no_painel():
    defs = [{"key": "voz_redes_canais", "value": {"facebook_comentario": False}}]
    s, m, sb, g, estado = montar(defs=defs)
    m.comentarios.append(_comentario("c8", "Olá"))
    V.ronda(sb, g, estado)
    assert s.msgs(id_externo="c8")[0]["detalhe"]["motivo"] == "canal-desligado"


def test_travao_ao_terceiro_erro_seguido():
    s, m, sb, g, estado = montar()
    for _ in range(3):
        m.erro_seguinte.append((500, {"error": {"code": 2, "message": "erro temporário"}}))
    for _ in range(3):
        with pytest.raises(V.ErroMeta):
            g.chamar("GET", PAGINA + "/feed")
    assert g.travao.parado()
    antes = len(m.chamadas)
    with pytest.raises(V.ErroMeta):
        g.chamar("GET", PAGINA + "/feed")
    assert len(m.chamadas) == antes                      # parado: nem chega a chamar a Meta
    assert len(s.t["porteiro_entrada"]) == 1             # um aviso só
    assert any(x["passo"] == "travao" for x in s.t["e2e_log"])


def test_token_invalido_para_tudo():
    s, m, sb, g, estado = montar()
    m.erro_seguinte.append((400, {"error": {"code": 190, "message": "Error validating access token"}}))
    with pytest.raises(V.ErroMeta):
        g.chamar("GET", PAGINA + "/feed")
    assert g.travao.parado() and estado["parado_ate"] > V._ts() + 300 * 24 * 3600


def test_messenger_sem_permissao_desliga_so_o_canal():
    s, m, sb, g, estado = montar()
    m.comentarios.append(_comentario("c9", "Boas"))
    r = V.ronda(sb, g, estado)
    assert g.travao.canal_off("facebook_messenger") and not g.travao.parado()
    assert r["enviados"] == 1                            # os comentários continuam
    # Na ronda seguinte já não se pergunta à Meta pelas conversas.
    m.chamadas.clear()
    V.ronda(sb, g, estado)
    assert not any("/conversations" in u for _, u in m.chamadas)


def test_resposta_escrita_pelo_danilo_no_painel_sai_pela_vps():
    s, m, sb, g, estado = montar(cerebro=lambda d: (200, {"texto": "IGNORAR"}))
    m.comentarios.append(_comentario("c10", "Obrigado!"))
    V.ronda(sb, g, estado)
    ent = s.msgs(id_externo="c10")[0]
    sb.inserir("redes_bora_mensagens", [{"canal": "facebook_comentario", "direcao": "saida", "fio": ent["fio"],
                                         "texto": "De nada, Luis!", "resposta_a": ent["id"], "quem": "equipa",
                                         "porta": "api-vps", "estado": "pendente-envio"}])
    V.ronda(sb, g, estado)
    sai = s.msgs(direcao="saida", quem="equipa")[0]
    assert sai["estado"] == "confirmado" and m.publicados[sai["id_externo"]] == "De nada, Luis!"


def test_resposta_da_equipa_fecha_a_conversa_escalada():
    def cerebro(d):
        return 200, {"texto": "Vamos ver isso e mandamos-te mensagem privada.", "motor": "claude-sonnet-5-5", "escalado": True}
    s, m, sb, g, estado = montar(cerebro=cerebro)
    m.comentarios.append(_comentario("c11", "O estafeta não apareceu"))
    V.ronda(sb, g, estado)
    ent = s.msgs(id_externo="c11")[0]
    assert ent["estado"] == "escalado"
    sb.inserir("redes_bora_mensagens", [{"canal": "facebook_comentario", "direcao": "saida", "fio": ent["fio"],
                                         "texto": "Já falámos contigo em privado.", "resposta_a": ent["id"],
                                         "quem": "equipa", "porta": "api-vps", "estado": "pendente-envio"}])
    V.ronda(sb, g, estado)
    assert s.msgs(id_externo="c11")[0]["estado"] == "respondido"


def test_falha_ao_publicar_tenta_3_vezes_e_avisa():
    s, m, sb, g, estado = montar()
    m.comentarios.append(_comentario("c11", "Têm entrega?"))
    V.ronda(sb, g, estado, ensaio=True)                  # decide sem publicar
    sai = s.msgs(direcao="saida")[0]
    sai["teste"] = False
    m.falhar_publicar = 3
    for i in range(3):
        g.travao.e["erros_seguidos"] = 0
        V.ronda(sb, g, estado)
    assert sai["estado"] == "erro" and sai["tentativas"] == 3
    assert any("não consegui publicar" in x["texto"] for x in s.t["porteiro_entrada"])


def test_duplicado_nao_entra_duas_vezes():
    s, m, sb, g, estado = montar()
    item = {"canal": "facebook_comentario_grupo", "id_externo": "ecra:abc", "fio": "facebook_comentario_grupo:p:a", "texto": "x"}
    assert N.registar_entrada(sb, item, "navegador-pc")
    assert N.registar_entrada(sb, item, "navegador-pc") is None


def test_assinatura_estavel_e_fio():
    a = N.assinatura("Luis", "Como posso  encomendar", "post1")
    assert a == N.assinatura("luis", "como posso encomendar", "post1") and a.startswith("ecra:")
    assert N.fio_de("facebook_messenger", conversa="t1") == "facebook_messenger:t1"
    assert N.fio_de("facebook_comentario", publicacao="p", autor="a") == "facebook_comentario:p:a"


def test_limpar_marcas_e_ignorar():
    assert N.limpar("pensa<response>Olá!</response>") == "Olá!"
    assert N.e_ignorar(" IGNORAR. ") and not N.e_ignorar("Não vamos ignorar")
    assert N.e_spam("vejam https://site-estranho.xyz/promo") and not N.e_spam("https://app.boraguarda.com/#/loja/x")


def test_diagnostico_regista_o_que_falta():
    s, m, sb, g, estado = montar()
    r = V.diagnostico(g, sb)
    assert "pages_messaging" in r["falta"] and r["token"]["app_id"] == "1598568711343805"
    assert r["canais"]["facebook_comentario"] == "consegue ler"
    assert r["canais"]["facebook_messenger"].startswith("recusado")
    assert r["canais"]["instagram"].startswith("página sem conta")
    assert any(x["passo"] == "bloco0-token-meta" for x in s.t["e2e_log"])


def test_estado_grava_e_le(tmp_path):
    p = str(tmp_path / "e" / "estado.json")
    V.gravar_estado({"a": 1}, p)
    assert V.ler_estado(p) == {"a": 1}
