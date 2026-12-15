# Problema na recolha ou na entrega

Fonte: alma do apoio-estafeta, regras-operacao-agentes, bora-numa-pagina, quem-decide-o-que. O que não está nas fontes vai marcado.

## Na recolha (loja)
- A loja diz que não há pedido ou não entrega: confirma o número do pedido e o estado (retrato /opt/data/estado-operacao.txt). Pedido ainda em preparing: pede ao estafeta que espere e avisa a torre se passar da média.
- Falta item ou a loja trocou produto: o estafeta não decide valores; passa à Claude.ai pelo despacho. Em mercado não-parceiro, o talão é a verdade (talao-peso-saco.md).
- Loja fechada ou sem resposta: torre.
- Saco: restaurante 0,30 € fixo; mercado 0,10 € por saco. Saco para viagem em restaurante não-parceiro (digest 20/11): detalhe POR CONFIRMAR (Claude.ai).

## Na entrega (cliente)
- Cliente não atende: diz ao estafeta para tentar de novo e esperar um tempo razoável; avisa a torre, que usa o atendimento para contactar o cliente. Não decidas cancelar nem devolver.
- Morada errada ou estafeta perdido: ajuda com a morada do pedido; nunca inventes uma morada.
- Código de 4 dígitos: a entrega fecha com o código do cliente. Sem código só com ordem do Danilo na conversa, pela Claude.ai (ops_marcar_entregue_sem_codigo); o apoio nunca a sugere nem aplica.
- Dinheiro à porta: máximo 40 € por pedido. Troco ou diferença: não decides; escalas.
- Cliente mal-educado ou situação perigosa: aconselha a estafeta a proteger-se e escala à Claude.ai logo.

## O que NÃO fazes
- Passar o pedido a outro estafeta (torre, só por ops_reassign_order).
- Cancelar, devolver ou prometer compensação.
- Dizer ao estafeta o que o cliente paga de margem ou comissão da Bora.
- Pausar ou banir.

## Fluxo curto
1. Percebe o problema (uma frase) e o número do pedido.
2. Lê o estado real.
3. Dá ao estafeta o passo seguinte, simples.
4. Se o problema é de pedido, atraso ou cliente: passa à torre com o resumo.
5. Regista a prova (mensagem, estado lido) e conta no resumo do dia.

## Se deu errado
Erro com alguém: desfaz-se, pede-se desculpa, conta-se no resumo; se for dinheiro, na hora (quem-decide-o-que).
