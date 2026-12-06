-- B13 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre DEPOIS de 00_base_local.sql e da PROPOSTA aplicada DUAS vezes (ver
-- correr_prova.sh). Cada linha "OK ..." é uma afirmação verificada; a primeira que
-- falhar pára tudo com erro. Grupo de 3 pessoas (Ana abre, Bruno e Carla entram) até
-- "fechado" e "pago", com as recusas pelo caminho.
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

-- ── Dados ────────────────────────────────────────────────────────────────────────────
insert into auth.users (id, email, raw_app_meta_data, is_anonymous) values
  ('a0000000-0000-0000-0000-00000000000a', 'ana@x.pt', '{}', false),
  ('b0000000-0000-0000-0000-00000000000b', 'bruno@x.pt', '{}', false),
  ('c0000000-0000-0000-0000-00000000000c', 'carla@x.pt', '{}', false),
  ('d0000000-0000-0000-0000-00000000000d', 'duarte@x.pt', '{}', false),
  ('e0000000-0000-0000-0000-00000000000e', null, '{}', true),
  ('40000000-0000-0000-0000-000000000004', 'admin@x.pt', '{"role":"admin"}', false),
  ('50000000-0000-0000-0000-000000000005', 'guest@bora.com', '{}', false);

insert into public.restaurants (id, name, is_partner, approval_status, coming_soon) values
  ('loja-p', 'Tasca da Prova', true, 'approved', false),
  ('loja-np', 'Mercado da Prova', false, 'approved', false),
  ('loja-x', 'Por Aprovar', true, 'pending', false),
  ('loja-s', 'Em Breve', true, 'approved', true);

insert into public.products (id, restaurant_id, name, is_available, price, deposit_units) values
  ('bitoque', 'loja-p', 'Bitoque', true, 9.50, 0),
  ('menu', 'loja-p', 'Menu do Dia', true, 8.00, 0),
  ('tarte', 'loja-p', 'Tarte', false, 3.00, 0),
  ('pizza', 'loja-np', 'Pizza', true, 10.00, 0);
insert into public.products (id, restaurant_id, name, is_available, price, discount_price, discount_enabled, discount_starts_at) values
  ('sopa', 'loja-p', 'Sopa', true, 2.00, 1.50, true, now() - interval '1 day');

insert into public.product_option_groups (id, product_id, name, is_required, min_choices, max_choices) values
  ('g-bebida', 'menu', 'Bebida', true, 1, 1),
  ('g-extras', 'menu', 'Extras', false, 0, 2);
insert into public.product_option_items (id, group_id, name, price_add, is_available, deposit_units) values
  ('i-agua', 'g-bebida', 'Água', 0, true, 1),
  ('i-sumo', 'g-bebida', 'Sumo', 1.00, true, 1),
  ('i-vinho', 'g-bebida', 'Vinho', 2.00, false, 0),
  ('i-ovo', 'g-extras', 'Ovo', 0.50, true, 0),
  ('i-queijo', 'g-extras', 'Queijo', 0.70, true, 0),
  ('i-bacon', 'g-extras', 'Bacon', 1.00, true, 0);

\echo
\echo == 1. A PROPOSTA criou o que diz
select prova.ok((select count(*) = 3 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relname like 'pedido_grupo%' and c.relkind = 'r' and c.relrowsecurity),
                'as 3 tabelas existem e têm RLS ligada');
select prova.ok((select value = 'false'::jsonb from public.platform_settings where key = 'feature_pedido_grupo'),
                'o interruptor feature_pedido_grupo nasce DESLIGADO no servidor');
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.pedido_grupo_criar('loja-p', 'Ana', null, null)->>'reason' = 'DESLIGADO',
                'com o interruptor como nasce (desligado) ninguém abre grupo');
reset role;
-- a prova liga o interruptor DE PROPÓSITO antes do percurso das 3 pessoas
update public.platform_settings set value = 'true'::jsonb where key = 'feature_pedido_grupo';
select prova.ok(public._pedido_grupo_ligado(), 'a prova liga o interruptor de propósito para o percurso');
select prova.ok((select count(*) = 2000 and count(distinct c) = 2000
                        and bool_and(c ~ '^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10}$')
                   from (select public._pedido_grupo_codigo() as c from generate_series(1, 2000)) x),
                '2000 códigos: 10 símbolos do alfabeto sem 0/O/1/I/L, nenhum repetido');

\echo
\echo == 2. Quem não tem sessão não abre grupo; quem tem, abre
select prova.entra('anon', null);
select prova.ok(prova.estado($$select public.pedido_grupo_criar('loja-p', 'Zé', null, null)$$) = '42501',
                'visitante sem sessão não chama pedido_grupo_criar (42501)');
select prova.ok(prova.estado($$select public.pedido_grupo_entrar('X', 'Zé')$$) = '42501'
            and prova.estado($$select public.pedido_grupo_ler('X')$$) = '42501'
            and prova.estado($$select public.pedido_grupo_por_item('X', 'bitoque', 1)$$) = '42501'
            and prova.estado($$select public.pedido_grupo_fechar('X')$$) = '42501'
            and prova.estado($$select public.pedido_grupo_ligar_pedido('X')$$) = '42501'
            and prova.estado($$select public.admin_pedido_grupo_listar(10)$$) = '42501',
                'visitante sem sessão não chama entrar, ler, pôr item, fechar, ligar pedido nem a lista do admin (42501)');
reset role;

select prova.entra('authenticated', '50000000-0000-0000-0000-000000000005');
select prova.ok(public.pedido_grupo_criar('loja-p', 'Convidado', null, null)->>'reason' = 'CONTA_NECESSARIA',
                'a conta partilhada guest@bora.com não abre grupo');
select prova.ok(public.pedido_grupo_entrar('QUALQUER', 'Convidado')->>'reason' = 'CONTA_NECESSARIA',
                'a conta partilhada guest@bora.com não entra em grupo');
reset role;
select prova.entra('authenticated', 'e0000000-0000-0000-0000-00000000000e');
select prova.ok(public.pedido_grupo_criar('loja-p', 'Anónimo', null, null)->>'reason' = 'CONTA_NECESSARIA',
                'sessão anónima não abre grupo (quem abre é quem paga)');
reset role;

select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.pedido_grupo_criar('loja-x', 'Ana', null, null)->>'reason' = 'LOJA_INDISPONIVEL',
                'loja por aprovar: recusa');
