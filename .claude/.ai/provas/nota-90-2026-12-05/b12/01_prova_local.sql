-- nota-90 B12 — prova LOCAL da proposta (Postgres de usar e deitar fora; NÃO é produção).
-- Correr com: 02_correr_prova_local.sh  (cria a base, carrega 00_base_local.sql, este ficheiro
-- aplica a PROPOSTA duas vezes e confere cada regra). Qualquer falha pára com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create or replace function pg_temp.confere(p_o_que text, p_ok boolean) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FALHOU: %', p_o_que; end if;
  return 'OK    ' || p_o_que;
end $$;
create or replace function pg_temp.sou(p_uid uuid, p_admin boolean default false) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then '' else jsonb_build_object('sub', p_uid, 'role', 'authenticated',
      'app_metadata', jsonb_build_object('role', case when p_admin then 'admin' else 'client' end))::text end, false);
$$;

-- pessoas de teste
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'a@teste.local', '{}'),
  ('00000000-0000-0000-0000-00000000000b', 'b@teste.local', '{}'),
  ('00000000-0000-0000-0000-00000000000c', 'c@teste.local', '{}'),
  ('00000000-0000-0000-0000-00000000000d', 'd@teste.local', '{}'),
  ('00000000-0000-0000-0000-00000000000e', 'e@teste.local', '{}'),
  ('00000000-0000-0000-0000-00000000000f', 'f@teste.local', '{}'),
  ('00000000-0000-0000-0000-0000000000ad', 'admin@teste.local', '{"role":"admin"}');
insert into public.users (id, name, email, phone, role, marketing_opt_in, marketing_respondido_em) values
  ('00000000-0000-0000-0000-00000000000a', 'Ana Desliga Promoções', 'a@teste.local', '910000001', 'client', true,  now()),
  ('00000000-0000-0000-0000-00000000000b', 'Bruno Tudo Ligado',     'b@teste.local', '910000002', 'client', true,  now()),
  ('00000000-0000-0000-0000-00000000000c', 'Carla Sem Restaurante', 'c@teste.local', '910000003', 'client', true,  now()),
  ('00000000-0000-0000-0000-00000000000d', 'Duarte Só Restaurante', 'd@teste.local', '910000004', 'client', false, null),
  ('00000000-0000-0000-0000-00000000000e', 'Eva Nunca Respondeu',   'e@teste.local', '910000005', 'client', false, null),
  ('00000000-0000-0000-0000-00000000000f', 'Filipe Sem Aparelho',   'f@teste.local', '910000006', 'client', true,  now()),
  ('00000000-0000-0000-0000-0000000000ad', 'Admin',                 'admin@teste.local', null,    'admin',  false, null);
insert into public.client_push_tokens (user_id, fcm_token)
select id, 'tok-' || right(id::text, 1) from public.users where right(id::text, 1) in ('a','b','c','d','e');
insert into public.orders (id, user_id, created_at, is_test_order, status)
select 'o-' || right(id::text, 1), id, now() - interval '40 days', false, 'delivered' from public.users where role = 'client';

-- definições de origem dos 5 robôs (para provar no fim que o "COMO SE REVERTE" as repõe tal e qual)
create temp table originais as
select f, md5(pg_get_functiondef(f::regprocedure)) as h
  from unnest(array['public.restaurante_do_dia_processar(boolean)', 'public.loja_da_manha_processar(boolean)',
                    'public.checkin_lembretes_processar()', 'public._reativacao_candidatos()',
                    'public._admin_broadcast_alvos(text,text)']) f;

