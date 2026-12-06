-- B18 · Destaque Bora · prova LOCAL, do princípio ao fim, TODA dentro de uma transação que acaba em ROLLBACK.
-- Corre depois de 00_base_local.sql + PROPOSTA_20261206_nota90_b18_destaque_bora.sql (+ a função
-- _destaque_total_semana da PROPOSTA do acerto). Cada verificação escreve "OK ..."; a primeira que
-- falhar pára tudo (ON_ERROR_STOP).
\set ON_ERROR_STOP 1
begin;

-- ── ajudantes da prova (temporários)
create function pg_temp.como(p_uid text, p_sql text) returns text language plpgsql as $$
declare r text; d record;
begin
  -- @A@ @B@ @P@ (loja-teste: categoria, inicio, pesquisa) e @L2@ @L3@ @L4@: os ids, trocados ANTES
  -- de mudar de papel (a app não lê a tabela, por isso a prova também não a lê como app).
  for d in select id, case when restaurant_id = 'loja-teste'
                           then case lugar when 'categoria' then 'A' when 'inicio' then 'B' else 'P' end
                           else replace(restaurant_id, 'loja', 'L') end as nome
             from public.destaques_bora loop
    p_sql := replace(p_sql, '@' || d.nome || '@', quote_literal(d.id) || '::uuid');
  end loop;
  perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), true);
  begin
    execute 'set local role authenticated';
    execute p_sql into r;
    execute 'reset role';
    return 'ok:' || coalesce(r, 'null');
  exception when others then
    execute 'reset role';
    return 'erro:' || sqlerrm;
  end;
end $$;

create function pg_temp.igual(p_rotulo text, p_obtido anyelement, p_esperado anyelement) returns void
language plpgsql as $$
begin
  if p_obtido is distinct from p_esperado then
    raise exception 'FALHOU %: obtido=% esperado=%', p_rotulo, p_obtido, p_esperado;
  end if;
  raise notice 'OK %', p_rotulo;
end $$;

create function pg_temp.erro(p_rotulo text, p_resultado text, p_codigo text) returns void
language plpgsql as $$
begin
  if p_resultado not like 'erro:%' || p_codigo || '%' then
    raise exception 'FALHOU %: esperava erro "%", veio "%"', p_rotulo, p_codigo, p_resultado;
  end if;
  raise notice 'OK % (recusado: %)', p_rotulo, p_codigo;
end $$;

-- ── pessoas e lojas de teste
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@teste', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-0000000000b1', 'dono1@teste', '{}'),
  ('00000000-0000-0000-0000-0000000000b2', 'dono2@teste', '{}'),
  ('00000000-0000-0000-0000-0000000000c1', 'cliente1@teste', '{}'),
  ('00000000-0000-0000-0000-0000000000c2', 'cliente2@teste', '{}');
insert into public.restaurants (id, name, user_id, approval_status, photo_url, cover_url, gallery_urls) values
  ('loja-teste', 'Loja Teste', '00000000-0000-0000-0000-0000000000b1', 'approved',
   'https://fotos/loja-teste-fachada.jpg', 'https://fotos/loja-teste-capa.jpg', '["https://fotos/loja-teste-sala.jpg"]'),
  ('loja2', 'Loja Dois',   '00000000-0000-0000-0000-0000000000b2', 'approved', 'https://fotos/l2.jpg', null, '[]'),
  ('loja3', 'Loja Três',   '00000000-0000-0000-0000-0000000000b2', 'approved', 'https://fotos/l3.jpg', null, '[]'),
  ('loja4', 'Loja Quatro', '00000000-0000-0000-0000-0000000000b2', 'approved', 'https://fotos/l4.jpg', null, '[]'),
  ('loja5', 'Loja Cinco',  '00000000-0000-0000-0000-0000000000b2', 'approved', 'https://fotos/l5.jpg', null, '[]');

\set admin '''00000000-0000-0000-0000-0000000000a1'''
\set dono1 '''00000000-0000-0000-0000-0000000000b1'''
\set dono2 '''00000000-0000-0000-0000-0000000000b2'''
\set cli1 '''00000000-0000-0000-0000-0000000000c1'''
\set cli2 '''00000000-0000-0000-0000-0000000000c2'''

-- ── 1. Permissões e RLS
select pg_temp.igual('anon nao executa nenhuma funcao nova',
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
     and (p.proname like 'destaque%' or p.proname like '_destaque%' or p.proname like 'admin_destaque%')
     and has_function_privilege('anon', p.oid, 'execute'))::int, 0);