select prova.ok(public.pedido_grupo_criar('loja-s', 'Ana', null, null)->>'reason' = 'LOJA_INDISPONIVEL',
                'loja "Em breve": recusa');
select prova.ok(public.pedido_grupo_criar('loja-p', '   ', null, null)->>'reason' = 'NOME_EM_FALTA',
                'nome em branco: recusa');
select prova.ok(public.pedido_grupo_criar('loja-p', 'Ana', 2, null)->>'reason' = 'PRAZO_INVALIDO',
                'prazo de 2 minutos: recusa (mínimo 5)');
select prova.ok(public.pedido_grupo_criar('loja-p', 'Ana', null, 50)->>'reason' = 'LIMITE_INVALIDO',
                'limite de 0,50 €: recusa (mínimo 1 €)');

select public.pedido_grupo_criar('loja-p', 'Ana Silva', 30, 1200) as criado \gset
select (:'criado'::jsonb)->>'codigo' as cod \gset
select prova.ok((:'criado'::jsonb)->>'ok' = 'true' and (:'criado'::jsonb)->>'estado' = 'aberto'
            and (:'criado'::jsonb)->>'sou_anfitriao' = 'true' and (:'criado'::jsonb)->>'ja_existia' = 'false'
            and (:'criado'::jsonb)->>'loja_nome' = 'Tasca da Prova'
            and ((:'criado'::jsonb)->>'limite_por_pessoa_cents')::int = 1200
            and ((:'criado'::jsonb)->>'prazo')::timestamptz between now() + interval '29 minutes' and now() + interval '31 minutes'
            and jsonb_array_length((:'criado'::jsonb)->'pessoas') = 1,
                'a Ana abre o grupo na Tasca da Prova: aberto, prazo 30 min, limite 12 €, só ela lá dentro');
select prova.ok(:'cod' ~ '^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10}$', 'o código do link tem 10 símbolos do alfabeto');

select public.pedido_grupo_criar('loja-p', 'Ana Silva', null, null) as outra_vez \gset
select prova.ok((:'outra_vez'::jsonb)->>'codigo' = :'cod' and (:'outra_vez'::jsonb)->>'ja_existia' = 'true',
                'MESMA PESSOA EM DOIS TELEMÓVEIS (anfitriã): abrir outra vez devolve o mesmo grupo');
select prova.ok(public.pedido_grupo_criar('loja-np', 'Ana Silva', null, null)->>'reason' = 'JA_TENS_GRUPO',
                'a Ana não abre um segundo grupo noutra loja com um ainda aberto');
reset role;
select prova.ok((select count(*) = 1 from public.pedido_grupo), 'há um só grupo na tabela');

\echo
\echo == 3. O link: espreitar sem sessão, entrar com sessão
select prova.entra('anon', null);
select public.pedido_grupo_espreitar('  ' || lower(:'cod') || ' ') as esp \gset
select prova.ok((:'esp'::jsonb)->>'ok' = 'true' and (:'esp'::jsonb)->>'loja_nome' = 'Tasca da Prova'
            and (:'esp'::jsonb)->>'anfitriao_nome' = 'Ana' and (:'esp'::jsonb)->>'estado' = 'aberto',
                'visitante sem sessão espreita o link (minúsculas e espaços aceites): loja, primeiro nome de quem convidou, estado');
select prova.ok(not (:'esp'::jsonb ? 'pessoas') and not (:'esp'::jsonb ? 'restaurant_id')
            and (:'esp')::text not like '%a0000000%' and (:'esp')::text not like '%Silva%',
                'o espreitar não mostra pessoas, pratos, apelido nem ids');
select prova.ok(public.pedido_grupo_espreitar('AAAAAAAAAA')->>'reason' = 'NAO_ENCONTRADO',
                'código que não existe: não encontrado');
reset role;

select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_ler(:'cod')->>'reason' = 'NAO_ES_DO_GRUPO',
                'quem não entrou não lê a lista do grupo');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'bitoque', 1)->>'reason' = 'NAO_ES_DO_GRUPO',
                'quem não entrou não junta pratos');
reset role;

select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_entrar(:'cod', '')->>'reason' = 'NOME_EM_FALTA', 'entrar sem nome: recusa');
select public.pedido_grupo_entrar(:'cod', E'  Bruno \n  Costa  ') as b_entra \gset
select prova.ok((:'b_entra'::jsonb)->>'ok' = 'true' and (:'b_entra'::jsonb)->>'sou_anfitriao' = 'false'
            and (:'b_entra'::jsonb)->'pessoas'->1->>'nome' = 'Bruno Costa'
            and (:'b_entra'::jsonb)->'pessoas'->1->>'eu' = 'true',
                'o Bruno entra pelo link; o nome fica limpo ("Bruno Costa", sem quebras de linha)');
reset role;
select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select prova.ok(jsonb_array_length(public.pedido_grupo_entrar(:'cod', 'Carla')->'pessoas') = 3,
                'a Carla entra: 3 pessoas no grupo');
reset role;

\echo
\echo == 4. Cada pessoa junta o que quer; o servidor confere loja, opções e limite
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok((public.pedido_grupo_por_item(:'cod', 'bitoque', 1)->>'meu_total_cents')::int = 950,
                'Ana: 1 Bitoque = 9,50 €');
reset role;

select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok((public.pedido_grupo_por_item(:'cod', 'menu', 1,
                   '[{"group":"Bebida","items":["Sumo"]},{"group":"Extras","items":["Ovo"]}]'::jsonb)->>'meu_total_cents')::int = 950,
                'Bruno: Menu do Dia com Sumo (+1,00) e Ovo (+0,50) = 9,50 € (8,00 + opções pagas)');
select prova.ok((public.pedido_grupo_por_item(:'cod', 'sopa', 1)->>'meu_total_cents')::int = 1100,
                'Bruno: + Sopa em promoção (1,50 em vez de 2,00) = 11,00 €');
select public.pedido_grupo_por_item(:'cod', 'bitoque', 1) as b_limite \gset
select prova.ok((:'b_limite'::jsonb)->>'reason' = 'LIMITE_EXCEDIDO'
            and ((:'b_limite'::jsonb)->>'limite_cents')::int = 1200
            and ((:'b_limite'::jsonb)->>'gasto_cents')::int = 1100
            and ((:'b_limite'::jsonb)->>'falta_cents')::int = 100,
                'LIMITE EXCEDIDO: o Bruno (11,00 €) não junta um Bitoque de 9,50 € com limite de 12 €; a resposta diz que lhe sobra 1,00 €');
