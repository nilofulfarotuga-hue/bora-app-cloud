-- B29 · PROVA no servidor (Postgres 16 local, base descartável), TODA EM ROLLBACK.
-- Corre DEPOIS de 00_base_local.sql e da PROPOSTA aplicada DUAS vezes (ver
-- correr_prova.sh). Cada linha "OK ..." é uma afirmação verificada; a primeira que
-- falhar pára tudo com erro.
-- História: a estafeta Ana entrega na Rua do Comércio e guarda a porta (pino + foto).
-- Dias depois o Bruno leva outro pedido para a mesma morada (escrita de outra
-- maneira) e vê o pino e a foto. O cliente, a Carla (estafeta sem pedido lá) e o
-- anónimo não veem nada.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

begin;

create schema prova;
grant usage on schema prova to anon, authenticated, service_role;

create function prova.entra(p_papel text, p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), true);
  perform set_config('role', p_papel, true);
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
insert into auth.users (id, email, raw_app_meta_data) values
  ('a0000000-0000-0000-0000-00000000000a', 'ana@x.pt', '{}'),
  ('b0000000-0000-0000-0000-00000000000b', 'bruno@x.pt', '{}'),
  ('c0000000-0000-0000-0000-00000000000c', 'carla@x.pt', '{}'),
  ('d0000000-0000-0000-0000-00000000000d', 'cliente@x.pt', '{}'),
  ('40000000-0000-0000-0000-000000000004', 'admin@x.pt', '{"role":"admin"}');
insert into public.drivers (user_id, name) values
  ('a0000000-0000-0000-0000-00000000000a', 'Ana Estafeta'),
  ('b0000000-0000-0000-0000-00000000000b', 'Bruno Estafeta'),
  ('c0000000-0000-0000-0000-00000000000c', 'Carla Estafeta');
-- Guarda: 40.5373, -7.2676. 0,0001 de latitude ≈ 11 m.
insert into public.orders (id, user_id, status, assigned_driver_id, dropoff_address, dropoff_lat, dropoff_lng, is_test_order) values
  ('o1', 'd0000000-0000-0000-0000-00000000000d', 'onTheWay', 'a0000000-0000-0000-0000-00000000000a',
   'Rua do Comércio, 12 - 6300-000 Guarda', 40.5373, -7.2676, true),
  ('o2', 'd0000000-0000-0000-0000-00000000000d', 'pickedUp', 'b0000000-0000-0000-0000-00000000000b',
   'rua do comercio 12  6300 000 GUARDA', 40.53731, -7.26761, true),
  ('o3', 'd0000000-0000-0000-0000-00000000000d', 'onTheWay', 'b0000000-0000-0000-0000-00000000000b',
   'R. Comércio 12, Guarda', 40.53735, -7.26762, true),
  ('o4', 'd0000000-0000-0000-0000-00000000000d', 'onTheWay', 'c0000000-0000-0000-0000-00000000000c',
   'Avenida dos Bombeiros, 5, Guarda', 40.5400, -7.2600, true),
  ('o5', 'd0000000-0000-0000-0000-00000000000d', 'delivered', 'a0000000-0000-0000-0000-00000000000a',
   'Rua do Comércio, 12 - 6300-000 Guarda', 40.5373, -7.2676, true),
  -- vizinho do lado: OUTRO número, a ~14 m (o geocoder pôs as duas casas quase juntas)
  ('o6', 'd0000000-0000-0000-0000-00000000000d', 'onTheWay', 'c0000000-0000-0000-0000-00000000000c',
   'Rua do Comércio, 14 - 6300-000 Guarda', 40.53743, -7.2676, true),
  -- pedido sem texto de morada, só o ponto, a ~2 m
  ('o7', 'd0000000-0000-0000-0000-00000000000d', 'pickedUp', 'b0000000-0000-0000-0000-00000000000b',
   null, 40.53731, -7.26759, true),
  -- pedido com morada mas sem ponto de entrega
  ('o8', 'd0000000-0000-0000-0000-00000000000d', 'onTheWay', 'c0000000-0000-0000-0000-00000000000c',
   'Travessa Sem Ponto, 3, Guarda', null, null, true);
update public.orders set delivered_at = now() - interval '5 hours' where id = 'o5';
insert into storage.objects (bucket_id, name) values
  ('order-photos', 'a0000000-0000-0000-0000-00000000000a/porta_o1_1.jpg'),
  ('order-photos', 'a0000000-0000-0000-0000-00000000000a/entrega_o1_1.jpg');

