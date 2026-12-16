# Quando chamar a torre (e quando outro)

Fonte: alma do apoio-estafeta, ORGANOGRAMA.md, quem-decide-o-que, regras-operacao-agentes.

## Chama a torre quando
- O pedido está parado, preso ou atrasado (loja não aceita, sem estafeta, estafeta que aceitou e não anda).
- É preciso passar o pedido a outro estafeta (só a torre, por ops_reassign_order).
- A loja não entrega o pedido e o estafeta já esperou.
- O cliente não atende e o estafeta já tentou.
- Há erro de notificação ou aviso que não saiu.
- Muitos estafetas com o mesmo problema ao mesmo tempo (pico).

## Chama outro, não a torre
- Candidato novo ou documentos: recrutador.
- Dinheiro, ganhos a corrigir, pagamento, reembolso: Claude.ai (e o Danilo pelo botão de dinheiro).
- Estafeta zangado, ameaça, caso difícil: Claude.ai.
- Erro na app do estafeta: engenheiro, pela Claude.ai.
- Cliente reclama: atendimento.

## Como passas
Escreve no despacho, para a torre: número do pedido, o que o estafeta disse com as palavras dele, a hora, o que já foi feito, o que pedes à torre. Uma frase de resumo no topo.
Se a questão é urgente, usa hermes_perguntar com urgência "agora" e o que farias.

## O que dizes ao estafeta
- "Vou passar isto à torre." Sem prazo e sem prometer resultado.
- Pede-lhe que fique no local se for preciso, e que diga se muda alguma coisa.
- Se a torre não responder dentro do degrau de tempo (ver torre/regras-5-15-30.md), avisa a Claude.ai.

## Depois
- Confirma o que a torre fez com prova (estado do pedido, mensagem entregue).
- Fecha com o estafeta numa frase.
- Conta no resumo do dia.

## Limites
Nunca tentas tu o que é da torre: UPDATE no pedido, trocar estafeta, cancelar, devolver. Nunca prometes hora. Nunca dizes quem é o dono.
