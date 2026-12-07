# Sons do Bora — como foram feitos (05/12/2026, vozes trocadas a 07/12/2026)

Os ficheiros finais estão em `assets/toque/` (cada som em `.ogg` para Android, `.caf` IMA4 para iPhone, `.mp3` para a app aberta e a web).

- `bora_chamada` = toque 2 escolhido pelo Danilo: "ti-di-BÓ-ra, bó-ra!" (Ré5 Fá#5 | Si5 Sol5, 120 BPM) em marimba, xilofone e vibrafone, guitarra de aço, percussão de mão, voz de mulher "Bora!" aos 0, 8 e 16 s. 24 s, repete em ciclo. Gerado por `toque6.py` (`T5.construir(T5.OPCOES['1'], voz=...)`); desde 07/12 por `refazer_vozes.py chamada`.
- `bora_chamada_parceiro` = toque 3: a mesma melodia em steel drum e marimba, sem voz. `T5.construir(T5.OPCOES['2'])`.
- `bora_cancelado`, `bora_mensagem`, `bora_pronto`, `bora_gorjeta`, `bora_aviso`, `bora_ja_esta`: `familia.py` (`bora_ja_esta` desde 07/12 por `refazer_vozes.py ja_esta`).

Volume: chamadas a −10 LUFS, sons curtos a −14 LUFS; picos verdadeiros ≤ −1,3 dBTP. iPhone: todos abaixo de 30 s (limite da Apple).

## Refazer
1. `pip install numpy scipy soundfile pyloudnorm` e `pip install --no-deps tinysoundfont`; ffmpeg no PATH.
2. Instrumentos: `sf/GeneralUser-GS.sf2` de https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/GeneralUser-GS.sf2 (licença GeneralUser GS v2.0: uso livre em música comercial; texto em `documentation/LICENSE.txt` desse repo).
3. Vozes: as que estão na app são as de `voz/gemini/` (`bora_cleo_usada_44k.wav` e `ja_esta_cleo_usada_44k.wav`, já cortadas). As de `voz/vozes.ogg` e `voz/jaesta.ogg` (MiniMax) ficam só como histórico: não usar.
4. `python refazer_vozes.py chamada voz/gemini/bora_cleo_usada_44k.wav saida/bora_chamada` e `python refazer_vozes.py ja_esta voz/gemini/ja_esta_cleo_usada_44k.wav saida/bora_ja_esta` (cada um num processo novo, para a música sair igual). Os outros sons: `python familia.py familia` e `python toque6.py saida`. Formatos (`.ogg` q6, `.mp3` 160k, `.caf` IMA4): `familia.formatos()`.

## Voz
Desde 07/12/2026 a voz de mulher ("Bora!" no toque e "Já está!" no aviso de pedido entregue) é a voz **Cleo** do **Gemini 3.8 Flash TTS**, gerada no Google AI Studio (conta da Bora/Danilo), toma 1 de 3, com a instrução de estilo: mulher jovem de Lisboa, português europeu, enérgica e a sorrir. Termos aplicáveis: Gemini API Additional Terms of Service (em vigor desde 23/03/2026) — a Google não reclama a propriedade do conteúdo gerado; uso para fins profissionais/de negócio. Escolha: juiz Gemini (todas as vozes testadas soaram com sotaque de Portugal; a Cleo foi a mais parecida com a voz anterior, ~241 Hz de tom médio) e a mistura final ganhou à versão anterior em clareza por cima da música.

As vozes anteriores (MiniMax speech-2.8-hd pela plataforma Buzzy, licença comercial pouco clara) saíram da app nesta troca.
