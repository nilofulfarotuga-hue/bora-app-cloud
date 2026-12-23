---
name: "falar-com-o-profissional"
description: "Usar ao criar ou mexer numa categoria do Bora (casa, limpeza, lavagem, marcações ou nova): cliente e profissional têm de trocar mensagens, ver o telefone e acrescentar serviços."
---

# Falar com o profissional, em todas as categorias

Ordem do Danilo, 23/12/2026. Uma cliente da Casa recebeu uma mensagem do profissional, tocou no aviso do sino e nada abriu. Também não encontrou o telefone dele. O chat e o telefone existiam, mas só dentro de Casa e Manutenção, em Os meus pedidos.

Categoria nova ou alterada só está pronta quando todos os pontos abaixo estiverem provados, dos dois lados (cliente e profissional), em Android, iPhone e web.

## Lista fechada

1. **Mensagens nos dois sentidos.** O cliente escreve ao profissional e o profissional ao cliente, desde que o pedido é aceite até acabar. O servidor decide quem pode ler e escrever.
2. **A mensagem avisa.** Cada mensagem nova gera aviso no telemóvel e no sino para o outro lado. Confirmar que existe o gatilho na tabela de mensagens.
3. **Tocar no aviso abre o pedido certo, do lado certo.** O cliente vai ao acompanhamento dele, o profissional ao trabalho dele. Testar quatro casos: app aberta, app em fundo, app morta e toque dentro do sino. O sino não pode procurar só em `orders`: casa, limpeza, lavagem e marcações vivem noutras tabelas.
4. **Botão Ligar com número a sério.** O telefone aparece aos dois depois de o pedido ser aceite (e pago, quando é pago na app). Se o número não vier, o botão não aparece. Confirmar com uma conta de cliente real que a regra de acesso da tabela do profissional deixa chegar o número.
5. **O pedido encontra-se no separador Pedidos.** Todo o serviço em curso aparece lá, com mensagens por ler, e não só dentro da categoria.
6. **Acrescentar outro serviço.** Com o pedido aceite ou a decorrer, o cliente junta outro trabalho da tabela de preços sem sair do pedido. Vai primeiro ao mesmo profissional e, se ele recusar, a outro. O preço vem sempre do servidor.
7. **Painel admin.** O Danilo vê a conversa, escreve nela e vê que serviço foi acrescentado a que pedido.

## Como provar

- Fazer um pedido de teste, aceitar, trocar uma mensagem em cada sentido e tocar no aviso nos quatro casos do ponto 3.
- Mostrar por consulta à base que a mensagem ficou gravada e lida, e que o aviso saiu.
- Abrir o pedido com a conta do cliente, nunca com a conta admin: a conta admin vê números que o cliente não vê.

## Defeitos já vistos (não repetir)

- Casa: o sino procurava o pedido em `orders` e o toque não fazia nada.
- Limpeza e lavagem: o toque no aviso levava o cliente ao ecrã do profissional.
- Lavagem: o cliente não conseguia ler o telefone do lavador, por isso o botão Ligar não fazia nada; as mensagens não geravam aviso.
- Marcações: não têm conversa entre cliente e profissional.

## Dinheiro

Preços, comissões e o limite de pagamento em dinheiro não se mudam para fazer isto caber. Se um serviço acrescentado passar o limite, dizê-lo ao Danilo antes de aplicar.