-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b30_parte1_tabela_definicoes.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- PROPOSTA · nota-90 · B30 "Levantar já" · PARTE 1 de 3: definições e tabela
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (é o caminho por onde o estafeta levanta o que ganhou).
-- NÃO APLICADA. Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo fazer o que mexe
-- com o dinheiro aí"). Nasce tudo DESLIGADO (feature_levantar_ja = false).
--
-- ESTA PARTE
--   - 4 definições em platform_settings (só se ainda não existirem):
--       feature_levantar_ja          = false  (interruptor geral, app e servidor)
--       levantar_ja_minimo_cents     = 1000   (mínimo 10 €)
--       levantar_ja_prazo_horas      = 24     (prazo da fila do painel)
--       levantar_ja_stripe_ligado    = false  (usar a Stripe Connect quando o estafeta tem conta)
--   - tabela NOVA public.levantamentos_ja (um pedido de levantamento = uma linha, ligada
--     à linha de public.payouts que lhe corresponde). RLS ligado: o estafeta lê os seus,
--     o admin lê todos; ninguém escreve por fora das funções da parte 3.
--   - coluna NOVA driver_weekly_settlements.levantado_ja (o que saiu antes do acerto).
--
-- SEM DROP, SEM REVOKE sobre o que já existe. Os REVOKE abaixo são só da tabela NOVA
-- (no Supabase nasce aberta a anon/authenticated). Idempotente: pode correr duas vezes.
--
-- ORDEM: parte1 → parte2 (acerto) → parte3 (funções). Impressões digitais em
--   docs/propostas/nota-90-2026-12-05/b30/PARTES.md
--
-- COMO SE REVERTE: docs/propostas/nota-90-2026-12-05/b30/REVERTER_b30.sql
-- =============================================================================

insert into public.platform_settings (key, value, description, category) values
  ('feature_levantar_ja', 'false'::jsonb,
   'Levantar já (nota-90 B30): o estafeta pede o saldo já ganho quando quiser (mínimo, sem taxa, uma vez por dia). Desligado: o botão não aparece e o servidor recusa.',
   'drivers'),
  ('levantar_ja_minimo_cents', '1000'::jsonb,
   'Levantar já: valor mínimo de cada levantamento, em cêntimos (1000 = 10,00 €).',
   'drivers'),
  ('levantar_ja_prazo_horas', '24'::jsonb,
   'Levantar já: prazo, em horas, para o admin pagar um levantamento da fila (sem Stripe Connect).',
   'drivers'),
  ('levantar_ja_stripe_ligado', 'false'::jsonb,
   'Levantar já: usar a Stripe Connect (transferência automática) quando o estafeta tem conta ligada com pagamentos ativos. Desligado: tudo vai para a fila do painel.',
   'drivers')
on conflict (key) do nothing;

create table if not exists public.levantamentos_ja (
  id                 uuid primary key default gen_random_uuid(),
  driver_id          uuid not null references public.drivers(user_id),   -- user_id do estafeta
  payout_id          uuid not null unique references public.payouts(id),
  valor_cents        integer not null check (valor_cents > 0),
  dia_lisboa         date not null,
  semana_inicio      timestamptz not null,       -- = driver_settlement_week_bounds(now()).week_start
  via                text not null check (via in ('stripe', 'fila')),
  estado             text not null default 'na_fila'
                     check (estado in ('na_fila', 'a_transferir', 'pago', 'recusado')),
  prazo_ate          timestamptz not null,
  calculo            jsonb not null default '{}'::jsonb,   -- as contas no momento do pedido
  stripe_account_id  text,
  stripe_transfer_id text unique,
  stripe_erro        text,
  metodo             text,                        -- mbway | transferencia | stripe | outro
  comprovativo       text,
  motivo             text,
  pago_em            timestamptz,
  pago_por           uuid,
  recusado_em        timestamptz,
  recusado_por       uuid,
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz not null default now()
);

comment on table public.levantamentos_ja is
  'nota-90 B30: levantamentos "Levantar já" do estafeta. Cada linha tem a sua linha em payouts e a linha negativa no ledger (payout:<payout_id>). Recusado = estorno no ledger (payout_estorno:<payout_id>) e o valor volta ao acerto semanal. Só se escreve pelas funções levantar_ja_* / admin_levantar_ja_*.';

-- Uma vez por dia (hora de Lisboa): um recusado não conta.
create unique index if not exists ux_levantamentos_ja_um_por_dia
  on public.levantamentos_ja (driver_id, dia_lisboa) where estado <> 'recusado';
create index if not exists ix_levantamentos_ja_semana
  on public.levantamentos_ja (driver_id, semana_inicio);
create index if not exists ix_levantamentos_ja_estado
  on public.levantamentos_ja (estado, prazo_ate);

alter table public.levantamentos_ja enable row level security;
revoke all on table public.levantamentos_ja from public, anon, authenticated;
grant select on table public.levantamentos_ja to authenticated;
grant all on table public.levantamentos_ja to service_role;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                  and tablename = 'levantamentos_ja' and policyname = 'levantamentos_ja_estafeta_le_os_seus') then
    create policy levantamentos_ja_estafeta_le_os_seus on public.levantamentos_ja
      for select to authenticated using (driver_id = auth.uid());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public'
                  and tablename = 'levantamentos_ja' and policyname = 'levantamentos_ja_admin_le_todos') then
    create policy levantamentos_ja_admin_le_todos on public.levantamentos_ja
      for select to authenticated using (public.is_admin());
  end if;
end $$;

-- O acerto semanal guarda quanto saiu antes por "Levantar já" (para o recibo e o painel).
alter table public.driver_weekly_settlements
  add column if not exists levantado_ja numeric not null default 0;
