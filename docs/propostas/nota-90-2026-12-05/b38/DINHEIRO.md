# B38 · Pedido por telefone pago por link: o dinheiro, conta a conta

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo fazer o
que mexe com o dinheiro aí"), só para PREPARAR. Nada aplicado em produção. Interruptor
`feature_pedido_telefone` nasce `false`.

## De onde vem cada euro

1. **Ninguém calcula preço no B38.** O total que a atendente lê é o da cotação OFICIAL
   (`quote_order_pricing`, a mesma que a app usa), pedida em nome da conta de quem liga
   (`_b38_cotacao_oficial` empresta a identidade só durante a cotação e devolve a anterior).
   O valor cobrado é o `payment_buffer_total` (o mesmo campo que a `create-payment-intent` cobra
   na app). Se for diferente do `charge_total` (no não-parceiro a produção multiplica-o por
   `non_partner_payment_buffer_multiplier`, que hoje vale 1), a cotação é RECUSADA antes do link
   (`margem_de_pagamento`): a atendente lê um só valor, e a sobra iria para a conta de quem
   ligou e não de quem pagou.
2. **O pagamento é o caminho de sempre.** A Edge `pedido-telefone` (ação `pagar`) cria um
   `payment_drafts` com a entrada do `create_order` e um PaymentIntent com `metadata.draft_id`.
   Quando a Stripe confirma, o `stripe-webhook` chama a `finalize-order-from-intent`, que cria o
   pedido pelo `create_order` → `_create_order_core`. O B38 não toca em nenhum dos três.
3. **A entrada do pedido não usa dinheiro guardado:** carteira 0, sem tokens, sem dívida, sem
   vale do check-in (`_b38_entrada`). Quem paga o link paga o total todo.
   **Exceção, o cartão de fidelidade:** a `quote_order_pricing` e o `create_order` aplicam
   sozinhos o desconto do cartão da conta de quem liga (`cartao_fidelidade_desconto_previsto`).
   Ou seja, o prémio de quem liga é gasto num pagamento feito pelo familiar. A conta é a mesma
   dos dois lados (cotação e criação do pedido), por isso o valor ouvido é o valor cobrado.
4. **Nunca se cobra um valor que ninguém ouviu:** ao abrir o link a base volta a cotar; se der
   outro valor (o restaurante mudou o preço), o link é cancelado com o motivo `preco_mudou`.
   Ligar um PaymentIntent com valor diferente do ouvido é recusado (`valor_diferente`).
5. **Um pagamento por pedido:** o 2.º PaymentIntent no mesmo pedido é recusado; 12 toques em
   "Pagar" ao mesmo tempo dão 1 reserva (prova de corrida).
6. **Travas antes do link:** máximo `pedido_telefone_max_cents` = 80,00 €; carteira abaixo de
   `wallet_max_negative_balance_cents` recusada antes do link (o `create_order` recusava depois
   de pago); 3 links por número por dia; cotação com mais de 30 min tem de ser refeita.
7. **O rascunho vive o tempo do link:** a Edge insere o `payment_drafts` com `expires_at` = fim do
   link + 30 min (nunca menos de 30 min). Antes ficava com o padrão de 30 min e o
   `cleanup_payment_drafts` apagava-o com o link ainda válido (120 min): quem pagasse depois
   ficava cobrado sem pedido. Se mesmo assim um pagamento passar e o pedido não nascer, o
   sincronizar alerta a equipa (`alertarContaStripe`, "PAGO SEM PEDIDO") aos 15 min e depois de
   hora a hora, em vez de tentar em silêncio para sempre.
8. **Cancelar:** antes de haver pagamento, o painel cancela (com motivo, na auditoria). Depois de
   pago, cancela-se o pedido pelo caminho normal, que trata da devolução (o B38 não devolve nada).

## O que dá em PRODUÇÃO (medido pelo revisor a 07/12/2026, `quote_order_pricing` real em rollback)

O código do B38 não calcula preço nenhum: cobra sempre a cotação oficial. Mas os totais da base
local (tabela seguinte) NÃO são os de produção. Os de produção, medidos em rollback:

