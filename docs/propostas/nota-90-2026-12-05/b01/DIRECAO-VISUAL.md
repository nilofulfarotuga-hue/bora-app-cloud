# Direção visual v2 — Bora (nota-90 · B0.1 parte A · 05/12/2026)

> Nasce DESLIGADA. Com `feature_visual_v2` e `feature_modo_escuro` desligados a app
> é a de hoje, ao píxel (prova em `PROVA.md`, nesta pasta). Este documento diz o que
> muda quando se ligar.

## 1. A ideia, numa frase

A Guarda é a cidade mais alta do país: frio lá fora, conforto cá dentro. O Bora de
hoje é correto mas frio (cinzento-esverdeado, branco puro, sombra preta). O v2 troca
o cinzento frio por **granito claro e cal** — pedra aquecida pelo sol — e deixa o
verde fazer o trabalho e o laranja ficar para UMA coisa por ecrã.

## 2. As seis decisões

1. **Superfícies quentes em vez de cinzento frio.** Fundo `#F0EDE7` (granito claro),
   cartões `#FFFDF9` (cal), linhas `#E6E0D6`. O texto deixa de ser preto puro:
   `#1E1A15` (castanho-carvão). No escuro: `#151311` e cartões `#1E1B18` — carvão
   quente, não preto de ecrã desligado.
2. **Uma só escala de cantos:** 10 · 14 · 20 · 24 · 28 (botão 16, campo 14). Hoje há
   8, 10, 12, 14, 16, 20, 24 espalhados; no v2 cada tamanho tem um papel (etiqueta,
   campo, cartão, mosaico, folha).
3. **Uma só escala de sombras**, com um fio de castanho (`#3B2A1A`) em vez de preto:
   pequena, cartão, grande, barra. No escuro a sombra quase não se vê, por isso o
   cartão ganha um contorno fino (`#37322D`).
4. **Cartões com mais respiro:** 16 por dentro (era 12) e 12 entre cartões (era 8).
5. **Verde é a cor de agir.** O verde da marca `#16A34A` não muda, mas o branco por
   cima dele só dá 3,30:1 — não chega para texto. Por isso: botões e barra de cima
   usam o verde um tom mais fundo `#15803D` (5,02:1 com branco), e o texto/ícone
   verde em cima de fundo claro usa `#166534` (7,02:1). O `#16A34A` fica para
   enchimentos grandes e gráficos.
6. **Laranja só para o destaque único do ecrã.** O laranja `#F97316` não muda, mas
   leva texto escuro `#2A1505` por cima (6,20:1; branco dava 2,80:1). Os outros
   laranjas de hoje (avisos, etiquetas, ícones soltos) passam a âmbar-terra
   `#92400E` no claro e `#FBBF24` no escuro — avisam sem competir com o botão.

## 3. Tokens v2 (o que está em `lib/config/bora_tema.dart`)

| Token | Para quê | v2 claro | v2 escuro |
|---|---|---|---|
| `fundo` | fundo do ecrã | #F0EDE7 | #151311 |
| `superficie` | cartões e folhas | #FFFDF9 | #1E1B18 |
| `superficie2` | superfície alternativa | #F8F5EF | #282420 |
| `divisor` | linhas finas | #E6E0D6 | #37322D |
| `divisorForte` | contornos de campos | #D3CBBE | #4D463F |
| `texto` | texto principal | #1E1A15 | #F4EFE8 |
| `textoSecundario` | texto de apoio | #5E564C | #BDB4A8 |
| `textoSuave` | legendas, ícones parados | #6F665B | #9A9185 |
| `marca` | verde Bora: enchimentos grandes, gráficos | #16A34A | #16A34A |
| `marcaTexto` | texto e ícones verdes | #166534 | #4ADE80 |
| `marcaSuave` | fundo verde claro | #DDF3E4 | #12301F |
| `marcaLavada` | fundo verde muito leve | #EEF8F0 | #0F2418 |
| `acao` | botão principal (enchimento) | #15803D | #15803D |
| `sobreAcao` | texto do botão principal | #FFFFFF | #FFFFFF |
| `barraTopo` | barra de cima | #15803D | #14532D |
| `destaque` | laranja: o destaque único do ecrã | #F97316 | #F97316 |
| `sobreDestaque` | texto por cima do laranja | #2A1505 | #2A1505 |
| `nota` | avisos de apoio (era laranja) | #92400E | #FBBF24 |
| `notaSuave` | fundo desses avisos | #FCEFD2 | #3A2A0B |
| `sucesso` | correu bem | #166534 | #4ADE80 |
| `sucessoFundo` | fundo de "correu bem" | #DDF3E4 | #12301F |
| `erro` | erro | #B91C1C | #F87171 |
| `erroFundo` | fundo de erro | #FBE7E4 | #3B1513 |
| `aviso` | atenção | #92400E | #FBBF24 |
| `avisoFundo` | fundo de atenção | #FCEFD2 | #3A2A0B |
| `info` | informação | #1D4ED8 | #93C5FD |
| `infoFundo` | fundo de informação | #E2EBFB | #14253F |
| `esqueleto` | esqueleto a carregar | #E6E0D6 | #2E2A25 |
| `esqueletoBrilho` | brilho do esqueleto | #F5F1EA | #403A34 |

