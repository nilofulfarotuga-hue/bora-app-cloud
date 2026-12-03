-- PROPOSTA (ainda NÃO aplicada em produção) — missão pedido-agendado-pronto-2026-12-03.
-- A apply_migration desta correção foi recusada pela permissão na sessão da nuvem; SQL também
-- no livro, página sql-pedido-agendado-pronto-2026-12-03 (secção "correção conta exata").
--
-- Porquê: em numeric, 2.0/30.0 = 0,0666…67 e ×60 dá 4,0000…02, o ceil sobe para 5 min.
-- km*60/30.0 dá 4 certos — igual à app (lib/utils/pedido_agendado_pronto.dart) e ao aviso
-- da loja (notify-partner v28). Só muda a conta pura; nada de dinheiro.
-- Depois de aplicar, renomear este ficheiro para <versão>_pedido_agendado_pronto_conta_exata_2026_12_03.sql.
create or replace function public._pedido_agendado_pronto_calc(
  p_scheduled_for timestamptz,
  p_distance_km numeric,
  p_margem_min integer
) returns timestamptz
language sql
immutable
set search_path to ''
as $$
  select case when p_scheduled_for is null then null else
    to_timestamp(round(extract(epoch from (
      p_scheduled_for - make_interval(mins =>
        (case when p_distance_km is null or p_distance_km <= 0 then 10
              else least(greatest(ceil(p_distance_km * 60 / 30.0)::int, 3), 60) end)
        + greatest(coalesce(p_margem_min, 10), 0))
    )) / 300) * 300)
  end
$$;
