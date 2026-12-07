-- JÁ APLICADA EM PRODUÇÃO a 07/12/2026 (Claude.ai por MCP). Cópia para o histórico.
-- users: nenhum ecrã da app ouve esta tabela ao vivo (verificado no código a 07/12); só gastava o servidor
alter publication supabase_realtime drop table public.users;

-- espelho das fotos: já acabou (faltam 68 que falham sempre), mas varria 63 mil produtos a cada minuto (~0,4 s).
-- Passa a correr de 30 em 30 min (fotos novas continuam a ser copiadas).
select cron.alter_job((select jobid from cron.job where jobname='lote-minuto-tudo'),
  command := $c$select public.cron_lote('minuto-tudo', '{public.agendados_nao_parceiros_despachar(),public.casa_tick(),public._cleaning_cron_offer_reping(),public.expire_stale_driver_presence(),public.encomendas_telefone_relogio(),public.pedido_agendado_lembrar_lojas(),public._cleaning_cron_tempo_extra(),public._cron_reservas_sugestoes_caducar(),public.prescricao_vigiar(),public.mover_pedidos_demo(),public.sentinela_varrer(),public._cron_robo_glovo_tick(),public._cron_robo_glovo_rest_tick(),public._cron_robo_a3_tick()}'::text[])$c$);
select cron.alter_job((select jobid from cron.job where jobname='lote-30min'),
  command := $c$select public.cron_lote('30min', '{public._cleaning_cron_auto_confirm(),public.mbway_alerta_falhas(),public.espelho_fotos_tick()}'::text[])$c$);
