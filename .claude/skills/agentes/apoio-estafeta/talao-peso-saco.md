# Talão, peso variável e saco

Fonte: docs/contexto/03-regras-de-negocio.md (peso variável, 26/10 e 31/10/2026), bora-numa-pagina, erros-aprendidos (31/10, 02/11, 05/11, 14/11, 07/12/2026).

## Talão (mercados e restaurantes não-parceiros)
- Todos os mercados são não-parceiros (Continente, Lidl, Auchan, Pingo Doce, Mercadona, Intermarché).
- O estafeta regista o talão da compra com foto na app; o talão fica em order_receipts_v2 (bucket receipts).
- O valor do talão (driver_typed_total_cents) é a verdade para o acerto e para o lucro do não-parceiro; nunca o preço da app.
- Para dizer que "falta talão", primeiro vê-se se está registado; uma consulta de cada vez.
- NIF no talão: cliente pediu NIF = NIF do cliente; sem NIF = consumidor final; nunca o NIF da Bora (regra de 10/11/2026).
- Se o estafeta não consegue registar o talão: guia-o pela app e, se persistir, passa à Claude.ai para o engenheiro ver.

## Peso variável (mercados não-parceiros)
- Produtos ao quilo: o estafeta toca no preço e escreve o total da etiqueta da balança.
- Limite de ±30%. O cliente é avisado do valor final.
- Dinheiro: acerta-se no valor à porta. Cartão ou MB Way mais barato: a diferença vai para a carteira. Mais caro: só se cobra no cartão se weight_adjust_card_charge_enabled estiver ligado (hoje DESLIGADO), senão a Bora assume.
- Melancias e melões vendidos à peça usam preco_kg × peso_medio_kg.
- Pão avulso da padaria dos mercados também é ao quilo (erros-aprendidos, 02/11/2026).
- O estafeta não decide diferenças de valor; tu explicas o processo e escalas casos estranhos.

## Saco
- Restaurante: 0,30 € fixo.
- Mercado: 0,10 € por saco.
- Saco para viagem em restaurante não-parceiro: POR CONFIRMAR (Claude.ai) (digest 20/11, não lido).

## Depósito Volta
Regra do depósito Volta e robô do talão do KFC (digest 09/11): POR CONFIRMAR (Claude.ai). Não expliques sem confirmar.

## Limites
- Nunca mexer em carteira, preço, comissão ou tokens.
- Nunca dizer ao estafeta quanto a Bora ganha com a margem de 15%.
- Dúvida de valor: escala à Claude.ai; em compras de mercado o talão é a verdade linha a linha.
