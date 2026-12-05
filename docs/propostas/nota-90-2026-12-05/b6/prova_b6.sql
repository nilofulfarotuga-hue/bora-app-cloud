-- B6 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre DEPOIS de 00_base_local.sql e da PROPOSTA aplicada DUAS vezes
-- (ver correr_prova.sh). Cada linha "OK ..." é uma afirmação verificada; a
-- primeira que falhar pára tudo com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create schema prova;
grant usage on schema prova to anon, authenticated, service_role;

create function prova.entra(p_papel text, p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false);
  perform set_config('role', p_papel, false);
end $$;
create function prova.ok(p_cond boolean, p_msg text) returns text language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHOU: %', p_msg; end if;
  return 'OK  ' || p_msg;
end $$;
-- corre o SQL com o papel atual e devolve o SQLSTATE (ou SEM_ERRO)
create function prova.estado(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'SEM_ERRO';
exception when others then
  return sqlstate;
end $$;
grant execute on all functions in schema prova to anon, authenticated;

-- ── Dados ────────────────────────────────────────────────────────────────────
insert into auth.users (id, email, raw_app_meta_data) values
  ('a0000000-0000-0000-0000-00000000000a', 'ana@x.pt', '{}'),
  ('b0000000-0000-0000-0000-00000000000b', 'bruno@x.pt', '{}'),
  ('c0000000-0000-0000-0000-00000000000c', 'carla@x.pt', '{}'),
  ('d0000000-0000-0000-0000-00000000000d', 'duarte@x.pt', '{}'),
  ('e0000000-0000-0000-0000-00000000000e', 'eva@x.pt', '{}'),
  ('f0000000-0000-0000-0000-00000000000f', 'filipe@x.pt', '{}'),
  ('10000000-0000-0000-0000-000000000001', 'gil@x.pt', '{}'),
  ('20000000-0000-0000-0000-000000000002', 'visitante@x.pt', '{}'),
  ('30000000-0000-0000-0000-000000000003', 'dono@x.pt', '{}'),
  ('40000000-0000-0000-0000-000000000004', 'admin@x.pt', '{"role":"admin"}'),
  ('50000000-0000-0000-0000-000000000005', 'guest@bora.com', '{}');

insert into public.restaurants (id, name, user_) values
  ('loja-1', 'Tasca da Prova', '30000000-0000-0000-0000-000000000003'),
  ('loja-2', 'Outra Loja', null);
insert into public.products (id, name, restaurant_id) values
  ('bitoque', 'Bitoque', 'loja-1'), ('francesinha', 'Francesinha', 'loja-1'),
  ('sopa', 'Sopa', 'loja-1'), ('bacalhau', 'Bacalhau', 'loja-1'),
  ('pizza', 'Pizza', 'loja-2');

-- pedidos (orders.id é texto; ratings.order_id é uuid)
insert into public.orders (id, user_id, status, restaurant_id, items, customer_name, customer_phone, delivery_address, is_test_order) values
  ('00000000-0000-0000-0000-0000000000a1', 'a0000000-0000-0000-0000-00000000000a', 'delivered', 'loja-1',
     '[{"productId":"bitoque","quantity":1},{"productId":"sopa","quantity":1}]', 'ana margarida Silva', '+351912345678', 'Rua do Segredo 7, Guarda', false),
  ('00000000-0000-0000-0000-0000000000b1', 'b0000000-0000-0000-0000-00000000000b', 'delivered', 'loja-1',
     '[{"productId":"bitoque","quantity":1}]', 'Bruno Costa', '+351913333333', 'Rua B', false),
  ('00000000-0000-0000-0000-0000000000c1', 'c0000000-0000-0000-0000-00000000000c', 'delivered', 'loja-1',
     '[{"productId":"bitoque","quantity":1}]', 'Carla Dias', '+351914444444', 'Rua C', false),
  ('00000000-0000-0000-0000-0000000000d1', 'd0000000-0000-0000-0000-00000000000d', 'delivered', 'loja-1',
     '[{"productId":"bitoque","quantity":1},{"productId":"francesinha","quantity":2}]', '912345678', '+351915555555', 'Rua D', false),
  ('00000000-0000-0000-0000-0000000000e1', 'e0000000-0000-0000-0000-00000000000e', 'delivered', 'loja-1',
     '[{"productId":"bitoque","quantity":1},{"productId":"francesinha","quantity":1}]', 'Eva Lopes', '+351916666666', 'Rua E', false),
  ('00000000-0000-0000-0000-0000000000e2', 'e0000000-0000-0000-0000-00000000000e', 'delivered', 'loja-2',
     '[{"productId":"pizza","quantity":1}]', 'Eva Lopes', '+351916666666', 'Rua E', false),
  ('00000000-0000-0000-0000-0000000000f1', 'f0000000-0000-0000-0000-00000000000f', 'delivered', 'loja-1',
     '[{"productId":"bitoque","quantity":1}]', 'Filipe Teste', '+351917777777', 'Rua F', true),
  ('00000000-0000-0000-0000-000000000011', '10000000-0000-0000-0000-000000000001', 'cancelled', 'loja-1',
     '[{"productId":"bitoque","quantity":1}]', 'Gil Nunes', '+351918888888', 'Rua G', false),
  ('00000000-0000-0000-0000-000000000021', '20000000-0000-0000-0000-000000000002', 'delivered', 'loja-1',
     '[{"productId":"bitoque","quantity":1},{"productId":"sopa","quantity":1}]', 'Vera Visitante', '+351919999999', 'Rua V', false);

insert into public.ratings (id, order_id, subject_type, subject_id, stars, comment, tags, is_private, flagged_inappropriate, rater_user_id, photo_url, created_at) values
  -- R1 pública, com comentário e foto
  ('11111111-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000a1', 'partner', 'loja-1', 5, 'Bitoque no ponto.', '{Rápido}', false, false,
     'a0000000-0000-0000-0000-00000000000a',
     'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/a0000000-0000-0000-0000-00000000000a/avaliacao_a1_1.jpg',
     '2026-12-01 23:30:00+00'),
  -- R2 PRIVADA
  ('11111111-0000-0000-0000-000000000002', '00000000-0000-0000-0000-0000000000b1', 'partner', 'loja-1', 1, 'SEGREDO-PRIVADO', '{}', true, false,
     'b0000000-0000-0000-0000-00000000000b', null, '2026-12-02 12:00:00+00'),
  -- R3 ESCONDIDA pelo admin
  ('11111111-0000-0000-0000-000000000003', '00000000-0000-0000-0000-0000000000c1', 'partner', 'loja-1', 1, 'TEXTO-ESCONDIDO', '{}', false, true,
     'c0000000-0000-0000-0000-00000000000c', null, '2026-12-02 13:00:00+00'),
  -- R4 pública (vai ser DENUNCIADA), com foto
  ('11111111-0000-0000-0000-000000000004', '00000000-0000-0000-0000-0000000000d1', 'partner', 'loja-1', 3, 'TEXTO-A-DENUNCIAR', '{}', false, false,
     'd0000000-0000-0000-0000-00000000000d',
     'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/d0000000-0000-0000-0000-00000000000d/avaliacao_d1_1.jpg',
     '2026-12-03 12:00:00+00'),
  -- R5 à loja-1 mas com o pedido da loja-2 (nunca recebeu pedido desta loja por este pedido)
  ('11111111-0000-0000-0000-000000000005', '00000000-0000-0000-0000-0000000000e2', 'partner', 'loja-1', 1, 'PEDIDO-DE-OUTRA-LOJA', '{}', false, false,
     'e0000000-0000-0000-0000-00000000000e', null, '2026-12-03 13:00:00+00'),
  -- R6 pedido de teste
  ('11111111-0000-0000-0000-000000000006', '00000000-0000-0000-0000-0000000000f1', 'partner', 'loja-1', 1, 'PEDIDO-DE-TESTE', '{}', false, false,
     'f0000000-0000-0000-0000-00000000000f', null, '2026-12-03 14:00:00+00'),
  -- R7 pedido que não foi entregue
  ('11111111-0000-0000-0000-000000000007', '00000000-0000-0000-0000-000000000011', 'partner', 'loja-1', 1, 'PEDIDO-NAO-ENTREGUE', '{}', false, false,
     '10000000-0000-0000-0000-000000000001', null, '2026-12-03 15:00:00+00'),
  -- entrega: o que deram ao estafeta nos pedidos da loja-1 (5 e 4) e um privado (1) que não conta
  ('22222222-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000a1', 'driver', 'estafeta-1', 5, null, '{}', false, false,
     'a0000000-0000-0000-0000-00000000000a', null, '2026-12-01 23:31:00+00'),
  ('22222222-0000-0000-0000-000000000002', '00000000-0000-0000-0000-0000000000d1', 'driver', 'estafeta-1', 4, null, '{}', false, false,
     'd0000000-0000-0000-0000-00000000000d', null, '2026-12-03 12:01:00+00'),
  ('22222222-0000-0000-0000-000000000003', '00000000-0000-0000-0000-0000000000b1', 'driver', 'estafeta-1', 1, null, '{}', true, false,
     'b0000000-0000-0000-0000-00000000000b', null, '2026-12-02 12:01:00+00');

insert into storage.objects (bucket_id, name) values
  ('order-photos', 'a0000000-0000-0000-0000-00000000000a/avaliacao_a1_1.jpg'),
  ('order-photos', 'd0000000-0000-0000-0000-00000000000d/avaliacao_d1_1.jpg');

-- ── 0. O que a PROPOSTA criou ────────────────────────────────────────────────
select prova.ok((select value from public.platform_settings where key = 'feature_avaliacoes_cliente') = 'true'::jsonb,
  'interruptor feature_avaliacoes_cliente criado (true)');
select prova.ok((select value from public.platform_settings where key = 'avaliacoes_mais_gostado_min_votos') = '5'::jsonb,
  'avaliacoes_mais_gostado_min_votos criado (5)');
select prova.ok((select bool_and(c.relrowsecurity) from pg_class c
                  where c.oid in ('public.rating_reports'::regclass, 'public.product_votes'::regclass)),
  'rating_reports e product_votes nascem com RLS ligada');
select prova.ok(not has_function_privilege('anon', 'public.avaliacoes_loja_cliente(text,integer,integer)', 'execute')
            and not has_function_privilege('anon', 'public.denunciar_avaliacao(uuid,text,text)', 'execute')
            and not has_function_privilege('anon', 'public.votar_prato(text,text,integer)', 'execute')
            and not has_function_privilege('anon', 'public.pratos_mais_gostados(text)', 'execute')
            and not has_function_privilege('anon', 'public.admin_avaliacoes_moderacao(text,integer)', 'execute')
            and not has_function_privilege('anon', 'public.admin_moderar_avaliacao(uuid,boolean)', 'execute'),
  'as 6 funções novas estão fechadas a anon');
select prova.ok(not has_function_privilege('authenticated', 'public._avaliacoes_loja_visiveis(text)', 'execute')
            and not has_function_privilege('authenticated', 'public._definicao_ligada(text,boolean)', 'execute')
            and not has_function_privilege('authenticated', 'public._primeiro_nome_publico(text)', 'execute'),
  'as 3 funções internas não se chamam de fora');
select prova.ok(not has_table_privilege('authenticated', 'public.rating_reports', 'insert')
            and not has_table_privilege('authenticated', 'public.product_votes', 'insert')
            and not has_table_privilege('anon', 'public.rating_reports', 'select')
            and not has_table_privilege('anon', 'public.product_votes', 'select'),
  'ninguém escreve direto nas tabelas novas; anon nem lê');

-- ── 1. Sem sessão não entra ──────────────────────────────────────────────────
select prova.entra('anon', '');
select prova.ok(prova.estado($$select public.avaliacoes_loja_cliente('loja-1')$$) = '42501',
  'anon: avaliacoes_loja_cliente dá 42501 (sem permissão)');
select prova.ok(prova.estado($$select count(*) from public.ratings$$) = 'SEM_ERRO',
  'anon continua a conseguir ler ratings (a política nova não lhe parte a leitura)');

-- ── 2. O visitante com sessão vê só o que pode ───────────────────────────────
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
create temp table t_ver as select public.avaliacoes_loja_cliente('loja-1') as j;
grant select on t_ver to authenticated, anon;

select prova.ok((select (j->>'ligado')::boolean from t_ver), 'ligado = true');
select prova.ok((select (j->>'total')::int from t_ver) = 2,
  'total = 2: só R1 e R4 (fora a privada, a escondida, a de outra loja, a de teste e a de pedido não entregue)');
select prova.ok((select j::text from t_ver) not like '%SEGREDO-PRIVADO%', 'a avaliação PRIVADA não aparece');
select prova.ok((select j::text from t_ver) not like '%TEXTO-ESCONDIDO%', 'a avaliação ESCONDIDA não aparece');
select prova.ok((select j::text from t_ver) not like '%PEDIDO-DE-OUTRA-LOJA%', 'avaliação com pedido de outra loja não aparece');
select prova.ok((select j::text from t_ver) not like '%PEDIDO-DE-TESTE%', 'avaliação de pedido de teste não aparece');
select prova.ok((select j::text from t_ver) not like '%PEDIDO-NAO-ENTREGUE%', 'avaliação de pedido não entregue não aparece');
select prova.ok((select j::text from t_ver) like '%TEXTO-A-DENUNCIAR%', 'R4 aparece enquanto ninguém a denuncia');

-- privacidade do autor
select prova.ok((select j->'avaliacoes'->1->>'autor' from t_ver) = 'Ana',
  'autor = só o primeiro nome ("ana margarida Silva" -> "Ana")');
select prova.ok((select j->'avaliacoes'->0->>'autor' from t_ver) is null,
  'nome que é um número de telefone não sai (autor = null -> a app escreve "Cliente")');
select prova.ok((select j::text from t_ver) not like '%Silva%' and (select j::text from t_ver) not like '%argarida%',
  'nunca o apelido nem o segundo nome');
select prova.ok((select j::text from t_ver) not like '%912345678%' and (select j::text from t_ver) not like '%Rua do Segredo%',
  'nunca telefone nem morada');
select prova.ok((select j::text from t_ver) not like '%rater_user_id%' and (select j::text from t_ver) not like '%order_id%',
  'não sai o id de quem avaliou nem o do pedido como campo');

-- hora de Lisboa e nota da comida separada da entrega
select prova.ok((select j->'avaliacoes'->1->>'data' from t_ver) = '01/12/2026',
  'data em Europe/Lisbon (23:30 UTC de 01/12 = 01/12 em Lisboa no inverno)');
select prova.ok((select (j->>'media_comida')::numeric from t_ver) = 4.0, 'nota da COMIDA = 4,0 (5 e 3)');
select prova.ok((select (j->'entrega'->>'media')::numeric from t_ver) = 4.5
            and (select (j->'entrega'->>'total')::int from t_ver) = 2,
  'nota da ENTREGA à parte = 4,5 em 2 (a privada ao estafeta não conta)');
select prova.ok((select j->'distribuicao' from t_ver) = '{"5":1,"4":0,"3":1,"2":0,"1":0}'::jsonb, 'distribuição 5..1 certa');
select prova.ok((select (j->'avaliacoes'->0->>'minha')::boolean from t_ver) is false, 'minha = false nas dos outros');

-- leitura direta da tabela (RLS) e da foto
select prova.ok((select count(*) from public.ratings where subject_type = 'partner' and subject_id = 'loja-1') = 5,
  'tabela ratings (RLS): o visitante lê 5 da loja-1 (R1, R4, R5, R6, R7), nunca a privada nem a escondida');
select prova.ok((select count(*) from storage.objects) = 2, 'fotos: o visitante vê as 2 de avaliações públicas');

-- ── 3. Denunciar ─────────────────────────────────────────────────────────────
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000004', 'ofensiva') ->> 'error' = 'propria_avaliacao',
  'não se denuncia a própria avaliação');