select pg_temp.igual('authenticated nao executa os ajudantes internos',
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname like '\_destaque%' and has_function_privilege('authenticated', p.oid, 'execute'))::int, 0);
select pg_temp.igual('authenticated executa as 9 funcoes publicas',
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('destaque_precos','destaque_pedir','destaque_cancelar','destaque_meus','destaques_ativos',
                       'destaque_registar','admin_destaques_lista','admin_destaque_decidir','admin_destaque_precos_gravar')
     and has_function_privilege('authenticated', p.oid, 'execute'))::int, 9);
select pg_temp.igual('RLS ligada nas 3 tabelas novas',
  (select count(*) from pg_class where relname in ('destaques_bora','destaque_cobrancas','destaque_eventos')
     and relrowsecurity)::int, 3);
select pg_temp.igual('app nao le nem escreve as tabelas direto',
  has_table_privilege('authenticated', 'public.destaques_bora', 'select')
  or has_table_privilege('authenticated', 'public.destaque_eventos', 'insert')
  or has_table_privilege('anon', 'public.destaque_cobrancas', 'select'), false);

-- ── 2. Desligado (estado de fábrica): nada se pede, nada se vê, nada se regista
select pg_temp.igual('interruptor nasce desligado',
  (select value from public.platform_settings where key = 'feature_destaque_bora'), 'false'::jsonb);
select pg_temp.igual('precos iniciais 5/5/7 e maximo 3',
  (select string_agg(key || '=' || value::text, ',' order by key) from public.platform_settings
    where key in ('destaque_preco_semana_categoria','destaque_preco_semana_pesquisa','destaque_preco_semana_inicio','destaque_max_por_lugar')),
  'destaque_max_por_lugar=3,destaque_preco_semana_categoria=5,destaque_preco_semana_inicio=7,destaque_preco_semana_pesquisa=5');
select pg_temp.erro('desligado: parceiro nao pede',
  pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','categoria','restaurantes',7,current_date,'https://fotos/loja-teste-fachada.jpg')::text$q$),
  'destaque_desligado');
select pg_temp.igual('desligado: cliente nao ve nada',
  pg_temp.como(:cli1, $q$select count(*)::text from public.destaques_ativos('inicio')$q$), 'ok:0');
select pg_temp.erro('sem sessao nao ve precos', pg_temp.como(null, $q$select public.destaque_precos()::text$q$), 'sem_sessao');

-- ── 3. Ligar (o admin liga no painel)
update public.platform_settings set value = 'true' where key = 'feature_destaque_bora';
select pg_temp.igual('precos para o parceiro',
  pg_temp.como(:dono1, $q$select (public.destaque_precos() - 'categorias' - 'dias')::text$q$),
  'ok:{"ligado": true, "max_por_lugar": 3, "preco_semana_inicio": 7, "preco_semana_pesquisa": 5, "preco_semana_categoria": 5}');

-- ── 4. O parceiro pede (recusas primeiro)
select pg_temp.erro('foto que nao e da loja',
  pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','categoria','restaurantes',14,current_date,'https://banco-de-imagens/hamburguer.jpg')::text$q$),
  'foto_nao_e_da_loja');
select pg_temp.erro('outro parceiro nao pede pela loja',
  pg_temp.como(:dono2, $q$select public.destaque_pedir('loja-teste','categoria','restaurantes',14,current_date,'https://fotos/loja-teste-fachada.jpg')::text$q$),
  'forbidden');
select pg_temp.erro('so 7, 14 ou 30 dias',
  pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','categoria','restaurantes',10,current_date,'https://fotos/loja-teste-fachada.jpg')::text$q$),
  'dias_invalidos');
select pg_temp.erro('categoria tem de existir',
  pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','categoria','carros',7,current_date,'https://fotos/loja-teste-fachada.jpg')::text$q$),
  'categoria_invalida');
select pg_temp.erro('nao comeca no passado',
  pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','categoria','restaurantes',7,current_date - 1,'https://fotos/loja-teste-fachada.jpg')::text$q$),
  'inicio_invalido');

