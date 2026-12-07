-- JÁ APLICADA EM PRODUÇÃO a 07/12/2026 (Claude.ai por MCP). Cópia para o histórico.
-- Antes: ~30 tarefas a arrancar no mesmo segundo (cada uma = 1 ligação) num servidor de 60 ligações
-- => "connection failed"/"job startup timeout" e a app a ficar a carregar. Agora: poucos lotes em minutos desencontrados.
select cron.unschedule(j) from unnest(array[147,164,154,171,150,166,169,168,140,138, 142,163,162, 73,115,48,54,156,157, 132,103,71,167,83, 122,42,57,76, 49,170, 23,75]) j;

select cron.schedule('lote-minuto-tudo','* * * * *',
 $c$select public.cron_lote('minuto-tudo', '{public.agendados_nao_parceiros_despachar(),public.casa_tick(),public._cleaning_cron_offer_reping(),public.expire_stale_driver_presence(),public.encomendas_telefone_relogio(),public.pedido_agendado_lembrar_lojas(),public._cleaning_cron_tempo_extra(),public._cron_reservas_sugestoes_caducar(),public.prescricao_vigiar(),public.mover_pedidos_demo(),public.sentinela_varrer(),public._cron_robo_glovo_tick(),public._cron_robo_glovo_rest_tick(),public._cron_robo_a3_tick(),public.espelho_fotos_tick()}'::text[])$c$);

select cron.schedule('lote-par-2min','*/2 * * * *',
 $c$select public.cron_lote('par-2min', '{public._carwash_cron_offer_timeout(),public._carwash_cron_retry_unoffered(),public._cron_reserva_cartao_varrer(),public._cron_alerta_cancelamento_por_aprovar()}'::text[])$c$);

select cron.schedule('lote-5min','1-59/5 * * * *',
 $c$select public.cron_lote('5min', '{public._cron_check_orphan_orders(),public._cron_vigia_pago_sem_pedido(),public._cleaning_cron_offer_timeout(),public._cleaning_cron_expire_no_cleaner(),public._cleaning_cron_pro_late(),public._cleaning_cron_chat_sem_resposta()}'::text[])$c$);

select cron.schedule('lote-10min','8-59/10 * * * *',
 $c$select public.cron_lote('10min', '{public.restaurante_do_dia_processar(),public.run_payments_reconciler_cobrancas(),public._appointment_cron_expire_pending_payment(),public.loja_da_manha_processar(),public.preencher_custos_corridas()}'::text[])$c$);

select cron.schedule('lote-15min','11-59/15 * * * *',
 $c$select public.cron_lote('15min', '{public.gorjetas_devolver_cancelados(),public._appointment_cron_auto_no_show(),public._auto_approve_safe_suggestions(),public._settlement_receipts_retry()}'::text[])$c$);

select cron.schedule('lote-30min','13,43 * * * *',
 $c$select public.cron_lote('30min', '{public._cleaning_cron_auto_confirm(),public.mbway_alerta_falhas()}'::text[])$c$);

select cron.schedule('lote-hora','0 * * * *',
 $c$select public.cron_lote('hora', '{public.auto_close_no_show_reservations(),public._settlement_debt_reminders()}'::text[])$c$);
