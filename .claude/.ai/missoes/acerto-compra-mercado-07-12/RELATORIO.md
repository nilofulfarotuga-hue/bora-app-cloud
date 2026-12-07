# Acerto da compra de mercado — relatório (07/12/2026)

Fiz isto. A conta da compra de mercado passou a ser uma só: o que foi acrescentado (preço do talão mais a
margem de 15%), as substituições (talão mais margem, menos o preço da app), o peso real e os sacos, menos o
que não havia. Se a conta der a favor do cliente, a diferença vai para o saldo livre dele e ele é avisado; se
der a mais, cobra-se só essa diferença no cartão (com a descrição "Bora — acerto da compra do pedido X");
abaixo de 0,50 € ou acima de 50 € no cartão, ou em MB Way, fica por conta do Bora. Em dinheiro, paga-se o valor
final ao estafeta. A conta fica gravada numa tabela nova (order_purchase_acerto) que a app, o painel e o robô
do suporte usam. Testei a conta com 9 casos (só faltas, só acrescentados, faltas maiores, acrescentados maiores
em MB Way, substituição mais barata, peso que sobe e desce, dinheiro, e o caso real da Dona Isabel): os 9
certos em produção. No caso real a conta nova daria "devolvemos 17,62 € ao teu saldo" numa só mensagem, em vez
de 18,55 € no saldo calado mais 9,64 € cobrados à parte. O pedido real não foi tocado.

Também ficou: o aviso de peso passa a falar só da diferença daquele produto ("fica mais barato 0,12 €", nunca
"vai ser cobrada" quando desceu); a leitura do talão compara o talão com o pedido (comprado que não aparece no
talão, linha do talão que não é do pedido, sacos do talão contra os da app), avisa o estafeta no sino e regista
o erro; na app do cliente aparece "Conta final da compra" no pedido, com cada parte e o total final; no painel
aparece a conta líquida do pedido e o botão "Devolver saldo ao cartão"; o robô do suporte sabe explicar a conta.
O prémio do check-in não se perde quando a falta baixa o valor: o mínimo só se confere ao fazer o pedido.

Falta isto (porquê). A peça principal, a função que fecha o talão com a conta nova, e o aviso de peso não
foram aplicados no servidor: a trava do PC recusa porque essas funções já liam o cofre de chaves. Também o
registo da devolução ao cartão (mexe na carteira). Estão prontos em
supabase/migrations/PROPOSTA_20261207_acerto_compra_mercado.sql e no livro, página
proposta-acerto-compra-mercado-07-12, para a Claude.ai aplicar. Enquanto não for aplicada, o fecho continua
como antes. O envio do código para o GitHub deu erro 403 (a credencial do PC só lê, já conhecido): o código
está no PC, no ramo ai/2026-12-07-acerto-compra-mercado (pasta C:\BoraLocal\projetosflutter\bora-acerto-compra),
por isso a app não foi publicada nas lojas.

Erros que encontrei pelo caminho. As instruções do robô do suporte para "item em falta" e "diferença de preço"
falavam de uma reserva de 15% no cartão que hoje não corresponde ao que acontece; acrescentei a regra certa por
cima, mas o texto antigo continua lá. A Edge de reembolso (refund) só usa a chave Stripe pessoal: num pedido
pago na conta da empresa o botão "Devolver saldo ao cartão" vai dar erro (não tira nada do saldo nesse caso).
A pasta principal do repositório no PC está 1633 versões atrás do servidor. O aviso de peso na app (texto
"a diferença vai para a tua carteira no fim") ainda soma só o peso; com a conta nova devia dizer "entra na
conta final da compra".

No servidor: a Edge da cobrança (cobrar-diferenca-peso, versão 12) e a da leitura do talão (ocr-receipt,
versão 27) já estão no ar com o código novo. A do aviso "Compra concluída" (notify-purchase-finalized) foi
recusada pela trava, que a trata como função de dinheiro só pelo nome; a mudança está no patch
.claude/.ai/missoes/acerto-compra-mercado-07-12/notify-purchase-finalized.patch.

Próximo passo. A Claude.ai aplica a proposta do livro e envia o ramo para publicar nas 3 lojas.