-- Destaque de teste A: topo da categoria Restaurantes, 14 dias a 5 €/semana = 10,00 €.
select pg_temp.igual('pedido A aceite: 14 dias = 10,00',
  (pg_temp.como(:dono1, $q$select (public.destaque_pedir('loja-teste','categoria','restaurantes',14,
     (now() at time zone 'Europe/Lisbon')::date,'https://fotos/loja-teste-fachada.jpg','Hambúrguer da casa') ->> 'valor_total')$q$)),
  'ok:10.00');
select pg_temp.erro('nao repete o mesmo lugar nas mesmas datas',
  pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','categoria','restaurantes',7,
     (now() at time zone 'Europe/Lisbon')::date,'https://fotos/loja-teste-capa.jpg')::text$q$),
  'ja_tem_destaque_nestas_datas');
-- Destaque de teste B: faixa da página inicial, 30 dias a 7 €/semana = 30,00 €; foto da galeria.
select pg_temp.igual('pedido B aceite: 30 dias na pagina inicial = 30,00',
  (pg_temp.como(:dono1, $q$select (public.destaque_pedir('loja-teste','inicio',null,30,
     (now() at time zone 'Europe/Lisbon')::date,'https://fotos/loja-teste-sala.jpg') ->> 'valor_total')$q$)),
  'ok:30.00');
select pg_temp.igual('ainda pendentes, cliente nao ve',
  pg_temp.como(:cli1, $q$select count(*)::text from public.destaques_ativos('categoria','restaurantes')$q$), 'ok:0');

-- ── 5. O admin aprova
select pg_temp.erro('parceiro nao aprova',
  pg_temp.como(:dono1, $q$select public.admin_destaque_decidir(@A@,'aprovar')::text$q$),
  'forbidden');
select pg_temp.igual('admin aprova A',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@A@,'aprovar') ->> 'estado'$q$),
  'ok:aprovado');
select pg_temp.igual('admin aprova B',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@B@,'aprovar') ->> 'estado'$q$),
  'ok:aprovado');
select pg_temp.igual('tranches de A: 2 x 5,00',
  (select string_agg(c.dias || 'd=' || c.valor, ',' order by c.semana_inicio) from public.destaque_cobrancas c
     join public.destaques_bora d on d.id = c.destaque_id where d.lugar = 'categoria'), '7d=5.00,7d=5.00');
select pg_temp.igual('tranches de B: 4 x 7,00 + 2 dias = 2,00 (soma 30,00)',
  (select string_agg(c.dias || 'd=' || c.valor, ',' order by c.semana_inicio) || ' soma=' || sum(c.valor)
     from public.destaque_cobrancas c join public.destaques_bora d on d.id = c.destaque_id where d.lugar = 'inicio'),
  '7d=7.00,7d=7.00,7d=7.00,7d=7.00,2d=2.00 soma=30.00');
select pg_temp.igual('aprovacoes ficam no registo do admin',
  (select count(*) from public.admin_audit_log where action = 'destaque_aprovar')::int, 2);

-- ── 6. No máximo 3 por categoria ao mesmo tempo
select pg_temp.como(:dono2, $q$select public.destaque_pedir('loja2','categoria','restaurantes',7,(now() at time zone 'Europe/Lisbon')::date,'https://fotos/l2.jpg')::text$q$);
select pg_temp.como(:dono2, $q$select public.destaque_pedir('loja3','categoria','restaurantes',7,(now() at time zone 'Europe/Lisbon')::date,'https://fotos/l3.jpg')::text$q$);
select pg_temp.igual('loja4 ainda consegue pedir (so 1 aprovado)',
  left(pg_temp.como(:dono2, $q$select public.destaque_pedir('loja4','categoria','restaurantes',7,(now() at time zone 'Europe/Lisbon')::date,'https://fotos/l4.jpg')::text$q$), 3), 'ok:');
select pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@L2@,'aprovar')::text$q$);
select pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@L3@,'aprovar')::text$q$);
select pg_temp.erro('o 4.o na mesma categoria e recusado na aprovacao',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@L4@,'aprovar')::text$q$),
  'lugar_cheio');
select pg_temp.erro('e uma 5.a loja ja nem consegue pedir',
  pg_temp.como(:dono2, $q$select public.destaque_pedir('loja5','categoria','restaurantes',7,(now() at time zone 'Europe/Lisbon')::date,'https://fotos/l5.jpg')::text$q$),
  'lugar_cheio');
select pg_temp.igual('a pesquisa e outro lugar: ainda ha vaga',
  left(pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','pesquisa',null,7,(now() at time zone 'Europe/Lisbon')::date,'https://fotos/loja-teste-capa.jpg')::text$q$), 3), 'ok:');
select pg_temp.erro('recusar exige motivo',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@L4@,'recusar')::text$q$),
  'motivo_obrigatorio');
