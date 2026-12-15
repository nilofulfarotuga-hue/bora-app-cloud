---
name: texto-humano-bora
description: "Última passagem a qualquer texto do Bora antes de sair (post, legenda, grupo, anúncio, notificação, resposta do robô): tira os vícios de texto de IA e põe a voz de uma pessoa da Guarda, em PT-PT. Usar SEMPRE antes de publicar ou enviar texto do Bora, e quando o Danilo disser que um texto parece de robô."
metadata:
  type: marketing
  versao: 1
  criada_por: radar-pendentes-2026-12-15
---

# Texto humano do Bora (PT-PT)

Complementa `ferramentas/vps/social/VOZ-HUMANA.md` (as 7 regras da voz, que mandam) e a referência em inglês
`diretor-criativo/referencias/stop-slop`. Não inventa factos, preços nem promessas: só muda a forma de dizer.

## Como usar
1. Ler o texto em voz alta. Se ninguém da Guarda diria aquilo ao balcão, reescrever.
2. `python .claude/skills/texto-humano-bora/scripts/verificar.py "texto"` (ou `--ficheiro x.txt`): aponta os vícios.
   Resultado 1 = há vícios a tratar; 0 = limpo. É uma ajuda, não substitui a leitura.
3. Comparar com os exemplos reais de baixo: comprimento, pessoa, uma só chamada.

## Vícios de IA: apanhar e trocar
| Vício | Em vez disso |
|---|---|
| "Não é só X, é Y" / "mais do que uma app" / "X? Esquece." | dizer logo o Y |
| Três coisas sempre ("rápido, fácil e seguro") | uma só, a que interessa a quem lê |
| Travessão a ligar frases ( — ) | ponto final ou vírgula |
| Frase de impacto no fim ("A tua cidade inteira numa app.") | a chamada concreta (pedir, link, código) |
| Pergunta de gancho em todas as peças ("Fome? Saudades? Sem tempo?") | no máximo uma em cada três peças |
| descobre, experiência, solução, plataforma, na ponta dos dedos, sem complicações, revolucionar, elevar, mergulha | a palavra do dia a dia: pede, leva, vamos buscar |
| Mais de 1 emoji, ou emoji em vez de palavra | zero, ou só o 👉 do link |
| "Que bom que nos encontrou!", "Excelente pergunta!", "Espero ter ajudado" | responder direto ao que a pessoa perguntou |
| Listas e negritos numa mensagem de conversa | uma ou duas frases seguidas |
| Elogio ou urgência vazios ("imperdível", "não percas") | o facto que faz querer (o prato, a hora, a rua) |

## Língua
- PT-PT: telemóvel, ecrã, pequeno-almoço, autocarro, frigorífico, sandes; "levamos-to", "estás a pedir", não "está pedindo".
- Redes e grupos: "tu". Robô do WhatsApp com clientes e parceiros: "você" sem escrever a palavra ("Diga o que precisa").
- Grupos de brasileiros na Guarda: PT-PT simples, sem imitar brasileiro.

## Nunca
- Comissões, meses grátis ou condições de parceiro (cada um é tratado à parte: "fala connosco").
- Números de pedidos, nomes de clientes ou horas que não aconteceram. Lojas que a app não mostra ou "em breve".
- Dizer ou dar a entender quem é o dono do Bora.

## Exemplos reais (grupos da Guarda, plano de 09 a 15/11, e legendas da loja do dia)
1. "Segunda-feira e o frigorífico a pedir socorro? A Boom! Burger aqui da Guarda faz o Duplo Smash, nós vamos lá buscar e levamos-to a casa."
2. "Lanche resolvido: a Keli, do Sabores do Brasil, faz por encomenda coxinhas, kibe e enroladinhos, e nós entregamos onde estiveres na Guarda."
3. "A meio da semana sabe bem um açaí. O da Goola chega-te a casa bem fresco: pedes na app Bora e vamos nós buscar."
4. "Este é o King Elvis da Boom! Burger, fotografado lá dentro pelo próprio dono. Se te apetece, pedes na app Bora e nós levamos-to à porta."
5. "Sexta-feira, amigos lá em casa? Um cento de salgados da Keli resolve. Encomendas na app Bora com tempo e nós vamos buscar e entregar."
6. "Domingo é dia de bolo. Este é o bolo de cenoura com brigadeiro da Keli, feito por encomenda aqui na Guarda."
7. "Festa marcada? A Keli faz os salgados por encomenda e nós vamos buscá-los para ti."
8. "Está frio para sair? Pedes na app e vamos nós lá buscar, com o saco fechado até tua casa."
9. "Esqueceste-te de alguma coisa? Fazes a lista no telemóvel, um de nós vai ao supermercado e deixa-te as compras à porta."
10. "Chuva lá fora e a despensa vazia? Pedes as compras na app e vamos nós buscar."
11. "Domingo de manhã não tem de ser lavar o carro. Marcação de lavagem automóvel pela app, na Guarda."

## Exemplos reais (robô do WhatsApp, respostas enviadas em dezembro)
12. "Sim, a Farmácia Rêgo está aberta agora e disponível na app. Hoje fecha às 22:00."
13. "A sua nota de voz não chegou com som. Pode enviá-la outra vez ou escrever a mensagem?"
14. "Esta também chegou sem som, já é a terceira. Se calhar é melhor escrever aqui o que precisa."
15. "Olá! Estou aqui. Diga o que precisa."
16. "Boa noite! Fico contente que tenha gostado. Com quem estou a falar, e de que loja é?"

O que têm em comum: alguém concreto (a Keli, o dono da Boom!), um pormenor verdadeiro, quem leva somos "nós", e uma só
coisa a fazer no fim.

## Antes e depois (textos que saíram ou estavam prontos)
- Antes: "Que bom que nos encontrou! Aqui é a Bora, a app de entregas da Guarda: restaurantes, supermercados, farmácia,
  Favores e outros serviços. Em que posso ajudar?"
  Depois: "Olá! Daqui é a Bora, as entregas da Guarda. O que precisa hoje?"
- Antes: "A tua cidade inteira numa app. → Pede já no Bora"
  Depois: "Precisas de alguma coisa do centro? Pedes na app e um de nós vai buscar."
- Antes: "Fome entre aulas? 🍔🍟🍗 McDonald's, Burger King e KFC no Bora, direto para a tua residência na Guarda."
  Depois: "Se o almoço entre aulas é no McDonald's, pede na app e nós levamos-to à residência."

## Onde isto entra
- `diretor-criativo` (passo 4, copy) e `social-publisher` (antes de agendar) correm esta passagem.
- Robô das redes na VPS: lê `VOZ-HUMANA.md`, que aponta para aqui. Refinador: quando for instalado, esta é a lente do texto.
