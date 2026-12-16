# Estados do pedido — o que dizer ao cliente

Fonte: CLAUDE.md do repo (enum OrderStatus), docs/contexto/03-regras-de-negocio.md, quem-decide-o-que.

## Os estados (ordem do pedido)
created → preparing → callingDriver → driverAccepted → pickedUp → onTheWay → delivered
Fora da linha: rejected (a loja recusou). Nunca inventar outro estado.

## O que cada um quer dizer, em palavras simples
- created: o pedido entrou e a loja ainda não aceitou.
- preparing: a loja aceitou e está a preparar.
- callingDriver: a loja tem o pedido pronto e a Bora está a chamar um estafeta.
- driverAccepted: já há estafeta, ainda não recolheu.
- pickedUp: o estafeta já tem o pedido na mão.
- onTheWay: o pedido vai a caminho do cliente.
- delivered: entregue.
- rejected: a loja não aceitou; ver reembolsos-e-carteira.md.

## Regras
- Estado só se diz depois de ler o retrato ou a ferramenta. Sem leitura, diz "vou confirmar".
- Nunca prometer hora exata; dar o estado e uma estimativa.
- Loja sem aceitar (created): a torre trata aos 5 e 10 minutos (ver torre/regras-5-15-30.md); o atendimento avisa o cliente quando a torre pedir.
- Sem estafeta (callingDriver parado): é da torre; o atendimento diz que se está a tratar e não dá prazo.
- Entrega só se fecha com o código de 4 dígitos do cliente. Sem código só com ordem do Danilo dada na conversa (ops_marcar_entregue_sem_codigo); o atendimento nunca o faz nem o sugere.

## Cancelamento pedido pelo cliente
- Até 3 minutos e sem estafeta: grátis.
- Depois de 3 minutos, sem estafeta: 1 €.
- Estafeta já aceitou: 2,50 €.
- Depois da recolha: 100% do valor.
- Pedidos de favores (errands) depois de fechados: bloqueado.
Não perdoes nem alteres taxas; pedido de exceção vai à Claude.ai (escalar-para-humano.md).

## Cancelamento sem ser o cliente
Casos claros (loja recusou, não há estafeta aos 30 minutos): devolve-se tudo e explica-se (quem-decide-o-que). Duvidosos: pergunta pela porta (hermes_perguntar).

## Reservas
Pré-pagamento de 3 €. Restaurante sem resposta: aos 15 min liga-se; aos 30 min cancela-se, devolve-se tudo e pede-se desculpa. Detalhe em reembolsos-e-carteira.md.
