"""Refaz bora_chamada e bora_ja_esta com outra voz, sem mudar a musica (bloco B9, 07/12/2026).

    cd tools/toque
    python refazer_vozes.py chamada voz/gemini/bora_cleo_usada_44k.wav saida/bora_chamada
    python refazer_vozes.py ja_esta voz/gemini/ja_esta_cleo_usada_44k.wav saida/bora_ja_esta

Cada chamada corre num processo novo: o gerador aleatorio do toque5 (humanizacao das notas)
tem de comecar do zero para a musica sair igual a que esta publicada. Com as vozes antigas
(voz/fem_bora.wav e voz/jaesta.wav) este script da exatamente os ficheiros de 05/12.
A voz tem de ser WAV 44,1 kHz mono, ja cortada no fim (fala + ~0,1 s).
Sai so o .wav; os formatos da app (.ogg, .mp3, .caf) fazem-se com familia.formatos().
"""
import os
import sys

ORIGEM = os.getcwd()
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)

import soundfile as sf  # noqa: E402


def chamada(voz, saida):
    import toque3 as T3
    import toque5 as T5
    from toque2 import prep_voz
    T3.DUR = T5.UNIT * T5.NUNIT
    y = T5.construir(T5.OPCOES['1'], voz=prep_voz(voz))
    sf.write(saida + '.wav', y, T3.SR, subtype='PCM_16')
    return y


def ja_esta(voz, saida):
    import familia as F
    original = F.prep_voz
    F.prep_voz = lambda _caminho, fade_ms=25: original(voz, fade_ms=fade_ms)
    y = F.ja_esta()
    sf.write(saida + '.wav', y, F.SR, subtype='PCM_16')
    return y


if __name__ == '__main__':
    tipo = sys.argv[1]
    voz = os.path.abspath(os.path.join(ORIGEM, sys.argv[2]))
    saida = os.path.abspath(os.path.join(ORIGEM, sys.argv[3]))
    os.makedirs(os.path.dirname(saida), exist_ok=True)
    os.chdir(AQUI)  # familia.py procura sf/GeneralUser-GS.sf2 a partir daqui
    {'chamada': chamada, 'ja_esta': ja_esta}[tipo](voz, saida)
    print('ok', saida + '.wav')