\echo '== 1. ANTES da proposta: quem cada robô escolhe hoje =='
create temp table antes as
select 'rdd' as robo, (select coalesce(array_agg(user_id order by user_id), '{}') from public.restaurante_do_dia_pessoas) as ids where false;
select public.restaurante_do_dia_processar(true) \gset rdd_
insert into antes select 'rdd', coalesce(array_agg(user_id order by user_id), '{}') from public.restaurante_do_dia_pessoas;
select public.loja_da_manha_processar(true) \gset ldm_
insert into antes select 'ldm', coalesce(array_agg(user_id order by user_id), '{}') from public.loja_da_manha_pessoas;
insert into antes select 'checkin', array(select jsonb_array_elements_text(public.checkin_lembretes_processar() -> 'habitual'))::uuid[];
insert into antes select 'reativacao', coalesce(array_agg(user_id order by user_id), '{}') from public._reativacao_candidatos();
insert into antes select 'broadcast_promo', (select coalesce(array_agg(x order by x), '{}') from unnest(public._admin_broadcast_alvos('all_clients', 'promo')) x);
insert into antes select 'broadcast_admin', (select coalesce(array_agg(x order by x), '{}') from unnest(public._admin_broadcast_alvos('all_clients', 'admin')) x);
select robo || ': ' || (select string_agg(right(x::text, 1), ',' order by x) from unnest(ids) x) from antes order by robo;
truncate public.restaurante_do_dia_pessoas, public.restaurante_do_dia_envios, public.loja_da_manha_pessoas, public.loja_da_manha_envios, net.fila;

\echo '== 2. aplicar a PROPOSTA (1.ª vez) =='
\i :proposta
\echo '== 2b. aplicar a PROPOSTA (2.ª vez: tem de ser idempotente) =='
\i :proposta

select pg_temp.confere('cada função alterada tem a linha nova e já não tem a antiga',
  (select bool_and(position('pode_receber_push' in pg_get_functiondef(f::regprocedure)) > 0
                   and position('marketing_opt_in' in pg_get_functiondef(f::regprocedure)) = 0)
     from unnest(array['public.restaurante_do_dia_processar(boolean)', 'public.loja_da_manha_processar(boolean)',
                       'public.checkin_lembretes_processar()', 'public._reativacao_candidatos()',
                       'public._admin_broadcast_alvos(text,text)']) f));
select pg_temp.confere('check-in: as DUAS linhas foram trocadas',
  (length(pg_get_functiondef('public.checkin_lembretes_processar()'::regprocedure))
   - length(replace(pg_get_functiondef('public.checkin_lembretes_processar()'::regprocedure), 'pode_receber_push(u.id, ''checkin'')', ''))) / length('pode_receber_push(u.id, ''checkin'')') = 2);
select pg_temp.confere('interruptor criado e ligado',
  (select value = 'true'::jsonb and category = 'cliente' and description is not null from public.platform_settings where key = 'feature_preferencias_notificacoes'));
select pg_temp.confere('tabela nova com RLS ligada',
  (select relrowsecurity from pg_class where oid = 'public.notificacoes_preferencias'::regclass));

\echo '== 3. DEPOIS, sem ninguém ter mexido: os robôs escolhem exatamente as mesmas pessoas =='
create temp table depois (robo text, ids uuid[]);
select public.restaurante_do_dia_processar(true) \gset rdd_
insert into depois select 'rdd', coalesce(array_agg(user_id order by user_id), '{}') from public.restaurante_do_dia_pessoas;
select public.loja_da_manha_processar(true) \gset ldm_
insert into depois select 'ldm', coalesce(array_agg(user_id order by user_id), '{}') from public.loja_da_manha_pessoas;
insert into depois select 'checkin', array(select jsonb_array_elements_text(public.checkin_lembretes_processar() -> 'habitual'))::uuid[];
insert into depois select 'reativacao', coalesce(array_agg(user_id order by user_id), '{}') from public._reativacao_candidatos();
insert into depois select 'broadcast_promo', (select coalesce(array_agg(x order by x), '{}') from unnest(public._admin_broadcast_alvos('all_clients', 'promo')) x);
insert into depois select 'broadcast_admin', (select coalesce(array_agg(x order by x), '{}') from unnest(public._admin_broadcast_alvos('all_clients', 'admin')) x);
select pg_temp.confere('robô ' || a.robo || ': mesmas pessoas antes e depois (' || coalesce((select string_agg(right(x::text, 1), ',' order by x) from unnest(d.ids) x), 'ninguém') || ')', a.ids = d.ids)
  from antes a join depois d using (robo) order by a.robo;
