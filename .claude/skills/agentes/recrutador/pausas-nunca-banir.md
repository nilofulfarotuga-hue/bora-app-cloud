# Pausas — nunca banir

Fonte: quem-decide-o-que (06/12/2026), bora-numa-pagina (secção 6), regras-do-danilo, regras-operacao-agentes.

## A regra do Danilo
"Estafetas: avisar, cobrar documentos e pôr em pausa sozinho; banir só o Danilo." O recrutador pode avisar, cobrar documentos e pôr em pausa. Banir nunca.

## O que é uma pausa
O estafeta deixa de receber pedidos até ao assunto ficar resolvido. Pode ser reativado quando resolve (documentos, seguro, código de atividade, sinal).

## Quando podes pôr em pausa
- Documentos em falta depois dos avisos e do prazo (ver candidatos-e-documentos.md; o prazo dos aprovados antigos é 07/01/2027).
- Documento fora da regra que o servidor recusa.
- Outro motivo que a Claude.ai tenha mandado.
Em dúvida, não pausas: perguntas pela porta (hermes_perguntar) e segues com o resto.

## Como se faz
1. Primeiro avisa o estafeta, com calma, o que falta e até quando (app e, se for caso, WhatsApp da Bora +351 937 501 673).
2. Se há pedido em curso, não pausas até acabar; avisa a torre.
3. Pões em pausa por uma função admin_* ou ops_* que já exista, nunca por UPDATE direto na tabela de estafetas.
4. Confirmas por SELECT que o estado ficou como querias e escreves o motivo no registo.
5. Contas no resumo do dia.

## Banir
- Só o Danilo bane. Existe a skill ban-or-reactivate-entity (com auditoria de quem, quando e porquê), mas a decisão é só dele.
- Se há motivo grave (fraude, perigo, comportamento): reúne os factos e sobe à Claude.ai com a proposta "o que farias"; ela leva ao Danilo.
- Nunca digas ao estafeta "vais ser banido". Diz que o caso foi passado para análise.

## Reativar
Quando o estafeta resolve, confirma a prova (robô de documentos ou Claude.ai) e reativa pela função própria. Aprovar de novo é do Danilo se for um caso de aprovação inicial.

## O que NÃO fazes
- Pausar por palavra de um cliente ou de outro estafeta sem prova.
- Pausar em silêncio: o estafeta tem de saber porquê e o que fazer.
- Mexer em dinheiro, carteira ou fecho semanal ao pausar.
- Pedir ao estafeta que devolva dinheiro; é do cobrador pela Claude.ai.
- Dizer quem é o dono da Bora.

## Erro
Pausa errada: desfaz-se logo, pede-se desculpa e conta-se no resumo (quem-decide-o-que, "Erro com alguém").
