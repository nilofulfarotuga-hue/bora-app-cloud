# Sons do Bora — como foram feitos (05/12/2026)

Os ficheiros finais estão em `assets/toque/` (cada som em `.ogg` para Android, `.caf` IMA4 para iPhone, `.mp3` para a app aberta e a web).

- `bora_chamada` = toque 2 escolhido pelo Danilo: "ti-di-BÓ-ra, bó-ra!" (Ré5 Fá#5 | Si5 Sol5, 120 BPM) em marimba, xilofone e vibrafone, guitarra de aço, percussão de mão, voz de mulher "Bora!" aos 0, 8 e 16 s. 24 s, repete em ciclo. Gerado por `toque6.py` (`T5.construir(T5.OPCOES['1'], voz=...)`).
- `bora_chamada_parceiro` = toque 3: a mesma melodia em steel drum e marimba, sem voz. `T5.construir(T5.OPCOES['2'])`.
- `bora_cancelado`, `bora_mensagem`, `bora_pronto`, `bora_gorjeta`, `bora_aviso`, `bora_ja_esta`: `familia.py`.

Volume: chamadas a −10 LUFS, sons curtos a −14 LUFS; picos verdadeiros ≤ −1,3 dBTP. iPhone: todos abaixo de 30 s (limite da Apple).

## Refazer
1. `pip install numpy scipy soundfile pyloudnorm` e `pip install --no-deps tinysoundfont`; ffmpeg no PATH.
2. Instrumentos: `sf/GeneralUser-GS.sf2` de https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/GeneralUser-GS.sf2 (licença GeneralUser GS v2.0: uso livre em música comercial; texto em `documentation/LICENSE.txt` desse repo).
3. Vozes em `voz/` (`vozes.ogg` = "Bora!" mulher + "Bora, novo pedido!" homem + "Bora!" homem; `jaesta.ogg` = "Já está!" mulher). Decodificar para WAV 44,1 kHz mono e cortar como em `toque6.py`/`familia.py`.
4. `python toque6.py saida` e `python familia.py familia`.

## Voz
As vozes atuais foram geradas por TTS (MiniMax speech-2.8-hd, vozes Portuguese_FriendlyNeighbor e Portuguese_EnergeticBoy) pela plataforma Buzzy. Para uso comercial sem dúvidas, substituir por takes com licença comercial clara (ex.: Gemini TTS pela chave do projeto) com o mesmo texto, energia e timbre, e refazer `bora_chamada` e `bora_ja_esta`.