Cantos: `raioSm` 10 · `raioMd` 14 · `raioLg` 20 · `raioXl` 24 · `raioXxl` 28 ·
`raioBotao` 16 · `raioCampo` 14. Respiro do cartão 16, entre cartões 12. Toque: o
elemento encolhe para 0,97.

## 4. Contraste (WCAG AA: 4,5:1 texto normal · 3:1 texto grande e ícones)

Contas feitas com a fórmula do WCAG 2.x sobre os valores acima. O teste
`test/nota90_b01_visual_v2_test.dart` percorre TODOS os pares de `BoraTema.paresDeTexto` (incluindo os da paleta de
pedra e dos estados), nos dois conjuntos, e falha se algum descer do mínimo. Os
principais:

| Texto | Fundo | Mínimo AA | v2 claro | v2 escuro |
|---|---|---|---|---|
| `texto` | `fundo` | 4,5:1 | 14,81:1 | 16,20:1 |
| `texto` | `superficie` | 4,5:1 | 17,03:1 | 14,98:1 |
| `texto` | `superficie2` | 4,5:1 | 15,90:1 | 13,46:1 |
| `textoSecundario` | `fundo` | 4,5:1 | 6,17:1 | 9,05:1 |
| `textoSecundario` | `superficie` | 4,5:1 | 7,10:1 | 8,37:1 |
| `textoSecundario` | `superficie2` | 4,5:1 | 6,63:1 | 7,52:1 |
| `textoSuave` | `fundo` | 4,5:1 | 4,82:1 | 5,97:1 |
| `textoSuave` | `superficie` | 4,5:1 | 5,55:1 | 5,52:1 |
| `textoSuave` | `superficie2` | 4,5:1 | 5,18:1 | 4,96:1 |
| `marcaTexto` | `fundo` | 4,5:1 | 6,10:1 | 10,64:1 |
| `marcaTexto` | `superficie` | 4,5:1 | 7,02:1 | 9,84:1 |
| `marcaTexto` | `marcaSuave` | 4,5:1 | 6,12:1 | 8,21:1 |
| `marcaTexto` | `marcaLavada` | 4,5:1 | 6,56:1 | 9,37:1 |
| `sobreAcao` | `acao` | 4,5:1 | 5,02:1 | 5,02:1 |
| `sobreBarraTopo` | `barraTopo` | 4,5:1 | 5,02:1 | 9,11:1 |
| `sobreMarca` | `marca` | 3:1 | 3,30:1 | 3,30:1 |
| `marca` | `superficie` | 3:1 | 3,24:1 | 5,20:1 |
| `sobreDestaque` | `destaque` | 4,5:1 | 6,20:1 | 6,20:1 |
| `sobreDestaque` | `destaqueForte` | 4,5:1 | 4,88:1 | 4,88:1 |
| `sobreDestaque2` | `destaque2` | 4,5:1 | 5,02:1 | 5,02:1 |
| `nota` | `fundo` | 4,5:1 | 6,07:1 | 11,10:1 |
| `nota` | `superficie` | 4,5:1 | 6,98:1 | 10,27:1 |
| `nota` | `notaSuave` | 4,5:1 | 6,22:1 | 8,30:1 |
| `seloNeutroTexto` | `seloNeutroFundo` | 4,5:1 | 5,66:1 | 6,96:1 |
| `sucesso` | `superficie` | 4,5:1 | 7,02:1 | 9,84:1 |
| `sucessoTexto` | `sucessoFundo` | 4,5:1 | 6,12:1 | 8,21:1 |
| `erro` | `fundo` | 4,5:1 | 5,54:1 | 6,70:1 |
| `erro` | `superficie` | 4,5:1 | 6,37:1 | 6,20:1 |
| `erroTexto` | `erroFundo` | 4,5:1 | 5,44:1 | 5,83:1 |
| `aviso` | `superficie` | 4,5:1 | 6,98:1 | 10,27:1 |
| `avisoTexto` | `avisoFundo` | 4,5:1 | 6,22:1 | 8,30:1 |
| `info` | `superficie` | 4,5:1 | 6,60:1 | 9,51:1 |
| `info` | `infoFundo` | 4,5:1 | 5,59:1 | 8,52:1 |
| `ouroTexto` | `ouroFundo` | 4,5:1 | 6,22:1 | 8,30:1 |
| `texto` | `marcaSuave` | 4,5:1 | 14,84:1 | 12,50:1 |
| `texto` | `notaSuave` | 4,5:1 | 15,17:1 | 12,11:1 |
| `textoSecundario` | `pedra200` | 4,5:1 | 5,66:1 | 6,96:1 |
| `pedra500` | `superficie` | 4,5:1 | 5,55:1 | 5,52:1 |
| `pedra600` | `superficie` | 4,5:1 | 7,10:1 | 8,37:1 |

