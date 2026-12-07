# B30 "Levantar já" — ISTO MEXE EM PAGAMENTO/DINHEIRO

Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí").
**Nada aplicado em produção.** Tudo em PROPOSTA, sem DROP nem REVOKE de coisa que já exista,
com o interruptor `feature_levantar_ja` a nascer DESLIGADO.

## A regra, numa frase

O estafeta pode pedir, uma vez por dia, o que já ganhou nesta semana e ainda não recebeu
(descontado o dinheiro que tem em mão e o que deve de semanas anteriores), com mínimo de 10 € e
sem taxa. O que levanta sai do acerto de segunda-feira.

## As contas (todas no servidor, nunca no ecrã)

1. **Líquido da semana** = o `net_balance` do acerto oficial (`compute_driver_settlement`),
   igual ao que se paga à segunda:
   `ganhos das entregas + gorjetas online − dinheiro que recebeu em mão + o que pagou na loja + tokens convertidos − já levantado esta semana`.
2. **Dívidas antigas** = soma do que deve em acertos de semanas anteriores ainda `pending` com
   `net_balance < 0`.
3. **Disponível** = líquido da semana − dívidas antigas, arredondado para baixo ao cêntimo,
   nunca abaixo de 0.
4. **Pode levantar** se: interruptor ligado, conta aprovada, não banida/apagada, sem bloqueio
   por dívida, ainda não levantou hoje (hora de Lisboa; um recusado não conta), o acerto desta
   semana ainda não foi pago, e disponível ≥ mínimo (10,00 €).
5. **Valor** = o que pedir (a app pede sempre o disponível todo), entre o mínimo e o disponível.

## O que cada levantamento escreve

| Momento | payouts | ledger_entries (só INSERT) | levantamentos_ja |
|---|---|---|---|
| Pedido | 1 linha `pending`, valor em euros | `−valor`, tipo `payout`, ref. `payout:<id do payout>` (igual à `create_payout`) | `na_fila` (fila) ou `a_transferir` (Stripe) |
| Pago pelo admin | `paid` | — | `pago` + método + comprovativo |
| Pago pela Stripe | `paid` | — | `pago`, comprovativo `stripe:<transfer>` |
| Stripe falhou | fica `pending` | — | volta a `na_fila` (o estafeta recebe na mesma) |
| Recusado pelo admin | `failed` | `+valor`, tipo `payout`, ref. `payout_estorno:<id do payout>` | `recusado` + motivo |

- O acerto semanal desconta todos os levantamentos da semana que **não** estão recusados
  (`na_fila`, `a_transferir`, `pago`). Recusado → o valor volta ao acerto.
- **Recusar regrava o acerto gravado.** O fecho de segunda (00:05) grava o `net_balance` já com
  o desconto, e os recibos e a lista do fecho leem esse valor gravado. Por isso
  `admin_levantar_ja_recusar`, depois do estorno, chama
  `compute_driver_settlement(driver, semana_inicio, true)`, que só regrava se o acerto não
  estiver `paid`/`received` (esse caso já é barrado antes).
- **Recusar só enquanto o acerto dessa semana não foi pago.** Depois de pago (com o desconto),
  recusar deixava o estafeta sem o dinheiro: a função recusa e o admin tem de pagar.
- "Sem taxa": o estafeta recebe o valor inteiro. Na Stripe o custo da transferência/payout
  (hoje `stripe_payout_fee_pct` 0,25 % + `stripe_payout_fee_fixed_cents` 0,25 €) fica com a Bora.
  Na fila (MB Way/transferência) não há custo.

## Prova (base local descartável, contas feitas à mão)

Estafeta E1 nesta semana (ficheiro `01_dados_prova.sql`):

| Pedido | Pagamento | Ganho | Em mão | Pago na loja |
|---|---|---|---|---|
| A | cartão | 5,00 | — | — |
| B | cartão | 7,40 | — | — |
| C | dinheiro (20,00) | 4,00 | 20,00 | 0 |
| D | dinheiro (8,00), compra na loja 6,00 | 4,20 | 8,00 | 6,00 |
| E | MB Way | 12,00 | — | — |
| F | cartão | 15,30 | — | — |
| T | cartão, **pedido de teste** | (100,00 fica fora) | — | — |

- Ganhos: 5,00 + 7,40 + 4,00 + 4,20 + 12,00 + 15,30 = **47,90**; + gorjeta online 1,50 = **49,40**
- Em mão: 20,00 + 8,00 = **28,00**; pago na loja: **6,00**; tokens convertidos: **2,00**
- Líquido: 49,40 − 28,00 + 6,00 + 2,00 = **29,40 €** (a função de produção dá o mesmo)
- Dívida antiga (acerto da semana passada por fechar): **3,15 €**
- Disponível: 29,40 − 3,15 = **26,25 €** → 9,99 € recusado (mínimo), 26,26 € recusado (acima)
- Levanta **20,00 €** (fila): payout 20,00 `pending`, ledger −20,00 `payout:<id>`, saldo do
  ledger −20,00, prazo = pedido + 24 h, 1 aviso no painel
