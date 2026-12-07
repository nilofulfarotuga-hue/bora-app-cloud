# B36 · Moeda da Guarda — o dinheiro, conta a conta

⚠️ **ISTO MEXE EM PAGAMENTO/DINHEIRO.** Tokens dos clientes ao balcão das lojas parceiras e duas
linhas novas no acerto semanal do parceiro. Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo
fazer o que mexe com o dinheiro aí"). **Nada aplicado em produção.** Tudo nasce DESLIGADO
(`feature_moeda_guarda = false`).

## As regras (valores de produção lidos a 06/12/2026, nada de novo inventado)

| O quê | Regra | De onde vem |
|---|---|---|
| Valor do token | 1 token = 0,005 € | `token_value_cents_x100 = 50` (já existe) |
| Ganhar ao balcão | `ROUND(valor pago em dinheiro × 3)` tokens, mínimo 1 se pagou alguma coisa | `client_token_award_pct = 3` (já existe), igual à app (`fn_award_tokens_on_delivery`) |
| Quem paga os tokens ganhos | A LOJA, no acerto semanal: tokens × 0,005 € | B36 (prompt da missão) |
| Usar ao balcão | No máximo METADE do valor dos tokens que o cliente tem (arredonda para baixo) | `token_balance_max_use_pct = 50` (já existe) + regra do Danilo 15/10 |
| Quem paga o desconto | O BORA devolve à loja, no acerto semanal, o desconto em euros | B36 (prompt da missão) |
| Tokens por desconto | `ceil(desconto_cêntimos × 100 / 50)` = desconto em cêntimos × 2 | o cliente nunca paga menos do que gastou |
| Validade dos tokens ganhos | 60 dias (a mesma `add_tokens` da app) | `add_tokens` |

**Decisão tomada (para o Danilo confirmar ou mudar):** os tokens ganhos contam sobre o valor
**pago em dinheiro** (compra − desconto com tokens), não sobre a compra toda. Assim ninguém ganha
tokens com tokens (na app também não se ganha sobre o desconto). Mudar para "compra toda" é uma
linha em `moeda_parceiro_registar` (`_moeda_tokens_ganhos(v_pago)` → `(p_valor_compra_cents)`).

### Limites (definições `moeda_*`, editáveis no painel → Moeda da Guarda; cada mudança auditada)

| Chave | Valor inicial | Para quê |
|---|---|---|
| `moeda_codigo_validade_seg` | 90 | o código/QR do cliente muda a cada 90 s e só serve uma vez |
| `moeda_max_compra_cents` | 20000 (200 €) | valor máximo de uma compra (a loja pode ter o seu, mais baixo) |
| `moeda_max_compras_cliente_loja_dia` | 2 | compras por cliente, por loja e por dia |
| `moeda_max_tokens_ganhos_cliente_dia` | 600 (3 €) | tokens que um cliente ganha por dia ao balcão |
| `moeda_max_desconto_cliente_dia_cents` | 1000 (10 €) | desconto com tokens por cliente e por dia |
| `moeda_max_desconto_loja_dia_cents` | 5000 (50 €) | desconto com tokens por loja e por dia (a loja pode ter o seu) |
| `moeda_max_codigos_errados_hora` | 10 | códigos errados por pessoa da loja por hora (contra adivinhar) |

## As duas linhas no acerto semanal do parceiro

`compute_partner_weekly_settlement` (a de produção, com 4 acrescentos marcados "nota-90 B36"):

```
saldo da semana = (o de hoje, igual)  + moeda_tokens_ganhos_total + moeda_tokens_usados_total
moeda_tokens_ganhos_total = − ROUND( Σ tokens ganhos × 0,005 € , 2)   ← a loja paga
moeda_tokens_usados_total = + ROUND( Σ descontos em cêntimos / 100 , 2) ← o Bora devolve
```