-- ── 0. Nasce desligado e fechado ─────────────────────────────────────────────────────
select prova.ok((select value = 'false'::jsonb from public.platform_settings where key = 'feature_porta_certa'),
  'o interruptor feature_porta_certa nasce DESLIGADO');
select prova.ok((select count(*) = 3 from public.platform_settings where key like '%porta_certa%'),
  'as 3 definições do bloco existem (interruptor, raio, distância máxima)');
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.estafeta_porta_certa_ler('o1') = '{"ok": true, "porta": null, "ligado": false}'::jsonb,
  'desligado: o estafeta lê "ligado:false" e nenhuma porta');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676) ->> 'error' = 'desligado',
  'desligado: guardar recusa');
select prova.ok(prova.estado($$select public.admin_porta_certa_configurar(true)$$) = '42501',
  'um estafeta não liga o interruptor (só admin)');
select prova.entra('anon', null);
select prova.ok(prova.estado($$select public.estafeta_porta_certa_ler('o1')$$) = '42501',
  'anónimo não tem EXECUTE em estafeta_porta_certa_ler');
select prova.ok(prova.estado($$select public._porta_certa_do_pedido('o1')$$) = '42501',
  'anónimo não tem EXECUTE nos ajudantes');
reset role;

-- ── 1. O admin liga ──────────────────────────────────────────────────────────────────
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((public.admin_porta_certa_configurar(true) ->> 'ligado')::boolean,
  'o admin liga a Porta certa');
reset role;
select prova.ok(exists (select 1 from public.admin_audit_log where action = 'porta_certa_configurar'),
  'ligar fica no registo do admin (admin_audit_log)');

-- ── 2. A Ana guarda a porta no pedido o1 ─────────────────────────────────────────────
select prova.entra('authenticated', 'a0000000-0000-0000-0000-00000000000a');
select prova.ok(public.estafeta_porta_certa_ler('o1') -> 'porta' = 'null'::jsonb,
  'primeira entrega na morada: ainda não há porta guardada');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5400, -7.2676) ->> 'error' = 'longe_da_morada',
  'pino a ~300 m da morada é recusado (longe_da_morada)');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676,
    'https://exemplo.com/porta_x.jpg') ->> 'error' = 'url_invalida',
  'foto de fora do balde é recusada');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676,
    'https://outro-servidor.com/storage/v1/object/public/order-photos/a0000000-0000-0000-0000-00000000000a/porta_o1_1.jpg') ->> 'error' = 'url_invalida',
  'link de OUTRO servidor com o mesmo caminho do balde é recusado (tem de começar pelo prefixo do projeto)');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676,
    'order-photos/a0000000-0000-0000-0000-00000000000a/porta_../b/x.jpg') ->> 'error' = 'url_invalida',
  'caminho com ".." é recusado');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676,
    'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/b0000000-0000-0000-0000-00000000000b/porta_o1_1.jpg') ->> 'error' = 'url_invalida',
  'foto da pasta de OUTRO estafeta é recusada');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676,
    'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/a0000000-0000-0000-0000-00000000000a/entrega_o1_1.jpg') ->> 'error' = 'url_invalida',
  'a foto da prova de entrega (entrega_*) não serve de foto da porta');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676, null, repeat('x', 201)) ->> 'error' = 'nota_longa',
  'nota com mais de 200 letras é recusada');
select prova.ok(public.estafeta_porta_certa_guardar('o5', 40.5373, -7.2676) ->> 'error' = 'estado_invalido',
  'pedido entregue há mais de 3 horas já não aceita porta');
select prova.ok((public.estafeta_porta_certa_guardar('o1', 40.53732, -7.26758,
    'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/a0000000-0000-0000-0000-00000000000a/porta_o1_1.jpg',
    '  Portão verde, tocar no 2.º Esq.  ') ->> 'ok')::boolean,
  'a Ana guarda o pino a ~3 m da morada, a foto da entrada e a nota');
select prova.ok((public.estafeta_porta_certa_ler('o1') #>> '{porta,deste_pedido}')::boolean,
  'a Ana vê a porta que acabou de guardar (marcada "deste pedido")');
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.estafeta_porta_certa_guardar('o1', 40.5373, -7.2676) ->> 'error' = 'forbidden',
  'o Bruno não grava porta num pedido que não é dele');
select prova.ok(public.estafeta_porta_certa_ler('o1') ->> 'error' = 'forbidden',
  'o Bruno não lê a porta pelo pedido da Ana');
reset role;
select prova.ok((select count(*) = 1 and bool_and(nota = 'Portão verde, tocar no 2.º Esq.')
                   and bool_and(morada_chave = 'rua do comercio 12 6300 000 guarda')
                   from public.portas_certas),
  'na tabela: 1 porta, nota sem espaços a mais, chave da morada sem acentos');

