# B38 · Pedido por telefone pago por link: o dinheiro, conta a conta

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo fazer o
que mexe com o dinheiro aí"), só para PREPARAR. Nada aplicado em produção. Interruptor
`feature_pedido_telefone` nasce `false`.

## De onde vem cada euro

1. **Ninguém calcula preço no B38.** O total que a atendente lê é o da cotação OFICIAL
   (`quote_order_pricing`, a mesma que a app usa), pedida em nome da conta de quem liga
   (`_b38_cotacao_oficial` empresta a identidade só durante a cotação e devolve a anterior).
   O valor cobrado é o `payment_buffer_total` (o mesmo campo que a `create-payment-intent` cobra
   na app).
2. **O pagamento é o caminho de sempre.** A Edge `pedido-telefone` (ação `pagar`) cria um
   `payment_drafts` com a entrada do `create_order` e um PaymentIntent com `metadata.draft_id`.
   Quando a Stripe confirma, o `stripe-webhook` chama a `finalize-order-from-intent`, que cria o
   pedido pelo `create_order` → `_create_order_core`. O B38 não toca em nenhum dos três.
3. **A entrada do pedido não usa dinheiro guardado:** carteira 0, sem tokens, sem dívida, sem
   vale (`_b38_entrada`). Quem paga o link paga o total todo.
4. **Nunca se cobra um valor que ninguém ouviu:** ao abrir o link a base volta a cotar; se der
   outro valor (o restaurante mudou o preço), o link é cancelado com o motivo `preco_mudou`.
   Ligar um PaymentIntent com valor diferente do ouvido é recusado (`valor_diferente`).
5. **Um pagamento por pedido:** o 2.º PaymentIntent no mesmo pedido é recusado; 12 toques em
   "Pagar" ao mesmo tempo dão 1 reserva (prova de corrida).
6. **Travas antes do link:** máximo `pedido_telefone_max_cents` = 80,00 €; carteira abaixo de
   `wallet_max_negative_balance_cents` recusada antes do link (o `create_order` recusava depois
   de pago); 3 links por número por dia; cotação com mais de 30 min tem de ser refeita.
7. **Cancelar:** antes de haver pagamento, o painel cancela (com motivo, na auditoria). Depois de
   pago, cancela-se o pedido pelo caminho normal, que trata da devolução (o B38 não devolve nada).

## As contas feitas à mão (base local, imitação da cotação com as regras da app)

Regras da imitação (`00_base_local.sql`): restaurante parceiro ×1,05 + taxa de serviço 5 %;
não parceiro ×1,15 sem taxa de serviço; entrega 2,50 € + 0,50 € por km acima de 4 (arredondado
para cima); saco 0,30 €. Em produção quem manda é a `quote_order_pricing` real
(`PROVA_EM_ROLLBACK_b38.sql` compara com ela).

| Caso | Conta | Total |
|------|-------|-------|
| Maria, Tasca (parceiro): 2 sopas (2,00) + 1 bacalhau (9,50), perto | (2×2,00 + 9,50) = 13,50 × 1,05 = 14,175 → **14,18**; serviço 5 % de 14,18 = 0,709 → **0,71**; entrega **2,50**; saco **0,30** | 14,18 + 0,71 + 2,50 + 0,30 = **17,69 €** |
| Não parceiro: 2 frangos (7,00) | 2×7,00 = 14,00 × 1,15 = **16,10**; sem serviço; entrega **2,50**; saco **0,30** | 16,10 + 2,50 + 0,30 = **18,90 €** |
| O mesmo pedido da Maria, longe (9,48 km de estrada) | km acima de 4 = 5,48 → 6 × 0,50 = 3,00; entrega 2,50 + 3,00 = **5,50** | 14,18 + 0,71 + 5,50 + 0,30 = **20,69 €** |
| 8 bacalhaus | 8×9,50 = 76,00 × 1,05 = **79,80**; serviço **3,99**; entrega 2,50; saco 0,30 | **86,59 €** > 80,00 € → recusado antes do link |
| Prova em rollback (local): 2 bacalhaus | 19,00 × 1,05 = **19,95**; serviço **1,00**; entrega 2,50; saco 0,30 | **23,75 €** = cotação oficial (`oficial=23.75`) |
| Painel, resumo do mês | 2 pedidos pagos de 17,69 € | 17,69 + 17,69 = **35,38 €** |

Todas estas linhas estão em `saida_prova.txt` como `OK` (passo 3 e 4 do `correr_prova.sh`).

## O que nunca é tocado

`orders`, `payment_drafts` (só a Edge insere o rascunho, como a app), `client_wallets`,
`wallet_transactions`, `ledger_entries`, `bora_tokens`, `payouts`, `quote_order_pricing`,
`create_order`, `_create_order_core`, `finalizePurchase`, `stripe-webhook`,
`finalize-order-from-intent`, `pricing_service.dart`, `dispatch_engine`. A prova confirma no fim
que a carteira não mexeu e que `orders`/`payment_drafts` só têm o que a prova lá pôs à mão.
