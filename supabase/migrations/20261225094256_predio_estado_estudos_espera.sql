-- Prédio no painel: vários estudos por agente sem repetir o lugar, lista dos estudos para as TVs e pedidos à espera (sala do chefe).
set local lock_timeout = '2s';
set local statement_timeout = '20s';
do $mig$
declare d text := pg_get_functiondef('public.admin_predio_estado()'::regprocedure); n text;
begin
  n := replace(d, 'select e.robo as agente, e.video_titulo, e.motivo_medido, e.aberto_em from public.robo_estudos e where e.fechado_em is null',
                  'select distinct on (e.robo) e.robo as agente, e.video_titulo, e.motivo_medido, e.aberto_em from public.robo_estudos e where e.fechado_em is null order by e.robo, e.id desc');
  if n = d then raise exception 's_estudo nao encontrado'; end if;
  d := n;
  n := replace(d, '''versao'', 3,', '''versao'', 4,
           ''estudos'', (select coalesce(jsonb_agg(jsonb_build_object(''r'', e.robo, ''t'', left(e.video_titulo, 110), ''a'', left(e.aprendeu, 260)) order by e.id), ''[]''::jsonb)
                         from public.robo_estudos e where e.fechado_em is null),
           ''espera'', (select coalesce(jsonb_agg(to_jsonb(y) order by y.ug desc, y.d), ''[]''::jsonb) from public.espera_danilo y),');
  if n = d then raise exception 'versao nao encontrada'; end if;
  execute n;
end $mig$;