Só contam compras `registado` com `criado_em` dentro da semana (segunda 00:00 a domingo 23:59:59,
hora de Lisboa, a mesma `driver_settlement_week_bounds`). Sem compras ao balcão, as duas linhas
valem 0 e o acerto é **exatamente** o de hoje (provado: `lojas sem compras ao balcão: acerto igual
ao de produção`). O custo de cada compra fica gravado com 3 casas (`custo_tokens_ganhos_eur`); o
arredondamento a 2 casas faz-se uma vez, na soma da semana (3 compras de 1 token = 0,015 € →
0,02 €; diferença máxima de meio cêntimo por semana e por loja).

`post_order_to_ledger` e `apply_order_financial_split` **não mudam**: a Moeda da Guarda não passa
por pedidos nem pelo `ledger_entries`; o rasto é a tabela `moeda_movimentos` (+ `moeda_eventos`)
e a ligação `moeda_movimentos.settlement_id` ao acerto.

## Contas da prova (feitas à mão; `prova_b36.sql`, 74 afirmações OK em `saida_prova.txt`)

Loja-1 tem também um pedido da app entregue na semana com 18,00 € de parte da loja.

| # | Cliente (saldo) | Compra | Pediu | Desconto | Tokens usados | Paga | Tokens ganhos | Conta |
|---|---|---|---|---|---|---|---|---|
| 1 | C1 (1000 = 5,00 €) | 12,50 € | 2,00 € | 2,00 € | 400 | 10,50 € | 32 | metade de 5,00 € = 2,50 € ≥ 2,00; ROUND(10,50×3)=ROUND(31,5)=32 |
| 2 | C1 (632) | 7,99 € | 0 | 0 | 0 | 7,99 € | 24 | ROUND(23,97)=24 |
| — | C1 | 5,00 € | — | recusa | — | — | — | 3.ª compra no dia na mesma loja (limite 2) |
| 3 | C2 (101 = 0,505 €) | 5,00 € | 10,00 € | 0,25 € | 50 | 4,75 € | 14 | metade = floor(0,2525 €) = 0,25 €; 50 ≤ floor(101/2)=50; ROUND(14,25)=14 |
| 4 | C3 (0) | 200,00 € | 0 | 0 | 0 | 200,00 € | 600 | ROUND(600)=600 = teto do dia |
| 5 | C3 (loja-2) | 10,00 € | 0 | 0 | 0 | 10,00 € | 0 | teto de 600/dia já atingido |
| 6 | C4 (2000 = 10,00 €) | 10,00 € | 6,00 € | 0,75 € | 150 | 9,25 € | 28 | autorizado = metade 5,00 €; loja-1 com teto 3,00 €/dia e já deu 2,25 € → sobra 0,75; ROUND(27,75)=28 |

Saldos: C1 = 1000 − 400 + 32 + 24 = **656**; C2 = 101 − 50 + 14 = **65**; C4 = 2000 − 150 + 28 = **1878**.

Acerto da loja-1 (antes de anular): tokens ganhos 32+24+14+600+28 = 698 × 0,005 = **−3,49 €**;
descontos 2,00 + 0,25 + 0,75 = **+3,00 €**; saldo 18,00 − 3,49 + 3,00 = **17,51 €** (o Bora paga à
loja). Diferença para o acerto de produção: **−0,49 €**.

Anular a compra 1 (admin, motivo obrigatório): retira os 32 tokens ganhos
(`admin_revoke_token_grant`), devolve os 400 usados (`add_tokens`, chave
`moeda-guarda-devolve-<id>`). C1 = 656 − 32 + 400 = **1024**. Acerto loja-1: 666 tokens = −3,33 €;
descontos 0,25 + 0,75 = +1,00 €; saldo 18,00 − 3,33 + 1,00 = **15,67 €**. Se o acerto dessa semana
já estava guardado como pendente (o cron de segunda), anular refaz a conta dele na hora
(`compute_partner_weekly_settlement(..., true)`): o guardado passa de 17,51 € a 15,67 € (provado:
`anular refaz na hora o acerto pendente`), e não se paga à loja o desconto de uma compra anulada.

