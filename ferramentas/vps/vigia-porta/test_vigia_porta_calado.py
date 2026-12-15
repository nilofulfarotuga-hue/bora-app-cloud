# -*- coding: utf-8 -*-
"""Testes do vigia calado (missão voz-sem-dono-e-vigia-2026-12-15).

python3 -m unittest ferramentas/vps/vigia-porta/test_vigia_porta_calado.py
Falham sem a guarda (o vigia de ensaio reinicia e avisa com a VPS por emparelhar) e passam com ela.
"""
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)

import patch_vigia_porta_calado as patch  # noqa: E402
import porta_emparelhada as pe  # noqa: E402


class _Resposta(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


def _abrir_com(linhas):
    def abrir(pedido, timeout=0):
        abrir.pedido = pedido
        return _Resposta(json.dumps(linhas).encode())
    return abrir


ENV = {"SUPABASE_URL": "https://exemplo.supabase.co", "SUPABASE_SERVICE_ROLE_KEY": "chave-de-teste"}


class LerDefinicao(unittest.TestCase):
    def test_false_desde_02_10_cala_o_vigia(self):
        self.assertIs(pe.ler_emparelhada(ENV, _abrir_com([{"value": False}])), False)

    def test_true_deixa_trabalhar(self):
        self.assertIs(pe.ler_emparelhada(ENV, _abrir_com([{"value": True}])), True)
        self.assertIs(pe.ler_emparelhada(ENV, _abrir_com([{"value": "true"}])), True)

    def test_sem_a_chave_na_tabela_conta_como_por_emparelhar(self):
        self.assertIs(pe.ler_emparelhada(ENV, _abrir_com([])), False)

    def test_pergunta_so_pela_chave_vps_emparelhada(self):
        abrir = _abrir_com([{"value": False}])
        pe.ler_emparelhada(ENV, abrir)
        self.assertIn("key=eq.vps_emparelhada", abrir.pedido.full_url)
        self.assertIn("/rest/v1/whatsapp_settings", abrir.pedido.full_url)

    def test_sem_env_ou_sem_rede_e_ilegivel(self):
        self.assertIsNone(pe.ler_emparelhada({}, _abrir_com([{"value": True}])))

        def cai(*a, **k):
            raise OSError("sem rede")
        self.assertIsNone(pe.ler_emparelhada(ENV, cai))

    def test_ilegivel_tambem_cala(self):
        antes = os.environ.pop("PORTA_EMPARELHADA_FORCAR", None)
        orig = pe.ler_emparelhada
        try:
            os.environ["VIGIA_CALADO_LOG"] = os.devnull
            pe.REGISTO = os.devnull
            pe.ler_emparelhada = lambda: None
            self.assertFalse(pe.emparelhada())
            pe.ler_emparelhada = lambda: True
            self.assertTrue(pe.emparelhada())
        finally:
            pe.ler_emparelhada = orig
            if antes is not None:
                os.environ["PORTA_EMPARELHADA_FORCAR"] = antes


class Remendo(unittest.TestCase):
    def test_guarda_fica_antes_de_qualquer_codigo_e_depois_do_docstring(self):
        fonte = '#!/usr/bin/env python3\n# -*- coding: utf-8 -*-\n"""doc\nem duas linhas"""\nfrom __future__ import annotations\nimport os\nprint("x")\n'
        novo = patch.remendar(fonte, "sair")
        self.assertLess(novo.index(patch.MARCA), novo.index("import os\n"))
        self.assertGreater(novo.index(patch.MARCA), novo.index("from __future__"))
        compile(novo, "v.py", "exec")

    def test_instalar_duas_vezes_nao_duplica(self):
        uma = patch.remendar("import os\n", "sair")
        self.assertEqual(patch.remendar(uma, "sair"), uma)

    def test_modo_escolhido_pela_forma_de_lancar(self):
        nada = {"cron": [], "unidades": [], "timers": []}
        self.assertEqual(patch.escolher_modo("import time\nwhile True:\n    time.sleep(1800)\n", nada), "esperar")
        self.assertEqual(patch.escolher_modo("print(1)\n", nada), "sair")
        self.assertEqual(patch.escolher_modo("while True:\n  pass\n", dict(nada, cron=["*/30 * * * * vigia_porta.py"])), "sair")

    def test_vigia_de_ensaio_sem_emparelhar_nao_reinicia_nem_avisa(self):
        with tempfile.TemporaryDirectory() as t:
            import shutil
            shutil.copy(os.path.join(AQUI, "porta_emparelhada.py"), t)
            p = os.path.join(t, "vigia_porta.py")
            with open(p, "w", encoding="utf-8") as fh:
                fh.write(patch.remendar(patch.FALSO_UMA_VOLTA, "sair"))
            env = dict(os.environ, PORTA_EMPARELHADA_FORCAR="false", VIGIA_CALADO_LOG=os.devnull)
            r = subprocess.run([sys.executable, p], env=env, timeout=10)
            self.assertEqual(r.returncode, 0)
            self.assertFalse(os.path.exists(os.path.join(t, "REINICIOU")))
            self.assertFalse(os.path.exists(os.path.join(t, "AVISOU")))
            env["PORTA_EMPARELHADA_FORCAR"] = "true"
            subprocess.run([sys.executable, p], env=env, timeout=10)
            self.assertTrue(os.path.exists(os.path.join(t, "REINICIOU")))

    def test_ensaio_completo(self):
        self.assertEqual(patch.ensaio("/nao/existe/vigia_porta.py"), 0)


if __name__ == "__main__":
    unittest.main()
