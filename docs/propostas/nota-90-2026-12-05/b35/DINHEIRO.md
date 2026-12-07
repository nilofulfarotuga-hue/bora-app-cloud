# B35 Entrega de vizinhos — ISTO MEXE EM PAGAMENTO/DINHEIRO

Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí"), para
PREPARAR. Nada aplicado em produção. Interruptor `feature_entrega_vizinhos` nasce `false`.

## A regra, em contas

- Cada cliente do par paga **metade da sua própria taxa de entrega** (`orders.delivery_fee`).
  As duas taxas podem ser diferentes (km a mais acima de 4 km: +0,50 €/km).
- Metade = `round(taxa_cêntimos / 2)` (meio cêntimo arredonda para cima). Com taxa ímpar **o
  cliente paga o meio cêntimo a mais** (ex.: taxa 2,95 € → paga 1,48 € em vez de 1,475 € e
  recebe 1,47 € de volta); o Bora nunca devolve mais do que metade. Decisão de sentido: Danilo.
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

## Tetos (revisão 07/12/2026 — não se liga sem isto)

O custo para o Bora = devolvido à carteira (A e B) + desconto dado no checkout (B). Conta-se
pela data em que o par se formou, dia e mês pela hora de Lisboa.

| Chave em `entrega_vizinhos_config` | Valor proposto | Limites no painel |
|---|---|---|
| `teto_dia_cents` | 1000 (**10,00 €/dia**) | 0 – 100000, dia ≤ mês |
| `teto_mes_cents` | 15000 (**150,00 €/mês**) | 0 – 1000000 |
| `max_pares_cliente_dia` | **1 par por cliente por dia** | 0 – 10 |

Onde se confere:
- `vizinhos_fechar_par`: com o par trancado (`FOR UPDATE`) e um trinco global
  (`pg_advisory_xact_lock`), calcula o que falta do dia e do mês. Se as duas devoluções do par
  não cabem, **não se devolve nada** (tudo ou nada), o par fica `juntos` com o motivo escrito.
  Dois fechos ao mesmo tempo não conseguem passar os dois o teto.
- `vizinhos_desconto_checkout_cents`: se o desconto não cabe no que falta, desconto 0.
- `_vizinhos_ao_criar`: com o teto gasto não se formam pares novos.
- `_vizinhos_procurar_a`: um cliente que já entrou num par hoje (como A ou B, sem contar pares
  cancelados) não entra noutro. Trava a mesma pessoa com duas contas, ou dois vizinhos
  combinados, a pedir sempre na mesma loja para a mesma morada.
- Painel: mostra gasto do dia, do mês e quanto ainda dá; mudar os tetos fica na auditoria
  com o valor de antes e o de depois.

Pior caso com os valores propostos: 10,00 € por dia e 150,00 € por mês, nunca mais. O abuso
descrito na revisão (2 contas, 2 pedidos, 2,50 € por par) dá no máximo 1 par por conta por dia
e pára nos 10,00 € do dia para toda a gente.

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

### S12 — máximo de pares por cliente
c1 já entrou no par do S1 hoje. Pede outra vez perto de um pedido novo: não junta, desconto 0.

### S13 — teto do dia (10,00 €)
Gasto até aqui: S1 2,50 + S2 3,19 (1,47 + 1,72) + S11 2,50 = **8,19 €**. Falta 10,00 − 8,19 = **1,81 €**.
- Checkout com taxa 4,00 €: desconto seria 4,00 − 2,00 = 2,00 € > 1,81 € → **desconto 0**.
- Par novo 2,50 € + 2,50 € sai junto: devolveria 1,25 + 1,25 = 2,50 € > 1,81 € → **devolve 0**,
  par `juntos` com o motivo "teto"; o gasto do dia fica **8,19 €** (nunca passa os 10,00 €).
- Admin põe o teto do dia a 0 → não se formam pares, desconto 0. Auditoria guarda 10,00 € → 0.

### Painel no fim da prova (S1 + S2 + S11 + S13)
Devolvido: 2,50 (S1) + 1,47 (S2) + 2,50 (S11) + 0 (S13) = **6,47 €**; desconto no checkout 1,72 €;
gasto do dia 8,19 €, faltam 1,81 €; 4 juntos, 2 separados (S7, S10), 1 cancelado (S8).
A prova confere estes números.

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