select pg_temp.confere('os 6 robôs foram comparados', (select count(*) = 6 from antes a join depois d using (robo)));
truncate public.restaurante_do_dia_pessoas, public.restaurante_do_dia_envios, public.loja_da_manha_pessoas, public.loja_da_manha_envios, net.fila;

\echo '== 4. pedidos e avisos operacionais nunca são filtrados =='
select pg_temp.confere('categoria ' || coalesce(c, '(nula)') || ' passa sempre, mesmo a quem recusou tudo',
       public.pode_receber_push('00000000-0000-0000-0000-00000000000e', c))
  from unnest(array['pedidos', 'order_status', 'chat', 'checkin_premio', 'admin_message', '', null]) c;

\echo '== 5. valores por defeito respeitam o consentimento que já existe =='
select pg_temp.confere('Bruno (aceitou promoções): tudo ligado',
  public.pode_receber_push(u, 'promocoes') and public.pode_receber_push(u, 'lojas_favoritas')
  and public.pode_receber_push(u, 'checkin') and public.pode_receber_push(u, 'restaurante_do_dia'))
  from (select '00000000-0000-0000-0000-00000000000b'::uuid u) x;
select pg_temp.confere('Eva (nunca aceitou): promoções, lojas favoritas e restaurante do dia desligados; check-in ligado (regra de 18/10)',
  not public.pode_receber_push(u, 'promocoes') and not public.pode_receber_push(u, 'lojas_favoritas')
  and public.pode_receber_push(u, 'checkin') and not public.pode_receber_push(u, 'restaurante_do_dia'))
  from (select '00000000-0000-0000-0000-00000000000e'::uuid u) x;
select pg_temp.confere('pessoa que não existe: marketing nunca', not public.pode_receber_push(gen_random_uuid(), 'promocoes'));
select pg_temp.confere('sem user_id: marketing nunca', not public.pode_receber_push(null, 'restaurante_do_dia'));

\echo '== 5b. o bloco de prova escrito no cabeçalho da proposta (o que o orquestrador corre em produção) =='
\echo '(a linha ERROR a seguir é ESPERADA: é o RAISE que desfaz tudo e traz o resultado)'
\set ON_ERROR_STOP off
\i :bloco_prova
\set ON_ERROR_STOP on
select pg_temp.confere('depois do bloco de prova nada ficou gravado (rollback)',
  (select count(*) = 0 from public.notificacoes_preferencias)
  and (select count(*) = 0 from public.restaurante_do_dia_pessoas)
  and (select count(*) = 0 from net.fila)
  and (select marketing_opt_in from public.users where id = '00000000-0000-0000-0000-00000000000a'));

\echo '== 6. o caminho da app (definir_preferencia_notificacao com a sessão de cada pessoa) =='
select pg_temp.sou('00000000-0000-0000-0000-00000000000a');
select pg_temp.confere('Ana desliga as promoções: resposta ok e promocoes=false',
  (r ->> 'ok')::boolean and not (r ->> 'promocoes')::boolean and (r ->> 'pedidos')::boolean)
  from (select public.definir_preferencia_notificacao('promocoes', false) r) x;
select pg_temp.confere('Ana: o consentimento RGPD ficou desligado na casa de sempre (users.marketing_opt_in)',
  (select not marketing_opt_in and marketing_respondido_em is not null from public.users where id = '00000000-0000-0000-0000-00000000000a'));
select pg_temp.confere('Ana tenta desligar os pedidos: recusado (sempre_ligado)',
  (public.definir_preferencia_notificacao('pedidos', false) ->> 'reason') = 'sempre_ligado');
select pg_temp.confere('categoria inventada: recusada',
  (public.definir_preferencia_notificacao('xpto', false) ->> 'reason') = 'categoria_invalida');
