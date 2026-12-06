# Vozes com licença comercial (Gemini TTS)

Bloco B9 da missão `sons-bora-2026-12-05`. As vozes que estão hoje nos sons ("Bora!" e
"Já está!") vieram de uma ferramenta de TTS cuja licença comercial não está confirmada
(ver `tools/toque/README.md`). Aqui ficam os takes novos, feitos com o Gemini TTS e a
chave da API do projeto.

## Estado (05/12/2026)

O script `gerar_vozes_gemini.py` está escrito mas **não foi corrido**: a sessão da nuvem
não tem a chave do Gemini (só existe como segredo das Edge Functions). Os 6 WAV ainda
não estão nesta pasta.

## Como gerar (um comando, com a chave na variável de ambiente)

```bash
GEMINI_API_KEY=... python tools/toque/voz/gemini/gerar_vozes_gemini.py
```

Sai `bora_take1..3_<voz>.wav` e `ja_esta_take1..3_<voz>.wav`, WAV 44,1 kHz mono. A chave
nunca se escreve em ficheiro do repo. Antes de correr, confirmar o nome do modelo de voz
na documentação do Gemini (variável `GEMINI_TTS_MODEL`).

## Depois

A Claude.ai escolhe o melhor take de cada fala, faz a mistura com `tools/toque/toque6.py`
e `tools/toque/familia.py` e troca os ficheiros de `assets/toque/`,
`android/app/src/main/res/raw/` e `ios/Runner/` numa entrega seguinte. Os nomes dos
ficheiros não mudam, por isso não é preciso mexer em canais nem em código.