reset role;

select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'menu', 1)->>'reason' = 'OPCOES_EM_FALTA',
                'OPÇÕES OBRIGATÓRIAS: Menu do Dia sem bebida escolhida é recusado');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'menu', 1,
                  '[{"group":"Bebida","items":["Água","Sumo"]}]'::jsonb)->>'reason' = 'OPCOES_A_MAIS',
                'duas bebidas num grupo de escolha única: recusa');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'menu', 1,
                  '[{"group":"Bebida","items":["Vinho"]}]'::jsonb)->>'reason' = 'OPCAO_INVALIDA',
                'opção esgotada (Vinho): recusa');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'menu', 1,
                  '[{"group":"Bebida","items":["Água"]},{"group":"Para","items":["Outra pessoa"]}]'::jsonb)->>'reason' = 'OPCAO_INVALIDA',
                'ninguém escreve o grupo "Para" (o nome de outra pessoa) a partir do telemóvel: recusa');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'pizza', 1)->>'reason' = 'PRODUTO_DE_OUTRA_LOJA',
                'produto de outra loja: recusa');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'tarte', 1)->>'reason' = 'PRODUTO_INDISPONIVEL',
                'produto indisponível: recusa');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'bitoque', 0)->>'reason' = 'QUANTIDADE_INVALIDA'
            and public.pedido_grupo_por_item(:'cod', 'bitoque', 21)->>'reason' = 'QUANTIDADE_INVALIDA',
                'quantidade 0 ou 21: recusa');
select prova.ok((public.pedido_grupo_por_item(:'cod', 'menu', 1,
                   '[{"group":"Bebida","items":["Água"]}]'::jsonb, E'sem sal\nnenhum')->>'meu_total_cents')::int = 800,
                'Carla: Menu do Dia com Água e a nota "sem sal nenhum" = 8,00 €');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'menu', 1,
                  '[{"group":"Bebida","items":["Água"]}]'::jsonb, 'sem sal nenhum')->>'reason' = 'LIMITE_EXCEDIDO',
                'o limite também conta quando o prato repetido só aumenta a quantidade (8 + 8 > 12)');
select prova.ok((public.pedido_grupo_por_item(:'cod', 'sopa', 2)->>'meu_total_cents')::int = 1100,
                'Carla: + 2 Sopas = 11,00 €');
reset role;

\echo
\echo == 5. Cada um vê os nomes e os pratos de todos, mas só mexe nos seus
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select public.pedido_grupo_ler(:'cod') as b_ve \gset
select prova.ok((:'b_ve'::jsonb)->'pessoas'->0->>'nome' = 'Ana Silva'
            and (:'b_ve'::jsonb)->'pessoas'->0->>'anfitriao' = 'true'
            and (:'b_ve'::jsonb)->'pessoas'->0->'itens'->0->>'produto' = 'Bitoque'
            and (:'b_ve'::jsonb)->'pessoas'->2->>'nome' = 'Carla'
            and (:'b_ve'::jsonb)->'pessoas'->2->'itens'->0->>'nota' = 'sem sal nenhum',
                'o Bruno vê os nomes e os pratos da Ana e da Carla (com a nota dela)');
select prova.ok((:'b_ve'::jsonb)->'pessoas'->0->'itens'->0->>'id' is null
            and (:'b_ve'::jsonb)->'pessoas'->0->'itens'->0->>'preco_unit_cents' is null
            and (:'b_ve'::jsonb)->'pessoas'->1->'itens'->0->>'id' is not null
            and ((:'b_ve'::jsonb)->>'meu_total_cents')::int = 1100
            and (:'b_ve')::text not like '%user_id%' and (:'b_ve')::text not like '%0000-0000%',
                'o id e o preço só vêm nos pratos do próprio; nenhum user_id sai na lista');
select (:'b_ve'::jsonb)->'pessoas'->1->'itens'->1->>'id' as b_sopa \gset
reset role;
select id as c_menu from public.pedido_grupo_itens
 where user_id = 'c0000000-0000-0000-0000-00000000000c' and product_id = 'menu' \gset

select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_tirar_item(:'cod', :'c_menu'::uuid)->>'reason' = 'ITEM_NAO_E_TEU',
                'o Bruno não tira um prato da Carla');
select prova.ok((public.pedido_grupo_tirar_item(:'cod', :'b_sopa'::uuid)->>'meu_total_cents')::int = 950,
                'o Bruno tira a Sopa dele: fica em 9,50 €');
select prova.ok(public.pedido_grupo_fechar(:'cod')->>'reason' = 'SO_O_ANFITRIAO'
            and public.pedido_grupo_cancelar(:'cod')->>'reason' = 'SO_O_ANFITRIAO'
            and public.pedido_grupo_ligar_pedido(:'cod')->>'reason' = 'SO_O_ANFITRIAO',
                'um convidado não fecha, não cancela nem liga o pedido: só o anfitrião');

\echo
\echo == 6. Mesma pessoa em dois telemóveis (convidado)
select public.pedido_grupo_entrar(:'cod', 'Bruno no tablet') as b2 \gset
select prova.ok(jsonb_array_length((:'b2'::jsonb)->'pessoas') = 3
            and (:'b2'::jsonb)->'pessoas'->1->>'nome' = 'Bruno Costa'
            and jsonb_array_length((:'b2'::jsonb)->'pessoas'->1->'itens') = 1,
                'o Bruno abre o link no segundo telemóvel: continua a ser UMA pessoa, com os mesmos pratos');
select prova.ok((public.pedido_grupo_por_item(:'cod', 'sopa', 1)->>'meu_total_cents')::int = 1100
            and public.pedido_grupo_por_item(:'cod', 'sopa', 1)->>'reason' = 'LIMITE_EXCEDIDO',
                'o que ele junta no segundo telemóvel soma ao mesmo limite (11,00 €; mais uma Sopa já passa os 12 €)');
reset role;