select pg_temp.igual('admin recusa loja4 com motivo',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@L4@,'recusar','Categoria cheia esta semana') ->> 'estado'$q$),
  'ok:recusado');
select pg_temp.igual('o parceiro cancela o pedido da pesquisa (pendente)',
  pg_temp.como(:dono1, $q$select public.destaque_cancelar(@P@)::text$q$), 'ok:true');

-- ── 7. O cliente vê (com 3 na categoria, A primeiro)
select pg_temp.igual('cliente ve os 3 da categoria Restaurantes',
  pg_temp.como(:cli1, $q$select string_agg(restaurant_id, ',' order by restaurant_id) from public.destaques_ativos('categoria','restaurantes')$q$),
  'ok:loja-teste,loja2,loja3');
select pg_temp.igual('faixa da pagina inicial: B com a foto real da loja',
  pg_temp.como(:cli1, $q$select nome || '|' || foto_url from public.destaques_ativos('inicio')$q$),
  'ok:Loja Teste|https://fotos/loja-teste-sala.jpg');
select pg_temp.igual('outra categoria: nada',
  pg_temp.como(:cli1, $q$select count(*)::text from public.destaques_ativos('categoria','farmacia')$q$), 'ok:0');

-- ── 8. Métricas: vistas, cliques e pedidos vindos do destaque A
select pg_temp.como(:cli1, $q$select public.destaque_registar(@A@,'vista')::text$q$);
select pg_temp.como(:cli1, $q$select public.destaque_registar(@A@,'vista')::text$q$);
select pg_temp.como(:cli2, $q$select public.destaque_registar(@A@,'vista')::text$q$);
select pg_temp.igual('clique do cliente 1 regista',
  pg_temp.como(:cli1, $q$select public.destaque_registar(@A@,'clique')::text$q$), 'ok:true');
select pg_temp.igual('destaque recusado nao regista',
  pg_temp.como(:cli1, $q$select public.destaque_registar(@L4@,'clique')::text$q$), 'ok:false');
-- pedidos (escritos aqui só na base de brincar; em produção são os pedidos reais, a função só os LÊ)
insert into public.orders (id, user_id, restaurant_id, status, created_at, delivered_at, is_partner_store, subtotal) values
  ('p-vindo',     '00000000-0000-0000-0000-0000000000c1', 'loja-teste', 'delivered', now() + interval '5 minutes', now() + interval '40 minutes', true, 20),
  ('p-cancelado', '00000000-0000-0000-0000-0000000000c1', 'loja-teste', 'cancelled', now() + interval '6 minutes', null, true, 15),
  ('p-sem-clique','00000000-0000-0000-0000-0000000000c2', 'loja-teste', 'delivered', now() + interval '7 minutes', now() + interval '45 minutes', true, 12),
  ('p-outra-loja','00000000-0000-0000-0000-0000000000c1', 'loja2',      'delivered', now() + interval '8 minutes', now() + interval '50 minutes', true, 9),
  ('p-tarde',     '00000000-0000-0000-0000-0000000000c1', 'loja-teste', 'delivered', now() + interval '30 hours', now() + interval '31 hours', true, 9);
select pg_temp.igual('o parceiro ve: 2 vistas, 1 clique, 1 pedido vindo do destaque',
  pg_temp.como(:dono1, $q$select (select e -> 'metricas' from jsonb_array_elements(public.destaque_meus('loja-teste')) e
     where e ->> 'lugar' = 'categoria')::text$q$),
  'ok:{"vistas": 2, "cliques": 1, "pedidos": 1}');
select pg_temp.erro('outro parceiro nao ve as metricas da loja',
  pg_temp.como(:dono2, $q$select public.destaque_meus('loja-teste')::text$q$), 'forbidden');
select pg_temp.igual('admin ve a lista com metricas e o que fica a cobrar',
  pg_temp.como(:admin, $q$select (select e ->> 'a_cobrar' || '|' || (e -> 'metricas' ->> 'pedidos') from jsonb_array_elements(public.admin_destaques_lista() -> 'destaques') e
     where e ->> 'lugar' = 'categoria' and e ->> 'restaurant_id' = 'loja-teste')$q$),
  'ok:10.00|1');