select prova.entra('authenticated', '50000000-0000-0000-0000-000000000005');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000004', 'ofensiva') ->> 'error' = 'convidado',
  'conta de convidado não denuncia');
select prova.entra('authenticated', 'e0000000-0000-0000-0000-00000000000e');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000004', 'inventado') ->> 'error' = 'motivo_invalido',
  'motivo fora da lista é recusado');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000002', 'ofensiva') ->> 'error' = 'avaliacao_nao_encontrada',
  'uma avaliação privada nem se confirma que existe');
select prova.ok(prova.estado($$insert into public.rating_reports (rating_id, reporter_user_id, motivo) values ('11111111-0000-0000-0000-000000000004', 'e0000000-0000-0000-0000-00000000000e', 'spam')$$) = '42501',
  'INSERT direto em rating_reports dá 42501');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000004', 'ofensiva', '  linguagem imprópria  ')
                = '{"ok": true, "ja_denunciada": false}'::jsonb, 'a Eva denuncia a R4');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000004', 'spam')
                = '{"ok": true, "ja_denunciada": true}'::jsonb, 'segunda denúncia da mesma pessoa não duplica');
select prova.ok((select count(*) from public.rating_reports) = 1, 'a Eva lê a sua denúncia (1 linha)');
-- (achado-32) a denúncia de um cliente comum esconde e deixa UM aviso no painel
select prova.entra('postgres', '');
select prova.ok((select esconde and not do_dono from public.rating_reports
                  where rating_id = '11111111-0000-0000-0000-000000000004'),
  'a denúncia de um cliente comum esconde (esconde = true, do_dono = false)');
