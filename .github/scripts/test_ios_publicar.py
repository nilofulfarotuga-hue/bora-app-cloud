# -*- coding: utf-8 -*-
"""Testes do ios_publicar.py (nota-90 B4, 05/12/2026): notas de versao e retrato da ficha.

Correr na raiz do repo:  python3 -m unittest discover -s .github/scripts -p "test_*.py" -v

Nao falam com a Apple: as funcoes `get` e `patch` do script sao trocadas por
uma App Store Connect de brincar.
"""
import contextlib
import io
import os
import sys
import tempfile
import unittest

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
os.environ.setdefault("ASC_KEY_ID", "TESTE")
os.environ.setdefault("ASC_ISSUER_ID", "TESTE")
os.environ.setdefault("ASC_P8", os.devnull)

import ios_publicar as ip  # noqa: E402

RAIZ = os.path.normpath(os.path.join(AQUI, "..", ".."))
NOTA_VELHA = "Nesta versão: novo «Editar perfil»."
NOTA_NOVA = "Nesta versão:\n• O «+» abre sempre as opções do prato."


def _pasta(ficheiros):
    d = tempfile.mkdtemp(prefix="notas-")
    for nome, texto in ficheiros.items():
        with open(os.path.join(d, nome), "w", encoding="utf-8") as f:
            f.write(texto)
    return d


class Apple:
    """App Store Connect de brincar: versoes, localizacoes e o que foi escrito."""

    def __init__(self, versoes, locs_da_alvo=("pt-PT",)):
        # versoes: lista de (id, versionString, appStoreState, {locale: whatsNew})
        self.versoes = versoes
        self.alvo = {loc: None for loc in locs_da_alvo}
        self.patches = []
        self.pedidos = []

    def get(self, path, **params):
        self.pedidos.append(path)
        if path.endswith("/appStoreVersions"):
            return 200, {"data": [
                {"id": vid, "attributes": {"versionString": nome, "appStoreState": estado}}
                for vid, nome, estado, _ in self.versoes]}
        if path.endswith("/appStoreVersionLocalizations"):
            vid = path.split("/")[3]
            if vid == "ALVO":
                return 200, {"data": [
                    {"id": "loc-" + loc, "attributes": {"locale": loc, "whatsNew": txt}}
                    for loc, txt in self.alvo.items()]}
            for v, _, _, notas in self.versoes:
                if v == vid:
                    return 200, {"data": [
                        {"id": "%s-%s" % (v, loc), "attributes": {"locale": loc, "whatsNew": txt}}
                        for loc, txt in notas.items()]}
            return 404, {"errors": [{"title": "nao existe", "detail": vid}]}
        return 404, {"errors": [{"title": "caminho", "detail": path}]}

    def patch(self, path, data):
        loc = path.rsplit("/", 1)[1][len("loc-"):]
        self.alvo[loc] = data["attributes"]["whatsNew"]
        self.patches.append((loc, data["attributes"]["whatsNew"]))
        return 200, {"data": data}


class ComApple(unittest.TestCase):
    def ligar(self, apple, pastas):
        originais = (ip.get, ip.patch, ip.PASTAS_NOTAS)
        ip.get, ip.patch, ip.PASTAS_NOTAS = apple.get, apple.patch, pastas
        self.addCleanup(lambda: setattr(ip, "get", originais[0]))
        self.addCleanup(lambda: setattr(ip, "patch", originais[1]))
        self.addCleanup(lambda: setattr(ip, "PASTAS_NOTAS", originais[2]))

    def correr(self, f, *a):
        saida = io.StringIO()
        with contextlib.redirect_stdout(saida):
            r = f(*a)
        return r, saida.getvalue()