-- ── 9. A LINHA NO ACERTO (função nova _destaque_total_semana, a que compute_partner_weekly_settlement soma)
select pg_temp.igual('cobrar no acerto desligado: linha = 0',
  public._destaque_total_semana('loja-teste', b.week_start, b.week_end), 0::numeric)
  from public.driver_settlement_week_bounds(now()) b;
update public.platform_settings set value = 'true' where key = 'destaque_cobrar_no_acerto';
select pg_temp.igual('esta semana a loja paga A (5,00) + B (7,00): linha "Destaque Bora" = -12,00',
  public._destaque_total_semana('loja-teste', b.week_start, b.week_end), -12.00::numeric)
  from public.driver_settlement_week_bounds(now()) b;
select pg_temp.igual('na semana da 5.a tranche de B so os 2 dias: -2,00',
  public._destaque_total_semana('loja-teste', b.week_start, b.week_end), -2.00::numeric)
  from public.driver_settlement_week_bounds(now() + interval '28 days') b;
select pg_temp.igual('soma de todas as semanas = 40,00 (10 + 30)',
  (select sum(public._destaque_total_semana('loja-teste', b.week_start, b.week_end))
     from generate_series(0, 5) k, public.driver_settlement_week_bounds(now() + k * interval '7 days') b), -40.00::numeric);
select pg_temp.igual('loja recusada nao paga nada',
  public._destaque_total_semana('loja4', b.week_start, b.week_end), 0::numeric)
  from public.driver_settlement_week_bounds(now()) b;
-- O que o acerto desta semana passa a dizer à loja (mesma conta que a PROPOSTA soma ao saldo):
select 'ACERTO loja-teste esta semana: linha Destaque Bora = ' || public._destaque_total_semana('loja-teste', b.week_start, b.week_end)
       || ' € (somada ao saldo; o resto do acerto fica igual)' as acerto
  from public.driver_settlement_week_bounds(now()) b;

-- ── 9b. Datas na aprovação (achado do revisor, 06/12/2026): pedidos que ficaram pendentes para lá do início.
-- Escritos aqui como superutilizador com datas no passado (a app nunca pede no passado; isto é o pedido
-- que ficou à espera do admin). Categoria Supermercados, longe dos casos de cima.
insert into public.destaques_bora (id, restaurant_id, lugar, categoria, dias, inicio, fim, foto_url, preco_semana, valor_total)
select x.id::uuid, x.loja, 'categoria', 'supermercados', x.dias, h.d + x.desvio, h.d + x.desvio + x.dias - 1, x.foto, 5.00, x.valor
  from (select (now() at time zone 'Europe/Lisbon')::date d) h,
       (values ('00000000-0000-0000-0000-00000000e001', 'loja5', 14, -20, 'https://fotos/l5.jpg', 10.00),  -- já acabou
               ('00000000-0000-0000-0000-00000000e002', 'loja5', 14,  -3, 'https://fotos/l5.jpg', 10.00),  -- começou há 3 dias
               ('00000000-0000-0000-0000-00000000e003', 'loja2',  7,  -6, 'https://fotos/l2.jpg',  5.00),  -- começou há 6 dias
               ('00000000-0000-0000-0000-00000000e004', 'loja2',  7,   1, 'https://fotos/l2.jpg',  5.00))  -- começa amanhã
       x(id, loja, dias, desvio, foto, valor);
select pg_temp.erro('pedido que ja acabou (14 dias, comecou ha 20) nao se aprova',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir('00000000-0000-0000-0000-00000000e001','aprovar')::text$q$),
  'pedido_expirado');
select pg_temp.igual('o expirado fica pendente e sem tranches',
  (select d.estado || '|' || count(c.id) from public.destaques_bora d left join public.destaque_cobrancas c on c.destaque_id = d.id
    where d.id = '00000000-0000-0000-0000-00000000e001' group by d.estado), 'pendente|0');
select pg_temp.igual('pedido que comecou ha 3 dias e aprovado',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir('00000000-0000-0000-0000-00000000e002','aprovar') ->> 'estado'$q$),
  'ok:aprovado');
select pg_temp.igual('...e passa a comecar hoje, com os 14 dias inteiros',
  (select (inicio = (now() at time zone 'Europe/Lisbon')::date) || '|' || (fim - inicio + 1)
     from public.destaques_bora where id = '00000000-0000-0000-0000-00000000e002'), 'true|14');