select prova.ok((select count(*) from public.admin_notifications where event_type = 'avaliacao_denunciada') = 1
            and (select severity = 'medium' and entity_type = 'rating'
                    and entity_id = '11111111-0000-0000-0000-000000000004'
                    and deep_link = '/admin/avaliacoes-lojas'
                    and summary = 'Avaliação da loja Tasca da Prova denunciada. Motivo: linguagem ofensiva. Ficou escondida dos clientes até você analisar.'
                   from public.admin_notifications where event_type = 'avaliacao_denunciada'),
  'AVISO no painel: um só (a 2.ª tentativa não repete), gravidade média, com a loja, o motivo, "ficou escondida" e o atalho da moderação');

-- a R4 some de TODOS os caminhos públicos
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
create temp table t_ver2 as select public.avaliacoes_loja_cliente('loja-1') as j;
grant select on t_ver2 to authenticated, anon;
select prova.ok((select j::text from t_ver2) not like '%TEXTO-A-DENUNCIAR%' and (select (j->>'total')::int from t_ver2) = 1,
  'DENUNCIADA: a R4 sai da página do cliente (total 2 -> 1)');
select prova.ok((select (j->>'media_comida')::numeric from t_ver2) = 5.0, 'e sai da média (4,0 -> 5,0)');
select prova.ok((select count(*) from public.ratings where id = '11111111-0000-0000-0000-000000000004') = 0,
  'DENUNCIADA: a R4 sai da leitura direta da tabela (RLS)');
select prova.ok((select count(*) from storage.objects) = 1, 'DENUNCIADA: a foto da R4 deixa de se poder abrir');
select prova.ok((public.get_restaurant_ratings_summary('loja-1') ->> 'total')::int = 4
            and public.get_restaurant_ratings_summary('loja-1')::text not like '%TEXTO-A-DENUNCIAR%',
  'DENUNCIADA: a R4 sai da lista antiga (get_restaurant_ratings_summary)');
select prova.ok((select count(*) from public.rating_reports) = 0, 'o visitante não lê as denúncias dos outros');
select prova.entra('anon', '');
select prova.ok((select count(*) from public.ratings where id = '11111111-0000-0000-0000-000000000004') = 0,
  'DENUNCIADA: anon também não a lê na tabela');
-- quem a escreveu e o dono da loja continuam a vê-la (regras que já existiam)
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok((select count(*) from public.ratings where id = '11111111-0000-0000-0000-000000000004') = 1,
  'o autor continua a ler a sua avaliação');

