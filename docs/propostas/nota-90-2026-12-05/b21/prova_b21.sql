-- B21 · afirmações da prova LOCAL. Cada bloco falha (ERROR) se a regra não se
-- cumprir; no fim imprime "B21 PROVA: TUDO A PASSAR".
\set ON_ERROR_STOP on

create or replace function pg_temp.natal() returns date language sql as $$
  select case when make_date(extract(year from (now() at time zone 'Europe/Lisbon'))::int, 12, 25)
                   >= (now() at time zone 'Europe/Lisbon')::date
              then make_date(extract(year from (now() at time zone 'Europe/Lisbon'))::int, 12, 25)
              else make_date(extract(year from (now() at time zone 'Europe/Lisbon'))::int + 1, 12, 25) end $$;
create or replace function pg_temp.as_(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false) $$;
create or replace function pg_temp.lisboa(p_dia date, p_hora text) returns timestamptz language sql as $$
  select (p_dia + p_hora::time) at time zone 'Europe/Lisbon' $$;

-- 1. Fechadas a anon, abertas a authenticated.
do $$ begin
  assert not has_function_privilege('anon', 'public.partner_dia_especial(text,date,boolean,text,text,text,boolean)', 'execute'), 'anon pode partner_dia_especial';
  assert not has_function_privilege('anon', 'public.admin_dias_especiais_lojas(int)', 'execute'), 'anon pode admin_dias_especiais_lojas';
  assert has_function_privilege('authenticated', 'public.partner_dia_especial(text,date,boolean,text,text,text,boolean)', 'execute'), 'authenticated sem partner_dia_especial';
  assert (select value from public.platform_settings where key = 'feature_horarios_especiais') = 'false'::jsonb, 'interruptor não nasceu desligado';
  raise notice 'ok 1 · funções fechadas a anon; interruptor nasce desligado';
end $$;

set role authenticated;

-- 2. Interruptor desligado: o dono não grava.
select pg_temp.as_('00000000-0000-0000-0000-00000000000b') \g /dev/null
do $$ declare r jsonb; begin
  r := public.partner_dia_especial('loja-prova', pg_temp.natal(), true, null, null, 'Natal');
  assert r->>'error' = 'desligado', 'com o interruptor desligado gravou: ' || r::text;
  raise notice 'ok 2 · interruptor desligado trava o parceiro';
end $$;

reset role;
update public.platform_settings set value = 'true'::jsonb where key = 'feature_horarios_especiais';
set role authenticated;

-- 3. Outra pessoa não mexe na loja.
select pg_temp.as_('00000000-0000-0000-0000-00000000000c') \g /dev/null
do $$ declare r jsonb; begin
  r := public.partner_dia_especial('loja-prova', pg_temp.natal(), true, null, null, 'Natal');
  assert r->>'error' = 'forbidden', 'outra conta gravou: ' || r::text;
  raise notice 'ok 3 · só o dono (ou admin) grava';
end $$;

-- 4. O dono fecha o 25/12 (Natal): o servidor dá-o FECHADO; o 24/12 segue o horário normal.
select pg_temp.as_('00000000-0000-0000-0000-00000000000b') \g /dev/null
do $$ declare r jsonb; begin
  r := public.partner_dia_especial('loja-prova', pg_temp.natal(), true, null, null, '  Natal  ');
  assert (r->>'ok')::boolean, 'não gravou o Natal: ' || r::text;
  assert r->'dia'->>'nome' = 'Natal', 'nome não ficou limpo: ' || r::text;
  r := public.is_partner_open('loja-prova', pg_temp.lisboa(pg_temp.natal(), '12:00'));
  assert (r->>'is_open')::boolean = false, '25/12 ao meio-dia devia estar FECHADA: ' || r::text;
  r := public.is_partner_open('loja-prova', pg_temp.lisboa(pg_temp.natal() - 1, '12:00'));
  assert (r->>'is_open')::boolean = true, '24/12 ao meio-dia devia estar aberta: ' || r::text;
  raise notice 'ok 4 · 25/12 de teste aparece FECHADO no is_partner_open; 24/12 igual a sempre';
end $$;

