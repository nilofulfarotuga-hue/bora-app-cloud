-- B15 (versão sem apagar nada, 06/12/2026) · REVERTER as 3 partes
--   PROPOSTA_20261206_nota90_b15_parte1..3
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (a garantia dá tokens). NÃO SE APLICA com as
-- partes: é só para desfazer (por isso pode apagar). Para PARAR basta desligar
-- feature_garantia_pontualidade e feature_tempos_justos no painel.
--
-- O que faz, por ordem:
--   1. Desliga os dois interruptores e pára os 2 crons.
--   2. Tira os 4 gatilhos de orders.
--   3. Fecho do contabilista: tira só a linha acrescentada (volta a "outros").
--   4. Apaga as 25 funções do bloco e as 6 tabelas.
--   Tokens já dados pela garantia NÃO se anulam aqui: estão em
--   garantia_pontualidade_pagamentos (estado = 'pago', token_id) e anulam-se um a um
--   com a função oficial admin_revoke_token_grant(token_id, 'motivo') ANTES de correr
--   este ficheiro (as linhas de bora_tokens ficam sempre). Se houver pagos, o
--   ficheiro avisa e continua (os tokens são do cliente; a tabela é só o registo).
--   As definições de platform_settings ficam (desligadas).
--
-- Provado na base local por correr_prova_b15.sh (aplica, reverte, compara com o
-- estado de antes, reverte outra vez sem erro).

-- 1. Interruptores e crons.
update public.platform_settings set value = 'false'::jsonb
 where key in ('feature_garantia_pontualidade', 'feature_tempos_justos')
   and value is distinct from 'false'::jsonb;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.unschedule(jobname) from cron.job
     where jobname in ('garantia-pontualidade', 'tempos-justos-recalcular');
  end if;
end $$;

do $$
declare
  v_n integer := 0;
begin
  if to_regclass('public.garantia_pontualidade_pagamentos') is not null then
    execute $q$select count(*) from public.garantia_pontualidade_pagamentos where estado = 'pago'$q$ into v_n;
  end if;
  if v_n > 0 then
    raise notice 'REVERTER B15: a garantia já pagou % vezes. Os tokens ficam com os clientes (bora_tokens não se mexe aqui).', v_n;
  end if;
end $$;

-- 2. Gatilhos em orders.
drop trigger if exists zzzzz_pedido_promessa_gravar on public.orders;
drop trigger if exists zzzzz_pedido_promessa_pago on public.orders;
drop trigger if exists zzzzz_pedido_promessa_adiar on public.orders;
drop trigger if exists zzzzz_pedido_promessa_avisar on public.orders;

-- 3. Fecho do contabilista: tirar só a linha acrescentada pela parte 3.
do $r$
declare
  d text;
begin
  if to_regprocedure('public.fecho_contabilista_extras(integer,integer)') is null then
    return;
  end if;
  d := pg_get_functiondef('public.fecho_contabilista_extras(integer,integer)'::regprocedure);
  if position('garantia-pontualidade-' in d) = 0 then
    return;
  end if;
  execute regexp_replace(d, '\n\s*when bt\.source_order_id like ''garantia-pontualidade-%'' then ''garantia_pontualidade''', '');
end $r$;

-- 4. Funções e tabelas.
drop function if exists public.admin_tempos_justos_referencia_apagar(bigint);
drop function if exists public.admin_tempos_justos_referencia_gravar(text, text, integer, integer, text, boolean, text);
drop function if exists public.admin_tempos_justos_painel();
drop function if exists public.garantia_pontualidade_processar();
drop function if exists public._garantia_pontualidade_estado();
drop function if exists public.promessa_do_pedido(text);
drop function if exists public._pedido_promessa_avisar();
drop function if exists public._pedido_promessa_adiar();
drop function if exists public._pedido_promessa_pago();
drop function if exists public._pedido_promessa_gravar();
drop function if exists public._pedido_promessa_registar(public.orders, text);
drop function if exists public._promessa_espera_pagamento(public.orders);
drop function if exists public.promessas_entrega(double precision, double precision, text);
drop function if exists public._promessa_entrega_calcular(text, double precision, double precision, timestamptz, text, boolean);
drop function if exists public.tempos_justos_recalcular();
drop function if exists public._tempos_justos_pedidos(integer);
drop function if exists public._promessa_aplica(public.orders);
drop function if exists public._tj_erro(text, text, text);
drop function if exists public._tj_culpa_cliente(text);
drop function if exists public._tj_estrada_min(double precision, double precision, double precision, double precision);
drop function if exists public._tj_cadeia(text);
drop function if exists public._tj_round5(numeric);
drop function if exists public._tj_faixa(timestamptz);
drop function if exists public._tj_bool(text);
drop function if exists public._tj_int(text, integer, integer, integer);

drop table if exists public.garantia_pontualidade_pagamentos;
drop table if exists public.pedido_promessas;
drop table if exists public.tempos_justos_erros;
drop table if exists public.tempos_justos_referencias;
drop table if exists public.tempos_justos_corridas;
drop table if exists public.tempos_justos_lojas;