-- ── 4. Admin: ver, repor, esconder ───────────────────────────────────────────
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(prova.estado($$select public.admin_avaliacoes_moderacao()$$) = '42501', 'cliente não entra na moderação (42501)');
select prova.ok(prova.estado($$select public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000001', true)$$) = '42501',
  'cliente não esconde avaliações (42501)');

select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok(jsonb_array_length(public.admin_avaliacoes_moderacao('denunciadas')) = 1
            and public.admin_avaliacoes_moderacao('denunciadas')->0->>'comentario' = 'TEXTO-A-DENUNCIAR'
            and (public.admin_avaliacoes_moderacao('denunciadas')->0->>'denuncias_pendentes')::int = 1
            and public.admin_avaliacoes_moderacao('denunciadas')->0->'denuncias'->0->>'motivo' = 'ofensiva'
            and public.admin_avaliacoes_moderacao('denunciadas')->0->'denuncias'->0->>'detalhe' = 'linguagem imprópria'
            and public.admin_avaliacoes_moderacao('denunciadas')->0->>'loja' = 'Tasca da Prova',
  'admin vê a denúncia: loja, comentário, motivo e detalhe');
select prova.ok(jsonb_array_length(public.admin_avaliacoes_moderacao('todas')) = 7
            and jsonb_array_length(public.admin_avaliacoes_moderacao('escondidas')) = 1,
  'admin: "todas" = 7 avaliações de lojas, "escondidas" = 1');

select prova.ok(public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000004', false)
                = '{"ok": true, "escondida": false, "denuncias_fechadas": 1}'::jsonb, 'admin REPÕE a R4 (denúncia improcedente)');
select prova.ok((select estado from public.rating_reports) = 'improcedente'
            and (select resolvida_por from public.rating_reports) = '40000000-0000-0000-0000-000000000004', 'a denúncia fica fechada, com quem decidiu');
select prova.entra('postgres', '');
select prova.ok((select count(*) from public.admin_audit_log where action = 'avaliacao_moderada'
                    and admin_id = '40000000-0000-0000-0000-000000000004') = 1, 'fica no registo de ações do admin');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok((public.avaliacoes_loja_cliente('loja-1') ->> 'total')::int = 2, 'reposta: a R4 volta a aparecer ao cliente');

select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000004', true) ->> 'escondida')::boolean, 'admin ESCONDE a R4');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok((public.avaliacoes_loja_cliente('loja-1') ->> 'total')::int = 1
            and public.avaliacoes_loja_cliente('loja-1')::text not like '%TEXTO-A-DENUNCIAR%', 'escondida: a R4 some outra vez');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000004', 'spam') ->> 'error' = 'avaliacao_nao_encontrada',
  'uma avaliação escondida já não se denuncia');

-- ── 5. Polegar por prato e "Mais gostado" ────────────────────────────────────
select prova.ok(public.votar_prato('00000000-0000-0000-0000-0000000000a1', 'bitoque', 1) ->> 'error' = 'pedido_nao_entregue',
  'não se vota com o pedido de outra pessoa');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-000000000021', 'francesinha', 1) ->> 'error' = 'prato_fora_do_pedido',
  'não se vota num prato que não veio no pedido');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-000000000021', 'bitoque', 7) ->> 'error' = 'voto_invalido', 'voto fora de -1/0/1 é recusado');
select prova.ok(prova.estado($$insert into public.product_votes (user_id, product_id, restaurant_id, order_id, vote) values ('20000000-0000-0000-0000-000000000002', 'bitoque', 'loja-1', 'x', 1)$$) = '42501',
  'INSERT direto em product_votes dá 42501');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-000000000021', 'bitoque', 1) = '{"ok": true, "voto": 1}'::jsonb, 'visitante: gostei do bitoque');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-000000000021', 'sopa', -1) = '{"ok": true, "voto": -1}'::jsonb, 'visitante: não gostei da sopa');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-000000000021', 'bitoque', 1) = '{"ok": true, "voto": 1}'::jsonb
            and (select count(*) from public.product_votes where product_id = 'bitoque') = 1, 'votar duas vezes no mesmo prato não duplica');
select prova.entra('authenticated', '10000000-0000-0000-0000-000000000001');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-000000000011', 'bitoque', 1) ->> 'error' = 'pedido_nao_entregue',
  'pedido cancelado não dá direito a voto');
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok((public.votar_prato('00000000-0000-0000-0000-0000000000a1', 'bitoque', 1) ->> 'ok')::boolean, 'Ana: gostei do bitoque');
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok((public.votar_prato('00000000-0000-0000-0000-0000000000d1', 'bitoque', 1) ->> 'ok')::boolean
            and (public.votar_prato('00000000-0000-0000-0000-0000000000d1', 'francesinha', 1) ->> 'ok')::boolean, 'Duarte: gostei do bitoque e da francesinha');
select prova.entra('authenticated', 'e0000000-0000-0000-0000-00000000000e');
select prova.ok((public.votar_prato('00000000-0000-0000-0000-0000000000e1', 'bitoque', -1) ->> 'ok')::boolean
            and (public.votar_prato('00000000-0000-0000-0000-0000000000e1', 'francesinha', 1) ->> 'ok')::boolean, 'Eva: não gostei do bitoque, gostei da francesinha');
select prova.ok((select count(*) from public.product_votes) = 2, 'cada um só lê os seus votos (a Eva lê 2)');

-- com o mínimo de fábrica (5) ainda ninguém é "Mais gostado"
select prova.ok((select count(*) from public.pratos_mais_gostados('loja-1')) = 0, 'mínimo 5 votos: ainda sem "Mais gostado"');
select prova.entra('postgres', '');
update public.platform_settings set value = '2'::jsonb where key = 'avaliacoes_mais_gostado_min_votos';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
-- bitoque: 3 gostos, 1 não (75%, 4 votos) · francesinha: 2 gostos (100%, 2 votos) · sopa: 0/1 (1 voto)
select prova.ok((select string_agg(product_id || ':' || gostos || '/' || nao_gostos, ' ' order by gostos desc) from public.pratos_mais_gostados('loja-1'))
                = 'bitoque:3/1 francesinha:2/0', 'mínimo 2: "Mais gostado" = bitoque (3/1) e francesinha (2/0); a sopa (só polegares para baixo) nunca');
select prova.ok(public.avaliacoes_loja_cliente('loja-1')->'mais_gostados'->0->>'nome' = 'Bitoque'
            and jsonb_array_length(public.avaliacoes_loja_cliente('loja-1')->'mais_gostados') = 2, 'a página do cliente traz os "Mais gostados" pela mesma ordem');
select prova.ok((public.votar_prato('00000000-0000-0000-0000-000000000021', 'bitoque', 0) ->> 'ok')::boolean, 'visitante retira o voto do bitoque (0)');
select prova.ok(not exists (select 1 from public.pratos_mais_gostados('loja-1') where product_id = 'bitoque'),
  'retirar o voto (0) desconta-o: o bitoque fica com 2/1 (66%) e, abaixo dos 70%, perde a etiqueta');
-- nunca mais de 3
select prova.entra('postgres', '');
update public.platform_settings set value = '1'::jsonb where key = 'avaliacoes_mais_gostado_min_votos';
insert into public.product_votes (user_id, product_id, restaurant_id, order_id, vote) values
  ('a0000000-0000-0000-0000-00000000000a', 'sopa', 'loja-1', 'x', 1),
  ('b0000000-0000-0000-0000-00000000000b', 'sopa', 'loja-1', 'x', 1),
  ('c0000000-0000-0000-0000-00000000000c', 'sopa', 'loja-1', 'x', 1),
  ('a0000000-0000-0000-0000-00000000000a', 'bacalhau', 'loja-1', 'x', 1),
  ('b0000000-0000-0000-0000-00000000000b', 'bitoque', 'loja-1', 'x', 1);
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok((select count(*) from public.pratos_mais_gostados('loja-1')) = 3, '4 pratos elegíveis -> só 3 levam a etiqueta');