-- 5. Horário diferente: 31/12 das 10:00 às 16:00 (passagem de ano).
do $$ declare r jsonb; d date := pg_temp.natal() + 6; begin
  r := public.partner_dia_especial('loja-prova', d, false, '10:00', '16:00', 'Passagem de ano');
  assert (r->>'ok')::boolean, 'não gravou o 31/12: ' || r::text;
  assert (public.is_partner_open('loja-prova', pg_temp.lisboa(d, '12:00'))->>'is_open')::boolean, '31/12 12:00 devia estar aberta';
  assert not (public.is_partner_open('loja-prova', pg_temp.lisboa(d, '18:00'))->>'is_open')::boolean, '31/12 18:00 devia estar fechada';
  assert (public.is_partner_open('loja-prova', pg_temp.lisboa(d - 1, '18:00'))->>'is_open')::boolean, '30/12 18:00 devia estar aberta (horário normal)';
  raise notice 'ok 5 · horário diferente no 31/12 (10:00–16:00) e o 30/12 intacto';
end $$;

-- 6. Validações.
do $$ declare r jsonb; begin
  r := public.partner_dia_especial('loja-prova', pg_temp.natal(), false, '25:00', '16:00', null);
  assert r->>'error' = 'horario_invalido', 'aceitou 25:00: ' || r::text;
  r := public.partner_dia_especial('loja-prova', pg_temp.natal(), false, '10:00', '10:00', null);
  assert r->>'error' = 'horario_invalido', 'aceitou abrir=fechar: ' || r::text;
  r := public.partner_dia_especial('loja-prova', (now() at time zone 'Europe/Lisbon')::date - 1, true, null, null, null);
  assert r->>'error' = 'data_invalida', 'aceitou ontem: ' || r::text;
  raise notice 'ok 6 · horas inválidas e datas passadas recusadas';
end $$;

-- 7. Os dias especiais antigos ficam, e o Natal não duplica ao regravar.
do $$ declare r jsonb; n int; begin
  r := public.partner_dia_especial('loja-prova', pg_temp.natal(), true, null, null, 'Natal');
  reset role;
  select count(*) into n from public.restaurants, jsonb_array_elements(business_hours->'special_dates') e
   where id = 'loja-prova' and e->>'date' = pg_temp.natal()::text;
  assert n = 1, 'Natal duplicado: ' || n;
  select count(*) into n from public.restaurants, jsonb_array_elements(business_hours->'special_dates') e
   where id = 'loja-prova' and e->>'date' = '2026-12-08';
  assert n = 1, 'o dia especial antigo (08/12) desapareceu';
  select count(*) into n from public.restaurants where id = 'loja-prova' and business_hours->'mon'->>'open' = '10:00';
  assert n = 1, 'o horário semanal mudou';
  raise notice 'ok 7 · sem duplicados; dias antigos e semana intactos';
end $$;

set role authenticated;
select pg_temp.as_('00000000-0000-0000-0000-00000000000b') \g /dev/null

-- 8. Painel: o admin vê a lista; o dono não.
do $$ declare n int; ok boolean := false; begin
  begin
    perform * from public.admin_dias_especiais_lojas(60);
  exception when insufficient_privilege then ok := true; end;
  assert ok, 'o dono leu a lista do admin';
  perform pg_temp.as_('00000000-0000-0000-0000-00000000000a');
  select count(*) into n from public.admin_dias_especiais_lojas(400) where nome = 'Natal' and fechado;
  assert n = 1, 'o admin não vê o Natal fechado: ' || n;
  raise notice 'ok 8 · lista do painel só para admin, com o Natal fechado';
end $$;

-- 9. Apagar o 31/12.
do $$ declare r jsonb; begin
  perform pg_temp.as_('00000000-0000-0000-0000-00000000000b');
  r := public.partner_dia_especial('loja-prova', pg_temp.natal() + 6, p_apagar => true);
  assert (r->>'ok')::boolean, 'não apagou: ' || r::text;
  assert (public.is_partner_open('loja-prova', pg_temp.lisboa(pg_temp.natal() + 6, '18:00'))->>'is_open')::boolean,
    '31/12 18:00 devia voltar ao horário normal';
  raise notice 'ok 9 · apagar o dia especial volta ao horário normal';
end $$;

reset role;
\echo 'B21 PROVA: TUDO A PASSAR'