-- ── 3. SEGUNDA ENTREGA na mesma morada: o Bruno vê o pino e a foto ───────────────────
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(
  (public.estafeta_porta_certa_ler('o2') #>> '{porta,pino_lat}')::float8 = 40.53732
  and (public.estafeta_porta_certa_ler('o2') #>> '{porta,pino_lng}')::float8 = -7.26758
  and public.estafeta_porta_certa_ler('o2') #>> '{porta,foto_url}' like '%/a0000000-0000-0000-0000-00000000000a/porta_o1_1.jpg'
  and public.estafeta_porta_certa_ler('o2') #>> '{porta,nota}' = 'Portão verde, tocar no 2.º Esq.',
  'PRONTO B29: na 2.ª entrega (o2, morada escrita de outra maneira) o Bruno vê o pino e a foto');
select prova.ok(not (public.estafeta_porta_certa_ler('o2') #>> '{porta,deste_pedido}')::boolean,
  '... e a porta aparece como vinda de outra entrega');
select prova.ok(not (public.estafeta_porta_certa_ler('o2') -> 'porta') ? 'estafeta_user_id'
   and not (public.estafeta_porta_certa_ler('o2') -> 'porta') ? 'order_id',
  '... sem dizer quem a gravou nem de que pedido veio');
select prova.ok(public.estafeta_porta_certa_ler('o3') #>> '{porta,foto_url}' like '%porta_o1_1.jpg',
  'texto diferente ("R. Comércio 12") mas a ~5 m: também encontra a porta pelo raio');
select prova.ok(public.estafeta_porta_certa_ler('o7') #>> '{porta,foto_url}' like '%porta_o1_1.jpg',
  'pedido sem texto de morada (só o ponto, a ~2 m): encontra a porta pelo raio');
select prova.ok((select count(*) = 1 from storage.objects where name like '%porta_o1_1.jpg'),
  'o Bruno (pedido em curso na morada) consegue abrir a foto da porta no balde');
select prova.ok((select count(*) = 0 from storage.objects where name like '%entrega_o1_1.jpg'),
  '... mas não a foto da prova de entrega do pedido da Ana');
select prova.ok((select count(*) = 0 from public.portas_certas),
  'o Bruno não lê a tabela diretamente (só pelas funções)');
select prova.entra('authenticated', 'c0000000-0000-0000-0000-00000000000c');
select prova.ok(public.estafeta_porta_certa_ler('o4') -> 'porta' = 'null'::jsonb,
  'outra morada a ~700 m (o4): nenhuma porta');
select prova.ok(public.estafeta_porta_certa_ler('o6') -> 'porta' = 'null'::jsonb,
  'VIZINHO a ~14 m com outro número (Rua do Comércio 14): NÃO vê a porta do 12');
select prova.ok(public.estafeta_porta_certa_guardar('o8', 40.5373, -7.2676) ->> 'error' = 'sem_ponto_entrega',
  'pedido sem ponto de entrega: o pino é recusado (não há como conferir que está à porta)');
select prova.ok((select count(*) = 0 from storage.objects where name like '%porta_o1_1.jpg'),
  'a Carla (sem pedido na morada) não abre a foto da porta');
select prova.entra('authenticated', 'd0000000-0000-0000-0000-00000000000d');
select prova.ok(public.estafeta_porta_certa_ler('o2') ->> 'error' = 'forbidden',
  'o CLIENTE do pedido não vê a porta (só estafetas)');
select prova.ok((select count(*) = 0 from storage.objects where name like '%porta_o1_1.jpg'),
  'o cliente não abre a foto da porta');
select prova.ok((select count(*) = 0 from public.portas_certas),
  'o cliente não lê a tabela');
reset role;

-- ── 4. O Bruno corrige o pino sem foto nova: fica a foto antiga, uma porta só ────────
update public.orders set status = 'onTheWay' where id = 'o2';
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok((public.estafeta_porta_certa_guardar('o2', 40.53733, -7.26759, null, null) ->> 'ok')::boolean,
  'o Bruno grava o pino outra vez, sem foto nem nota');
reset role;
select prova.ok((select count(*) = 1 and bool_and(pino_lat = 40.53733) and bool_and(foto_url like '%porta_o1_1.jpg')
                   and bool_and(nota = 'Portão verde, tocar no 2.º Esq.')
                   and bool_and(estafeta_user_id = 'b0000000-0000-0000-0000-00000000000b')
                   from public.portas_certas where ativo),
  'continua 1 porta ativa: pino novo, foto e nota de antes, último estafeta guardado');

-- ── 5. Entregue: o Bruno deixa de abrir a foto ───────────────────────────────────────
update public.orders set status = 'delivered', delivered_at = now() where id in ('o2', 'o3', 'o7');
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok((select count(*) = 0 from storage.objects where name like '%porta_o1_1.jpg'),
  'com os pedidos entregues o Bruno já não abre a foto da porta');
reset role;

-- ── 6. Painel admin: ver, editar a nota, desativar (nada se apaga) ───────────────────
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok((public.admin_porta_certa_listar(null, 50) ->> 'total_ativas')::int = 1
  and public.admin_porta_certa_listar(null, 50) #>> '{portas,0,estafeta}' = 'Bruno Estafeta',
  'o admin vê a porta, com o nome do último estafeta');
select prova.ok(jsonb_array_length(public.admin_porta_certa_listar('Comércio', 50) -> 'portas') = 1
  and jsonb_array_length(public.admin_porta_certa_listar('Bombeiros', 50) -> 'portas') = 0,
  'a pesquisa por morada encontra (com e sem acentos)');
select prova.ok((select count(*) = 1 from public.portas_certas),
  'o admin lê a tabela diretamente (política portas_certas_admin_le)');
select prova.ok(public.admin_porta_certa_editar_nota(
    (select id from public.portas_certas limit 1), 'Portão verde') #>> '{portas,0,nota}' = 'Portão verde',
  'o admin edita a nota');
select prova.ok(prova.estado($$select public.admin_porta_certa_desativar((select id from public.portas_certas limit 1), '  ')$$) = 'P0001',
  'desativar sem motivo é recusado');
select prova.ok((public.admin_porta_certa_desativar((select id from public.portas_certas limit 1), 'pino errado') ->> 'total_ativas')::int = 0,
  'o admin desativa a porta com motivo');
reset role;
select prova.ok((select count(*) = 1 and bool_and(not ativo) and bool_and(desativada_motivo = 'pino errado')
                   and bool_and(desativada_por = '40000000-0000-0000-0000-000000000004') from public.portas_certas),
  'desativar não apaga: a linha fica com quem, quando e porquê');
select prova.ok((select count(*) = 3 from public.admin_audit_log
                  where action in ('porta_certa_configurar', 'porta_certa_editar_nota', 'porta_certa_desativar')),
  'ligar, editar e desativar ficam no registo do admin');
update public.orders set status = 'onTheWay', delivered_at = null where id = 'o3';
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.estafeta_porta_certa_ler('o3') -> 'porta' = 'null'::jsonb,
  'depois de desativada, o estafeta já não vê a porta');
select prova.ok((public.estafeta_porta_certa_guardar('o3', 40.53735, -7.26762) ->> 'ok')::boolean,
  '... e a morada fica livre para gravar outra vez');
reset role;
select prova.ok((select count(*) = 2 and count(*) filter (where ativo) = 1 from public.portas_certas),
  'histórico: 1 desativada + 1 ativa nova');

-- ── 6b. Valor mal escrito no painel: usa o de recurso (e só esse erro se engole) ─────
update public.platform_settings set value = '"25m"'::jsonb where key = 'porta_certa_raio_metros';
select prova.ok(public._porta_certa_inteiro('porta_certa_raio_metros', 25) = 25,
  'raio mal escrito ("25m") cai no valor de recurso (25)');
update public.platform_settings set value = '25'::jsonb where key = 'porta_certa_raio_metros';

-- ── 7. Desligar volta a esconder tudo ────────────────────────────────────────────────
select prova.entra('authenticated', '40000000-0000-0000-0000-000000000004');
select prova.ok(not (public.admin_porta_certa_configurar(false) ->> 'ligado')::boolean,
  'o admin desliga');
select prova.entra('authenticated', 'b0000000-0000-0000-0000-00000000000b');
select prova.ok(public.estafeta_porta_certa_ler('o3') = '{"ok": true, "porta": null, "ligado": false}'::jsonb,
  'desligado: o estafeta não vê nada');
reset role;

select 'FIM: todas as afirmações passaram (a seguir ROLLBACK: nada fica escrito)';
rollback;

select case when (select count(*) from public.portas_certas) = 0
             and (select value from public.platform_settings where key = 'feature_porta_certa') = 'false'::jsonb
            then 'OK  depois do ROLLBACK: 0 portas e o interruptor continua DESLIGADO'
            else 'FALHOU: o rollback deixou coisas escritas' end;