-- ── 6. Resumo por IA ─────────────────────────────────────────────────────────
select prova.entra('postgres', '');
insert into public.restaurant_review_summary (restaurant_id, summary, ratings_count) values ('loja-1', 'RESUMO-ANTIGO-COM-PRIVADAS', 3);
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(not (public.avaliacoes_loja_cliente('loja-1') ? 'resumo_ia'), 'resumo antigo (so_publicas=false) NÃO vai ao cliente');
select prova.ok((select count(*) from public.restaurant_review_summary) = 0, 'o cliente continua sem ler a tabela do resumo');
select prova.entra('postgres', '');
update public.restaurant_review_summary set summary = 'Elogiam o bitoque.', so_publicas = true where restaurant_id = 'loja-1';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-1') ->> 'resumo_ia' = 'Elogiam o bitoque.', 'resumo só com públicas: aparece');
select prova.entra('postgres', '');
update public.platform_settings set value = 'false'::jsonb where key = 'feature_resumo_avaliacoes_ia';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(not (public.avaliacoes_loja_cliente('loja-1') ? 'resumo_ia'), 'feature_resumo_avaliacoes_ia desligado: o resumo não aparece');

-- ── 7. Paginação e interruptor ───────────────────────────────────────────────
select prova.entra('postgres', '');
update public.ratings set flagged_inappropriate = false where id = '11111111-0000-0000-0000-000000000004';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(jsonb_array_length(public.avaliacoes_loja_cliente('loja-1', 1, 0)->'avaliacoes') = 1
            and (public.avaliacoes_loja_cliente('loja-1', 1, 0)->>'tem_mais')::boolean
            and not (public.avaliacoes_loja_cliente('loja-1', 1, 1)->>'tem_mais')::boolean, 'paginação: 1 por página, tem_mais certo');
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok((public.avaliacoes_loja_cliente('loja-1')->'avaliacoes'->1->>'minha')::boolean, 'minha = true na avaliação de quem está a ver');

select prova.entra('postgres', '');
update public.platform_settings set value = 'false'::jsonb where key = 'feature_avaliacoes_cliente';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-1') = '{"ligado": false}'::jsonb, 'interruptor desligado: a página devolve só {ligado:false}');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000001', 'spam') ->> 'error' = 'desligado'
            and public.votar_prato('00000000-0000-0000-0000-000000000021', 'bitoque', 1) ->> 'error' = 'desligado'
            and (select count(*) from public.pratos_mais_gostados('loja-1')) = 0, 'desligado: não se denuncia, não se vota, não há "Mais gostado"');

-- ── 8. (revisão) O resumo por IA não sobrevive a uma avaliação que saiu da vista
select prova.entra('postgres', '');
update public.platform_settings set value = 'true'::jsonb
 where key in ('feature_avaliacoes_cliente', 'feature_resumo_avaliacoes_ia');
update public.restaurant_review_summary set so_publicas = true where restaurant_id = 'loja-1';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-1') ->> 'resumo_ia' = 'Elogiam o bitoque.', 'ponto de partida: o resumo por IA está à vista');
select prova.ok((public.denunciar_avaliacao('11111111-0000-0000-0000-000000000001', 'falsa') ->> 'ok')::boolean, 'o visitante denuncia a R1');
select prova.ok(not (public.avaliacoes_loja_cliente('loja-1') ? 'resumo_ia'),
  'DENUNCIADA: o resumo por IA da loja (que a pode citar) deixa de ir ao cliente');
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000001', false) ->> 'ok')::boolean, 'admin repõe a R1');
select prova.entra('postgres', '');
select prova.ok((select so_publicas from public.restaurant_review_summary where restaurant_id = 'loja-1') is false,
  'o resumo fica de fora até a Edge o refazer (so_publicas = false)');
-- a Edge refez o resumo; o admin esconde pelo painel NOVO
update public.restaurant_review_summary set so_publicas = true where restaurant_id = 'loja-1';
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000001', true) ->> 'escondida')::boolean, 'admin esconde a R1 (painel novo)');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(not (public.avaliacoes_loja_cliente('loja-1') ? 'resumo_ia'), 'ESCONDIDA (painel novo): o resumo por IA deixa de ir ao cliente');
-- painel ANTIGO (admin_flag_rating faz este UPDATE) e o autor a passar a privada (submit_rating)
select prova.entra('postgres', '');
update public.ratings set flagged_inappropriate = false where id = '11111111-0000-0000-0000-000000000001';
update public.restaurant_review_summary set so_publicas = true where restaurant_id = 'loja-1';
update public.ratings set comment = 'Bitoque no ponto, outra vez.' where id = '11111111-0000-0000-0000-000000000001';
update public.ratings set is_private = true where subject_type = 'driver';
select prova.ok((select so_publicas from public.restaurant_review_summary where restaurant_id = 'loja-1') is true,
  'repor, mudar o comentário ou mexer na nota de um estafeta NÃO tira o resumo');
update public.ratings set flagged_inappropriate = true, flagged_at = now() where id = '11111111-0000-0000-0000-000000000001';
select prova.ok((select so_publicas from public.restaurant_review_summary where restaurant_id = 'loja-1') is false,
  'ESCONDIDA (painel antigo): o resumo por IA deixa de ir ao cliente');
update public.ratings set flagged_inappropriate = false where id = '11111111-0000-0000-0000-000000000001';
update public.restaurant_review_summary set so_publicas = true where restaurant_id = 'loja-1';
update public.ratings set is_private = true where id = '11111111-0000-0000-0000-000000000001';
select prova.ok((select so_publicas from public.restaurant_review_summary where restaurant_id = 'loja-1') is false,
  'PRIVADA depois de escrita: o resumo por IA deixa de ir ao cliente');
update public.restaurant_review_summary set so_publicas = true where restaurant_id = 'loja-1';
delete from public.ratings where id = '11111111-0000-0000-0000-000000000007';
select prova.ok((select so_publicas from public.restaurant_review_summary where restaurant_id = 'loja-1') is false,
  'APAGADA: o resumo por IA deixa de ir ao cliente');

-- ── 9. (revisão) Primeiro nome: o apelido não sai por um espaço esquisito ─────
select prova.ok(public._primeiro_nome_publico(E'João\tSilva') = 'João'
            and public._primeiro_nome_publico('João' || chr(160) || 'Silva') = 'João'
            and public._primeiro_nome_publico(E'ana\nPereira') = 'Ana'
            and public._primeiro_nome_publico('Rui' || chr(8239) || 'Matos') = 'Rui',
  'nome separado por tabulação, mudança de linha ou espaço que não parte: sai só o primeiro nome');
select prova.ok(public._primeiro_nome_publico('joao.silva') is null
            and public._primeiro_nome_publico('Ana*Silva') is null
            and public._primeiro_nome_publico('ana@x.pt') is null
            and public._primeiro_nome_publico('912345678') is null
            and public._primeiro_nome_publico('A') is null
            and public._primeiro_nome_publico(null) is null,
  'o que não é só letras (ponto, símbolo, email, número, uma letra, vazio) dá null -> "Cliente"');
select prova.ok(public._primeiro_nome_publico('  maria  silva') = 'Maria'
            and public._primeiro_nome_publico('Maria-João Costa') = 'Maria-joão'
            and public._primeiro_nome_publico('ÉLIA Santos') = 'Élia',
  'nomes normais continuam a sair (com acentos e hífen)');

-- ── 10. (achado-32) Trava de abuso da denúncia ───────────────────────────────
-- R8 e R10 são da loja-1 (dono na coluna user_); R9 é da loja-3 (dono só na
-- coluna user_id). restaurants tem as duas colunas de dono: leem-se as duas.
select prova.entra('postgres', '');
insert into auth.users (id, email, raw_app_meta_data) values
  ('60000000-0000-0000-0000-000000000006', 'dono2@x.pt', '{}');
