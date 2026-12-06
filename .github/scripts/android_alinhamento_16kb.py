#!/usr/bin/env python3
"""Bibliotecas nativas (.so) de um AAB/APK e as páginas de memória de 16 KB.

nota-90 achado-47 (05/12/2026): a Play Console avisa desde 17/11 que a app "pode falhar em
dispositivos de 16 KB" (Android 15+). Uma biblioteca nativa só carrega nesses aparelhos se
os seus segmentos LOAD estiverem alinhados a 16 KB (0x4000) ou mais. O Flutter e o NDK novos
já alinham; o que falha costuma ser uma .so pré-compilada que um plugin antigo traz.

Este script só LÊ o pacote e diz quais são. Não muda nada e, por omissão, nunca falha o build
(sai sempre com 0); com --falhar sai com 1 quando há alguma por alinhar.

Uso: python3 android_alinhamento_16kb.py caminho/app-release.aab [--falhar]
"""
from __future__ import annotations

import struct
import sys
import zipfile

PAGINA_16KB = 0x4000
PT_LOAD = 1
# Só os aparelhos de 64 bits têm páginas de 16 KB.
ABIS_64 = ("arm64-v8a", "x86_64")


def alinhamento_minimo(elf: bytes) -> int | None:
    """O menor p_align dos segmentos LOAD de um ELF de 64 bits; None se não for um."""
    if len(elf) < 0x40 or elf[:4] != b"\x7fELF" or elf[4] != 2:
        return None
    ordem = "<" if elf[5] == 1 else ">"
    e_phoff = struct.unpack_from(ordem + "Q", elf, 0x20)[0]
    e_phentsize, e_phnum = struct.unpack_from(ordem + "HH", elf, 0x36)
    if e_phentsize < 56:
        return None
    menor = None
    for i in range(e_phnum):
        base = e_phoff + i * e_phentsize
        if base + 56 > len(elf):
            break
        p_type = struct.unpack_from(ordem + "I", elf, base)[0]
        if p_type != PT_LOAD:
            continue
        p_align = struct.unpack_from(ordem + "Q", elf, base + 48)[0]
        menor = p_align if menor is None else min(menor, p_align)
    return menor


def abi_do_caminho(nome: str) -> str | None:
    """'base/lib/arm64-v8a/libapp.so' ou 'lib/arm64-v8a/libapp.so' → 'arm64-v8a'."""
    partes = nome.split("/")
    if not nome.endswith(".so") or "lib" not in partes:
        return None
    i = len(partes) - 1 - partes[::-1].index("lib")
    return partes[i + 1] if i + 2 < len(partes) else None


def analisar(caminho: str) -> list[tuple[str, int | None]]:
    """(nome, alinhamento) de cada .so de 64 bits do pacote, por ordem de nome."""
    saida: list[tuple[str, int | None]] = []
    with zipfile.ZipFile(caminho) as pacote:
        for nome in sorted(pacote.namelist()):
            if abi_do_caminho(nome) not in ABIS_64:
                continue
            saida.append((nome, alinhamento_minimo(pacote.read(nome))))
    return saida


def por_alinhar(linhas: list[tuple[str, int | None]]) -> list[tuple[str, int | None]]:
    return [(n, a) for n, a in linhas if a is None or a < PAGINA_16KB]


def relatorio(linhas: list[tuple[str, int | None]]) -> str:
    mas = por_alinhar(linhas)
    texto = [f"Bibliotecas nativas de 64 bits: {len(linhas)}. Por alinhar a 16 KB: {len(mas)}."]
    for nome, a in mas:
        quanto = "não deu para ler" if a is None else f"alinhada a {a // 1024} KB"
        texto.append(f"  POR ALINHAR  {nome}  ({quanto})")
    if not mas and linhas:
        texto.append("  Todas alinhadas a 16 KB ou mais.")
    if not linhas:
        texto.append("  O pacote não tem bibliotecas nativas de 64 bits (ou o caminho está errado).")
    return "\n".join(texto)


def main(argv: list[str]) -> int:
    caminhos = [a for a in argv[1:] if not a.startswith("--")]
    if len(caminhos) != 1:
        print(__doc__)
        return 0
    try:
        linhas = analisar(caminhos[0])
    except (OSError, zipfile.BadZipFile) as erro:
        print(f"Não deu para abrir {caminhos[0]}: {erro}")
        return 1 if "--falhar" in argv else 0
    print(relatorio(linhas))
    return 1 if "--falhar" in argv and por_alinhar(linhas) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