- Depois: líquido 29,40 − 20,00 = **9,40 €**; disponível 9,40 − 3,15 = **6,25 €**; segundo pedido
  no mesmo dia recusado
- Acerto semanal gravado: `net_balance` **9,40 €** (`bora_pays_driver`), `levantado_ja` **20,00 €**
- Caso "recusa depois do fecho" (prova 6b, em rollback): acerto gravado `pending` com 9,40 €,
  admin recusa os 20,00 € → acerto gravado volta a 9,40 + 20,00 = **29,40 €**, `levantado_ja` **0**,
  sem ninguém chamar o cálculo à mão. Sem esta linha ficava 9,40 € e o estafeta perdia 20,00 €.
- Admin paga com comprovativo `MBW-123`: payout `paid`; pagar outra vez e recusar recusados;
  auditado em `admin_audit_log`

Outros estafetas:
- E3 (15,00 € ganhos): levanta 15,00, admin recusa → ledger −15,00 + 15,00 = **0**, payout
  `failed`, acerto volta a **15,00 €**; pode pedir de novo no mesmo dia (10,00 €)
- E4 (12,00 €): levanta 12,00; acerto da semana marcado pago → recusar dá `acerto_da_semana_ja_pago`
- E5 (Stripe, 11,00 €): `a_transferir`, preparar devolve 1100 cêntimos para `acct_e5` e a chave
  `levantar_ja:<id>`; resultado `tr_123` → `pago`, payout `paid`; repetir o resultado não muda nada
- E6 (Stripe, 10,50 €): a Stripe falha → volta à fila com o erro guardado
- Totais: ledger = −(20,00 + 10,00 + 12,00 + 11,00 + 10,50) = **−63,50 €**; payouts vivos
  **63,50 €**; cada linha negativa do ledger tem o seu payout
- Sem levantamentos, o acerto novo é **igual** ao de produção para os 6 estafetas (todas as
  chaves do jsonb, menos a nova `levantado_ja`)
- Interruptor desligado: saldo `{"ok": true, "ligado": false}`, pedir `desligado`, zero
  payouts e zero linhas no ledger
- Permissões: anon não chama nada; o estafeta não chama funções internas, Stripe nem admin, e
  não escreve na tabela; pela RLS só vê os seus levantamentos

Rollback (o mesmo ficheiro que a Claude.ai corre em produção, `PROVA_EM_ROLLBACK_b30.sql`):
E1 + 15,00 € de tokens convertidos (só dentro da transação) → acerto **44,40 €**; levanta
**10,00 €** → acerto **34,40 €**, ledger **−10,00**, payout pago pelo admin; no fim 0 payouts,
0 linhas no ledger, 0 levantamentos, interruptor `false`.

Saída completa: `saida_prova.txt`. Correr outra vez: `bash correr_prova.sh` (precisa de
`service postgresql start`).

## O que mudou em produção se se aplicar (lista fechada)

1. 4 linhas novas em `platform_settings` (interruptor `false`, mínimo 1000, prazo 24,
   Stripe `false`).
2. Tabela nova `levantamentos_ja` (RLS, 2 políticas de leitura) e coluna nova
   `driver_weekly_settlements.levantado_ja` (0 em todas as linhas).
3. `compute_driver_settlement` com o desconto do levantado (mesma assinatura). Sem
   levantamentos: resultado igual ao de hoje.
4. 15 funções novas `_levantar_ja_*`, `levantar_ja_*`, `admin_levantar_ja_*`.

## Como se reverte

- Parar: `update public.platform_settings set value = 'false'::jsonb where key = 'feature_levantar_ja';`
- Desfazer: `REVERTER_b30.sql` (o passo 2 repõe o acerto de 06/12; só sem levantamentos vivos
  nesta semana). Payouts e ledger já escritos ficam (ledger só de acrescentar).

## Avisos

- O `vigia_dinheiro_diario` marca "payout parado" quando há um payout `pending` de um estafeta
  que já tem algum acerto pago. Um levantamento na fila (até 24 h) vai aparecer lá: é esperado
  e serve de lembrete para o pagar.
- O ledger do estafeta não é a fonte do acerto semanal (o acerto lê pedidos); as linhas
  `payout` seguem o padrão da `create_payout` para o saldo do ledger bater com o que saiu.