class LerNotas(unittest.TestCase):
    def test_um_ficheiro_por_idioma_e_as_duas_pastas(self):
        a = _pasta({"whatsnew-pt-PT": NOTA_NOVA + "\n", "LEIA-ME.md": "nao conta"})
        b = _pasta({"whatsnew-en-US": "New in this version.\n"})
        notas = ip.ler_notas([a, b])
        self.assertEqual(notas, {"pt-PT": NOTA_NOVA, "en-US": "New in this version."})

    def test_pasta_em_falta_e_ficheiro_vazio_nao_rebentam(self):
        a = _pasta({"whatsnew-pt-PT": "   \n"})
        self.assertEqual(ip.ler_notas([a, os.path.join(a, "nao-existe")]), {})

    def test_a_primeira_pasta_manda_quando_o_idioma_repete(self):
        a = _pasta({"whatsnew-pt-PT": "da pasta das duas lojas"})
        b = _pasta({"whatsnew-pt-PT": "da pasta so da Apple"})
        self.assertEqual(ip.ler_notas([a, b])["pt-PT"], "da pasta das duas lojas")


class TextoPara(unittest.TestCase):
    NOTAS = {"pt-PT": "português", "en-US": "english"}

    def test_idioma_exato_e_sem_olhar_a_maiusculas(self):
        self.assertEqual(ip.texto_para("pt-PT", self.NOTAS), "português")
        self.assertEqual(ip.texto_para("PT-pt", self.NOTAS), "português")

    def test_mesma_lingua_de_outro_pais(self):
        self.assertEqual(ip.texto_para("pt-BR", self.NOTAS), "português")
        self.assertEqual(ip.texto_para("en-GB", self.NOTAS), "english")

    def test_lingua_sem_texto(self):
        self.assertIsNone(ip.texto_para("fr-FR", self.NOTAS))
        self.assertIsNone(ip.texto_para("pt-PT", {}))


class EscolherNota(unittest.TestCase):
    NOTAS = {"pt-PT": NOTA_NOVA, "en-US": "New things."}

    def test_nota_nova_vai_tal_como_esta(self):
        self.assertEqual(ip.escolher_nota("pt-PT", self.NOTAS, {}), (NOTA_NOVA, "nova"))

    def test_nota_ja_publicada_da_lugar_a_nota_de_rede(self):
        usadas = {"pt-PT": {ip.sem_espacos(NOTA_NOVA)}}
        texto, motivo = ip.escolher_nota("pt-PT", self.NOTAS, usadas)
        self.assertEqual(motivo, "repetida")
        self.assertEqual(texto, ip.NOTA_DE_REDE["pt"])
        self.assertNotIn("Editar perfil", texto)

    def test_repetida_mesmo_com_espacos_e_maiusculas_diferentes(self):
        usadas = {"pt-PT": {ip.sem_espacos("  NESTA versão:\n\n• O «+» abre   sempre as opções do prato. ")}}
        self.assertEqual(ip.escolher_nota("pt-PT", self.NOTAS, usadas)[1], "repetida")

    def test_ingles_repetido_usa_a_rede_em_ingles(self):
        usadas = {"en-US": {ip.sem_espacos("New things.")}}
        self.assertEqual(ip.escolher_nota("en-US", self.NOTAS, usadas),
                         (ip.NOTA_DE_REDE["en"], "repetida"))

    # Revisao B4: a Apple recusa a submissao se um idioma da ficha ficar sem
    # "O que ha de novo". Ate 05/12 o ingles servia todos os idiomas que nao
    # fossem portugues; a troca para ficheiros nao pode perder isso.
    def test_idioma_sem_ficheiro_leva_a_nota_em_ingles(self):
        self.assertEqual(ip.escolher_nota("fr-FR", self.NOTAS, {}),
                         ("New things.", "emprestada"))

    def test_idioma_sem_ficheiro_e_sem_ingles_leva_a_rede(self):
        self.assertEqual(ip.escolher_nota("fr-FR", {"pt-PT": NOTA_NOVA}, {}),
                         (ip.NOTA_DE_REDE["en"], "emprestada"))

    def test_portugues_sem_ficheiro_nunca_leva_ingles(self):
        self.assertEqual(ip.escolher_nota("pt-BR", {"en-US": "New things."}, {}),
                         (ip.NOTA_DE_REDE["pt"], "emprestada"))

    def test_emprestada_que_ja_saiu_tambem_nao_se_repete(self):
        usadas = {"fr-FR": {ip.sem_espacos("New things.")}}
        self.assertEqual(ip.escolher_nota("fr-FR", self.NOTAS, usadas),
                         (ip.NOTA_DE_REDE["en"], "repetida"))

    def test_a_rede_cabe_nas_duas_lojas_e_nao_promete_nada(self):
        for texto in ip.NOTA_DE_REDE.values():
            self.assertLessEqual(len(texto), 500)
            self.assertNotIn("{versao}", texto)