\echo
\echo == 7. Convidado que sai; grupo cheio
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(jsonb_array_length(public.pedido_grupo_entrar(:'cod', 'Duarte')->'pessoas') = 4, 'o Duarte entra: 4 pessoas');
select prova.ok((public.pedido_grupo_por_item(:'cod', 'bitoque', 1)->>'meu_total_cents')::int = 950, 'o Duarte junta um Bitoque');
select prova.ok(public.pedido_grupo_sair(:'cod')->>'ok' = 'true', 'CONVIDADO QUE SAI: o Duarte sai');
select prova.ok(public.pedido_grupo_ler(:'cod')->>'reason' = 'NAO_ES_DO_GRUPO', 'depois de sair já não lê a lista');
reset role;
select prova.ok((select count(*) = 0 from public.pedido_grupo_itens where user_id = 'd0000000-0000-0000-0000-00000000000d'),
                'os pratos do Duarte saíram com ele');
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(jsonb_array_length(public.pedido_grupo_ler(:'cod')->'pessoas') = 3, 'a Ana volta a ver 3 pessoas');
select prova.ok(public.pedido_grupo_sair(:'cod')->>'reason' = 'ANFITRIAO_NAO_SAI', 'a anfitriã não "sai": cancela');
reset role;
update public.platform_settings set value = '3'::jsonb where key = 'pedido_grupo_max_pessoas';
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_entrar(:'cod', 'Duarte')->>'reason' = 'GRUPO_CHEIO',
                'com o máximo em 3 pessoas, o Duarte já não entra (grupo cheio)');
reset role;
update public.platform_settings set value = '10'::jsonb where key = 'pedido_grupo_max_pessoas';

\echo
\echo == 8. Loja que fecha a meio
insert into public.partner_status_override (restaurant_id, forced_state, reason) values ('loja-p', 'closed', 'prova');
select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select public.pedido_grupo_ler(:'cod') as fechou \gset
select prova.ok((:'fechou'::jsonb)->>'loja_aberta' = 'false' and (:'fechou'::jsonb)->>'estado' = 'aberto'
            and jsonb_array_length((:'fechou'::jsonb)->'pessoas'->2->'itens') = 2,
                'LOJA QUE FECHA A MEIO: a lista diz loja_aberta=false; o grupo continua aberto e ninguém perde os pratos');
reset role;
delete from public.partner_status_override where restaurant_id = 'loja-p';
select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select prova.ok(public.pedido_grupo_ler(:'cod')->>'loja_aberta' = 'true', 'a loja reabre: loja_aberta=true');
reset role;

\echo
\echo == 9. Prazo passado
update public.pedido_grupo set prazo = now() - interval '1 minute' where codigo = :'cod';
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'sopa', 1)->>'reason' = 'PRAZO_PASSADO',
                'PRAZO PASSADO: o Bruno já não junta pratos');
select prova.ok(public.pedido_grupo_ler(:'cod')->>'prazo_passado' = 'true', 'quem já lá está continua a ver a lista, com prazo_passado=true');
reset role;
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_entrar(:'cod', 'Duarte')->>'reason' = 'PRAZO_PASSADO', 'ninguém entra depois do prazo');
reset role;

\echo
\echo == 10. Só a anfitriã fecha: os pratos das 3 pessoas saem com o nome de cada uma
-- a Sopa esgota entre o pedido da Carla e o fecho
update public.products set is_available = false where id = 'sopa';
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select public.pedido_grupo_fechar(:'cod') as fecho \gset
select prova.ok((:'fecho'::jsonb)->>'ok' = 'true' and (:'fecho'::jsonb)->>'estado' = 'fechado'
            and (:'fecho'::jsonb)->>'ja_estava_fechado' = 'false' and (:'fecho'::jsonb)->>'loja_parceira' = 'true'
            and (:'fecho'::jsonb)->>'restaurant_id' = 'loja-p',
                'a Ana fecha o grupo (mesmo depois do prazo): fechado, loja parceira');
select prova.ok((select array_agg(i->>'pessoa' order by o) = array['Ana Silva','Bruno Costa','Bruno Costa','Carla','Carla']
                   from jsonb_array_elements((:'fecho'::jsonb)->'itens') with ordinality t(i, o)),
                '5 linhas, pela ordem: Ana Silva, Bruno Costa ×2, Carla ×2 (o Duarte, que saiu, não aparece)');
select prova.ok((select (i->>'preco_base')::numeric = 8.00 and (i->>'extras')::numeric = 1.50
                        and (i->>'disponivel')::boolean and (i->>'deposit_units')::int = 1
                        and i->'opcoes' = '[{"group":"Bebida","items":["Sumo"]},{"group":"Extras","items":["Ovo"]}]'::jsonb
                   from jsonb_array_elements((:'fecho'::jsonb)->'itens') i
                  where i->>'pessoa' = 'Bruno Costa' and i->>'product_id' = 'menu'),
                'o Menu do Bruno leva o preço base (8,00), as opções pagas (1,50), as escolhas e o depósito da lata (1)');
select prova.ok((select (i->>'disponivel')::boolean = false and (i->>'quantidade')::int = 2
                   from jsonb_array_elements((:'fecho'::jsonb)->'itens') i
                  where i->>'pessoa' = 'Carla' and i->>'product_id' = 'sopa'),
                'PRODUTO QUE ENTRETANTO ESGOTOU: as 2 Sopas da Carla vêm marcadas disponivel=false');
select prova.ok((select i->>'nota' = 'sem sal nenhum' and (i->>'disponivel')::boolean
                   from jsonb_array_elements((:'fecho'::jsonb)->'itens') i
                  where i->>'pessoa' = 'Carla' and i->>'product_id' = 'menu'),
                'a nota da Carla ("sem sal nenhum") segue com o prato dela');
select public.pedido_grupo_fechar(:'cod') as fecho2 \gset
select prova.ok((:'fecho2'::jsonb)->>'ja_estava_fechado' = 'true'
            and (:'fecho2'::jsonb)->'itens' = (:'fecho'::jsonb)->'itens',
                'MESMA PESSOA EM DOIS TELEMÓVEIS (fecho): fechar outra vez devolve os mesmos pratos, sem mudar nada');
reset role;

\echo
\echo == 11. Grupo fechado: ninguém entra nem mexe
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_por_item(:'cod', 'bitoque', 1)->>'reason' = 'GRUPO_FECHADO'
            and public.pedido_grupo_sair(:'cod')->>'reason' = 'GRUPO_FECHADO'
            and public.pedido_grupo_ler(:'cod')->>'estado' = 'fechado',
                'GRUPO FECHADO: o Bruno não junta pratos nem sai; a lista diz "fechado"');
