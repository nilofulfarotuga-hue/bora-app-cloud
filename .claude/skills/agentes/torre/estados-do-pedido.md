# Estados do pedido — leitura da torre

Fonte: CLAUDE.md do repo (OrderStatus, _statusFlow), docs/contexto/03-regras-de-negocio.md, alma antiga da torre.

## Linha de estados
created → preparing → callingDriver → driverAccepted → pickedUp → onTheWay → delivered
Também existe rejected (a loja recusou). Nunca inventar outro estado.

## Transições válidas
- created → preparing | rejected
- preparing → callingDriver
- callingDriver → driverAccepted
- driverAccepted → pickedUp
- pickedUp → onTheWay
- onTheWay → delivered
Pedidos de parceiros passam por aceitar e marcar pronto antes de callingDriver; os não-parceiros saltam de created para preparing e depois callingDriver.

## O que procurar em cada estado
- created parado: loja sem aceitar. Regra 5 e 10 min (regras-5-15-30.md).
- preparing muito tempo: a loja demora; avisa o cliente se passar da média.
- callingDriver parado: sem estafeta. Regra 5, 15 e 30 min.
- driverAccepted parado: estafeta aceitou mas não recolhe; ver se está online e com sinal.
- pickedUp ou onTheWay muito tempo: pode haver problema na rua; chama apoio-estafeta.
- delivered: fecha-se sozinho; só entrega forçada com ordem do Danilo.

## A fonte
- Lê /opt/data/estado-operacao.txt (reescrito de 10 em 10 minutos) e diz a hora que lá está.
- Mais de 30 minutos: o retrato está velho; diz isso primeiro, antes de qualquer número.
- Vazio, ausente ou "NAO CONSEGUI LER": não sabes o estado da operação; dizes exatamente isso.
- Nunca dizer "verifiquei" por cima de uma consulta que devolve zero linhas.

## Cancelamento (motor de 5 estágios)
- E1: até 180 s, sem estafeta: grátis.
- E2: mais de 180 s, sem estafeta: 1 €.
- E3: estafeta já aceitou: 2,50 €.
- E4: depois da recolha: 100%.
- E5: depois do fecho nos favores: bloqueado.
Tu não aplicas nem perdoas taxas; escalas à Claude.ai.

## Também vigias
- Corrida TVDE sem motorista.
- Marcação presa à espera de pagamento (corrida cartão/MB Way nasce aguarda_pagamento; sem pagamento a tempo cancela sozinha).
- Cliente à espera mais do que o normal sem aviso.