select pg_temp.sou('00000000-0000-0000-0000-00000000000c');
select pg_temp.confere('Carla desliga só o restaurante do dia: fica com promoções ligadas',
  (r ->> 'ok')::boolean and not (r ->> 'restaurante_do_dia')::boolean and (r ->> 'promocoes')::boolean)
  from (select public.definir_preferencia_notificacao('restaurante_do_dia', false) r) x;
select pg_temp.sou('00000000-0000-0000-0000-00000000000d');
select pg_temp.confere('Duarte (sem promoções) liga só o restaurante do dia',
  (r ->> 'ok')::boolean and (r ->> 'restaurante_do_dia')::boolean and not (r ->> 'promocoes')::boolean)
  from (select public.definir_preferencia_notificacao('restaurante_do_dia', true) r) x;
select pg_temp.sou(null);
select pg_temp.confere('sem sessão: recusado', (public.definir_preferencia_notificacao('promocoes', true) ->> 'reason') = 'sem_sessao');

\echo '== 7. A PROVA PEDIDA: quem desligou não entra no registo de envios do dia =='
select public.restaurante_do_dia_processar(true) as robo \gset
\echo robô respondeu: :robo
select 'registo restaurante_do_dia_pessoas: ' || string_agg(u.name, ' | ' order by u.name)
  from public.restaurante_do_dia_pessoas p join public.users u on u.id = p.user_id;
select pg_temp.confere('Ana (promoções desligadas) NÃO está no registo de envios',
  not exists (select 1 from public.restaurante_do_dia_pessoas where user_id = '00000000-0000-0000-0000-00000000000a'));
select pg_temp.confere('Carla (restaurante do dia desligado) NÃO está no registo de envios',
  not exists (select 1 from public.restaurante_do_dia_pessoas where user_id = '00000000-0000-0000-0000-00000000000c'));
select pg_temp.confere('Bruno (tudo ligado) está no registo de envios',
  exists (select 1 from public.restaurante_do_dia_pessoas where user_id = '00000000-0000-0000-0000-00000000000b'));
select pg_temp.confere('Duarte (ligou só o restaurante do dia) está no registo de envios',
  exists (select 1 from public.restaurante_do_dia_pessoas where user_id = '00000000-0000-0000-0000-00000000000d'));
select pg_temp.confere('Eva (nunca aceitou) e Filipe (sem aparelho) NÃO estão',
  not exists (select 1 from public.restaurante_do_dia_pessoas where right(user_id::text, 1) in ('e', 'f')));
select pg_temp.confere('o pedido que ia para a Edge leva só o Bruno e o Duarte',
  (select array(select jsonb_array_elements_text(body -> 'user_ids') order by 1)
          = array['00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000d']
     from net.fila order by id desc limit 1));
select public.loja_da_manha_processar(true) as robo_manha \gset
select pg_temp.confere('loja da manhã: as mesmas duas pessoas (' || (select string_agg(right(user_id::text, 1), ',' order by user_id) from public.loja_da_manha_pessoas) || ')',
  (select array_agg(right(user_id::text, 1) order by user_id) = array['b', 'd'] from public.loja_da_manha_pessoas));
select pg_temp.confere('filtro da Edge: de [Ana, Bruno, Carla, Duarte, Eva] passam Bruno e Duarte',
  (select array(select right(x::text, 1) from unnest(public.filtrar_quem_pode_receber_push(
     array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000c',
           '00000000-0000-0000-0000-00000000000d', '00000000-0000-0000-0000-00000000000e']::uuid[], 'restaurante_do_dia')) x order by 1) = array['b', 'd']));