class NotasJaPublicadas(ComApple):
    def test_junta_as_notas_das_versoes_ja_entregues_e_ignora_a_alvo(self):
        apple = Apple([
            ("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {"pt-PT": "rascunho"}),
            ("v39", "1.0.39", "READY_FOR_SALE", {"pt-PT": NOTA_VELHA}),
            ("v38", "1.0.38", "REPLACED_WITH_NEW_VERSION", {"pt-PT": NOTA_VELHA, "en-US": "Old."}),
            ("v37", "1.0.37", "REPLACED_WITH_NEW_VERSION", {"pt-PT": None}),
        ])
        self.ligar(apple, [])
        usadas, _ = self.correr(ip.notas_ja_publicadas, "ALVO")
        self.assertEqual(usadas, {"pt-PT": {ip.sem_espacos(NOTA_VELHA)},
                                  "en-US": {ip.sem_espacos("Old.")}})

    def test_so_olha_para_as_mais_recentes(self):
        versoes = [("v%d" % n, "1.0.%d" % n, "REPLACED_WITH_NEW_VERSION", {"pt-PT": "nota %d" % n})
                   for n in range(1, 13)]
        apple = Apple(versoes)
        self.ligar(apple, [])
        usadas, _ = self.correr(ip.notas_ja_publicadas, "ALVO")
        self.assertEqual(usadas["pt-PT"], {ip.sem_espacos("nota %d" % n) for n in range(8, 13)})

    def test_apple_a_falhar_nao_rebenta(self):
        apple = Apple([])
        apple.get = lambda path, **p: (500, {"errors": [{"title": "erro", "detail": "x"}]})
        self.ligar(apple, [])
        usadas, saida = self.correr(ip.notas_ja_publicadas, "ALVO")
        self.assertEqual(usadas, {})
        self.assertIn("::warning::", saida)

    def test_rede_a_cair_logo_na_lista_avisa_e_devolve_vazio(self):
        # achado-19: ConnectTimeout/ReadTimeout sao EXCECOES, nao respostas 5xx.
        for erro in (ip.requests.exceptions.ConnectTimeout("sem ligacao"),
                     ip.requests.exceptions.ReadTimeout("a Apple nao respondeu")):
            apple = Apple([])

            def get(path, _erro=erro, **p):
                raise _erro
            apple.get = get
            self.ligar(apple, [])
            usadas, saida = self.correr(ip.notas_ja_publicadas, "ALVO")
            self.assertEqual(usadas, {})
            self.assertIn("::warning::", saida)
            self.assertIn(type(erro).__name__, saida)

    def test_rede_a_cair_a_meio_devolve_o_que_ja_tinha_lido(self):
        apple = Apple([
            ("v39", "1.0.39", "READY_FOR_SALE", {"pt-PT": NOTA_VELHA}),
            ("v38", "1.0.38", "REPLACED_WITH_NEW_VERSION", {"pt-PT": "outra nota"}),
        ])
        get_bom = apple.get

        def get(path, **p):
            if "/v38/" in path:
                raise ip.requests.exceptions.ReadTimeout("a Apple nao respondeu")
            return get_bom(path, **p)
        apple.get = get
        self.ligar(apple, [])
        usadas, saida = self.correr(ip.notas_ja_publicadas, "ALVO")
        self.assertEqual(usadas, {"pt-PT": {ip.sem_espacos(NOTA_VELHA)}})
        self.assertIn("::warning::", saida)


class ListaDeVersoesComPaginas(ComApple):
    """achado-25: a lista de versoes vinha cortada as 50, sem seguir a pagina seguinte."""

    def _apple(self, paginas):
        """paginas: lista de listas de (id, versionString, appStoreState, {locale: whatsNew})."""
        apple = Apple([v for pagina in paginas for v in pagina])
        get_bom = apple.get
        apple.params = []

        def linhas(pagina):
            return [{"id": vid, "attributes": {"versionString": nome, "appStoreState": estado}}
                    for vid, nome, estado, _ in pagina]

        def get(path, **params):
            caminho = path.split("?")[0]
            if not caminho.endswith("/appStoreVersions"):
                return get_bom(path, **params)
            apple.pedidos.append(path)
            apple.params.append(params)
            n = int(path.split("cursor=")[1].split("&")[0]) if "cursor=" in path else 0
            corpo = {"data": linhas(paginas[n])}
            if n + 1 < len(paginas):
                corpo["links"] = {"next": "%s%s?cursor=%d&limit=200" % (ip.BASE, caminho, n + 1)}
            return 200, corpo
        apple.get = get
        return apple

    def test_pede_200_de_cada_vez_e_junta_as_paginas(self):
        velhas = [("v%d" % n, "1.0.%d" % n, "REPLACED_WITH_NEW_VERSION", {}) for n in range(1, 4)]
        novas = [("v%d" % n, "1.0.%d" % n, "REPLACED_WITH_NEW_VERSION", {}) for n in range(4, 6)]
        apple = self._apple([velhas, novas])
        self.ligar(apple, [])
        (c, j), _ = self.correr(lambda: ip.get_todas(
            "/v1/apps/%s/appStoreVersions" % ip.APP,
            **{"fields[appStoreVersions]": "versionString"}))
        self.assertEqual(c, 200)
        self.assertEqual([d["id"] for d in j["data"]], ["v1", "v2", "v3", "v4", "v5"])
        self.assertEqual(len(apple.params), 2)
        self.assertEqual(apple.params[0], {"fields[appStoreVersions]": "versionString",
                                           "limit": "200"})
        # A pagina seguinte pede-se pelo endereco que a Apple deu, sem o dominio.
        self.assertTrue(apple.pedidos[-1].startswith("/v1/apps/"))
        self.assertIn("cursor=1", apple.pedidos[-1])

    def test_o_nome_da_build_ve_a_versao_editavel_da_segunda_pagina(self):
        # Sem seguir a pagina 2, criava-se a "1.0.4" e a Apple dava 409.
        pagina1 = [("v%d" % n, "1.0.%d" % n, "REPLACED_WITH_NEW_VERSION", {}) for n in range(1, 4)]
        pagina2 = [("v9", "1.0.9", "PREPARE_FOR_SUBMISSION", {})]
        self.ligar(self._apple([pagina1, pagina2]), [])
        nome, _ = self.correr(ip.nome_para_a_build)
        self.assertEqual(nome, "1.0.9")

    def test_a_versao_alvo_reaproveita_a_editavel_da_segunda_pagina(self):
        pagina1 = [("v%d" % n, "1.0.%d" % n, "REPLACED_WITH_NEW_VERSION", {}) for n in range(1, 4)]
        pagina2 = [("v9", "1.0.9", "PREPARE_FOR_SUBMISSION", {})]
        apple = self._apple([pagina1, pagina2])
        apple.post = lambda path, data: self.fail("nao devia criar versao nova: %s" % path)
        original = ip.post
        ip.post = apple.post
        self.addCleanup(lambda: setattr(ip, "post", original))
        self.ligar(apple, [])
        (vid, nome), _ = self.correr(ip.versao_alvo)
        self.assertEqual((vid, nome), ("v9", "1.0.9"))

    def test_as_notas_ja_publicadas_incluem_a_versao_mais_recente_da_segunda_pagina(self):
        pagina1 = [("v1", "1.0.1", "REPLACED_WITH_NEW_VERSION", {"pt-PT": "nota antiga"})]
        pagina2 = [("v60", "1.0.60", "READY_FOR_SALE", {"pt-PT": NOTA_VELHA})]
        self.ligar(self._apple([pagina1, pagina2]), [])
        usadas, _ = self.correr(ip.notas_ja_publicadas, "ALVO", 1)
        self.assertEqual(usadas, {"pt-PT": {ip.sem_espacos(NOTA_VELHA)}})

    def test_segunda_pagina_a_falhar_devolve_o_erro_dessa_pagina(self):
        apple = self._apple([[("v1", "1.0.1", "READY_FOR_SALE", {})], []])
        get_paginas = apple.get

        def get(path, **params):
            if "cursor=1" in path:
                return 500, {"errors": [{"title": "erro", "detail": "pagina 2"}]}
            return get_paginas(path, **params)
        apple.get = get
        self.ligar(apple, [])
        (c, j), _ = self.correr(ip.get_todas, "/v1/apps/%s/appStoreVersions" % ip.APP)
        self.assertEqual(c, 500)
        self.assertIn("pagina 2", ip.erro_apple(j))

    def test_nao_segue_um_endereco_que_nao_seja_da_apple(self):
        apple = Apple([])
        apple.get = lambda path, **p: (200, {"data": [{"id": "v1"}],
                                             "links": {"next": "https://outro.sitio/v1/x?cursor=1"}})
        self.ligar(apple, [])
        (c, j), _ = self.correr(ip.get_todas, "/v1/apps/%s/appStoreVersions" % ip.APP)
        self.assertEqual((c, [d["id"] for d in j["data"]]), (200, ["v1"]))

    def test_os_tres_sitios_que_listam_versoes_usam_a_lista_completa(self):
        with open(os.path.join(AQUI, "ios_publicar.py"), "r", encoding="utf-8") as f:
            fonte = f.read()
        self.assertEqual(fonte.count('get_todas("/v1/apps/%s/appStoreVersions" % APP'), 3)
        self.assertNotIn('"limit": "50"', fonte)
        self.assertEqual(ip.LIMITE_POR_PAGINA, "200")


class EscreverNotas(ComApple):
    def test_nota_nova_e_escrita_e_lida_de_volta(self):
        apple = Apple([("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {}),
                       ("v39", "1.0.39", "READY_FOR_SALE", {"pt-PT": NOTA_VELHA})])
        self.ligar(apple, [_pasta({"whatsnew-pt-PT": NOTA_NOVA})])
        _, saida = self.correr(ip.escrever_notas, "ALVO", "1.0.40")
        self.assertEqual(apple.patches, [("pt-PT", NOTA_NOVA)])
        self.assertNotIn("::warning::", saida)
        self.assertIn("notas pt-PT ->", saida)

    def test_nota_que_ja_saiu_numa_versao_anterior_nao_se_repete(self):
        apple = Apple([("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {}),
                       ("v39", "1.0.39", "READY_FOR_SALE", {"pt-PT": NOTA_VELHA})])
        self.ligar(apple, [_pasta({"whatsnew-pt-PT": NOTA_VELHA})])
        _, saida = self.correr(ip.escrever_notas, "ALVO", "1.0.40")
        self.assertEqual(apple.patches, [("pt-PT", ip.NOTA_DE_REDE["pt"])])
        self.assertIn("::warning::", saida)
        self.assertIn("whatsnew-pt-PT", saida)

    def test_a_versao_e_trocada_no_texto(self):
        apple = Apple([("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {})])
        self.ligar(apple, [_pasta({"whatsnew-pt-PT": "Versão {versao}: mais rápida."})])
        self.correr(ip.escrever_notas, "ALVO", "1.0.40")
        self.assertEqual(apple.patches, [("pt-PT", "Versão 1.0.40: mais rápida.")])

    def test_ficha_com_ingles_usa_a_pasta_so_da_apple(self):
        apple = Apple([("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {})],
                      locs_da_alvo=("pt-PT", "en-US"))
        self.ligar(apple, [_pasta({"whatsnew-pt-PT": NOTA_NOVA}),
                           _pasta({"whatsnew-en-US": "New: sizes on the dish card."})])
        self.correr(ip.escrever_notas, "ALVO", "1.0.40")
        self.assertEqual(dict(apple.patches),
                         {"pt-PT": NOTA_NOVA, "en-US": "New: sizes on the dish card."})

    def test_idioma_da_ficha_sem_ficheiro_nao_fica_vazio(self):
        # Ficha com pt-PT e es-ES, repo so com pt-PT e en-US: o espanhol leva o
        # ingles (como ate 05/12) e a corrida avisa; nenhum idioma fica vazio.
        apple = Apple([("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {})],
                      locs_da_alvo=("pt-PT", "es-ES"))
        self.ligar(apple, [_pasta({"whatsnew-pt-PT": NOTA_NOVA}),
                           _pasta({"whatsnew-en-US": "New: sizes on the dish card."})])
        _, saida = self.correr(ip.escrever_notas, "ALVO", "1.0.40")
        self.assertEqual(dict(apple.patches),
                         {"pt-PT": NOTA_NOVA, "es-ES": "New: sizes on the dish card."})
        self.assertTrue(all(apple.alvo.values()))
        self.assertIn("::warning::nao ha ficheiro whatsnew para o idioma es-ES", saida)

    def test_rede_a_cair_ao_ver_as_notas_antigas_nao_impede_de_escrever(self):
        # achado-19: a build ja esta ligada; um timeout aqui nao pode matar o resto.
        apple = Apple([("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {}),
                       ("v39", "1.0.39", "READY_FOR_SALE", {"pt-PT": NOTA_VELHA})])
        get_bom = apple.get

        def get(path, **p):
            if path.endswith("/appStoreVersions"):
                raise ip.requests.exceptions.ConnectTimeout("sem ligacao")
            return get_bom(path, **p)
        apple.get = get
        self.ligar(apple, [_pasta({"whatsnew-pt-PT": NOTA_NOVA})])
        _, saida = self.correr(ip.escrever_notas, "ALVO", "1.0.40")
        self.assertEqual(apple.patches, [("pt-PT", NOTA_NOVA)])
        self.assertIn("::warning::", saida)

    def test_sem_ficheiros_de_notas_nao_escreve_nada(self):
        apple = Apple([("ALVO", "1.0.40", "PREPARE_FOR_SUBMISSION", {})])
        self.ligar(apple, [os.path.join(tempfile.mkdtemp(), "vazio")])
        _, saida = self.correr(ip.escrever_notas, "ALVO", "1.0.40")
        self.assertEqual(apple.patches, [])
        self.assertIn("::warning::", saida)


class RetratoDaFicha(ComApple):
    def _apple(self, primaria, locs):
        apple = Apple([])

        def get(path, **params):
            if path == "/v1/apps/" + ip.APP:
                return 200, {"data": {"attributes": {"name": "Bora", "primaryLocale": primaria,
                                                     "bundleId": "pt.boraapp.bora"}}}
            if path.endswith("/appInfos"):
                return 200, {"data": [{"id": "info1"}], "included": [
                    {"type": "appInfoLocalizations", "id": "l%d" % i,
                     "attributes": {"locale": loc, "name": nome, "subtitle": "Mercado, comida e serviços"}}
                    for i, (loc, nome) in enumerate(locs)]}
            return 404, {}
        apple.get = get
        return apple

    def test_ficha_certa_nao_avisa(self):
        self.ligar(self._apple("pt-PT", [("pt-PT", ip.NOME_DA_FICHA)]), [])
        ok, saida = self.correr(ip.retrato_da_ficha)
        self.assertTrue(ok)
        self.assertIn("idioma principal da ficha: pt-PT", saida)
        self.assertIn("ficha pt-PT: nome='%s'" % ip.NOME_DA_FICHA, saida)
        self.assertNotIn("::warning::", saida)

    def test_nome_diferente_avisa_sem_rebentar(self):
        self.ligar(self._apple("pt-PT", [("pt-PT", "Bora App")]), [])
        ok, saida = self.correr(ip.retrato_da_ficha)
        self.assertFalse(ok)
        self.assertIn("::warning::", saida)
        self.assertIn("Bora App", saida)

    def test_ficha_sem_portugues_de_portugal_avisa(self):
        self.ligar(self._apple("en-US", [("en-US", ip.NOME_DA_FICHA)]), [])
        ok, saida = self.correr(ip.retrato_da_ficha)
        self.assertFalse(ok)
        self.assertIn("pt-PT", saida)
        self.assertIn("::warning::", saida)

    def test_apple_a_falhar_so_avisa(self):
        apple = Apple([])
        apple.get = lambda path, **p: (_ for _ in ()).throw(RuntimeError("rede"))
        self.ligar(apple, [])
        ok, saida = self.correr(ip.retrato_da_ficha)
        self.assertFalse(ok)
        self.assertIn("::warning::", saida)


class FicheirosDoRepo(unittest.TestCase):
    """As notas que estao mesmo no repo servem as duas lojas."""

    def test_ha_nota_em_portugues_de_portugal_para_as_duas_lojas(self):
        notas = ip.ler_notas([os.path.join(RAIZ, "lojas", "notas_de_versao")])
        self.assertIn("pt-PT", notas)

    def test_cada_nota_cabe_na_play(self):
        for loc, texto in ip.ler_notas().items():
            self.assertLessEqual(len(texto), 500, "%s tem %d caracteres (a Play corta aos 500)"
                                 % (loc, len(texto)))

    def test_o_nome_da_ficha_cabe_nas_duas_lojas(self):
        self.assertEqual(ip.NOME_DA_FICHA, "Bora — entregas e serviços")
        self.assertLessEqual(len(ip.NOME_DA_FICHA), 30)

    def test_versao_seguinte_continua_a_ser_a_maior_mais_um(self):
        self.assertEqual(ip.proximo_nome(["1.0.9", "1.0.10", "1.0.2"]), "1.0.11")
        self.assertEqual(ip.proximo_nome([]), "1.0.1")


if __name__ == "__main__":
    unittest.main()


class GetRepeteQuandoAAppleNaoResponde(unittest.TestCase):
    """09/12/2026 (corrida 614): um timeout da Apple no primeiro GET deitava o
    script abaixo com o IPA ja enviado. O GET repete ate 3 vezes."""

    def _correr(self, respostas):
        import requests as rq
        chamadas = []

        class Resp:
            def __init__(self, codigo):
                self.status_code = codigo
                self.text = ""

            def json(self):
                return {"data": []}

        def falso_get(url, headers=None, params=None, timeout=None):
            chamadas.append(url)
            r = respostas[len(chamadas) - 1]
            if isinstance(r, Exception):
                raise r
            return Resp(r)

        velhos = (ip.requests.get, ip.time.sleep, ip._h)
        ip.requests.get, ip.time.sleep, ip._h = falso_get, (lambda s: None), (lambda: {})
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                return ip.get("/v1/builds"), len(chamadas), rq
        finally:
            ip.requests.get, ip.time.sleep, ip._h = velhos

    def test_timeout_depois_responde(self):
        import requests as rq
        (c, _), n, _ = self._correr([rq.exceptions.ReadTimeout(), 200])
        self.assertEqual((c, n), (200, 2))

    def test_500_depois_responde(self):
        (c, _), n, _ = self._correr([500, 502, 200])
        self.assertEqual((c, n), (200, 3))

    def test_desiste_ao_terceiro_timeout(self):
        import requests as rq
        with self.assertRaises(rq.exceptions.ReadTimeout):
            self._correr([rq.exceptions.ReadTimeout()] * 3)

    def test_4xx_nao_repete(self):
        (c, _), n, _ = self._correr([404])
        self.assertEqual((c, n), (404, 1))