select pg_temp.igual('...tranches desde hoje (nenhuma antes da aprovacao): 2 x 5,00',
  (select string_agg((c.semana_inicio - (now() at time zone 'Europe/Lisbon')::date) || ':' || c.valor, ',' order by c.semana_inicio)
     from public.destaque_cobrancas c where c.destaque_id = '00000000-0000-0000-0000-00000000e002'), '0:5.00,7:5.00');
select pg_temp.igual('...e a 1.a tranche cai na semana ainda por fechar (linha desta semana = -5,00)',
  public._destaque_total_semana('loja5', b.week_start, b.week_end), -5.00::numeric)
  from public.driver_settlement_week_bounds(now()) b;
select pg_temp.igual('...nada a cobrar na semana passada (ja fechada)',
  public._destaque_total_semana('loja5', b.week_start, b.week_end), 0::numeric)
  from public.driver_settlement_week_bounds(now() - interval '7 days') b;
select pg_temp.igual('...e esta no ar para o cliente',
  pg_temp.como(:cli1, $q$select string_agg(restaurant_id, ',') from public.destaques_ativos('categoria','supermercados')$q$),
  'ok:loja5');
select pg_temp.erro('mudar para hoje nao pode pisar outro pedido da mesma loja no mesmo lugar',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir('00000000-0000-0000-0000-00000000e003','aprovar')::text$q$),
  'ja_tem_destaque_nestas_datas');
select pg_temp.igual('...e esse fica como estava (pendente, datas originais)',
  (select estado || '|' || (inicio - (now() at time zone 'Europe/Lisbon')::date)
     from public.destaques_bora where id = '00000000-0000-0000-0000-00000000e003'), 'pendente|-6');

-- ── 10. Suspender: sai do ar já; as semanas que ainda não começaram deixam de se cobrar
select pg_temp.igual('admin suspende B',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir(@B@,'suspender','Foto escura') ->> 'estado'$q$),
  'ok:suspenso');
select pg_temp.igual('B fora do ar',
  pg_temp.como(:cli1, $q$select count(*)::text from public.destaques_ativos('inicio')$q$), 'ok:0');
select pg_temp.igual('B: fica so a tranche desta semana (7,00); 4 anuladas',
  (select sum(c.valor) filter (where c.estado = 'a_cobrar') || '|' || count(*) filter (where c.estado = 'anulada')
     from public.destaque_cobrancas c join public.destaques_bora d on d.id = c.destaque_id where d.lugar = 'inicio'),
  '7.00|4');

-- ── 11. Preços mudam no painel (com motivo e registo); destaques já pedidos ficam com o preço antigo
select pg_temp.erro('parceiro nao muda precos',
  pg_temp.como(:dono1, $q$select public.admin_destaque_precos_gravar(1,1,1,3,'x')::text$q$), 'forbidden');
select pg_temp.igual('admin muda precos com motivo',
  pg_temp.como(:admin, $q$select public.admin_destaque_precos_gravar(6,5,8,3,'teste de preço')::text$q$), 'ok:true');
select pg_temp.igual('preco novo para pedidos novos (categoria 6)',
  pg_temp.como(:dono1, $q$select (public.destaque_precos() ->> 'preco_semana_categoria')$q$), 'ok:6.00');
select pg_temp.igual('destaque A continua a 5,00/semana',
  (select preco_semana from public.destaques_bora where lugar = 'categoria' and restaurant_id = 'loja-teste'), 5.00::numeric);

-- ── 12. Notas do revisor (06/12/2026, 2.ª volta)
-- (a) O preço mudou entre o ecrã e o pedido: o servidor recusa em vez de fixar um valor que o parceiro não viu.
select pg_temp.erro('ecra mostrou 5,00 mas o preco ja e 6,00: recusa',
  pg_temp.como(:dono1, $q$select public.destaque_pedir('loja-teste','categoria','farmacia',7,
     (now() at time zone 'Europe/Lisbon')::date,'https://fotos/loja-teste-capa.jpg',null,5.00)::text$q$),
  'preco_mudou');
select pg_temp.igual('com o total certo (6,00) o pedido entra',
  pg_temp.como(:dono1, $q$select (public.destaque_pedir('loja-teste','categoria','farmacia',7,
     (now() at time zone 'Europe/Lisbon')::date,'https://fotos/loja-teste-capa.jpg',null,6.00) ->> 'valor_total')$q$),
  'ok:6.00');
