-- B38 · DESFAZER as 3 partes (pedido por telefone). NÃO faz parte das PROPOSTA: só se corre para
-- voltar atrás. Este ficheiro APAGA (as funções, as tabelas e o cron do B38, e só esses).
--
-- Antes de desfazer, o mais simples é desligar (não apaga nada):
--   select public.admin_update_setting('feature_pedido_telefone', 'false'::jsonb);
--
-- TRAVA: recusa correr com um pedido por telefone a meio de pagar ('a_pagar') ou com o pagamento
-- a ser preparado: esse dinheiro ainda pode virar pedido e o sincronizar tem de o ver.
-- Os pedidos que já nasceram (orders) e os rascunhos (payment_drafts) NUNCA são tocados.
do $$
declare
  v_n integer := 0;
begin
  if to_regclass('public.pedidos_telefone') is not null then
    execute 'select count(*) from public.pedidos_telefone where estado = ''a_pagar''
               or (pagamento_reservado_ate is not null and pagamento_reservado_ate > now())' into v_n;
  end if;
  if v_n > 0 then
    raise exception 'REVERTER B38 RECUSADO: há % pedidos por telefone a meio de pagar', v_n;
  end if;
end $$;

do $$
begin
  if to_regclass('cron.job') is not null then
    execute 'select cron.unschedule(jobid) from cron.job where jobname = ''pedido-telefone-sincronizar''';
  end if;
end $$;

drop function if exists public.pedido_telefone_cron();
drop function if exists public.admin_pedido_telefone_mensagem_enviada(bigint);
drop function if exists public.admin_pedido_telefone_cancelar(uuid, text);
drop function if exists public.admin_pedidos_telefone_resumo();
drop function if exists public.admin_pedidos_telefone_listar(integer);
drop function if exists public.pedido_telefone_mensagem_resultado(bigint, boolean, text);
drop function if exists public.pedido_telefone_mensagens_por_enviar(integer);
drop function if exists public.pedido_telefone_sincronizar();
drop function if exists public.pedido_telefone_pagamento_falhou(uuid, text);
drop function if exists public.pedido_telefone_largar_reserva(uuid);
drop function if exists public.pedido_telefone_ligar_pagamento(uuid, uuid, text, text, integer);
drop function if exists public.pedido_telefone_reservar_pagamento(text);
drop function if exists public.pedido_telefone_ver(text);
drop function if exists public.pedido_telefone_confirmar(uuid, boolean, text, text, text, text, boolean);
drop function if exists public.pedido_telefone_cotar(uuid);
drop function if exists public._b38_cotar(uuid);
drop function if exists public._b38_cotacao_oficial(uuid, jsonb);
drop function if exists public._b38_entrada(uuid);
drop function if exists public.pedido_telefone_montar(jsonb);
drop function if exists public.pedido_telefone_produtos(text, text);
drop function if exists public._b38_eur(integer);
drop function if exists public._b38_km(double precision, double precision, double precision, double precision);
drop function if exists public._b38_tel(text);
drop function if exists public._b38_cfg_txt(text, text);
drop function if exists public._b38_cfg_bool(text, boolean);
drop function if exists public._b38_cfg_num(text, numeric);

drop table if exists public.pedido_telefone_mensagens;
drop table if exists public.pedidos_telefone;

delete from public.platform_settings where key in (
  'feature_pedido_telefone', 'pedido_telefone_criar_conta', 'pedido_telefone_sms_ativo',
  'pedido_telefone_max_cents', 'pedido_telefone_link_minutos', 'pedido_telefone_max_dia_numero',
  'pedido_telefone_fator_estrada', 'pedido_telefone_apagar_dias', 'pedido_telefone_link_base_url');