Os dois pares a 3:1 são de propósito: `marca` (`#16A34A`) só se usa em enchimentos
grandes, ícones e gráficos — nunca em texto pequeno.

O laranja de destaque sobre o fundo dá 2,40:1 no claro: é um enchimento (botão,
bolinha), nunca texto; o que se lê é o texto escuro por cima (6,20:1).

**Hoje (v1), para comparar** — o v1 fica como está, isto é só o ponto de partida:
branco sobre o verde `#16A34A` = 3,30:1 · branco sobre o laranja = 2,80:1 · verde
sobre o fundo = 2,93:1 · cinzento das legendas `#9CA3AF` sobre branco = 2,54:1.
Nenhum destes cumpre AA para texto normal; o v2 resolve os quatro.

## 5. Movimento

- **Categorias da página inicial "a convidar o toque"** (Danilo, 27/11): no v2
  respiram. Cada mosaico cresce até 1,025 e inclina meio grau, em 1,5 s, escalonado
  na diagonal (90 ms por coluna, 140 ms por linha); depois 6 s de descanso com o
  relógio parado. No máximo 6 vezes por visita. Não corre com "reduzir movimento",
  com a app em segundo plano, com a grelha fora de vista nem com o dedo no ecrã.
  Usa o mesmo interruptor da onda de hoje (`home_convite_categorias`).
- **Toque:** o que se toca encolhe para 0,97.
- **A carregar:** esqueleto com a forma do que vem, brilho leve (1,4 s); pára com
  "reduzir movimento".
- **Ecrã vazio:** um desenho parado da linha da serra, o que se passa, o que fazer
  e um botão.

## 6. O que se decidiu e porquê (para o Danilo poder dizer "não")

| Decisão | Porquê | Como se desfaz |
|---|---|---|
| Barra de cima e botões em `#15803D` (um tom mais fundo que o verde da marca) | branco sobre `#16A34A` dá 3,30:1 e falha o AA | trocar `acao` e `barraTopo` do v2 para `#16A34A` (2 linhas) |
| Texto escuro em cima do laranja | branco sobre laranja dá 2,80:1 | trocar `sobreDestaque` para branco (1 linha) |
| Avisos secundários em âmbar-terra, não laranja | regra do laranja: um por ecrã | trocar `nota`/`notaForte` para o laranja |
| Botões "Marcar como Pronto" e "Chamar estafeta já" do parceiro em verde no v2 | aparecem vários ao mesmo tempo (um por pedido): não podem ser todos "o destaque" | trocar `destaque2` para o laranja |
| Botão redondo de ajuda ("?") em verde no v2 | hoje é laranja e aparece em quase todos os ecrãs, ao lado do destaque do próprio ecrã: eram dois laranjas | trocar `destaque2` para o laranja |
| Modo escuro só existe com o visual v2 | o v1 tem centenas de brancos fixos; escuro por cima dele ficava ilegível | — |

## 7. O que este bloco NÃO fez (fica para a Fase 6)

Ver `PROVA.md`, secção "O que falta".
