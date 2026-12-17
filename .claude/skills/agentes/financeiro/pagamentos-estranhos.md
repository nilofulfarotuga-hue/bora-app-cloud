# pagamentos-estranhos — um pagamento que não bate com nenhum pedido

Exemplo real: PaymentIntent pi_3UmyzkGlT3R2jCYp0Zt8gE25 de 5 €, sem metadata (sem order_id, sem cliente). O vigia de
reconciliação já cria avisos no despacho (ex.: 2691 de 11/12, "pi_metadata"); o financeiro confere e explica, nunca
corrige dinheiro.

Sinais (só leitura, pela porta):
- PaymentIntent/cobrança da Stripe sem metadata.order_id, ou com order_id que não existe em orders.
- Pedido pago na app sem cobrança correspondente (payment_status paid/authorized sem pi).
- Reembolso sem pedido cancelado, reembolsos repetidos à mesma pessoa, reembolso acima de 30 € (limite da Claude.ai).
- Pedido em dinheiro acima de 40 € (limite do Bora).
- Diferença entre cash_total_due e o total cobrado no fecho semanal.

O que se faz:
1. Juntar a prova: id, valor, hora, o que a base tem (SELECT pela porta; a Stripe só pelo que o fecho/stripe_extrato já
   traz — o financeiro não tem a chave da Stripe).
2. Escrever no caderno (secção 6) e no e2e_log (`financeiro`, `pagamento-estranho-<id>`, estado `info`) o que se viu e a
   hipótese (ex.: "teste de 5 € de 16/12 do Danilo?", "pagamento por link sem draft").
3. Perguntar à Claude.ai pela caixa `hermes_perguntar` (urgência "hoje" se houver cliente à espera; "agora" se for acima
   de 30 € ou parecer fraude).
4. Nunca reembolsar, cancelar, mexer em ledger/wallets/orders, nem falar com o cliente.

Mensal: no fecho (`fecho-mensal-hugo.md`) entra a lista dos pagamentos estranhos do mês com o estado (explicado /
por explicar), para o Hugo saber o que não está em nenhuma fatura.