insert into public.restaurants (id, name, user_, user_id) values
  ('loja-3', 'Loja do Segundo Dono', null, '60000000-0000-0000-0000-000000000006');
insert into public.orders (id, user_id, status, restaurant_id, items, customer_name, is_test_order) values
  ('00000000-0000-0000-0000-0000000000a8', 'a0000000-0000-0000-0000-00000000000a', 'delivered', 'loja-1', '[{"productId":"bitoque","quantity":1}]', 'Ana Silva', false),
  ('00000000-0000-0000-0000-0000000000b9', 'b0000000-0000-0000-0000-00000000000b', 'delivered', 'loja-3', '[]', 'Bruno Costa', false),
  ('00000000-0000-0000-0000-0000000000c0', 'c0000000-0000-0000-0000-00000000000c', 'delivered', 'loja-1', '[{"productId":"bitoque","quantity":1}]', 'Carla Dias', false);
insert into public.ratings (id, order_id, subject_type, subject_id, stars, comment, tags, is_private, flagged_inappropriate, rater_user_id, created_at) values
  ('11111111-0000-0000-0000-000000000008', '00000000-0000-0000-0000-0000000000a8', 'partner', 'loja-1', 1, 'CRITICA-QUE-O-DONO-NAO-GOSTA', '{}', false, false,
     'a0000000-0000-0000-0000-00000000000a', '2026-12-04 10:00:00+00'),
  ('11111111-0000-0000-0000-000000000009', '00000000-0000-0000-0000-0000000000b9', 'partner', 'loja-3', 2, 'CRITICA-A-LOJA-TRES', '{}', false, false,
     'b0000000-0000-0000-0000-00000000000b', '2026-12-04 11:00:00+00'),
  ('11111111-0000-0000-0000-000000000010', '00000000-0000-0000-0000-0000000000c0', 'partner', 'loja-1', 2, 'CRITICA-JA-REPOSTA', '{}', false, false,
     'c0000000-0000-0000-0000-00000000000c', '2026-12-04 12:00:00+00');
update public.restaurant_review_summary set so_publicas = true where restaurant_id = 'loja-1';

-- (a) a denúncia do DONO fica registada mas não esconde
select prova.entra('authenticated', '30000000-0000-0000-0000-000000000003');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000008', 'falsa', 'DETALHE-DO-DONO')
                = '{"ok": true, "ja_denunciada": false}'::jsonb,
  'o DONO da loja (coluna user_) denuncia uma crítica: recebe a mesma resposta de qualquer cliente');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-1')::text like '%CRITICA-QUE-O-DONO-NAO-GOSTA%'
            and (select count(*) from public.ratings where id = '11111111-0000-0000-0000-000000000008') = 1
            and not public.avaliacao_denunciada('11111111-0000-0000-0000-000000000008'),
  'DONO: a denúncia do dono NÃO esconde a avaliação (página do cliente, leitura da tabela e regra)');
select prova.entra('postgres', '');
select prova.ok((select estado = 'pendente' and not esconde and do_dono from public.rating_reports
                  where rating_id = '11111111-0000-0000-0000-000000000008'),
  'DONO: a denúncia fica registada (pendente, esconde = false, do_dono = true)');
select prova.ok((select so_publicas from public.restaurant_review_summary where restaurant_id = 'loja-1') is true,
  'DONO: o resumo por IA da loja não sai (a avaliação continua à vista)');
select prova.ok((select severity = 'low' and deep_link = '/admin/avaliacoes-lojas'
                    and summary = 'Avaliação da loja Tasca da Prova denunciada. Motivo: avaliação falsa ou enganosa. A denúncia é do dono da loja: a avaliação não foi escondida, continua visível.'
                    and (payload ->> 'escondida')::boolean is false
                    and (payload ->> 'do_dono_da_loja')::boolean
                   from public.admin_notifications where entity_id = '11111111-0000-0000-0000-000000000008'),
  'DONO: AVISO no painel com gravidade baixa, a dizer que é do dono e que não foi escondida');
select prova.entra('authenticated', '60000000-0000-0000-0000-000000000006');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000009', 'ofensiva')
                = '{"ok": true, "ja_denunciada": false}'::jsonb, 'o dono da loja-3 (só na coluna user_id) denuncia');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-3')::text like '%CRITICA-A-LOJA-TRES%'
            and not public.avaliacao_denunciada('11111111-0000-0000-0000-000000000009'),
  'DONO (coluna user_id): também não esconde');
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((select count(*)
                   from jsonb_array_elements(public.admin_avaliacoes_moderacao('denunciadas')) e
                  where e ->> 'id' in ('11111111-0000-0000-0000-000000000008', '11111111-0000-0000-0000-000000000009')
                    and (e ->> 'denuncias_pendentes')::int = 1
                    and (e -> 'denuncias' -> 0 ->> 'do_dono')::boolean
                    and not (e -> 'denuncias' -> 0 ->> 'esconde')::boolean) = 2,
  'admin: as denúncias dos donos continuam na lista "denunciadas", marcadas do_dono = true e esconde = false');

-- (b) a denúncia do dono não protege a avaliação: a de um cliente comum esconde
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000008', 'spam')
                = '{"ok": true, "ja_denunciada": false}'::jsonb, 'um cliente comum denuncia a mesma avaliação');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-1')::text not like '%CRITICA-QUE-O-DONO-NAO-GOSTA%'
            and (select count(*) from public.ratings where id = '11111111-0000-0000-0000-000000000008') = 0,
  'denúncia normal continua a esconder logo, mesmo depois de o dono ter denunciado (denunciada não aparece)');

-- (c) o admin esconde, depois repõe: denúncias novas já não a escondem
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok(public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000008', true)
                = '{"ok": true, "escondida": true, "denuncias_fechadas": 2}'::jsonb,
  'admin esconde: fecha as 2 denúncias (a do dono e a do cliente)');
select prova.ok(public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000008', false)
                = '{"ok": true, "escondida": false, "denuncias_fechadas": 0}'::jsonb, 'admin muda de ideias e repõe');
select prova.ok((select count(*) from public.rating_reports
                  where rating_id = '11111111-0000-0000-0000-000000000008' and estado = 'improcedente') = 2,
  'repor passa a improcedentes as denúncias que a decisão antiga tinha deixado procedentes');
select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000008', 'ofensiva')
                = '{"ok": true, "ja_denunciada": false}'::jsonb,
  'denúncia nova de uma avaliação que o admin já repôs: a resposta é a mesma');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-1')::text like '%CRITICA-QUE-O-DONO-NAO-GOSTA%'
            and (select count(*) from public.ratings where id = '11111111-0000-0000-0000-000000000008') = 1,
  'REPOSTA (depois de escondida): a denúncia nova NÃO a volta a esconder');

-- (d) o caso direto: denunciada -> o admin recusa a denúncia -> nova denúncia
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000010', 'spam', 'DETALHE-LIVRE-912345678')
                = '{"ok": true, "ja_denunciada": false}'::jsonb, 'o visitante denuncia a R10');
