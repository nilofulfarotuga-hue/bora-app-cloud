-- Prova DESFEITA (begin … rollback) da 20261231173000_favor_agendado_chama_na_hora.sql.
-- Só lê pedidos: não cria nem muda nenhum, não chama estafetas e não corre os lembretes.
-- O resto (parado até à hora, depois chama; "Agora" chama logo; lembretes) prova-se fora
-- da produção: supabase/tests/favor_agendado_chama_na_hora.mjs.
-- Correr fora das 11:30–14:30 e das 18:30–22:30.
begin;
set local statement_timeout = '5s';

create temp table antes on commit drop as
select id, service_type, public._agendado_minutos_antes(id) as minutos
  from (select id, service_type from public.orders
         where service_type in ('errand', 'storeShopping', 'restaurant')
         order by created_at desc limit 30) u;

-- >>> colar aqui a migração inteira <<<

-- Esperado: errand → todos 0. Os outros → mudaram = 0.
select a.service_type, count(*) as pedidos,
       count(*) filter (where d.minutos = 0) as com_zero,
       count(*) filter (where d.minutos is distinct from a.minutos) as mudaram
  from antes a
  cross join lateral (select public._agendado_minutos_antes(a.id) as minutos) d
 group by 1 order by 1;

-- Esperado: false, false (continuam fechadas às apps).
select has_function_privilege('anon', 'public._agendado_minutos_antes(text)', 'execute') as anon_minutos,
       has_function_privilege('authenticated', 'public.favor_lembretes_tick()', 'execute') as auth_lembretes;

rollback;
