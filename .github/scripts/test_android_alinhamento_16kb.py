"""nota-90 achado-47: o relatório das bibliotecas nativas por alinhar a 16 KB."""
import os
import struct
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, os.path.dirname(__file__))
import android_alinhamento_16kb as alvo  # noqa: E402


def elf64(alinhamentos, tipo_extra=None):
    """Um ELF de 64 bits mínimo, com um segmento LOAD por alinhamento pedido."""
    segmentos = [(1, a) for a in alinhamentos]
    if tipo_extra is not None:
        segmentos.append(tipo_extra)
    cabecalho = bytearray(0x40)
    cabecalho[:4] = b"\x7fELF"
    cabecalho[4] = 2  # 64 bits
    cabecalho[5] = 1  # little-endian
    struct.pack_into("<Q", cabecalho, 0x20, 0x40)  # e_phoff
    struct.pack_into("<HH", cabecalho, 0x36, 56, len(segmentos))
    corpo = b""
    for p_type, p_align in segmentos:
        ph = bytearray(56)
        struct.pack_into("<I", ph, 0, p_type)
        struct.pack_into("<Q", ph, 48, p_align)
        corpo += bytes(ph)
    return bytes(cabecalho) + corpo


class Alinhamento(unittest.TestCase):
    def test_menor_alinhamento_dos_segmentos_load(self):
        self.assertEqual(alvo.alinhamento_minimo(elf64([0x4000, 0x4000])), 0x4000)
        self.assertEqual(alvo.alinhamento_minimo(elf64([0x4000, 0x1000])), 0x1000)
        self.assertEqual(alvo.alinhamento_minimo(elf64([0x10000])), 0x10000)

    def test_segmentos_que_nao_sao_load_nao_contam(self):
        # PT_DYNAMIC (2) alinhado a 8 bytes não torna a biblioteca "por alinhar".
        self.assertEqual(alvo.alinhamento_minimo(elf64([0x4000], tipo_extra=(2, 8))), 0x4000)

    def test_o_que_nao_e_elf_de_64_bits_devolve_none(self):
        self.assertIsNone(alvo.alinhamento_minimo(b"nao sou um elf"))
        de32 = bytearray(elf64([0x4000]))
        de32[4] = 1
        self.assertIsNone(alvo.alinhamento_minimo(bytes(de32)))

    def test_abi_pelo_caminho_no_aab_e_no_apk(self):
        self.assertEqual(alvo.abi_do_caminho("base/lib/arm64-v8a/libapp.so"), "arm64-v8a")
        self.assertEqual(alvo.abi_do_caminho("lib/x86_64/libflutter.so"), "x86_64")
        self.assertEqual(alvo.abi_do_caminho("lib/armeabi-v7a/libapp.so"), "armeabi-v7a")
        self.assertIsNone(alvo.abi_do_caminho("base/dex/classes.dex"))
        self.assertIsNone(alvo.abi_do_caminho("base/assets/lib/nota.txt"))

    def test_pacote_inteiro_so_as_de_64_bits_e_diz_quais_faltam(self):
        with tempfile.TemporaryDirectory() as pasta:
            caminho = os.path.join(pasta, "app.aab")
            with zipfile.ZipFile(caminho, "w") as z:
                z.writestr("base/lib/arm64-v8a/libboa.so", elf64([0x4000]))
                z.writestr("base/lib/arm64-v8a/libantiga.so", elf64([0x1000]))
                z.writestr("base/lib/armeabi-v7a/libantiga.so", elf64([0x1000]))
                z.writestr("base/lib/x86_64/libestragada.so", b"lixo")
                z.writestr("base/dex/classes.dex", b"dex")
            linhas = alvo.analisar(caminho)
            self.assertEqual([n for n, _ in linhas], [
                "base/lib/arm64-v8a/libantiga.so",
                "base/lib/arm64-v8a/libboa.so",
                "base/lib/x86_64/libestragada.so",
            ])
            mas = alvo.por_alinhar(linhas)
            self.assertEqual([n for n, _ in mas],
                             ["base/lib/arm64-v8a/libantiga.so", "base/lib/x86_64/libestragada.so"])
            texto = alvo.relatorio(linhas)
            self.assertIn("Por alinhar a 16 KB: 2", texto)
            self.assertIn("libantiga.so  (alinhada a 4 KB)", texto)
            self.assertNotIn("libboa.so", texto)
            # Por omissão nunca falha o build; com --falhar, sim.
            self.assertEqual(alvo.main(["x", caminho]), 0)
            self.assertEqual(alvo.main(["x", caminho, "--falhar"]), 1)

    def test_tudo_alinhado_e_pacote_que_nao_abre(self):
        with tempfile.TemporaryDirectory() as pasta:
            caminho = os.path.join(pasta, "app.aab")
            with zipfile.ZipFile(caminho, "w") as z:
                z.writestr("base/lib/arm64-v8a/libboa.so", elf64([0x4000]))
            self.assertIn("Todas alinhadas", alvo.relatorio(alvo.analisar(caminho)))
            self.assertEqual(alvo.main(["x", caminho, "--falhar"]), 0)
            self.assertEqual(alvo.main(["x", os.path.join(pasta, "nao-existe.aab")]), 0)


if __name__ == "__main__":
    unittest.main()