-- (b) Dois pendentes repetidos da mesma loja (o que dois pedidos ao mesmo tempo deixavam criar antes do
-- trinco): a aprovação do 2.º recusa, nunca há cobrança em dobro.
insert into public.destaques_bora (id, restaurant_id, lugar, categoria, dias, inicio, fim, foto_url, preco_semana, valor_total)
select x.id::uuid, 'loja3', 'categoria', 'lojas', 7, h.d + 10, h.d + 16, 'https://fotos/l3.jpg', 5.00, 5.00
  from (select (now() at time zone 'Europe/Lisbon')::date d) h,
       (values ('00000000-0000-0000-0000-00000000f001'), ('00000000-0000-0000-0000-00000000f002')) x(id);
select pg_temp.igual('1.o repetido aprovado',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir('00000000-0000-0000-0000-00000000f001','aprovar') ->> 'estado'$q$),
  'ok:aprovado');
select pg_temp.erro('2.o repetido da mesma loja, lugar e datas: recusado na aprovacao',
  pg_temp.como(:admin, $q$select public.admin_destaque_decidir('00000000-0000-0000-0000-00000000f002','aprovar')::text$q$),
  'ja_tem_destaque_nestas_datas');
select pg_temp.igual('...e so ha 1 tranche dessa loja nessas datas',
  (select count(*) from public.destaque_cobrancas where restaurant_id = 'loja3' and semana_inicio = (now() at time zone 'Europe/Lisbon')::date + 10)::int, 1);
-- (c) Rasto: a tranche guarda o acerto em que entrou; com o acerto pago passa a "cobrado".
insert into public.partner_weekly_settlements (id, partner_id, week_start_at, week_end_at, status)
select '00000000-0000-0000-0000-00000000aa01', 'loja-teste', b.week_start, b.week_end, 'pending'
  from public.driver_settlement_week_bounds(now()) b;
select public._destaque_ligar_acerto('loja-teste', b.week_start, b.week_end, '00000000-0000-0000-0000-00000000aa01')
  from public.driver_settlement_week_bounds(now()) b;
select pg_temp.igual('tranche de A desta semana ligada ao acerto',
  (select count(*) from public.destaque_cobrancas c join public.destaques_bora d on d.id = c.destaque_id
    where d.restaurant_id = 'loja-teste' and d.lugar = 'categoria' and c.settlement_id = '00000000-0000-0000-0000-00000000aa01')::int, 1);
select pg_temp.igual('acerto ainda aberto: A continua 10,00 a cobrar, 0 cobrado',
  pg_temp.como(:admin, $q$select (select (e ->> 'a_cobrar') || '|' || (e ->> 'cobrado') from jsonb_array_elements(public.admin_destaques_lista() -> 'destaques') e
     where e ->> 'lugar' = 'categoria' and e ->> 'restaurant_id' = 'loja-teste' and e ->> 'categoria' = 'restaurantes')$q$),
  'ok:10.00|0');
update public.partner_weekly_settlements set status = 'paid' where id = '00000000-0000-0000-0000-00000000aa01';
select pg_temp.igual('acerto pago: falta cobrar desce para 5,00 e 5,00 cobrado',
  pg_temp.como(:admin, $q$select (select (e ->> 'a_cobrar') || '|' || (e ->> 'cobrado') from jsonb_array_elements(public.admin_destaques_lista() -> 'destaques') e
     where e ->> 'lugar' = 'categoria' and e ->> 'restaurant_id' = 'loja-teste' and e ->> 'categoria' = 'restaurantes')$q$),
  'ok:5.00|5.00');

select 'RESULT destaque_teste=ponta_a_ponta linha_acerto_semana=-12.00 metricas=2/1/1 maximo_3=ok' as resultado;
rollback;

-- ── Depois do ROLLBACK: nada ficou escrito
select case when (select count(*) from public.destaques_bora) = 0
             and (select count(*) from public.destaque_cobrancas) = 0
             and (select count(*) from public.destaque_eventos) = 0
             and (select count(*) from public.orders) = 0
             and (select count(*) from public.admin_audit_log) = 0
             and (select count(*) from public.partner_weekly_settlements) = 0
             and (select value from public.platform_settings where key = 'feature_destaque_bora') = 'false'::jsonb
        then 'ROLLBACK limpo: 0 destaques, 0 tranches, 0 eventos, interruptor desligado'
        else 'ROLLBACK SUJO' end as depois_do_rollback;
