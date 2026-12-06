# B35 Entrega de vizinhos — ISTO MEXE EM PAGAMENTO/DINHEIRO

Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí"), para
PREPARAR. Nada aplicado em produção. Interruptor `feature_entrega_vizinhos` nasce `false`.

## A regra, em contas

- Cada cliente do par paga **metade da sua própria taxa de entrega** (`orders.delivery_fee`).
  As duas taxas podem ser diferentes (km a mais acima de 4 km: +0,50 €/km).
- Metade = `round(taxa_cêntimos / 2)` (meio cêntimo arredonda para cima; o Bora fica com esse
  meio cêntimo do lado dele, nunca o cliente).
- **A (primeiro)** paga a taxa toda no checkout. Quando os dois saem juntos (os dois recolhidos
  pelo MESMO estafeta), recebe na carteira: `taxa_A − metade(taxa_A)`.
- **B (segundo)** paga metade no checkout (quando o encaixe do checkout existir). Na carteira
  recebe: `taxa_paga_B − metade(taxa_cheia_B)`, onde `taxa_cheia_B = taxa_paga_B + desconto`.
  Sem o encaixe do checkout (como fica se só se aplicar a parte 1), B paga tudo e recebe a
  metade de volta, igual a A: a conta fica certa nos dois casos.
- **Estafeta**: recebe por cada pedido como hoje. `driver_earnings` não é lido nem escrito.
- **Quem paga a diferença**: o Bora (sai da margem). Fica escrito em `vizinhos_pares`
  (devolvido_a/b e desconto do checkout) e em `wallet_transactions` (uma linha `adjustment` por
  cliente, chave `vizinhos:<par>:<pedido>`). Não se escreve em `ledger_entries`.
- Se NÃO saem juntos (estafetas diferentes, um entregue antes de o outro sair, ou um cancelado):
  A não recebe nada; B fica com o desconto que teve no checkout (custo do Bora, é o preço que lhe
  foi mostrado).
- Desligar a meio: pares já formados cumprem o prometido; não se formam pares novos.

## Contas feitas à mão (as mesmas que a prova confere)

### S1 — 2,50 € + 2,50 €, sem encaixe do checkout
| | A (c1) | B (c2) |
|---|---|---|
| Taxa paga | 2,50 € | 2,50 € |
| Metade = round(250/2) | 1,25 € | 1,25 € |
| Devolvido à carteira = 2,50 − 1,25 | **1,25 €** | **1,25 €** |
| Fica a pagar de entrega | 1,25 € | 1,25 € |
| Estafeta recebe | 3,80 € | 3,80 € |

Custo para o Bora: 1,25 + 1,25 = **2,50 €** (uma taxa inteira). Estafeta: 7,60 € pelos dois, igual a hoje.

### S2 — 2,95 € + 3,45 €, com encaixe do checkout (B já pagou metade)
| | A (c3) | B (c4) |
|---|---|---|
| Taxa cheia | 2,95 € | 3,45 € |
| Metade = round(cêntimos/2) | round(147,5) = 1,48 € | round(172,5) = 1,73 € |
| Desconto no checkout | — | 3,45 − 1,73 = **1,72 €** |
| Taxa paga no checkout | 2,95 € | 1,73 € |
| Devolvido à carteira | 2,95 − 1,48 = **1,47 €** | 1,73 − 1,73 = **0,00 €** |
| Fica a pagar de entrega | 1,48 € | 1,73 € |

Custo para o Bora: 1,47 + 1,72 = **3,19 €**. (Soma das taxas cheias 6,40 €; os clientes pagam
1,48 + 1,73 = 3,21 €; 6,40 − 3,21 = 3,19 €. Confere.)

### Painel no fim da prova (S1 + S2 + S11)
Devolvido: 2,50 (S1) + 1,47 (S2) + 2,50 (S11) = **6,47 €**; desconto no checkout 1,72 €;
3 juntos, 2 separados (S7, S10), 1 cancelado (S8). A prova confere estes números.

## Onde o dinheiro mexe (lista fechada)

1. `wallet_transactions` — INSERT de linhas `kind='adjustment'` pela função NOVA
   `wallet_credit_vizinhos` (chave de idempotência; repetir não paga outra vez — provado).
   A `wallet_credit_generic` de 5 parâmetros não muda.
2. `client_wallets.free_balance_cents` — muda sozinho pelos gatilhos vivos
   (`_wallet_tx_before_insert`, `_wallet_tx_sync_balance` → `wallet_recompute_balance`),
   cópias verbatim conferidas por md5 na prova.
3. Checkout do B (desconto) — **só quando o encaixe no `_create_order_core` for feito** (não está
   nesta proposta; ver COMO-APLICAR.md). Função pronta: `vizinhos_desconto_checkout_cents`.

Não mexe: `pricing_service.dart`, `quote_order_pricing`, `_create_order_core`,
`finalizePurchase`, `bora_tokens`, `stripe-webhook`, `ledger_entries`, `post_order_to_ledger`,
`apply_order_financial_split`, `driver_earnings`, RLS de orders/wallets/ledger.

## Como se reverte

- Desligar: `feature_entrega_vizinhos = false` (painel admin › Dinheiro › Entrega de vizinhos).
  Sem pares novos = comportamento de hoje.
- Uma devolução errada corrige-se com uma linha nova de estorno em `wallet_transactions`
  (a tabela é só de acrescentar), com o motivo escrito.
