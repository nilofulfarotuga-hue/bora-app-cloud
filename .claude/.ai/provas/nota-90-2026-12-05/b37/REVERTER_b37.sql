-- nota-90 B37 Casa no automático — REVERTER DE VEZ (corre-se à mão, só se o Danilo/Claude.ai
-- decidir tirar a função; para só desligar basta o interruptor feature_plano_casa no painel).
-- Tira o cron, as funções novas, as três tabelas novas e as quatro definições do bloco.
do $rev$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'plano-casa-tick';
  end if;
  drop function if exists public.plano_casa_tick(), public.plano_casa_calendario(integer),
    public.plano_casa_cabaz_criar(text, integer, text), public.plano_casa_cabaz_mudar_dia(uuid, integer),
    public.plano_casa_cabaz_desligar(uuid), public.plano_casa_cabaz_confirmar(uuid),
    public.plano_casa_cabaz_saltar(uuid), public.plano_casa_resumo_definir(boolean),
    public.plano_casa_admin_resumo(), public.plano_casa_admin_listar(integer),
    public._plano_casa_eventos(uuid, date, date), public._plano_casa_ligado(),
    public._plano_casa_int(text, integer), public._plano_casa_proxima(integer, date),
    public._plano_casa_avisar(uuid, text, text, text, text), public._plano_casa_resumo(date);
  drop table if exists public.plano_casa_eventos;
  drop table if exists public.plano_casa_cabazes;
  drop table if exists public.plano_casa_utilizadores;
end $rev$;
delete from public.platform_settings
 where key in ('feature_plano_casa', 'plano_casa_vespera_hora', 'plano_casa_resumo_hora', 'plano_casa_max_cabazes');