select pg_temp.confere('filtro da Edge com categoria de pedidos: passam todos',
  array_length(public.filtrar_quem_pode_receber_push(array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000e']::uuid[], 'pedidos'), 1) = 2);
select pg_temp.confere('avisos do painel do tipo promo: Ana fora, Bruno dentro',
  (select not ('00000000-0000-0000-0000-00000000000a' = any (v)) and '00000000-0000-0000-0000-00000000000b' = any (v)
     from (select public._admin_broadcast_alvos('all_clients', 'promo') v) x));
select pg_temp.confere('avisos do painel operacionais (admin): Ana continua a receber',
  '00000000-0000-0000-0000-00000000000a' = any (public._admin_broadcast_alvos('all_clients', 'admin')));
select pg_temp.confere('clientes parados: Ana fora, Bruno dentro',
  (select not bool_or(user_id = '00000000-0000-0000-0000-00000000000a') and bool_or(user_id = '00000000-0000-0000-0000-00000000000b')
     from public._reativacao_candidatos()));

\echo '== 8. lembretes do check-in =='
select pg_temp.sou('00000000-0000-0000-0000-00000000000b');
select pg_temp.confere('Bruno desliga os lembretes do check-in',
  not (public.definir_preferencia_notificacao('checkin', false) ->> 'checkin')::boolean);
select pg_temp.sou(null);
select pg_temp.confere('ficou gravado na casa de sempre (checkin_lembrete_prefs)',
  (select desligado from public.checkin_lembrete_prefs where user_id = '00000000-0000-0000-0000-00000000000b'));
select pg_temp.confere('o robô do check-in já não escolhe o Bruno, nos dois modos; a Eva continua',
  (select not (r -> 'habitual' ? '00000000-0000-0000-0000-00000000000b') and not (r -> 'antigo' ? '00000000-0000-0000-0000-00000000000b')
          and (r -> 'habitual' ? '00000000-0000-0000-0000-00000000000e') and (r -> 'antigo' ? '00000000-0000-0000-0000-00000000000e')
     from (select public.checkin_lembretes_processar() r) x));
update public.platform_settings set value = 'true' where key = 'checkin_push_so_opt_in';
select pg_temp.confere('com "check-in só a quem aceitou promoções" ligado no painel: a Eva deixa de receber',
  not public.pode_receber_push('00000000-0000-0000-0000-00000000000e', 'checkin'));
update public.platform_settings set value = 'false' where key = 'checkin_push_so_opt_in';

\echo '== 9. interruptor desligado: tudo volta a ser como hoje =='
update public.platform_settings set value = 'false' where key = 'feature_preferencias_notificacoes';
select pg_temp.confere('desligado: a escolha da Carla é ignorada (volta a seguir as promoções aceites)',
  public.pode_receber_push('00000000-0000-0000-0000-00000000000c', 'restaurante_do_dia'));
select pg_temp.confere('desligado: a escolha do Duarte é ignorada (não aceitou promoções)',
  not public.pode_receber_push('00000000-0000-0000-0000-00000000000d', 'restaurante_do_dia'));
select pg_temp.sou('00000000-0000-0000-0000-00000000000c');
select pg_temp.confere('desligado: a app não grava', (public.definir_preferencia_notificacao('restaurante_do_dia', true) ->> 'reason') = 'desligado');
select pg_temp.confere('desligado: a leitura diz ligado=false', not (public.minhas_preferencias_notificacoes() ->> 'ligado')::boolean);
select pg_temp.sou(null);
update public.platform_settings set value = 'true' where key = 'feature_preferencias_notificacoes';

\echo '== 10. quem pode o quê =='
select pg_temp.confere('anon NÃO executa ' || f, not has_function_privilege('anon', f, 'execute'))
  from unnest(array['public.pode_receber_push(uuid,text)', 'public.filtrar_quem_pode_receber_push(uuid[],text)',
                    'public.minhas_preferencias_notificacoes()', 'public.definir_preferencia_notificacao(text,boolean)',
                    'public.admin_notif_preferencias_resumo()', 'public.admin_notif_preferencias_utilizador(text)',
                    'public.admin_notif_preferencias_configurar(boolean)']) f;
select pg_temp.confere('cliente com sessão NÃO executa ' || f || ' (revelava a escolha de outra pessoa)', not has_function_privilege('authenticated', f, 'execute'))
  from unnest(array['public.pode_receber_push(uuid,text)', 'public.filtrar_quem_pode_receber_push(uuid[],text)']) f;
select pg_temp.confere('servidor executa pode_receber_push e o filtro',
  has_function_privilege('service_role', 'public.pode_receber_push(uuid,text)', 'execute')
  and has_function_privilege('service_role', 'public.filtrar_quem_pode_receber_push(uuid[],text)', 'execute'));
select pg_temp.confere('anon não lê nem escreve a tabela',
  not has_table_privilege('anon', 'public.notificacoes_preferencias', 'select')
  and not has_table_privilege('anon', 'public.notificacoes_preferencias', 'insert'));

set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000e","role":"authenticated"}', false);
select pg_temp.confere('RLS: a Eva não vê as escolhas da Carla nem do Duarte', (select count(*) = 0 from public.notificacoes_preferencias));
do $$ begin
  begin
    insert into public.notificacoes_preferencias (user_id, categoria, ligado) values ('00000000-0000-0000-0000-00000000000c', 'lojas_favoritas', true);
    raise exception 'FALHOU: a Eva escreveu uma escolha em nome da Carla';
  exception when insufficient_privilege then raise notice 'OK    RLS: a Eva não consegue escrever em nome da Carla';
  end;
  begin
    perform public.admin_notif_preferencias_resumo();
    raise exception 'FALHOU: cliente leu o resumo do admin';
  exception when insufficient_privilege then raise notice 'OK    cliente não lê o resumo do admin';
  end;
  begin
    perform public.admin_notif_preferencias_configurar(false);
    raise exception 'FALHOU: cliente desligou o interruptor';
  exception when insufficient_privilege then raise notice 'OK    cliente não mexe no interruptor';
  end;
end $$;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000c","role":"authenticated"}', false);
select pg_temp.confere('RLS: a Carla vê só a sua linha', (select count(*) = 1 and bool_and(user_id = '00000000-0000-0000-0000-00000000000c') from public.notificacoes_preferencias));
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000ad","role":"authenticated","app_metadata":{"role":"admin"},"email":"admin@teste.local"}', false);
select pg_temp.confere('RLS: o admin vê todas (Carla e Duarte)', (select count(*) = 2 from public.notificacoes_preferencias));

\echo '== 11. painel admin =='
select 'resumo: ' || public.admin_notif_preferencias_resumo()::text;
select pg_temp.confere('resumo: 6 clientes, 5 com aparelho, interruptor ligado',
  (r ->> 'clientes')::int = 6 and (r ->> 'com_aparelho')::int = 5 and (r ->> 'ligado')::boolean)
  from (select public.admin_notif_preferencias_resumo() r) x;
select pg_temp.confere('resumo ' || (c ->> 'categoria') || ': desligadas=' || (c ->> 'desligadas') || ' por_escolha=' || (c ->> 'por_escolha'),
  case c ->> 'categoria'
    when 'promocoes'          then (c ->> 'desligadas')::int = 3 and (c ->> 'por_escolha')::int = 1  -- Ana (escolha), Duarte e Eva (nunca aceitaram)
    when 'lojas_favoritas'    then (c ->> 'desligadas')::int = 3 and (c ->> 'por_escolha')::int = 0
    when 'checkin'            then (c ->> 'desligadas')::int = 1 and (c ->> 'por_escolha')::int = 1  -- Bruno
    when 'restaurante_do_dia' then (c ->> 'desligadas')::int = 3 and (c ->> 'por_escolha')::int = 1  -- Ana e Eva (promoções), Carla (escolha)
  end)
  from jsonb_array_elements(public.admin_notif_preferencias_resumo() -> 'categorias') c;
select 'ficha: ' || public.admin_notif_preferencias_utilizador('carla')::text;
select pg_temp.confere('ficha da Carla: promoções sim, restaurante do dia não, pedidos sempre',
  jsonb_array_length(f) = 1 and (f -> 0 ->> 'promocoes')::boolean and not (f -> 0 ->> 'restaurante_do_dia')::boolean
  and (f -> 0 ->> 'pedidos')::boolean and (f -> 0 ->> 'tem_aparelho')::boolean and f -> 0 ->> 'escolheu_em' is not null)
  from (select public.admin_notif_preferencias_utilizador('carla') f) x;
select pg_temp.confere('ficha: procura pelo telefone', jsonb_array_length(public.admin_notif_preferencias_utilizador('910000004')) = 1);
select pg_temp.confere('ficha: uma letra só não procura (evita despejar a lista inteira)', jsonb_array_length(public.admin_notif_preferencias_utilizador('a')) = 0);
select pg_temp.confere('admin desliga o interruptor pelo painel',
  not (public.admin_notif_preferencias_configurar(false) ->> 'ligado')::boolean);
reset role;
select pg_temp.sou(null);
select pg_temp.confere('a mudança ficou no histórico do painel (admin_audit_log), com quem a fez',
  (select count(*) = 1 and bool_and(admin_email = 'admin@teste.local' and details = '{"ligado": false}'::jsonb)
     from public.admin_audit_log where action = 'notif_preferencias_configurar' and entity_id_text = 'feature_preferencias_notificacoes'));
update public.platform_settings set value = 'true' where key = 'feature_preferencias_notificacoes';

\echo '== 12. se uma função de produção tiver mudado, a proposta pára e não altera nada =='
create or replace function public._reativacao_candidatos() returns table (user_id uuid, ultimo_pedido_em timestamptz)
language sql stable as $$ select null::uuid, null::timestamptz where false $$;
\echo '(a linha ERROR a seguir é ESPERADA: é a proposta a recusar-se a mexer numa função que mudou)'
\set ON_ERROR_STOP off
\i :proposta
\set ON_ERROR_STOP on
select pg_temp.confere('a função que mudou ficou intacta (sem pode_receber_push)',
  position('pode_receber_push' in pg_get_functiondef('public._reativacao_candidatos()'::regprocedure)) = 0);

\echo '== 13. o "COMO SE REVERTE" do cabeçalho, corrido tal e qual =='
-- (a _reativacao_candidatos foi trocada de propósito no passo 12: fica de fora da comparação)
\i :reverter
select pg_temp.confere('revertido: ' || o.f || ' voltou a ser exatamente a função de origem',
       md5(pg_get_functiondef(o.f::regprocedure)) = o.h)
  from originais o where o.f <> 'public._reativacao_candidatos()' order by o.f;
select pg_temp.confere('revertido: nenhum robô ficou a chamar pode_receber_push',
  (select count(*) = 0 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosrc like '%pode_receber_push%'));
select pg_temp.confere('revertido: as 7 funções novas e o interruptor saíram',
  (select count(*) = 0 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('pode_receber_push', 'filtrar_quem_pode_receber_push', 'minhas_preferencias_notificacoes',
                        'definir_preferencia_notificacao', 'admin_notif_preferencias_resumo',
                        'admin_notif_preferencias_utilizador', 'admin_notif_preferencias_configurar'))
  and not exists (select 1 from public.platform_settings where key = 'feature_preferencias_notificacoes'));
select pg_temp.confere('revertido: as escolhas dos clientes NÃO foram apagadas (a tabela fica, como diz o cabeçalho)',
  (select count(*) = 2 from public.notificacoes_preferencias));
truncate public.restaurante_do_dia_pessoas, public.restaurante_do_dia_envios, net.fila;
select public.restaurante_do_dia_processar(true) as robo_revertido \gset
select pg_temp.confere('revertido: o restaurante do dia volta a escolher só pelas promoções aceites (Bruno e Carla sim; Ana e Duarte não)',
  (select array_agg(right(user_id::text, 1) order by user_id) = array['b', 'c'] from public.restaurante_do_dia_pessoas));

\echo '== FIM: todas as verificações passaram =='
