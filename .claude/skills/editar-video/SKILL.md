---
name: editar-video
description: "Editar um vídeo com fala no PC, grátis e sem GPU: corta silêncios, queima legendas (whisper local), muda de plano a cada 2-2,5 s, gancho nos 3 primeiros segundos, música baixa, exporta 9:16 e 16:9. Usar quando o Danilo pedir para editar, legendar ou fazer reel/short de um vídeo. Não publica nada."
metadata:
  type: marketing
  versao: 1
  criada_por: radar-pendentes-2026-12-15
---

# Editar vídeo (ffmpeg + whisper local)

Origem: radar de vídeos, pendente desde 11/10. Regra dos cortes e do gancho: página `playbook-redes-e-crescimento`
do livro (aprovada 15/12). Só para vídeo **com fala**. O resultado fica no PC; publicar é outra missão.

## Antes
- RAM livre: modelo `base` pede 0,7 GB, `small` 1,2 GB, `medium` 2,5 GB (o programa recusa se não houver).
- Vídeo de terceiros ou com pessoas reais: só com autorização. O ficheiro de entrada nunca é alterado.
- Escrever o gancho: uma frase até ~8 palavras que diga o assunto. Nada de comissões, meses grátis ou preços de parceiros.

## Fazer
```
python .claude/skills/editar-video/scripts/editar.py bruto.mp4 --pasta C:/BoraLocal/_entregas/<nome> \
  --gancho "Frase curta e clara" --musica fundo.mp3
```
1. A 1.ª corrida escreve `legendas.json`. **Ler e corrigir** o texto (o whisper erra nomes: Bora, Guarda, marcas).
2. Voltar a correr com `--legendas <pasta>/legendas.json` (já não transcreve, é rápido).

Opções: `--formatos 9x16,16x9` · `--modelo base|small|medium` · `--ritmo 2.4` (s por plano) · `--min-pausa 0.5` ·
`--ruido -35` (subir para -30 com ruído de fundo) · `--volume-musica -20` (dB abaixo da voz) · `--sem-cortes` · `--fonte`.

O que faz: silêncios (script da skill `corte-automatico-reels`) → transcrição palavra a palavra → legendas de até
4 palavras → novo plano a cada 2,4 s no máximo (aproximação diferente da mesma imagem, no início de uma legenda) →
gancho em fundo verde do segundo 0 ao 3 → voz nivelada e música que baixa quando há fala → `final-9x16.mp4` e
`final-16x9.mp4`. Se a orientação for diferente da do bruto, o vídeo fica inteiro sobre fundo desfocado.

## Verificar (obrigatório)
- `relatorio.json`: duração antes/depois, plano mais longo ≤ 2,5 s.
- Tirar fotogramas e **olhar**: `ffmpeg -i final-9x16.mp4 -vf "fps=1,scale=270:-1,tile=5x3" -frames:v 1 folha.png`.
  Ver se a legenda se lê, não tapa a cara nem fica por baixo dos botões, e se o gancho aparece logo no 1.º segundo.
- Se o bruto já trouxer legendas queimadas, procurar a versão sem elas: ficariam duas por cima uma da outra.

## Limites
- "Mudar de plano" aqui é aproximar/afastar a mesma imagem. Havendo mais filmagens (a entrega a chegar, o prato, o
  ecrã da app), montá-las por cima rende mais: é esse o B-roll do playbook.
- Não deteta frases repetidas nem enganos: ver no `legendas.json` e cortar antes.

## Gráficos animados: HyperFrames (opcional)
Confirmado na fonte a 15/12/2026 (github.com/heygen-com/hyperframes e npm 0.10.45): Apache-2.0, sem custo por vídeo, Node ≥ 22.19 +
FFmpeg; desenha no Chrome invisível do próprio PC, sem GPU nem chave. **Não** usar `hyperframes cloud render`, avatares
nem vozes HeyGen (são serviços de fora). Só vale a pena para títulos animados, mapas e gráficos: para cortar e legendar,
o programa de cima chega. Precisa de ~2 GB livres.