select prova.ok(public.avaliacoes_loja_cliente('loja-1')::text not like '%CRITICA-JA-REPOSTA%',
  'a R10 sai logo da vista (denúncia normal)');
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok(public.admin_moderar_avaliacao('11111111-0000-0000-0000-000000000010', false)
                = '{"ok": true, "escondida": false, "denuncias_fechadas": 1}'::jsonb, 'admin recusa a denúncia e repõe a R10');
select prova.entra('authenticated', 'e0000000-0000-0000-0000-00000000000e');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000010', 'ofensiva')
                = '{"ok": true, "ja_denunciada": false}'::jsonb, 'a Eva denuncia a R10 já reposta: mesma resposta');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(public.avaliacoes_loja_cliente('loja-1')::text like '%CRITICA-JA-REPOSTA%'
            and (select count(*) from public.ratings where id = '11111111-0000-0000-0000-000000000010') = 1,
  'REPOSTA: a R10 NÃO volta a esconder-se com a denúncia nova');
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((select count(*)
                   from jsonb_array_elements(public.admin_avaliacoes_moderacao('denunciadas')) e
                  where e ->> 'id' = '11111111-0000-0000-0000-000000000010'
                    and (e ->> 'denuncias_pendentes')::int = 1
                    and exists (select 1 from jsonb_array_elements(e -> 'denuncias') d
                                 where d ->> 'estado' = 'pendente'
                                   and not (d ->> 'esconde')::boolean
                                   and not (d ->> 'do_dono')::boolean)) = 1,
  'REPOSTA: a denúncia nova fica pendente na lista do admin (esconde = false, do_dono = false)');
select prova.entra('postgres', '');
select prova.ok((select severity = 'low'
                    and summary = 'Avaliação da loja Tasca da Prova denunciada. Motivo: linguagem ofensiva. Você já tinha reposto esta avaliação: não foi escondida de novo, continua visível.'
                    and (payload ->> 'ja_reposta')::boolean
                   from public.admin_notifications
                  where entity_id = '11111111-0000-0000-0000-000000000010' and severity = 'low'),
  'REPOSTA: AVISO no painel com gravidade baixa, a dizer que já tinha sido reposta');

-- (e) se o aviso ao painel falhar, a denúncia fica gravada na mesma
alter table public.admin_notifications
  add constraint prova_avaria check (event_type <> 'avaliacao_denunciada') not valid;
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.denunciar_avaliacao('11111111-0000-0000-0000-000000000009', 'spam')
                = '{"ok": true, "ja_denunciada": false}'::jsonb,
  'com o aviso ao painel avariado de propósito, a denúncia responde ok na mesma');
select prova.entra('postgres', '');
alter table public.admin_notifications drop constraint prova_avaria;
select prova.ok((select count(*) from public.rating_reports
                  where rating_id = '11111111-0000-0000-0000-000000000009'
                    and reporter_user_id = 'd0000000-0000-0000-0000-00000000000d' and esconde) = 1
            and public.avaliacao_denunciada('11111111-0000-0000-0000-000000000009')
            and (select count(*) from public.admin_notifications
                  where entity_id = '11111111-0000-0000-0000-000000000009') = 1,
  'AVISO AVARIADO: a denúncia ficou gravada e escondeu; só o aviso não entrou (a falha fica no registo do servidor)');

-- (f) um aviso por denúncia nova, e nenhum com dados pessoais
select prova.ok((select count(*) from public.rating_reports) = 9
            and (select count(*) from public.admin_notifications where event_type = 'avaliacao_denunciada') = 8,
  'cada denúncia nova cria um aviso: 9 denúncias, 8 avisos (só a do aviso avariado ficou sem)');
select prova.ok(not exists (
                  select 1 from public.admin_notifications n
                   where n.event_type = 'avaliacao_denunciada'
                     and (n.summary || ' ' || n.payload::text)
                         ~* '(DETALHE|912345678|x\.pt|[0-9a-f]0000000-0000-0000-0000-00000000000[0-9a-f]|CRITICA|TEXTO|\m(ana|bruno|carla|duarte|eva|vera|filipe|gil)\M)'),
  'nenhum aviso leva dados pessoais: nem quem denunciou, nem o texto livre, nem o cliente, nem o comentário');

-- ── 11. (achado-33) Polegar por prato: farmácias, pedidos de teste, indisponíveis
select prova.entra('postgres', '');
select prova.ok(not has_function_privilege('anon', 'public.polegar_pratos_aplicavel(text)', 'execute')
            and has_function_privilege('authenticated', 'public.polegar_pratos_aplicavel(text)', 'execute')
            and not has_function_privilege('authenticated', 'public._pedido_sem_polegar(text,uuid)', 'execute')
            and not has_function_privilege('authenticated', 'public._loja_e_farmacia(text)', 'execute'),
  'polegar_pratos_aplicavel fechada a anon; as duas funções internas não se chamam de fora');
update public.restaurants set category = 'restaurant' where id in ('loja-1', 'loja-2', 'loja-3');
insert into public.restaurants (id, name, category) values ('farm-1', 'Farmácia da Prova', 'pharmacy');
insert into public.products (id, name, restaurant_id) values ('benuron', 'Ben-u-ron 1 g', 'farm-1');
insert into public.orders (id, user_id, status, restaurant_id, items, customer_name, is_test_order) values
  ('00000000-0000-0000-0000-0000000000f8', 'a0000000-0000-0000-0000-00000000000a', 'delivered', 'farm-1',
     '[{"productId":"benuron","quantity":1}]', 'Ana Silva', false);

-- pedido de teste (o da conta Filipe, entregue, com bitoque)
select prova.entra('authenticated', 'f0000000-0000-0000-0000-00000000000f');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-0000000000f1', 'bitoque', 1)
                = '{"ok": false, "error": "nao_aplicavel"}'::jsonb
            and (select count(*) from public.product_votes) = 0,
  'PEDIDO DE TESTE: votar_prato recusa (nao_aplicavel) e não grava nada');
select prova.ok(public.polegar_pratos_aplicavel('00000000-0000-0000-0000-0000000000f1') is false,
  'PEDIDO DE TESTE: o bloco dos polegares não se aplica');

-- farmácia
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.votar_prato('00000000-0000-0000-0000-0000000000f8', 'benuron', 1)
                = '{"ok": false, "error": "nao_aplicavel"}'::jsonb
            and (select count(*) from public.product_votes where product_id = 'benuron') = 0,
  'FARMÁCIA: votar_prato recusa (nao_aplicavel) e não grava nada');
select prova.ok(public.polegar_pratos_aplicavel('00000000-0000-0000-0000-0000000000f8') is false,
  'FARMÁCIA: o bloco dos polegares não se aplica');
select prova.ok(public.polegar_pratos_aplicavel('00000000-0000-0000-0000-0000000000a1') is true
            and (public.votar_prato('00000000-0000-0000-0000-0000000000a1', 'bitoque', 1) ->> 'ok')::boolean,
  'pedido normal de restaurante: o bloco aplica-se e o voto entra');
