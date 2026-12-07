
-- 3. Funções, tabelas e definições da Moeda da Guarda.
drop function if exists public.admin_moeda_anular(uuid, text);
drop function if exists public.admin_moeda_loja(text, boolean, boolean, integer, integer);
drop function if exists public.admin_moeda_painel(date, date);
drop function if exists public.moeda_parceiro_estado(text);
drop function if exists public.moeda_parceiro_registar(text, text, integer, boolean);
drop function if exists public.moeda_parceiro_aderir(text, boolean);
drop function if exists public.moeda_codigo_estado(uuid);
drop function if exists public.moeda_meu_codigo(integer);
drop function if exists public._moeda_anular(uuid, text);
drop function if exists public._moeda_evento(text, text, uuid, jsonb);
drop function if exists public._moeda_tokens_ganhos(integer);
drop function if exists public._moeda_tokens_do_desconto(integer);
drop function if exists public._moeda_metade_cents(integer);
drop function if exists public._moeda_e_da_loja(text, uuid);
drop function if exists public._moeda_token_x100();
drop function if exists public._moeda_ligada();
drop function if exists public._moeda_int(text, integer, integer, integer);
drop function if exists public._moeda_ligar_acerto(text, timestamptz, timestamptz, uuid);
drop function if exists public._moeda_totais_semana(text, timestamptz, timestamptz);
drop table if exists public.moeda_eventos;
drop table if exists public.moeda_movimentos;
drop table if exists public.moeda_codigos;
drop table if exists public.moeda_lojas;
delete from public.platform_settings where category = 'moeda_guarda'
   and (key = 'feature_moeda_guarda' or key like 'moeda\_%');