reset role;
select id as b_menu from public.pedido_grupo_itens
 where user_id = 'b0000000-0000-0000-0000-00000000000b' and product_id = 'menu' \gset
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_tirar_item(:'cod', :'b_menu'::uuid)->>'reason' = 'GRUPO_FECHADO', 'nem tira pratos depois do fecho');
reset role;
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_entrar(:'cod', 'Duarte')->>'reason' = 'GRUPO_FECHADO', 'ninguém entra com o grupo fechado');
reset role;

\echo
\echo == 12. Do fecho ao "pago": o grupo liga-se ao pedido normal que a anfitriã fez a seguir
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.pedido_grupo_ligar_pedido(:'cod')->>'reason' = 'PEDIDO_NAO_ENCONTRADO',
                'antes do checkout não há pedido para ligar');
reset role;
-- o checkout normal (create_order) é que cria o pedido; aqui a prova põe as linhas à mão
insert into public.orders (id, created_at, user_id, status, restaurant_id) values
  ('ped-antigo', (select fechado_em - interval '1 hour' from public.pedido_grupo where codigo = :'cod'),
     'a0000000-0000-0000-0000-00000000000a', 'delivered', 'loja-p'),
  ('ped-cancelado', now() + interval '1 second', 'a0000000-0000-0000-0000-00000000000a', 'cancelled', 'loja-p'),
  ('ped-outra-loja', now() + interval '2 seconds', 'a0000000-0000-0000-0000-00000000000a', 'created', 'loja-np'),
  ('ped-do-bruno', now() + interval '3 seconds', 'b0000000-0000-0000-0000-00000000000b', 'created', 'loja-p'),
  ('ped-do-grupo', now() + interval '4 seconds', 'a0000000-0000-0000-0000-00000000000a', 'created', 'loja-p');
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select public.pedido_grupo_ligar_pedido(:'cod') as ligou \gset
select prova.ok((:'ligou'::jsonb)->>'estado' = 'pago' and (:'ligou'::jsonb)->>'pedido_id' = 'ped-do-grupo',
                'liga ao pedido certo: da Ana, nesta loja, depois do fecho, não cancelado (ignora o antigo, o cancelado, o de outra loja e o do Bruno)');
select prova.ok(public.pedido_grupo_cancelar(:'cod')->>'reason' = 'GRUPO_PAGO', 'grupo pago já não se cancela');
select prova.ok(public.pedido_grupo_ler(:'cod')->>'pedido_id' = 'ped-do-grupo', 'a anfitriã vê o pedido que o grupo gerou');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_ler(:'cod')->>'estado' = 'pago' and public.pedido_grupo_ler(:'cod')->>'pedido_id' is null,
                'os convidados veem "pago", sem o id do pedido');
reset role;
select prova.ok((select count(*) = 5 from public.orders) and (select bool_and(customer_notes is null) from public.orders),
                'a PROPOSTA não escreveu em orders (as 5 linhas são as que a prova lá pôs)');

\echo
\echo == 13. Anfitriã que cancela (loja não parceira: o limite usa o preço com a percentagem)
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select public.pedido_grupo_criar('loja-np', 'Ana Silva', null, null)->>'codigo' as cod2 \gset
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_entrar(:'cod2', 'Bruno')->>'ok' = 'true', 'novo grupo no Mercado da Prova; o Bruno entra');
select prova.ok((public.pedido_grupo_por_item(:'cod2', 'pizza', 1)->>'meu_total_cents')::int = 1150,
                'loja não parceira: Pizza de 10,00 € conta 11,50 € para o limite (10,00 × 1,15), como no orçamento');
reset role;
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.pedido_grupo_cancelar(:'cod2')->>'estado' = 'cancelado', 'ANFITRIÃ QUE CANCELA: grupo cancelado');
select prova.ok(public.pedido_grupo_fechar(:'cod2')->>'reason' = 'GRUPO_CANCELADO', 'grupo cancelado não se fecha');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_por_item(:'cod2', 'pizza', 1)->>'reason' = 'GRUPO_CANCELADO'
            and public.pedido_grupo_ler(:'cod2')->>'estado' = 'cancelado',
                'o Bruno já não junta pratos; a lista diz "cancelado"');
reset role;
select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select prova.ok(public.pedido_grupo_entrar(:'cod2', 'Carla')->>'reason' = 'GRUPO_CANCELADO', 'ninguém entra num grupo cancelado');
reset role;

\echo
\echo == 14. Grupo vazio e grupo expirado
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select public.pedido_grupo_criar('loja-p', 'Ana Silva', null, null)->>'codigo' as cod3 \gset
select prova.ok(public.pedido_grupo_fechar(:'cod3')->>'reason' = 'SEM_ITENS', 'grupo sem pratos não se fecha');
select prova.ok(public.pedido_grupo_ler(:'cod3')->>'limite_por_pessoa_cents' is null and public.pedido_grupo_ler(:'cod3')->>'prazo' is null,
                'prazo e limite são opcionais: este grupo não tem nenhum dos dois');
reset role;
update public.pedido_grupo set criado_em = now() - interval '25 hours' where codigo = :'cod3';
select prova.entra('anon', null);
select prova.ok(public.pedido_grupo_espreitar(:'cod3')->>'estado' = 'expirado', 'aberto há 25 horas: quem espreita vê "expirado"');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_entrar(:'cod3', 'Bruno')->>'reason' = 'GRUPO_EXPIRADO', 'ninguém entra num grupo expirado');
reset role;
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.pedido_grupo_por_item(:'cod3', 'bitoque', 1)->>'reason' = 'GRUPO_EXPIRADO'
            and public.pedido_grupo_fechar(:'cod3')->>'reason' = 'GRUPO_EXPIRADO',
                'num grupo expirado nem a anfitriã junta pratos ou fecha');
select public.pedido_grupo_criar('loja-np', 'Ana Silva', 60, 2000)->>'codigo' as cod4 \gset
select prova.ok(:'cod4' is not null and :'cod4' <> :'cod3', 'o grupo expirado não impede a Ana de abrir outro');
reset role;
select prova.ok((select estado = 'cancelado' from public.pedido_grupo where codigo = :'cod3'),
                'ao abrir o novo, o expirado ficou arrumado como cancelado');

