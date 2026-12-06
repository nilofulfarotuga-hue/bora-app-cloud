-- =============================================================================
-- B30 "Levantar já" · REVERTER (NÃO se aplica com as partes; só para desfazer).
-- ATENÇÃO: este ficheiro APAGA (drop) e por isso o Supabase pede confirmação humana.
-- Para PARAR basta o passo 1. O resto só se for mesmo para tirar o B30 do esquema.
-- Os payouts e as linhas do ledger já feitos NUNCA se apagam (ledger só de acrescentar).
-- =============================================================================

-- 1. Parar já (não apaga nada): o servidor recusa pedidos novos e a app esconde o botão.
update public.platform_settings set value = 'false'::jsonb where key = 'feature_levantar_ja';

-- 2. O acerto volta ao corpo de produção de 06/12/2026 (sem o desconto do levantado).
--    SÓ correr se não houver levantamentos vivos nesta semana; senão o estafeta recebia duas vezes:
--    select count(*) from public.levantamentos_ja where estado <> 'recusado'
--      and semana_inicio = (select week_start from public.driver_settlement_week_bounds(now()));
--    O corpo exato está em docs/propostas/nota-90-2026-12-05/b30/00_base_local.sql
--    (bloco "compute_driver_settlement TAL COMO ESTÁ EM PRODUÇÃO"): copiar e correr esse bloco.

-- 3. Tirar as funções novas (só depois do passo 2).
-- drop function if exists public.admin_levantar_ja_voltar_fila(uuid, text);
-- drop function if exists public.admin_levantar_ja_recusar(uuid, text);
-- drop function if exists public.admin_levantar_ja_marcar_pago(uuid, text, text);
-- drop function if exists public.admin_levantar_ja_listar(text, integer);
-- drop function if exists public.admin_levantar_ja_resumo();
-- drop function if exists public.levantar_ja_stripe_resultado(uuid, boolean, text, text);
-- drop function if exists public.levantar_ja_stripe_preparar(uuid);
-- drop function if exists public.levantar_ja_pedir(integer);
-- drop function if exists public.levantar_ja_saldo();
-- drop function if exists public._levantar_ja_linha(public.levantamentos_ja);
-- drop function if exists public._levantar_ja_bloqueio(uuid, jsonb);
-- drop function if exists public._levantar_ja_via(uuid);
-- drop function if exists public._levantar_ja_contas(uuid);
-- drop function if exists public._levantar_ja_int(text, integer, integer, integer);
-- drop function if exists public._levantar_ja_bool(text);

-- 4. A tabela e a coluna ficam (têm o histórico do dinheiro). Se nunca houve levantamentos:
-- drop table if exists public.levantamentos_ja;
-- alter table public.driver_weekly_settlements drop column if exists levantado_ja;
-- delete from public.platform_settings where key in
--   ('feature_levantar_ja', 'levantar_ja_minimo_cents', 'levantar_ja_prazo_horas', 'levantar_ja_stripe_ligado');
