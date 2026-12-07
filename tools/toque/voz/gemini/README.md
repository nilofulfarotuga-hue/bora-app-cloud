# Vozes com licença comercial (Gemini TTS)

Bloco B9 da missão `sons-bora-2026-12-05`. As vozes que estavam nos sons ("Bora!" e
"Já está!") vieram de uma ferramenta de TTS cuja licença comercial não estava confirmada
(ver `tools/toque/README.md`). Aqui ficam os takes novos, feitos com o Gemini TTS.

## Estado (07/12/2026): feito

Gerado no Google AI Studio (Playground → Text to speech), modelo **Gemini 3.8 Flash TTS**
(`gemini-3.8-flash-tts`), sem chave de API (a sessão da nuvem não tinha a do projeto).
Estilo pedido: "Young woman from Lisbon speaking European Portuguese (Portugal accent, never
Brazilian). Energetic, cheerful and smiling, like a short upbeat jingle shout in an app ad.
Crisp, clear, confident, one quick exclamation." Temperatura 1.

Testadas 7 vozes de mulher (Laomedeia, Zephyr, Leda, Aoede, Kore, Autonoe, Cleo) com o
juiz Gemini; ganhou a **Cleo** nas duas falas. Depois 3 tomas da Cleo de cada fala,
misturadas com a música e julgadas outra vez: ganhou a toma 1 nas duas.

Ficheiros desta pasta:
- `bora_take1..3_cleo.wav`, `ja_esta_take1..3_cleo.wav`: as tomas como saíram do AI Studio
  (WAV 24 kHz mono, sem mexer).
- `bora_cleo_usada_44k.wav`, `ja_esta_cleo_usada_44k.wav`: a toma 1 passada a 44,1 kHz
  (soxr) e cortada no fim (fala + 0,1 s, fade de 40 ms). São estas as que entram na mistura.

Termos: Gemini API Additional Terms of Service (23/03/2026) — "Google won't claim ownership
over that content" (conteúdo gerado); uso profissional/de negócio. O som é um ficheiro fixo
dentro da app (a app não chama a API do Gemini), por isso a regra das "API Clients" na
Europa não se aplica a este uso.

## Como gerar pela API (se um dia houver chave)

```bash
GEMINI_API_KEY=... GEMINI_TTS_MODEL=gemini-3.8-flash-tts GEMINI_TTS_VOZES=Cleo python tools/toque/voz/gemini/gerar_vozes_gemini.py
```

A chave nunca se escreve em ficheiro do repo.

## Mistura

`tools/toque/refazer_vozes.py` (ver `tools/toque/README.md`). Os nomes dos ficheiros da
app não mudam, por isso não é preciso mexer em canais nem em código.
