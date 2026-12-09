# Tradutor Bora v2 — quanto custa cada minuto (08/12/2026)

Preços oficiais da Google, lidos hoje em https://aistudio.google.com/docs/pricing (o antigo ai.google.dev/gemini-api/docs/pricing redireciona para lá), nível pago, em dólares:

- `gemini-4-live` (o modelo que a v1 usa): áudio que entra 3,00 $ por milhão de tokens (ou 0,005 $ por minuto), áudio que sai 12,00 $ por milhão (ou 0,018 $ por minuto), texto que entra 0,75 $, texto que sai 4,50 $. O `gemini-3.8-live` e o `gemini-3.1-flash-live-preview` têm o mesmo preço.
- `gemini-2.5-flash-lite` (texto): entrada 0,10 $ por milhão de tokens, saída 0,40 $ por milhão.
- A página diz 25 tokens por segundo de áudio.

Câmbio usado só para dar uma ideia em euros: 1 $ ≈ 0,90 € (aproximado, não é cotação do dia).

## Tamanho de uma tradução típica (medido)

Medi 20 frases típicas de conversa (entregas, farmácia, restaurante, táxi, as mesmas que o teste usa e outras do livro de frases): o português tem em média 33 caracteres (mediana 34, máximo 70) e o inglês 34 (mediana 32, máximo 53). Isto dá cerca de 9 a 10 tokens de texto por frase (contando 1 token a cada 3,5 a 4 caracteres).

## Modo Poupança (grátis para a pessoa)

O reconhecimento de voz e a voz que fala são do próprio telemóvel: custam zero ao Bora. Só a tradução de texto vai ao servidor (`action:'traduzir'`).

Por tradução, com `gemini-2.5-flash-lite`:
- entrada: instrução do servidor (estimativa de 150 tokens, ainda não vi o código do servidor novo) + frase (10 tokens) = cerca de 160 tokens → 160 × 0,10 $ / 1 000 000 = 0,000016 $
- saída: cerca de 12 tokens (tradução + língua detetada) → 12 × 0,40 $ / 1 000 000 = 0,0000048 $
- total: cerca de 0,000021 $ por tradução

Numa conversa a sério cabem 4 a 6 frases por minuto (cada um fala uns 4 s, a voz do telemóvel diz a tradução em 2 a 3 s).
- **Custo por minuto de conversa: cerca de 0,0001 $ (0,0001 €)**, ou seja 1 cêntimo dá para uns 100 minutos.
- Uma pessoa que fale 1 hora por dia custa uns 0,6 cêntimos por mês.

## Modo Voz natural (premium, 10 minutos grátis por dia)

O telemóvel manda o som do microfone ao Gemini Live durante toda a ligação, menos quando a tradução está a tocar (a página cala o microfone para não se ouvir a ela própria). O Gemini devolve a tradução em áudio.

Num minuto de conversa típica (estimativa, ainda não medida em conversa real: a tradução toca 40 a 50 % do tempo):
- áudio que entra: cerca de 0,6 min × 0,005 $ = 0,003 $
- áudio que sai: cerca de 0,45 min × 0,018 $ = 0,0081 $
- texto (instrução de 250 tokens e transcrições): menos de 0,001 $
- **Custo por minuto: cerca de 0,012 $ (cerca de 1,1 cêntimos)**.

Cuidado (confirmar com a fatura do primeiro dia): o Live cobra de novo os tokens que ficam na memória da conversa em cada volta. Numa ligação longa o custo por minuto sobe; a página usa `slidingWindow` para limitar a memória. Conta de pior caso razoável: até 0,02 a 0,03 $ por minuto em ligações de 10 minutos. E cada ligação nova conta pelo menos 60 s no servidor, por isso a página só religa 2 vezes e depois passa à Poupança.

- 10 minutos grátis por dia: 0,12 $ por pessoa por dia no máximo (pior caso 0,30 $).
- Pacote de 1 hora a 1,99 €: custa ao Bora 0,72 $ (pior caso 1,80 $) antes das taxas do MB WAY e do Stripe: margem fina no pior caso.
- Tokens: 5 tokens por minuto. 10 minutos (50 tokens) custam ao Bora uns 0,12 $.

## Comparação

A Voz natural custa cerca de 100 vezes mais por minuto do que a Poupança. Por isso a Poupança é o modo por defeito e é ilimitada, e a Voz natural tem minutos contados.
