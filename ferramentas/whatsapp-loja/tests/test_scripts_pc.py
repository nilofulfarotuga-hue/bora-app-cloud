# -*- coding: utf-8 -*-
"""Provas dos scripts do PC (guardiao-chrome.ps1 e instalar-sempre-ligado.ps1) com o PowerShell (pwsh). Fora do
Windows corre-se em -Ensaio / -SoCopiar com pastas temporarias. Sem pwsh, os testes ficam saltados (nao passam)."""
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest

LOJA = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PWSH = shutil.which("pwsh") or shutil.which("powershell")
BASE = "a8df8e4e1d3eff1fb806826824873013def2b2be"   # commit de que a missao partiu (o instalador conhece estes hashes)


def correr(script, *args):
    r = subprocess.run([PWSH, "-NoProfile", "-File", os.path.join(LOJA, script), *args], capture_output=True, text=True, timeout=120)
    return r.returncode, r.stdout + r.stderr


@unittest.skipUnless(PWSH, "sem PowerShell")
class A_Guardiao(unittest.TestCase):
    def setUp(self):
        self.pasta = tempfile.mkdtemp()

    def g(self, saude, agora, *extra):
        return correr("guardiao-chrome.ps1", "-Ensaio", "-Pasta", self.pasta, "-TemChrome", "1",
                      "-SaudeJson", json.dumps(saude), "-Agora", str(agora), *extra)

    def test_chrome_aberto_extensao_calada_abre_whatsapp(self):
        rc, out = self.g({"extensao_calada_s": 240}, time.time())
        self.assertEqual(rc, 0, out)
        self.assertIn("ABRIR WhatsApp Web", out)
        self.assertIn("extensao calada ha 240 s", out)
        self.assertIn("ABRIR WhatsApp Web", open(os.path.join(self.pasta, "guardiao-chrome.log"), encoding="utf-8").read())

    def test_extensao_viva_nao_faz_nada(self):
        rc, out = self.g({"extensao_calada_s": 20}, time.time())
        self.assertEqual(rc, 0, out)
        self.assertNotIn("ABRIR", out)

    def test_no_maximo_uma_vez_em_10_min(self):
        agora = time.time()
        open(os.path.join(self.pasta, "guardiao-chrome.ultima-abertura"), "w").write(str(int(agora - 300)))
        rc, out = self.g({"extensao_calada_s": 900}, agora)
        self.assertNotIn("ABRIR", out)
        self.assertIn("espera 10 min", out)
        rc, out = self.g({"extensao_calada_s": 900}, agora + 301)
        self.assertIn("ABRIR WhatsApp Web", out)

    def test_chrome_fechado_abre(self):
        rc, out = correr("guardiao-chrome.ps1", "-Ensaio", "-Pasta", self.pasta, "-TemChrome", "0", "-Agora", str(time.time()))
        self.assertIn("chrome estava fechado", out)


@unittest.skipUnless(PWSH, "sem PowerShell")
class Instalador(unittest.TestCase):
    def setUp(self):
        self.viva = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.viva, "cerebro"))
        os.makedirs(os.path.join(self.viva, "vigia-whatsapp-bora"))
        # a arvore viva tem a versao de que a missao partiu (commit base), com CRLF como o git do Windows a poe
        for rel in ("servidor_cerebro.py", "vigia-whatsapp-bora/content.js"):
            antigo = subprocess.run(["git", "show", BASE + ":ferramentas/whatsapp-loja/" + rel], cwd=LOJA, capture_output=True).stdout
            with open(os.path.join(self.viva, rel), "wb") as fh:
                fh.write(antigo.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))

    def arvore(self):
        out = {}
        for raiz, _, fs in os.walk(self.viva):
            for f in fs:
                p = os.path.join(raiz, f)
                out[os.path.relpath(p, self.viva)] = hashlib.sha256(open(p, "rb").read()).hexdigest()
        return out

    def test_ensaio_nao_muda_nada(self):
        antes = self.arvore()
        rc, out = correr("instalar-sempre-ligado.ps1", "-Ensaio", "-Destino", self.viva)
        self.assertEqual(rc, 0, out)
        self.assertIn("copiaria: servidor_cerebro.py (com .bak)", out)
        self.assertIn("copiaria: cerebro/propaganda.py (novo)", out)
        self.assertIn("registaria WhatsAppWebBora", out)
        self.assertIn("pararia o pythonw", out)
        self.assertEqual(self.arvore(), antes, "o ensaio nao escreveu nada")

    def test_copia_com_bak(self):
        rc, out = correr("instalar-sempre-ligado.ps1", "-SoCopiar", "-Destino", self.viva)
        self.assertEqual(rc, 0, out)
        a = self.arvore()
        self.assertTrue(any(k.startswith("servidor_cerebro.py.bak-") for k in a), a.keys())
        self.assertTrue(any(k.startswith(os.path.join("vigia-whatsapp-bora", "content.js.bak-")) for k in a))
        for rel in ("servidor_cerebro.py", "cerebro/propaganda.py", "vigia-whatsapp-bora/background_v9j.js", "vigia-whatsapp-bora/manifest.json"):
            self.assertEqual(open(os.path.join(self.viva, rel), "rb").read(), open(os.path.join(LOJA, rel), "rb").read(), rel)
        # 2.a vez: tudo igual, nada copiado
        rc, out = correr("instalar-sempre-ligado.ps1", "-SoCopiar", "-Destino", self.viva)
        self.assertIn("0 de 10 ficheiros copiados", out)

    def test_ficheiro_mudado_no_pc_nao_se_pisa(self):
        with open(os.path.join(self.viva, "servidor_cerebro.py"), "a") as fh:
            fh.write("# mudanca de outra sessao no PC\n")
        antes = self.arvore()
        rc, out = correr("instalar-sempre-ligado.ps1", "-SoCopiar", "-Destino", self.viva)
        self.assertEqual(rc, 3, out)
        self.assertIn("DIFERENTE no PC (mudado por outra sessao): servidor_cerebro.py", out)
        self.assertEqual(self.arvore(), antes, "nada copiado")
        rc, out = correr("instalar-sempre-ligado.ps1", "-SoCopiar", "-Forcar", "-Destino", self.viva)
        self.assertEqual(rc, 0, out)

    def test_arvore_viva_inexistente_para(self):
        rc, out = correr("instalar-sempre-ligado.ps1", "-Ensaio", "-Destino", os.path.join(self.viva, "nao-existe"))
        self.assertEqual(rc, 2)
        self.assertIn("a arvore viva nao existe", out)


if __name__ == "__main__":
    unittest.main()
