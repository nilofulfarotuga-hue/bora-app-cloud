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

## 01/12/2026 — acertos do «mais tempo» (ramo `ai/2026-12-01-limpeza-mais-tempo`)

As 1 a 5 já estão no ar (20261130204237 … 204526, aplicadas pela Claude.ai a 30/11 20:48).
Falta aplicar, por esta ordem:

| # | Ficheiro | O que faz | Dinheiro? |
|---|---|---|---|
| 6 | `PROPOSTA-6-mais-tempo-acertos.sql` | equipa (× profissionais, todas aceitam, só cartão/MB Way); quanto tempo dá antes da limpeza seguinte (folga 30 min); janela até 15 min depois do fim; avisos completos (pago com a hora nova e o ganho; falhou aos dois); 3D Secure (`requires_action` → o cliente confirma); a profissional pode mandar cobrar o cartão ao aceitar; devolução manual do admin | sim |
| 7 | `supabase/functions/cleaning-tempo-extra/` (deste ramo) | ações novas `autenticar` (cliente, 3D Secure) e `devolver` (admin, só pedidos em `a_devolver`); `cobrar` também da profissional (só cartão guardado) | sim (Stripe) |

Provas no PC (01/12): `pglast` analisa as 41 instruções e os 12 corpos plpgsql sem erros;
`deno test regras_test.ts` → 7 passed; `deno check --node-modules-dir=none index.ts` → sem erros;
`dart analyze` dos 7 ficheiros da app → No issues found. As PROVAS P1-P7 (fim da PROPOSTA-6)
correm-se no servidor numa transação desfeita depois de aplicar.
A app deste ramo funciona com o servidor antigo (equipa continua escondida, sem cartão «acaba às»)
e com o novo.

## Interruptores (todos nascem DESLIGADOS; o admin liga no painel «Qualidade e extras da limpeza»)
`fotos_obrigatorias` (só com a app nova nas 3 lojas), `garantia_ligada`, `extras_ligados`,
`tempo_extra_ligado`.

## 03/12/2026 — o que está no ar e o que falta (missão fechar-pendentes-2026-12-03)

Aplicado pela Claude.ai a 03/12 com o autorizo do Danilo (21:16):
- `PROPOSTA-6` como migração `20261203212317_limpeza_mais_tempo_acertos` — o ficheiro deste ramo
  foi posto **igual ao que está no ar** (texto da migração aplicada). Ficou de fora: a troca da
  restrição `cleaning_tempo_extra_estado_check` e as linhas de `revoke` (o conector pede
  confirmação para DROP e REVOKE). No lugar das permissões, `_cleaning_tempo_extra_vagas`, `_cabe`
  e `_avisar` passaram a security invoker e `cleaning_tempo_extra_devolvido` tem guarda (só chave
  de serviço ou admin).
- `PROPOSTA-5` como `20261203212351_limpeza_acerto_semanal_tempo_extra`, a contar **por vaga** (a
  do ramo só pagava a profissional da vaga 1). Ficheiro deste ramo igual ao do ar.
- Cópias em `supabase/migrations/` com as mesmas versões.
- `tempo_extra_ligado` continua **false**.

**PENDENTE — troca da restrição de estado.** No ar (SELECT 03/12) a `cleaning_tempo_extra_estado_check`
ainda só aceita `pedido, recusado, expirado, a_cobrar, pago, falhou, cancelado`. Enquanto não aceitar
`a_devolver` e `devolvido`, a devolução manual do painel (`admin_cleaning_tempo_extra_devolver`) falha
no UPDATE. SQL (precisa de DROP, por isso fica para quem o puder confirmar):

    alter table public.cleaning_tempo_extra drop constraint if exists cleaning_tempo_extra_estado_check;
    alter table public.cleaning_tempo_extra add constraint cleaning_tempo_extra_estado_check
      check (estado in ('pedido','recusado','expirado','a_cobrar','pago','falhou','cancelado','a_devolver','devolvido'));

Também ficaram por fazer os `revoke` (hoje `_cleaning_tempo_extra_fim` continua security definer e
executável por `authenticated`: só devolve a hora de fim de uma limpeza, mas não devia ser público).

**Falta aplicar (por esta ordem):**

| # | Ficheiro | O que faz | Dinheiro? |
|---|---|---|---|
| 7 | `PROPOSTA-7-devolver-leitura-admin.sql` | `cleaning_tempo_extra_para_devolver(p_id, p_admin_user_id)`: lê o pedido para a devolução só se quem pede for admin (guarda dentro da função, sem DROP nem REVOKE) | sim (devolução Stripe) |
| 8 | `supabase/functions/cleaning-tempo-extra/` deste ramo | na ação `devolver` confere o admin PRIMEIRO e lê o pedido pela PROPOSTA-7 (antes ia pela `para_cobrar`, que dava 404 ao admin e nunca devolvia) | sim (Stripe) |

A Edge só se publica depois da PROPOSTA-7 (sem ela a ação `devolver` responde 404). `cobrar`,
`confirmar` e `autenticar` não mudam.
