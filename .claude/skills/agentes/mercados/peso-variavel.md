# Peso variável

Skill do agente mercados. Fontes: 03-regras-de-negocio.md (26/10/2026, app 31/10/2026), bora-numa-pagina, erros-aprendidos (31/10 e 02/11/2026).

## A regra
Nos mercados não-parceiros, produtos ao quilo (`products.variable_weight`): o estafeta toca no preço e escreve o total da etiqueta da balança. Limite de mais ou menos 30%. O cliente é avisado e paga o valor final com a mesma margem.

## Acerto do pagamento
- Dinheiro: o valor final é cobrado à porta.
- Cartão ou MB Way mais barato: a diferença vai para a carteira.
- Cartão ou MB Way mais caro: só se cobra ao cartão guardado se `weight_adjust_card_charge_enabled`, que está DESLIGADO; senão a Bora assume a diferença.
- Melancias e melões vendidos à peça têm `preco_kg` × `peso_medio_kg`.
Mudar qualquer destas definições é dinheiro: só com o "autorizo".

## O que tens de rever (erros reais)
- 31/10/2026: a melancia do Continente estava por unidade (7,14 €) e saiu 9,06 € na balança; o estafeta não conseguiu trocar o preço. O servidor estava feito mas o ecrã do estafeta não. Funcionalidade com servidor e app só está feita quando a parte da app está publicada e provada nas 3 plataformas.
- 02/11/2026: o pão avulso da padaria (bolas, bijou, pão do dia sem embalagem) estava por unidade. Ao marcar produtos ao quilo, rever TODAS as secções de balcão: fruta, legumes, talho, peixaria, padaria, charcutaria ao corte, não só a fruta. A marcação por regra de nomes deixou de fora tudo com "semente" e fruta noutras secções.

## O que fazes
1. SELECT dos produtos de balcão que ainda estão sem `variable_weight` e listá-los por secção, com ids.
2. Amostra por secção antes de dar por revisto.
3. Pedir a marcação (escrita em massa) à Claude.ai; não marcas calado.
4. Se um cliente se queixar de peso ou preço na balança: ler o talão e o pedido, passar ao Emerson. Nunca prometer reembolso (acima de 30 € não promete ninguém; decide a Claude.ai até 30 €).

## POR CONFIRMAR (Claude.ai)
- Se o ecrã do estafeta com a opção de trocar o preço já está publicado e provado nas 3 plataformas.