\echo
\echo == 15. Painel admin: ver, ligar/desligar, cancelar
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(prova.estado($$select public.admin_pedido_grupo_listar(10)$$) = '42501'
            and prova.estado($$select public.admin_pedido_grupo_configurar(false)$$) = '42501'
            and prova.estado($$select public.admin_pedido_grupo_cancelar(gen_random_uuid())$$) = '42501',
                'quem não é admin não lista, não configura nem cancela (42501)');
reset role;
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select public.admin_pedido_grupo_listar(100) as adm \gset
select prova.ok((:'adm'::jsonb)->>'ligado' = 'true' and jsonb_array_length((:'adm'::jsonb)->'grupos') = 4,
                'o admin vê os 4 grupos e o interruptor ligado');
select prova.ok((select g->>'loja' = 'Tasca da Prova' and g->>'anfitriao' = 'Ana Silva' and (g->>'pessoas')::int = 3
                        and (g->>'itens')::int = 6 and g->>'estado' = 'pago' and g->>'pedido_id' = 'ped-do-grupo'
                        and g->>'pedido_estado' = 'created' and g->>'criado_em' ~ '^\d\d/\d\d/\d{4} \d\d:\d\d$'
                   from jsonb_array_elements((:'adm'::jsonb)->'grupos') g where g->>'codigo' = :'cod'),
                'a linha do 1.º grupo: loja, anfitriã, 3 pessoas, 6 artigos, pago, pedido que gerou, hora de Lisboa');
select prova.ok(public.admin_pedido_grupo_configurar(false)->>'ligado' = 'false', 'o admin desliga o pedido em grupo');
reset role;
select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select prova.ok(public.pedido_grupo_criar('loja-p', 'Carla', null, null)->>'reason' = 'DESLIGADO'
            and public.pedido_grupo_entrar(:'cod4', 'Carla')->>'reason' = 'DESLIGADO'
            and public.pedido_grupo_espreitar(:'cod4')->>'reason' = 'DESLIGADO',
                'INTERRUPTOR DESLIGADO: ninguém abre, entra nem espreita');
reset role;
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.pedido_grupo_por_item(:'cod4', 'pizza', 1)->>'reason' = 'DESLIGADO'
            and public.pedido_grupo_fechar(:'cod4')->>'reason' = 'DESLIGADO'
            and public.pedido_grupo_ler(:'cod4')->>'ok' = 'true',
                'desligado: não se juntam pratos nem se fecha; a lista continua a ler-se');
reset role;
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok(public.admin_pedido_grupo_configurar(true)->>'ligado' = 'true', 'o admin volta a ligar');
select id as id4 from public.pedido_grupo where codigo = :'cod4' \gset
select id as id1 from public.pedido_grupo where codigo = :'cod' \gset
select prova.ok((select g->>'estado' = 'cancelado'
                   from jsonb_array_elements(public.admin_pedido_grupo_cancelar(:'id4'::uuid)->'grupos') g
                  where g->>'codigo' = :'cod4'),
                'o admin cancela um grupo aberto');