Compra 7: C3 (600 tokens) pede 3,00 € → só pode 1,50 € (metade de 3,00 €) na loja-2; paga 8,50 €
e não ganha (teto). Acerto loja-2: **+1,50 €**. Anular a compra 4 é recusado (`tokens_ganhos_ja_gastos`).
Acerto já pago: anular é recusado (`acerto_ja_pago`).

Prova de produção (`PROVA_EM_ROLLBACK_b36.sql`): cliente com +1000 tokens de teste, código com 2,00 €,
compra de 12,50 € → desconto 2,00 € (400 tokens), paga 10,50 €, ganha 32; acerto da semana da loja
muda −0,16 € (32 × 0,005) e +2,00 € = **+1,84 €**; acaba em exceção `RESULT TUDO CERTO` e não deixa
nada escrito (testado localmente: fotografia das tabelas igual antes e depois).

## Segurança do dinheiro

- Tokens SÓ pelas funções oficiais: `add_tokens` (dar e devolver, chaves únicas
  `moeda-guarda-<movimento>` / `moeda-guarda-devolve-<movimento>`), `consume_tokens` (gastar, com o
  interruptor interno `bora.internal_token_consume` ligado e logo desligado, o mesmo que o servidor
  já usa nos pedidos) e `admin_revoke_token_grant` (retirar, só admin). Zero
  UPDATE/INSERT/DELETE em `bora_tokens`, `orders`, `ledger_entries`, carteiras.
- O parceiro **não** regista na própria conta nem na de ninguém da equipa da loja
  (`conta_da_propria_loja`), **não** lê o saldo do cliente (`get_user_tokens` recusa) nem a tabela
  das compras (só pelas funções, sem identificar o cliente).
- Cada código serve uma vez (`moeda_movimentos.codigo_id` único + `FOR UPDATE`); limites do dia
  contados com trinco por cliente e por loja (`pg_advisory_xact_lock`), certos com dois balcões.
- Tudo auditado em `moeda_eventos` (registos, recusas com motivo, adesões, anulações, mudanças do
  admin); ligar/desligar e limites pela `admin_update_setting` (vai ao `admin_audit_log`).
- Anular: só o admin, com motivo; recusa se o acerto dessa semana já foi pago ou se o cliente já
  gastou os tokens ganhos; com o acerto pendente já guardado, refaz a conta dele na hora.
- Tokens devolvidos ao anular: entram pela `add_tokens` com validade NOVA de 60 dias. Se os tokens
  originais estavam quase a caducar, o cliente fica com eles mais tempo e o Bora pode acabar a pagar
  tokens que teriam caducado. Custo pequeno (no máximo os tokens dessa compra) e pago pelo Bora.
- A adesão é da loja (`moeda_parceiro_aderir`, guarda `termos_versao`). O admin bloqueia,
  desbloqueia, desliga e muda limites, e só volta a ligar uma loja que já aceitou os termos
  (`loja_nao_aderiu` se nunca aderiu).
- Arredondamento a 2 casas na soma da semana: a diferença (no máximo meio cêntimo por loja e por
  semana) é paga pela loja ao Bora.
- O cliente lê as suas compras sem ver quem da loja as registou (`registado_por`/`anulado_por`
  fora da permissão de leitura).

## Como se desfaz

1. Parar já: desligar `feature_moeda_guarda` (painel → Moeda da Guarda). Ninguém regista mais; o
   que já foi registado continua a entrar no acerto (é dinheiro devido).
2. Esquema: `REVERTER_b36.sql` — recusa se houver compras por acertar; repõe o acerto de 06/12 byte
   a byte (md5 c75aae3e…); tira funções, tabelas e definições `moeda_*`. As 2 colunas novas do
   acerto ficam (histórico). Tokens já dados/devolvidos ficam.

## Perguntas para o contabilista (não bloqueiam a proposta)

- Na fatura da loja ao cliente, o desconto pago com tokens é "pagamento por vale do Bora" (o Bora
  paga essa parte à loja) — confirmar o tratamento de IVA.
- O `fecho_contabilista_extras` ainda não classifica os tokens com chave `moeda-guarda-*` (pagos
  pelas lojas, não pelo Bora): acrescentar a categoria quando a função for aplicada.
