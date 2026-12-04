-- Missão pedido-agendado-pronto-2026-12-03. Aplicada em produção pela Claude.ai a 03/12/2026
-- 21:26 (versão 20261203212629), a partir da página sql-pedido-agendado-pronto-2026-12-03.
--
-- Porquê: em numeric, 2.0/30.0 = 0,0666…67 e ×60 dá 4,0000…02, o ceil sobe para 5 min.
-- km*60/30.0 dá 4 certos — igual à app (lib/utils/pedido_agendado_pronto.dart) e ao aviso
-- da loja (notify-partner v28). Só muda a conta pura; nada de dinheiro.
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