select prova.ok(prova.estado('select public.admin_pedido_grupo_cancelar(''' || :'id1' || '''::uuid)') = 'P0001',
                'o admin não cancela um grupo já pago');
reset role;
select prova.ok((select count(*) = 3 from public.admin_audit_log
                  where action in ('pedido_grupo_configurar', 'pedido_grupo_cancelar')
                    and admin_id = '40000000-0000-0000-0000-000000000004'),
                'ligar, desligar e cancelar ficaram no registo de ações do admin (3 linhas)');

\echo
\echo == 16. As tabelas não se leem nem escrevem por fora das funções
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok((select count(*) = 0 from public.pedido_grupo)
            and (select count(*) = 0 from public.pedido_grupo_pessoas)
            and (select count(*) = 0 from public.pedido_grupo_itens),
                'um cliente com sessão não vê linha nenhuma nas 3 tabelas (RLS)');
select prova.ok(prova.estado($$insert into public.pedido_grupo_itens (grupo_id, user_id, product_id, produto_nome, quantidade, preco_unit_cents)
                              select id, 'b0000000-0000-0000-0000-00000000000b', 'bitoque', 'x', 1, 0 from public.pedido_grupo limit 1$$) = '42501'
            and prova.estado($$update public.pedido_grupo set estado = 'aberto'$$) = '42501'
            and prova.estado($$delete from public.pedido_grupo_itens$$) = '42501',
                'nem insere, altera ou apaga diretamente (42501)');
select prova.ok(prova.estado($$select public._pedido_grupo_vista(gen_random_uuid(), gen_random_uuid())$$) = '42501'
            and prova.estado($$select public._pedido_grupo_preco_cents('bitoque', '[]'::jsonb, true)$$) = '42501'
            and prova.estado($$select public._pedido_grupo_codigo()$$) = '42501'
            and prova.estado($$select public._pedido_grupo_ligado()$$) = '42501',
                'as funções de apoio (_pedido_grupo_*) não se chamam de fora (42501)');
reset role;
select prova.entra('anon', null);
select prova.ok(prova.estado($$select count(*) from public.pedido_grupo$$) = '42501'
            and prova.estado($$select count(*) from public.pedido_grupo_itens$$) = '42501',
                'visitante sem sessão nem chega às tabelas (42501)');
reset role;
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((select count(*) = 4 from public.pedido_grupo) and (select count(*) > 0 from public.pedido_grupo_itens),
                'o admin lê as tabelas (política só de leitura)');
select prova.ok(prova.estado($$update public.pedido_grupo set estado = 'aberto'$$) = '42501',
                'mas nem o admin escreve nelas diretamente: só pelas funções');
reset role;

\echo
\echo == 17. Conta apagada leva os seus dados
delete from auth.users where id = 'c0000000-0000-0000-0000-00000000000c';
select prova.ok((select count(*) = 0 from public.pedido_grupo_pessoas where user_id = 'c0000000-0000-0000-0000-00000000000c')
            and (select count(*) = 0 from public.pedido_grupo_itens where user_id = 'c0000000-0000-0000-0000-00000000000c'),
                'apagar a conta da Carla apaga o nome e os pratos dela nos grupos');

\echo
\echo == 18. Grupo fechado que ninguém paga: janela de 2 horas e depois expira
-- o Duarte abre um grupo na Tasca, junta um prato, o Bruno também, e o Duarte fecha
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select public.pedido_grupo_criar('loja-p', 'Duarte', null, null)->>'codigo' as cod5 \gset
select prova.ok(public.pedido_grupo_por_item(:'cod5', 'bitoque', 1)->>'ok' = 'true', 'o Duarte abre um grupo na Tasca e junta um Bitoque');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_entrar(:'cod5', 'Bruno')->>'ok' = 'true'
            and public.pedido_grupo_por_item(:'cod5', 'bitoque', 1)->>'ok' = 'true', 'o Bruno entra e junta outro');
reset role;
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_fechar(:'cod5')->>'estado' = 'fechado', 'o Duarte fecha o grupo');
reset role;
-- fechado há 1 hora; o único pedido do Duarte na Tasca é de 2 h 01 depois do fecho
update public.pedido_grupo set criado_em = now() - interval '90 minutes', fechado_em = now() - interval '1 hour'
 where codigo = :'cod5';
insert into public.orders (id, created_at, user_id, status, restaurant_id) values
  ('ped-fora-da-janela', (select fechado_em + interval '2 hours 1 minute' from public.pedido_grupo where codigo = :'cod5'),
     'd0000000-0000-0000-0000-00000000000d', 'created', 'loja-p');
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_ligar_pedido(:'cod5')->>'reason' = 'PEDIDO_NAO_ENCONTRADO',
                'JANELA DE 2 HORAS: um pedido na mesma loja feito mais de 2 horas depois do fecho não é do grupo');
select prova.ok(public.pedido_grupo_ler(:'cod5')->>'estado' = 'fechado', 'dentro da janela o grupo continua "fechado" para o anfitrião');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_ler(:'cod5')->>'estado' = 'fechado', '... e para o convidado');
reset role;

-- passaram 2 h 01 desde o fecho e ninguém pagou: o único pedido do Duarte na Tasca
-- continua fora da janela (o caso de quem pagou DENTRO da janela está no ponto 19)
update public.pedido_grupo set criado_em = now() - interval '3 hours', fechado_em = now() - interval '2 hours 1 minute'
 where codigo = :'cod5';
select prova.ok(not exists (select 1 from public.orders o, public.pedido_grupo g
                             where g.codigo = :'cod5' and o.user_id = g.anfitriao_user_id
                               and o.restaurant_id = g.restaurant_id
                               and o.created_at between g.fechado_em and g.fechado_em + interval '2 hours'),
                'o Duarte não tem nenhum pedido na Tasca dentro da janela deste grupo');
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_ler(:'cod5')->>'estado' = 'expirado',
                'FECHADO SEM PEDIDO EXPIRA: 2 horas depois do fecho o anfitrião vê "expirado" (a app esquece o grupo)');
select prova.ok(public.pedido_grupo_ligar_pedido(:'cod5')->>'reason' = 'GRUPO_EXPIRADO',
                'grupo expirado já não se liga a pedido nenhum (só antes de expirar)');
select prova.ok(public.pedido_grupo_fechar(:'cod5')->>'reason' = 'GRUPO_EXPIRADO', 'nem se volta a fechar');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_ler(:'cod5')->>'estado' = 'expirado', 'o convidado também vê "expirado"');
reset role;
select prova.entra('anon', null);
select prova.ok(public.pedido_grupo_espreitar(:'cod5')->>'estado' = 'expirado', 'quem espreita o link vê "expirado"');
reset role;
select prova.ok((select estado = 'fechado' and order_id is null from public.pedido_grupo where codigo = :'cod5'),
                'expirado não se grava: na tabela continua "fechado", sem pedido');
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((select g->>'estado' = 'expirado' from jsonb_array_elements(public.admin_pedido_grupo_listar(100)->'grupos') g
                  where g->>'codigo' = :'cod5'),
                'o painel admin mostra-o como "expirado"');
reset role;

-- o expirado não impede o Duarte de abrir outro; este paga dentro da janela
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select public.pedido_grupo_criar('loja-p', 'Duarte', null, null)->>'codigo' as cod6 \gset
select prova.ok(:'cod6' <> :'cod5' and public.pedido_grupo_por_item(:'cod6', 'bitoque', 1)->>'ok' = 'true'
            and public.pedido_grupo_fechar(:'cod6')->>'estado' = 'fechado',
                'o grupo fechado e expirado não impede o Duarte de abrir, encher e fechar outro');
reset role;
update public.pedido_grupo set criado_em = now() - interval '100 minutes', fechado_em = now() - interval '90 minutes'
 where codigo = :'cod6';
insert into public.orders (id, created_at, user_id, status, restaurant_id) values
  ('ped-do-grupo-6', (select fechado_em + interval '80 minutes' from public.pedido_grupo where codigo = :'cod6'),
     'd0000000-0000-0000-0000-00000000000d', 'created', 'loja-p');
-- Revisão de 06/12/2026: o ped-do-grupo-6 cai também dentro da janela do cod5 (que
-- expirou sem pedido). Um pedido é de um grupo só: o cod5 não "ressuscita" com ele.
select prova.ok((select o.created_at between g.fechado_em and g.fechado_em + interval '2 hours'
                   from public.orders o, public.pedido_grupo g
                  where o.id = 'ped-do-grupo-6' and g.codigo = :'cod5'),
                'o pedido do grupo 6 cai dentro da janela de 2 horas do grupo 5 (o caso a provar)');
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_ler(:'cod5')->>'estado' = 'expirado',
                'UM PEDIDO, UM GRUPO: o pedido feito depois do fecho do grupo 6 não faz o grupo 5 voltar a "fechado"');
select prova.ok(public.pedido_grupo_ligar_pedido(:'cod5')->>'reason' = 'GRUPO_EXPIRADO',
                '... e o grupo 5 não se liga a ele (GRUPO_EXPIRADO)');
reset role;
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_ligar_pedido(:'cod6')->>'pedido_id' = 'ped-do-grupo-6',
                'pedido feito 1 h 20 depois do fecho: liga a esse (não ao de antes do fecho nem ao de depois da janela)');
select prova.ok(public.pedido_grupo_ler(:'cod5')->>'estado' = 'expirado'
            and public.pedido_grupo_ligar_pedido(:'cod5')->>'reason' = 'GRUPO_EXPIRADO',
                'depois de o grupo 6 ficar pago, o grupo 5 continua "expirado" e não se liga');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_ler(:'cod5')->>'estado' = 'expirado', '... o convidado também vê o grupo 5 "expirado"');
reset role;
select prova.entra('anon', null);
select prova.ok(public.pedido_grupo_espreitar(:'cod5')->>'estado' = 'expirado', '... e quem espreita o link');
reset role;
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((select g->>'estado' = 'expirado' from jsonb_array_elements(public.admin_pedido_grupo_listar(100)->'grupos') g
                  where g->>'codigo' = :'cod5'),
                '... e o painel admin');
reset role;
select prova.ok((select estado = 'fechado' and order_id is null from public.pedido_grupo where codigo = :'cod5')
            and (select count(*) = 1 from public.pedido_grupo where order_id = 'ped-do-grupo-6'),
                'na tabela: o grupo 5 sem pedido; o ped-do-grupo-6 está num grupo só');
select prova.ok(prova.estado($$update public.pedido_grupo set estado = 'pago', order_id = 'ped-do-grupo-6'
                                where codigo = '$$ || :'cod5' || $$'$$) = '23505',
                'o índice único recusa ligar o mesmo pedido a dois grupos (corrida de duas ligações)');
-- o pedido feito ANTES do fecho de um grupo seguinte continua do grupo anterior:
-- o Duarte fecha o 8, paga-o, abre e fecha o 9; o pedido do 8 não passa para o 9
-- (no Mercado, onde o Duarte não tem mais pedidos)
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select public.pedido_grupo_criar('loja-np', 'Duarte', null, null)->>'codigo' as cod8 \gset
select prova.ok(public.pedido_grupo_por_item(:'cod8', 'pizza', 1)->>'ok' = 'true'
            and public.pedido_grupo_fechar(:'cod8')->>'estado' = 'fechado', 'o Duarte abre e fecha o grupo 8');
select public.pedido_grupo_criar('loja-np', 'Duarte', null, null)->>'codigo' as cod9 \gset
select prova.ok(public.pedido_grupo_por_item(:'cod9', 'pizza', 1)->>'ok' = 'true'
            and public.pedido_grupo_fechar(:'cod9')->>'estado' = 'fechado', '... e logo a seguir o grupo 9');
reset role;
update public.pedido_grupo set criado_em = now() - interval '60 minutes', fechado_em = now() - interval '50 minutes'
 where codigo = :'cod8';
update public.pedido_grupo set criado_em = now() - interval '40 minutes', fechado_em = now() - interval '30 minutes'
 where codigo = :'cod9';
insert into public.orders (id, created_at, user_id, status, restaurant_id) values
  ('ped-do-grupo-8', now() - interval '40 minutes', 'd0000000-0000-0000-0000-00000000000d', 'created', 'loja-np');
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_ligar_pedido(:'cod9')->>'reason' = 'PEDIDO_NAO_ENCONTRADO',
                'o pedido feito antes do fecho do grupo 9 não é do 9 (mesmo com o 8 ainda por ligar)');
select prova.ok(public.pedido_grupo_ligar_pedido(:'cod8')->>'pedido_id' = 'ped-do-grupo-8',
                '... é do grupo 8, o fechado mais recente antes dele');
select prova.ok(public.pedido_grupo_cancelar(:'cod9')->>'estado' = 'cancelado', 'o Duarte cancela o grupo 9');
reset role;

\echo
\echo == 19. Pagou dentro da janela, mas a app só liga depois das 2 horas
-- o Duarte fecha outro grupo, paga 1 h 50 depois do fecho, e a app dele (fechada, sem
-- rede) só pede a ligação quando já passaram 5 horas desde o fecho
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select public.pedido_grupo_criar('loja-p', 'Duarte', null, null)->>'codigo' as cod7 \gset
select prova.ok(public.pedido_grupo_por_item(:'cod7', 'bitoque', 1)->>'ok' = 'true', 'o Duarte abre outro grupo na Tasca');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_entrar(:'cod7', 'Bruno')->>'ok' = 'true'
            and public.pedido_grupo_por_item(:'cod7', 'bitoque', 1)->>'ok' = 'true', 'o Bruno entra e junta um prato');
reset role;
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_fechar(:'cod7')->>'estado' = 'fechado', 'o Duarte fecha');
reset role;
update public.pedido_grupo set criado_em = now() - interval '5 hours 30 minutes', fechado_em = now() - interval '5 hours'
 where codigo = :'cod7';
insert into public.orders (id, created_at, user_id, status, restaurant_id) values
  ('ped-grupo-7-1h50', (select fechado_em + interval '1 hour 50 minutes' from public.pedido_grupo where codigo = :'cod7'),
     'd0000000-0000-0000-0000-00000000000d', 'created', 'loja-p');
select prova.ok((select now() > fechado_em + interval '2 hours' from public.pedido_grupo where codigo = :'cod7'),
                'já passaram mais de 2 horas desde o fecho (agora vai além da janela)');
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.pedido_grupo_ler(:'cod7')->>'estado' = 'fechado',
                'COM PEDIDO NA JANELA NÃO EXPIRA: o anfitrião vê "fechado" (a app vai ligar, não esquece)');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_ler(:'cod7')->>'estado' = 'fechado', '... o convidado também não vê "expirado"');
reset role;
select prova.entra('anon', null);
select prova.ok(public.pedido_grupo_espreitar(:'cod7')->>'estado' = 'fechado', '... nem quem espreita o link');
reset role;
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((select g->>'estado' = 'fechado' from jsonb_array_elements(public.admin_pedido_grupo_listar(100)->'grupos') g
                  where g->>'codigo' = :'cod7'),
                '... nem o painel admin');
reset role;
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select public.pedido_grupo_ligar_pedido(:'cod7') as ligou7 \gset
select prova.ok((:'ligou7'::jsonb)->>'ok' = 'true' and (:'ligou7'::jsonb)->>'estado' = 'pago'
            and (:'ligou7'::jsonb)->>'pedido_id' = 'ped-grupo-7-1h50',
                'PEDIDO AOS 1 h 50, LIGADO DEPOIS DAS 2 h: o grupo liga-se a esse pedido e fica "pago"');
select prova.ok(public.pedido_grupo_ler(:'cod7')->>'estado' = 'pago', 'o anfitrião vê "pago"');
reset role;
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.pedido_grupo_ler(:'cod7')->>'estado' = 'pago', 'o convidado vê "pago"');
reset role;
select prova.ok((select estado = 'pago' and order_id = 'ped-grupo-7-1h50' from public.pedido_grupo where codigo = :'cod7'),
                'na tabela: "pago", com o pedido feito dentro da janela');

\echo
\echo FIM: todas as afirmações passaram