| Caso | Conta | Total |
|------|-------|-------|
| Boom! Burger (parceiro): 2 × 9,92 a 2 km | 19,84 (sem × 1,05 por cima do catálogo) + serviço 0,99 + entrega 2,50 + saco 0,30 | **23,63 €** |
| Tasca (parceiro), o pedido da Maria | 13,50 + serviço 0,68 + entrega 2,50 + saco 0,30 | **16,98 €** |
| Doner Kebab (não parceiro): 20 × 0,50 | 11,60 (+15 %, arredondado por unidade) + serviço 0,99 + pedido pequeno 1,39 + entrega 2,50 + saco 0,30 | **16,78 €** |
| Entrega a 6,37 km | 2,50 + 0,50 × 2,37 (km proporcional) | **3,69 €** |

Antes de ligar: correr o `PROVA_EM_ROLLBACK_b38.sql` em produção com uma conta de teste. É essa
prova, e não a base local, que vale para produção.

## As contas feitas à mão (base local, IMITAÇÃO: só prova a mecânica, NÃO são valores de produção)

Regras da imitação (`00_base_local.sql`): restaurante parceiro ×1,05 + taxa de serviço 5 %;
não parceiro ×1,15 sem taxa de serviço; entrega 2,50 € + 0,50 € por km acima de 4 (ao km
proporcional, como a regra `03-regras-de-negocio.md` e a produção); saco 0,30 €;
`payment_buffer_total` = total (× `non_partner_payment_buffer_multiplier` no não-parceiro).
Diferenças para produção: o × 1,05 do parceiro, a taxa de serviço (produção tem fixa e taxa de
pedido pequeno) e o não-parceiro sem serviço só existem na imitação.

| Caso | Conta | Total |
|------|-------|-------|
| Maria, Tasca (parceiro): 2 sopas (2,00) + 1 bacalhau (9,50), perto | (2×2,00 + 9,50) = 13,50 × 1,05 = 14,175 → **14,18**; serviço 5 % de 14,18 = 0,709 → **0,71**; entrega **2,50**; saco **0,30** | 14,18 + 0,71 + 2,50 + 0,30 = **17,69 €** |
| Não parceiro: 2 frangos (7,00) | 2×7,00 = 14,00 × 1,15 = **16,10**; sem serviço; entrega **2,50**; saco **0,30** | 16,10 + 2,50 + 0,30 = **18,90 €** |
| O mesmo pedido da Maria, longe (9,72 km = linha reta × 1,3) | km acima de 4 = 5,72 → 0,50 × 5,72 = 2,86; entrega 2,50 + 2,86 = **5,36** | 14,18 + 0,71 + 5,36 + 0,30 = **20,55 €** |
| Não parceiro com margem de pagamento 1,10 | 18,90 × 1,10 = 20,79 ≠ 18,90 | **recusado antes do link** (`margem_de_pagamento`) |
| 8 bacalhaus | 8×9,50 = 76,00 × 1,05 = **79,80**; serviço **3,99**; entrega 2,50; saco 0,30 | **86,59 €** > 80,00 € → recusado antes do link |
| Prova em rollback (local): 2 bacalhaus | 19,00 × 1,05 = **19,95**; serviço **1,00**; entrega 2,50; saco 0,30 | **23,75 €** = cotação oficial (`oficial=23.75`) |
| Painel, resumo do mês | 2 pedidos pagos de 17,69 € | 17,69 + 17,69 = **35,38 €** |

Todas estas linhas estão em `saida_prova.txt` como `OK` (passo 3 e 4 do `correr_prova.sh`).

## Valores que o Danilo decide (estão em `platform_settings`, mudam-se no painel)

Nenhum destes está nas regras de negócio nem na ESPEC; foram postos para a v1 e ficam à espera
dele: `pedido_telefone_fator_estrada` = 1,3 (linha reta × 1,3 quando a Google falha: muda a
entrega cobrada e o ganho do estafeta), `pedido_telefone_max_cents` = 80,00 €, 3 links por
número por dia e link de 120 min.

## O que nunca é tocado

`orders`, `payment_drafts` (só a Edge insere o rascunho, como a app), `client_wallets`,
`wallet_transactions`, `ledger_entries`, `bora_tokens`, `payouts`, `quote_order_pricing`,
`create_order`, `_create_order_core`, `finalizePurchase`, `stripe-webhook`,
`finalize-order-from-intent`, `pricing_service.dart`, `dispatch_engine`. A prova confirma no fim
que a carteira não mexeu e que `orders`/`payment_drafts` só têm o que a prova lá pôs à mão.