select prova.ok(public.polegar_pratos_aplicavel('00000000-0000-0000-0000-0000000000b1') is false
            and public.polegar_pratos_aplicavel('nao-existe') is false,
  'pedido de outra pessoa ou que não existe: não se aplica (e não se confirma que existe)');
select prova.entra('anon', '');
select prova.ok(prova.estado($$select public.polegar_pratos_aplicavel('00000000-0000-0000-0000-0000000000a1')$$) = '42501',
  'anon: polegar_pratos_aplicavel dá 42501');

-- "Mais gostado" numa farmácia: vazio, mesmo que a tabela tenha votos antigos
select prova.entra('postgres', '');
insert into public.product_votes (user_id, product_id, restaurant_id, order_id, vote) values
  ('a0000000-0000-0000-0000-00000000000a', 'benuron', 'farm-1', 'x', 1),
  ('b0000000-0000-0000-0000-00000000000b', 'benuron', 'farm-1', 'x', 1),
  ('c0000000-0000-0000-0000-00000000000c', 'benuron', 'farm-1', 'x', 1);
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok((select count(*) from public.pratos_mais_gostados('farm-1')) = 0
            and public.avaliacoes_loja_cliente('farm-1') -> 'mais_gostados' = '[]'::jsonb,
  'FARMÁCIA: pratos_mais_gostados devolve vazio (e a página da loja também)');
select prova.entra('postgres', '');
update public.restaurants set category = 'store' where id = 'farm-1';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok((select string_agg(product_id, ',') from public.pratos_mais_gostados('farm-1')) = 'benuron',
  'contraprova: a mesma loja, se não fosse farmácia, mostrava o produto (é a categoria que o tira)');
select prova.entra('postgres', '');
update public.restaurants set category = 'pharmacy' where id = 'farm-1';

-- prato indisponível não leva "Mais gostado"
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok((select string_agg(product_id, ',' order by product_id) from public.pratos_mais_gostados('loja-1'))
                = 'bitoque,francesinha,sopa',
  'ponto de partida: os 3 "Mais gostado" da loja-1 são bitoque, sopa e francesinha');
select prova.entra('postgres', '');
update public.products set is_available = false where id = 'bitoque';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok((select string_agg(product_id, ',' order by product_id) from public.pratos_mais_gostados('loja-1'))
                = 'bacalhau,francesinha,sopa',
  'INDISPONÍVEL: o bitoque sai dos "Mais gostado" e o lugar passa ao prato seguinte');
select prova.ok(public.avaliacoes_loja_cliente('loja-1') -> 'mais_gostados' @> '[{"product_id":"bacalhau"}]'::jsonb
            and not (public.avaliacoes_loja_cliente('loja-1') -> 'mais_gostados' @> '[{"product_id":"bitoque"}]'::jsonb),
  'INDISPONÍVEL: a página do cliente também não o mostra');
select prova.entra('postgres', '');
update public.products set is_available = null where id = 'bitoque';
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(exists (select 1 from public.pratos_mais_gostados('loja-1') where product_id = 'bitoque'),
  'prato sem a marca de disponível (null) conta como disponível, como na app');

-- com o interruptor desligado o bloco não se aplica
select prova.entra('postgres', '');
update public.products set is_available = true where id = 'bitoque';
update public.platform_settings set value = 'false'::jsonb where key = 'feature_avaliacoes_cliente';
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.polegar_pratos_aplicavel('00000000-0000-0000-0000-0000000000a1') is false,
  'interruptor desligado: o bloco dos polegares não se aplica');
select prova.entra('postgres', '');
update public.platform_settings set value = 'true'::jsonb where key = 'feature_avaliacoes_cliente';

-- ── 12. (achado-34) O resumo por IA lê as avaliações pela MESMA regra da página
-- A Edge resumo-avaliacoes entra com a chave de serviço e faz esta leitura:
--   rpc _avaliacoes_loja_visiveis(loja) · comment não nulo · stars, comment,
--   created_at · mais recentes primeiro · limite 60
select prova.entra('postgres', '');
select prova.ok(has_function_privilege('service_role', 'public._avaliacoes_loja_visiveis(text)', 'execute')
            and not has_function_privilege('authenticated', 'public._avaliacoes_loja_visiveis(text)', 'execute')
            and not has_function_privilege('anon', 'public._avaliacoes_loja_visiveis(text)', 'execute'),
  'a regra (_avaliacoes_loja_visiveis) lê-se com a chave de serviço e continua fechada a anon e a quem tem sessão');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
create temp table t_pagina as
  select (public.avaliacoes_loja_cliente('loja-1', 50, 0) ->> 'total')::int as total,
         (select string_agg(a ->> 'comentario', ' | ' order by a ->> 'comentario')
            from jsonb_array_elements(public.avaliacoes_loja_cliente('loja-1', 50, 0) -> 'avaliacoes') a) as comentarios;
grant select on t_pagina to service_role;
select prova.entra('service_role', '');
create temp table t_edge as
  select v.stars, v.comment, v.created_at
    from public._avaliacoes_loja_visiveis('loja-1') v
   where v.comment is not null
   order by v.created_at desc
   limit 60;
select prova.ok((select count(*) from t_edge) = 3
            and (select string_agg(comment, ' | ' order by created_at desc) from t_edge)
                = 'CRITICA-JA-REPOSTA | CRITICA-QUE-O-DONO-NAO-GOSTA | TEXTO-A-DENUNCIAR',
  'RESUMO: a leitura da Edge traz as 3 avaliações à vista da loja-1, mais recentes primeiro');
select prova.ok((select count(*) from t_edge) = (select total from t_pagina)
            and (select string_agg(comment, ' | ' order by comment) from t_edge) = (select comentarios from t_pagina),
  'RESUMO: são exatamente as mesmas avaliações que a página do cliente mostra');
select prova.ok(not exists (select 1 from t_edge
                             where comment in ('PEDIDO-DE-TESTE', 'PEDIDO-DE-OUTRA-LOJA', 'SEGREDO-PRIVADO', 'TEXTO-ESCONDIDO')),
  'RESUMO: fora o pedido de teste, o pedido de outra loja, a privada e a escondida');
select prova.ok((select string_agg(r.comment, ' | ' order by r.comment)
                   from public.ratings r
                  where r.subject_type = 'partner' and r.subject_id = 'loja-1' and r.comment is not null
                    and r.is_private is not true and r.flagged_inappropriate is not true
                    and r.comment not in (select comment from t_edge))
                = 'PEDIDO-DE-OUTRA-LOJA | PEDIDO-DE-TESTE',
  'contraprova: a leitura antiga da Edge (direta à tabela) deixava entrar o pedido de teste e o de outra loja');
select prova.ok((select count(*) from public._avaliacoes_loja_visiveis('loja-3')) = 0,
  'RESUMO: a avaliação com denúncia que esconde (R9, loja-3) não entra');
select prova.entra('authenticated', '20000000-0000-0000-0000-000000000002');
select prova.ok(prova.estado($$select count(*) from public._avaliacoes_loja_visiveis('loja-1')$$) = '42501',
  'quem tem sessão normal não chama a regra diretamente (42501)');

select prova.entra('postgres', '');
select 'FIM: todas as afirmações passaram';
