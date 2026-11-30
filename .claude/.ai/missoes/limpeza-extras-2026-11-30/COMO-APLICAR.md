# limpeza-extras-2026-11-30 — o que a Claude.ai aplica no servidor

Nada disto foi aplicado pelo Claude Code (regra nova de 30/11: sem `apply_migration` nem SQL de
escrita no PC). A app do ramo `ai/2026-11-30-limpeza-extras` já está pronta para tudo isto e
**esconde cada peça enquanto a função do servidor não existir**: pode ir às lojas antes.

## Ordem (cada uma depende da anterior)

| # | Ficheiro | O que faz | Dinheiro? | md5 |
|---|---|---|---|---|
| 1 | `PROPOSTA-1-fotos-antes-depois.sql` | bucket privado `cleaning-photos`, `cleaning_photos`, definições editáveis, `cleaning_mark_done` exige fotos só com `fotos_obrigatorias = true` | não | 8277bfabaaa0c16a6f5527afc0d6eabd |
| 2 | `PROPOSTA-2-extras-por-tempo.sql` | catálogo `cleaning_extras` (janelas/forno/frigorífico/varanda 30 min, engomar 60 min), `cleaning_booking_set_extras` antes de pagar | sim (total sobe com os extras) | 4d078117d99334d2ed18d0f7084db914 |
| 3 | `PROPOSTA-3-garantia-48h.sql` | `cleaning_garantias`, pedido do cliente, reserva a 0 € à mesma profissional; outra = paga pela Bora + alerta URGENTE | sim (Bora paga a outra) | 58e41ce39532ba75551b58821617aca7 |
| 4 | `PROPOSTA-4-mais-tempo.sql` | `cleaning_tempo_extra`, pedir / aceitar (5 min) / cobrar / aplicar só depois de pago, cron de minuto a minuto | sim (cobrança à parte) | f85f0fcc3439068f290cbd30e85a2a37 |
| 5 | `edge-cleaning-tempo-extra/` → `supabase/functions/cleaning-tempo-extra/` | cobra o tempo extra: cartão guardado off_session (chave idempotente) ou MB Way | sim (Stripe) | index ac39e68c1af0acc99751bf6c8e5db0bb · regras 4fbb668a2d54319ab0e889446476e114 · teste e4db9ff144f7077b5fd93d4b5a8b1eae |

Depois de aplicar cada uma: copiar para `supabase/migrations/<versão>_<nome>.sql` (regra 5).

## Provas feitas no PC
- `deno test regras_test.ts` → 5 passed; `deno check index.ts` (com `_shared` ao lado) → sem erros.
- `dart analyze` dos ficheiros da app → No issues found.
- O SQL NÃO correu em lado nenhum (nem em transação desfeita): conferir no servidor de teste
  antes de produção. Os nomes de colunas e de funções usados foram lidos da base a 30/11 17:4x.

## A confirmar antes de aplicar
1. Acerto semanal da profissional: tem de somar `tempo_extra_pro_cents` (cartão/MB Way) e a parte
   paga pela Bora na garantia (reserva `cash_settled` a 0 € com `cleaner_earnings_cents` > 0).
2. Garantia: gatilhos `trg_00a_exige_contacto` e `trg_cleaning_paid_offer` com a reserva a 0 €.
3. O `_cleaning_next_offer` dá a oferta primeiro à `requested_cleaner_id` (garantia).

## Interruptores (todos nascem DESLIGADOS; o admin liga no painel «Qualidade e extras da limpeza»)
`fotos_obrigatorias` (só com a app nova nas 3 lojas), `garantia_ligada`, `extras_ligados`,
`tempo_extra_ligado`.
