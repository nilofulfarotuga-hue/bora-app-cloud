---
name: hyperframes
description: "Criar um vídeo do zero por código (HTML vira MP4) com HyperFrames, grátis e sem GPU: anúncio, explicativo, reel animado, títulos, números e logótipo. Usar quando pedirem motion ou vídeo sem filmagem. Vídeo gravado com fala: editar-video."
metadata:
  type: marketing
  depends_on: bora-knowledge
  versao: 1
  origem: github.com/heygen-com/hyperframes (Apache-2.0, texto em LICENSE.txt), adaptada ao Bora a 01/01/2027
---

# HyperFrames: código que vira vídeo

Escreve-se uma página HTML com uma linha de tempo GSAP parada; o programa percorre-a fotograma a fotograma e sai MP4.
Serve para motion design, texto, interface e dados. Não substitui os personagens do filme nem imagem realista.

## Correr
No PC já está instalado (0.10.45, o mesmo que a `editar-video` usa; não atualizar essa pasta sem testar a `editar-video`):
```bash
export HYPERFRAMES_NO_TELEMETRY=1 DO_NOT_TRACK=1
HF="node C:/BoraLocal/ferramentas/hyperframes/node_modules/hyperframes/bin/hyperframes.mjs"
```
Noutra máquina: `npm i hyperframes@0.10.45` numa pasta própria e apontar `HF` para lá. Precisa de Node 22.19+ e ffmpeg.
Onde as referências dizem `npx hyperframes`, usar `$HF`.

## Regras da casa (mandam sobre as referências)
- Nada sai da máquina: não usar `cloud`, `publish`, `share`, `auth`, `feedback`, `events`, avatares nem vozes HeyGen.
- As referências falam de `/media-use`, `/figma`, `/hyperframes-registry` e da app de computador: não estão instaladas. Ignorar.
- Ninguém pergunta ao Danilo qual das histórias prefere: decide-se e entrega-se o vídeo feito.
- Ecrãs, logótipos e fotos de parceiros são os reais. Nunca inventar um ecrã da app, um número ou uma avaliação.
- Marca: verde `#16A34A`, laranja `#F97316` num só elemento por ecrã, Inter, texto em PT-PT passado pela `texto-humano-bora`.
- Música e voz só com direitos de uso. Publicar é outro passo.
- No PC, ver a memória antes (skill `pc-sem-travar`); com pouca memória, `render --low-memory-mode`.

## Passos
1. `$HF init <pasta> --skip-skills --non-interactive`
2. Ler o tipo de vídeo em `references/types/` e, acima de 15 s, `references/story.md`. Escrever `SPEC.md` curto: planos com
   tempos, cores, letra, movimento.
3. Escrever `index.html` (contrato abaixo; detalhe em `references/format.md`, movimento em `references/motion.md`).
4. `$HF check --json` até não haver erros.
5. `$HF snapshot --at 0,1,2` e **olhar** as imagens: texto cortado, coisas por cima, primeiro fotograma vazio.
6. `$HF render --quality draft -o rascunho.mp4`, ver, corrigir, e por fim `--quality delivery -o final.mp4`.
7. Provar: `ffprobe` com a duração e o tamanho certos, e folha de fotogramas vista:
   `ffmpeg -i final.mp4 -vf "fps=1,scale=270:-1,tile=5x3" -frames:v 1 folha.png`

## Contrato (o que mais falha)
- Raiz com `data-composition-id`, `data-start="0"`, `data-duration`, `data-width`, `data-height`. Reel = 1080x1920.
- Elemento com tempo: `class="clip"`, `data-start`, `data-duration`, `id`. Anima-se um filho do clip, não o clip.
- `window.__timelines["<id>"] = gsap.timeline({ paused: true })`. Nunca `play()`, `repeat: -1`, `Date.now()` ou acaso sem semente.
- Animar `x`, `y`, `scale`, `opacity`; nunca `left`, `top`, `width`, `height`, `display` ou `visibility`.
- `<video>` com som leva `data-has-audio="true"`, senão `muted`. Todo o `<audio>` tem `id`.
- Vertical: texto e produto entre 288 e 1248 px de altura e 120 a 888 px de largura, por causa dos botões das redes.
- O primeiro fotograma já diz o assunto: nunca preto, nunca só o logótipo.

## O que ler
| Precisas de | Ler |
|---|---|
| Anúncio, explicativo, música, dados, vertical, 3D, personagem | `references/types/*.md` |
| História e guião de planos | `references/story.md`, `references/spec.md` |
| Ritmo, cortes, títulos | `references/motion.md` |
| Som, legendas, cartões por cima | `references/sound.md`, `captions.md`, `overlays.md` |
| Estilo visual, mapas, texto em movimento | `references/look.md`, `film.md` |
| Atributos, erros, GSAP/Lottie/3D | `references/format.md`, `runtimes.md` |
| Revisão antes de entregar | `references/review.md` |
