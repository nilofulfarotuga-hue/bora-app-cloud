-- B11 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre em dois tempos (ver correr_prova.sh): depois da PROPOSTA aplicada duas
-- vezes (tempo_um=true) e depois de o admin desligar e a PROPOSTA correr de novo
-- (tempo_um=false). Cada linha "OK ..." é uma afirmação verificada; a primeira que
-- falhar pára tudo com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create or replace function pg_temp.ok(p_cond boolean, p_msg text) returns text
language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHOU: %', p_msg; end if;
  return 'OK  ' || p_msg;
end $$;

select pg_temp.ok(
  (select count(*) from public.platform_settings
    where key = 'feature_pedido_ecra_bloqueado') = 1,
  'o interruptor existe, uma só linha (aplicar duas vezes não duplica)');

select pg_temp.ok(
  (select category from public.platform_settings
    where key = 'feature_pedido_ecra_bloqueado') = 'cliente',
  'categoria cliente (aparece em Definições da plataforma > CLIENTE)');

select pg_temp.ok(
  (select length(description) > 40 and is_secret = false
     from public.platform_settings
    where key = 'feature_pedido_ecra_bloqueado'),
  'tem descrição para o painel e não é segredo');

select pg_temp.ok(
  (select count(*) from public.platform_settings) = 2
  and (select value from public.platform_settings
        where key = 'feature_barra_pedido_ativo') = 'true'::jsonb,
  'não mexeu em mais nenhuma linha (a que já lá estava ficou igual)');

\if :tempo_um
select pg_temp.ok(
  (select value from public.platform_settings
    where key = 'feature_pedido_ecra_bloqueado') = 'true'::jsonb,
  'nasce LIGADO no servidor');
\else
select pg_temp.ok(
  (select value from public.platform_settings
    where key = 'feature_pedido_ecra_bloqueado') = 'false'::jsonb,
  'o admin desligou e voltar a aplicar NÃO voltou a ligar');
\endif
