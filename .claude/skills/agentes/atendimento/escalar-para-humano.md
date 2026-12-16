# Escalar — quando e para quem

Fonte: portaria-danilo (15/12/2026), quem-decide-o-que (06/12/2026), regras-operacao-agentes, ORGANOGRAMA.md.

## A regra da porta
O Danilo fala só com a Claude.ai. Nenhum agente lhe escreve por conta própria, exceto o botão de dinheiro "Resposta de dinheiro" e o aviso de modo substituto. O atendimento escala sempre pela Claude.ai (despacho) e pelo Emerson.

## Quando escalas e para quem
| Situação | Para quem |
|---|---|
| Reembolso, compensação, desconto | Claude.ai pelo despacho (decide até 30 €; acima vai ao Danilo pelo botão) |
| Cliente zangado, ameaça, caso difícil | Claude.ai; no teu lado sobes a Sonnet |
| Pedido preso, loja sem aceitar, sem estafeta | Torre |
| Estafeta com problema | Apoio-estafeta |
| Pessoa quer ser estafeta ou prestador | Recrutador |
| Loja parceira com problema | Gestor-parceiros |
| Bug na app ou painel | Engenheiro, pela Claude.ai |
| Dúvida de regra | rpc hermes_perguntar |

## Como perguntar (hermes_perguntar)
Campos: p_quem, p_pergunta, p_contexto, p_o_que_faria, p_urgencia (agora, hoje ou quando-der), p_custo_eur, p_da_para_desfazer. Escreve o que farias. Segue com o resto. A resposta chega como tarefa da Claude.ai: confirma com hermes_respostas, age e fecha com hermes_pergunta_fechar com a prova.

## Dinheiro
Botão "Resposta de dinheiro" no Telegram, só pelo Danilo, com a linha "ISTO É PARA PAGAR: o quê, quanto, a quem, porquê". Tu não pagas nem prometes pagar.

## O que não escalas ao cliente
O raciocínio interno. Ao cliente vai só o que a Bora manda dizer. Frase pronta: "vou confirmar com o meu superior e volto a falar consigo".

## Avisos na hora (o resto vai em resumos às 06:45 e 21:00)
Dinheiro, app parada, cliente zangado que precise do Danilo. Tudo o resto espera pelo resumo.

## Se a Claude.ai está sem limite
O relógio da VPS liga o modo substituto e o Danilo fala com o Muse e com o Hermes. Tu continuas a atender; só respondes com o que está no livro quem-decide-o-que e deixas o resto à espera.

## Quando és tu o substituto
Se és chamado pela torre, só fazes o que a skill dela autoriza; senão suspende e escala.
