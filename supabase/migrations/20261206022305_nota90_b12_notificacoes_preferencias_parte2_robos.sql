-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- nota-90 B12, parte 2 de 2 (ronda-2h 06/12): os robôs de marketing passam a perguntar a pode_receber_push.
do $altera$
declare
  r     record;
  v_def text;
  v_n   integer;
begin
  for r in
    select * from (values
      ('public.restaurante_do_dia_processar(boolean)',
       $a$and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))$a$,
       $b$and public.pode_receber_push(u.id, 'restaurante_do_dia')$b$, 1),
      ('public.loja_da_manha_processar(boolean)',
       $a$and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))$a$,
       $b$and public.pode_receber_push(u.id, 'restaurante_do_dia')$b$, 1),
      ('public.checkin_lembretes_processar()',
       $a$AND (NOT v_so_opt_in OR COALESCE(u.marketing_opt_in, false))$a$,
       $b$AND public.pode_receber_push(u.id, 'checkin')$b$, 2),
      ('public._reativacao_candidatos()',
       $a$AND (NOT v_opt_in OR us.marketing_opt_in)$a$,
       $b$AND (NOT v_opt_in OR public.pode_receber_push(us.id, 'promocoes'))$b$, 1),
      ('public._admin_broadcast_alvos(text,text)',
       $a$WHERE EXISTS (SELECT 1 FROM public.users pu WHERE pu.id = x AND pu.marketing_opt_in);$a$,
       $b$WHERE public.pode_receber_push(x, 'promocoes');$b$, 1)
    ) as t(fn, antes, depois, vezes)
  loop
    if to_regprocedure(r.fn) is null then
      raise exception 'nota90 b12: a função % não existe. Nada foi alterado.', r.fn;
    end if;
    v_def := pg_get_functiondef(to_regprocedure(r.fn));
    v_n := (length(v_def) - length(replace(v_def, r.antes, ''))) / length(r.antes);
    if v_n = 0 and position(r.depois in v_def) > 0 then
      raise notice 'nota90 b12: % já usa pode_receber_push, nada a fazer', r.fn;
      continue;
    end if;
    if v_n <> r.vezes then
      raise exception 'nota90 b12: % mudou desde 05/12/2026 (esperava a linha antiga % vez(es), encontrei %). Nada foi alterado: rever a proposta.',
        r.fn, r.vezes, v_n;
    end if;
    execute replace(v_def, r.antes, r.depois);
  end loop;
end
$altera$;
