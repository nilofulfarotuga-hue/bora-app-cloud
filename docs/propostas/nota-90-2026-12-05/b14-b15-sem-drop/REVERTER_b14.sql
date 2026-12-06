-- B14 (versão sem apagar nada, 06/12/2026) · REVERTER as 4 partes
--   PROPOSTA_20261206_nota90_b14_parte1..4
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. NÃO SE APLICA com as partes: é só para
-- desfazer, se o dono quiser tirar o bloco B14 da base (por isso pode apagar).
-- Para PARAR a venda e o resgate não é preciso nada disto: basta desligar
-- feature_cartao_presente no painel.
--
-- O que faz, por ordem:
--   0. RECUSA correr se houver cartões pagos por resgatar (é dinheiro de
--      clientes: primeiro devolve-se ou deixa-se resgatar, um a um, no painel).
--   1. Desliga os dois interruptores e pára os 4 crons.
--   2. Apaga as funções do bloco, incluindo a wallet_credit_gift_card.
--      _cartao_presente_recusa sai ANTES da tabela cartoes_presente (usa o tipo
--      da linha; sem isto apagar a tabela falha).
--   3. Apaga as 3 tabelas (com elas vão os dados de quem recebeu presentes).
--   4. Carteira: NÃO mexe. As linhas dos cartões já resgatados (idempotency_key
--      'gift_card:<id>', tipo 'adjustment') ficam em wallet_transactions (o livro é
--      só de acrescentar). A wallet_credit_generic e a restrição dos tipos nunca
--      foram mexidas por esta versão, por isso não há nada a repor.
--   As 13 definições de platform_settings ficam (desligadas): não fazem nada
--   sem as funções.
--
-- Provado na base local por correr_prova_b14.sh (aplica, reverte, compara com o
-- estado de antes, reverte outra vez sem erro).

-- 0. Trava: dinheiro de clientes por resolver.
do $$
declare
  v_n integer := 0;
  v_cents bigint := 0;
begin
  if to_regclass('public.cartoes_presente') is not null then
    execute $q$select count(*), coalesce(sum(valor_cents), 0) from public.cartoes_presente where estado = 'pago'$q$
       into v_n, v_cents;
  end if;
  if v_n > 0 then
    raise exception 'REVERTER B14 RECUSADO: há % cartões pagos por resgatar (% cêntimos de clientes). Devolver ou deixar resgatar primeiro.', v_n, v_cents;
  end if;
end $$;

-- 1. Interruptores e crons.
update public.platform_settings set value = 'false'::jsonb, updated_at = now()
 where key in ('feature_cartao_presente', 'feature_enviar_presente')
   and value is distinct from 'false'::jsonb;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.unschedule(jobname) from cron.job
     where jobname in ('cartao-presente-expirar', 'cartao-presente-confirmar-pendentes', 'presentes-rgpd-limpeza',
                       'cartao-presente-devolucoes-stripe');
  end if;
end $$;

-- 2. Funções (painel, crons, cliente, servidor, presente, carteira do cartão, auxiliares).
drop function if exists public.admin_cartao_presente_fechar_reembolso(uuid, text);
drop function if exists public.admin_cartao_presente_cancelar_reembolso(uuid);
drop function if exists public.admin_cartao_presente_pedir_reembolso(uuid, text);
drop function if exists public.admin_cartao_presente_ver(uuid);
drop function if exists public.admin_cartoes_presente_listar(text, integer);
drop function if exists public.admin_cartoes_presente_resumo(integer);
drop function if exists public.cartao_presente_cron_devolucoes();
drop function if exists public.cartao_presente_stripe_devolvido(uuid, text, integer, text);
drop function if exists public.cartao_presente_cron_confirmar();
drop function if exists public.cartao_presente_expirar();
drop function if exists public.cartao_presente_regenerar_codigo(uuid);
drop function if exists public.cartoes_presente_meus();
drop function if exists public.cartao_presente_resgatar(text);
drop function if exists public.cartao_presente_ver(text);
drop function if exists public.cartao_presente_marcar_cancelado(uuid, text);
drop function if exists public.cartao_presente_marcar_pago(uuid, text, integer);
drop function if exists public.cartao_presente_ligar_pagamento(uuid, text, text);
drop function if exists public.cartao_presente_criar(uuid, integer, text, text, text);
drop function if exists public.wallet_credit_gift_card(uuid, integer, text, text);
drop function if exists public.admin_presente_apagar_dados(text);
drop function if exists public.admin_presentes_listar(integer);
drop function if exists public.presente_limpar_dados_antigos();
drop function if exists public.presente_para_estafeta(text);
drop function if exists public.presente_ver(text);
drop function if exists public.presente_meu(text);
drop function if exists public.presente_gravar(text, text, text, text);
-- auxiliares (a que usa o tipo da linha de cartoes_presente só existe com a tabela)
do $$
begin
  if to_regclass('public.cartoes_presente') is not null then
    execute 'drop function if exists public._cartao_presente_recusa(public.cartoes_presente, uuid)';
  end if;
end $$;
drop function if exists public._cartao_presente_falhas(uuid);
drop function if exists public._cartao_presente_url(text);
drop function if exists public._cartao_presente_gerar_codigo();
drop function if exists public._cartao_presente_hash(text);
drop function if exists public._cartao_presente_normalizar(text);
drop function if exists public._presente_telefone(text);
drop function if exists public._b14_primeiro_nome(text);
drop function if exists public._b14_cfg_txt(text, text);
drop function if exists public._b14_cfg_bool(text, boolean);
drop function if exists public._b14_cfg_int(text, integer);

-- 3. Tabelas.
drop table if exists public.cartao_presente_tentativas;
drop table if exists public.cartoes_presente;
drop table if exists public.pedido_presentes;

-- 4. Carteira: só informa.
do $$
declare
  v_n integer;
begin
  select count(*) into v_n from public.wallet_transactions where idempotency_key like 'gift_card:%';
  if v_n > 0 then
    raise notice 'REVERTER B14: há % linhas de cartões-presente na carteira (idempotency_key gift_card:...). FICAM (o livro é só de acrescentar).', v_n;
  end if;
end $$;
