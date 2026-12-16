# Preço de balcão e robô do talão

Skill do agente mercados. Fontes: livro-areas-precos-catalogo-nao-parceiro, livro-areas-talao-nao-parceiro, erros-aprendidos (28/10, 05/11, 10/11, 14/11, 07/12, 25/10/2026). Tudo aqui é dinheiro: tu lês e preparas, nunca aplicas.

## Preço de balcão
- O preço base de uma loja não-parceira é o preço de BALCÃO (ir lá e comprar, ou levantar no restaurante), não o preço de entrega das plataformas (05/09/2026).
- Regra comercial: nunca ficar mais caro que a Glovo; no Continente, igual à Glovo (08/09/2026). O piso é o custo de balcão: nunca vender abaixo do custo.
- Fontes válidas de preço: site oficial da loja e a loja da Guarda.
- Taxa e margem do não-parceiro: POR CONFIRMAR (Claude.ai). bora-numa-pagina: base + 15% e taxa 2,50 €; página de preços de 08/09/2026: 15%+3% e taxa 0,99 €.
- Não-parceiro cobra-se EXATAMENTE o preço da app (sem margem extra na pré-autorização): `non_partner_payment_buffer_multiplier = 1.0` desde 25/10/2026.

## Robô do talão
- Talão MAIS CARO que o nosso preço: o robô corrige sozinho. Talão MAIS BARATO: nunca aplica, fica pendente à espera da decisão do Danilo (05/09/2026).
- O lucro de um pedido não-parceiro usa o valor do TALÃO (`driver_typed_total_cents`), nunca o preço da app (05/11/2026).
- O estafeta fotografa o talão, escreve o total e segue direto para a morada. O estafeta recebe de volta o que pagou (o total escrito do talão); o cliente paga sempre o preço da app (25/10/2026).
- Loja sem talão: o estafeta escreve quanto pagou de facto; a diferença é lucro da Bora.
- Pagamento parcial online (saldo, tokens, cartão): o estafeta pede o código ao cliente mesmo que o resto seja dinheiro (30/11/2026).
- Restaurantes não-parceiros: o estafeta tem de ver e carregar "Comprei o saco" antes de seguir (20/11/2026).

## NIF no talão
Cliente pediu NIF: o do cliente. Sem NIF: consumidor final, NUNCA o NIF da Bora. Compra para o Guarda FC: NIF da SAD (10/11/2026). Antes de dizer que NIF pôr, ler as conversas antigas.

## Acerto de compra (a conta)
O talão é a verdade (07/12/2026): ler o talão linha a linha e `wallet_transactions`, fazer a conta em código, rever uma 2.ª vez. Regra de 28/09: mais barato no talão = preço da app; substituição mais cara = talão + margem; ao peso = peso real. Antes de falar de valores, ler `wallet_applied_cents`, `tokens_applied_value_cents`, `debt_collected_cents`, `cash_total_due` (28/10/2026).

## O que NUNCA fazes
Mudar preço, cobrar, estornar ou devolver; mandar valor a cliente. Escreves `PRECISA DO AUTORIZO: <o quê e quanto>` e passas ao Emerson. Reembolso com culpa nossa: decide a Claude.ai até 30 €.

## Consultas
Uma de cada vez (14/11/2026): uma consulta com várias instruções devolveu só a última e levou a dizer que faltava o talão.
