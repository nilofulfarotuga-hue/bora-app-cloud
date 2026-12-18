// Prova em PGlite 0.2.17 da PROPOSTA-aviso-loja-so-apos-pagamento.sql (regra do Danilo, 18/12/2026).
//   node prova_pglite.mjs <caminho do PGlite: pasta com node_modules> [saida.json]
// Monta um mini-esquema com as mesmas colunas/funções que a produção usa, põe a versão ANTIGA do reaviso e do
// aviso ao admin, mostra o erro (MB WAY pending toca), aplica a proposta e prova os cenários (a)-(c).
import { readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(path.join(process.argv[2] ?? '/tmp/pglite-aviso', 'x.js'));
const { PGlite } = require('@electric-sql/pglite');
const proposta = readFileSync(path.join(aqui, 'PROPOSTA-aviso-loja-so-apos-pagamento.sql'), 'utf8');

const db = new PGlite();
const res = [];
let falhas = 0;
const prova = (nome, ok, extra = '') => { res.push({ nome, ok, extra }); if (!ok) falhas++; console.log(`${ok ? 'OK  ' : 'FALHOU'} ${nome} ${extra}`); };
const um = async (sql, p) => (await db.query(sql, p)).rows[0];
const n = async (sql) => Number((await um(sql)).c);

await db.exec(`
create role anon; create role authenticated; create role service_role;
create schema net; create schema vault;
create table net_log (kind text, url text, body jsonb, at timestamptz default now());
create function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds int) returns bigint language sql
  as $$ insert into public.net_log(kind, url, body) values ('post', url, body) returning 1::bigint $$;
create function net.http_get(url text, timeout_milliseconds int) returns bigint language sql
  as $$ insert into public.net_log(kind, url) values ('get', url) returning 1::bigint $$;
create table vault.decrypted_secrets (name text, decrypted_secret text);
insert into vault.decrypted_secrets values ('project_url','https://x.supabase.co'), ('service_role_key','k');
create table restaurants (id text primary key, name text, user_ uuid, user_id uuid, alert_call_webhook_url text, order_by_phone boolean default false);
create table orders (id text primary key, restaurant_id text, status text default 'created', payment_method text, payment_status text,
  created_at timestamptz default now(), scheduled_for timestamptz, is_test_order boolean default false, final_total numeric, price numeric,
  order_type text, service_type text, customer_name text, client_phone text);
create table partner_push_tokens (partner_id uuid, active boolean);
create table partner_order_alert_pings (order_id text primary key, restaurant_id text, pings int not null default 0, last_ping_at timestamptz,
  calls int not null default 0, last_call_at timestamptz);
create table loja_entrega_semanal (restaurant_id text, ligado boolean);
create table admin_log (kind text, order_id text, texto text, at timestamptz default now());
create function _e_pedido_demo_loja(t text) returns boolean language sql as $$ select false $$;
create function _alerta_txt_pedido(o orders) returns text language sql as $$ select 'PEDIDO NOVO #' || left(o.id, 8) $$;
create function _alerta_morada(o orders) returns text language sql as $$ select null::text $$;
create function notify_admin_urgent_push(a text, b text, c text, d text, e jsonb, f text) returns void language sql
  as $$ insert into public.admin_log(kind, order_id, texto) values ('push', d, b) $$;
create function _telegram_admin(t text) returns void language sql as $$ insert into public.admin_log(kind, texto) values ('telegram', t) $$;
insert into restaurants values ('r1','Loja Demo','11111111-1111-1111-1111-111111111111',null,'https://hook.example/ligar',false),
                               ('r2','Loja Telefone','22222222-2222-2222-2222-222222222222',null,null,true);
insert into partner_push_tokens values ('11111111-1111-1111-1111-111111111111', true), ('22222222-2222-2222-2222-222222222222', true);

-- ===== VERSAO ANTIGA (copiada de producao a 18/12/2026) =====
create function partner_reavisar_pedidos_por_aceitar() returns integer language plpgsql security definer set search_path to 'public' as $f$
declare v_url text; v_key text; r record; n integer := 0;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key';
  if v_url is null or v_key is null then return 0; end if;
  for r in select o.id, o.restaurant_id from orders o join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created' and o.created_at > now() - interval '15 minutes' and o.created_at < now() - interval '5 seconds'
       and (o.scheduled_for is null or exists (select 1 from loja_entrega_semanal c where c.restaurant_id = o.restaurant_id and c.ligado))
       and exists (select 1 from partner_push_tokens p where p.partner_id = coalesce(rs.user_, rs.user_id) and p.active)
       and not exists (select 1 from partner_order_alert_pings g where g.order_id = o.id and (g.last_ping_at > now() - interval '4 seconds' or g.pings >= 180))
     limit 20
  loop
    begin
      perform net.http_post(url := v_url || '/functions/v1/notify-partner', headers := jsonb_build_object('Authorization','Bearer ' || v_key),
        body := jsonb_build_object('restaurantId', r.restaurant_id, 'orderId', r.id, 'kind', 'new_order'), timeout_milliseconds := 5000);
      insert into partner_order_alert_pings (order_id, restaurant_id, pings, last_ping_at) values (r.id, r.restaurant_id, 1, now())
      on conflict (order_id) do update set pings = partner_order_alert_pings.pings + 1, last_ping_at = now();
      n := n + 1;
    exception when others then raise notice 'partner_reavisar: %', sqlerrm; end;
  end loop;
  for r in select o.id, o.restaurant_id, rs.alert_call_webhook_url as hook from orders o join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created' and o.created_at > now() - interval '15 minutes' and o.created_at < now() - interval '60 seconds'
       and (o.scheduled_for is null or exists (select 1 from loja_entrega_semanal c where c.restaurant_id = o.restaurant_id and c.ligado))
       and coalesce(rs.alert_call_webhook_url, '') <> ''
       and not exists (select 1 from partner_order_alert_pings g where g.order_id = o.id and (g.last_call_at > now() - interval '3 minutes' or g.calls >= 4))
     limit 5
  loop
    begin
      perform net.http_get(url := r.hook, timeout_milliseconds := 5000);
      insert into partner_order_alert_pings (order_id, restaurant_id, calls, last_call_at) values (r.id, r.restaurant_id, 1, now())
      on conflict (order_id) do update set calls = partner_order_alert_pings.calls + 1, last_call_at = now();
    exception when others then raise notice 'partner_chamada: %', sqlerrm; end;
  end loop;
  return n;
end $f$;
create function notify_new_order_admin() returns trigger language plpgsql security definer set search_path to 'public' as $f$
declare v_resumo text; v_espera_pagamento boolean := false;
begin
  if coalesce(new.is_test_order, false) and public._e_pedido_demo_loja(new.id) then return new; end if;
  v_resumo := public._alerta_txt_pedido(new);
  perform public.notify_admin_urgent_push('new_order', v_resumo, 'order', new.id, '{}'::jsonb, '/admin/orders');
  select coalesce(r.order_by_phone, false) and lower(coalesce(new.payment_method, '')) in ('card', 'mbway') and coalesce(new.payment_status, '') <> 'paid'
    into v_espera_pagamento from public.restaurants r where r.id = new.restaurant_id;
  if not coalesce(v_espera_pagamento, false) then perform public._telegram_admin(left(v_resumo, 4000)); end if;
  return new;
end $f$;
create trigger trg_notify_new_order_admin after insert on orders for each row execute function notify_new_order_admin();
`);

const novo = async (id, rest, metodo, estado, idade = 20) =>
  db.query(`insert into orders (id, restaurant_id, payment_method, payment_status, created_at) values ($1,$2,$3,$4, now() - ($5 || ' seconds')::interval)`, [id, rest, metodo, estado, String(idade)]);
const limpar = async () => { await db.exec(`truncate net_log, admin_log, partner_order_alert_pings; delete from orders;`); };
const avisos = async (id) => ({
  push: await n(`select count(*) c from net_log where kind='post' and body->>'orderId'='${id}'`),
  chamadas: await n(`select count(*) c from net_log where kind='get'`),
  pings: await n(`select count(*) c from partner_order_alert_pings where order_id='${id}'`),
  adminPush: await n(`select count(*) c from admin_log where kind='push' and order_id='${id}'`),
  adminTelegram: await n(`select count(*) c from admin_log where kind='telegram'`),
});

// ---- ANTES: a falha reproduzida ----
await novo('antes-mbway', 'r1', 'mbway', 'pending', 90);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
let a = await avisos('antes-mbway');
prova('ANTES (erro reproduzido): MB WAY pending já tocou a loja', a.push === 1 && a.chamadas === 1 && a.adminPush === 1 && a.adminTelegram === 1, JSON.stringify(a));
await limpar();

// ---- aplica a proposta ----
await db.exec(proposta);
prova('migração aplica sem erro', true);
prova('backup das 2 funções antigas guardado', (await n(`select count(*) c from bkp_fn_aviso_loja_20261218`)) === 2);
prova('backup tem a versão antiga (sem _loja_pode_ser_avisada)', (await n(`select count(*) c from bkp_fn_aviso_loja_20261218 where def not ilike '%_loja_pode_ser_avisada%'`)) === 2);

// (a) MB WAY pendente: nada de nada
await novo('a-mbway-pend', 'r1', 'mbway', 'pending', 90);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
a = await avisos('a-mbway-pend');
prova('(a) MB WAY pending: 0 push, 0 chamada, 0 ping, 0 aviso admin (push+Telegram)', a.push + a.chamadas + a.pings + a.adminPush + a.adminTelegram === 0, JSON.stringify(a));
for (const est of ['requires_action', 'processing', 'failed', 'cancelled_no_charge']) {
  await db.query(`update orders set payment_status=$1 where id='a-mbway-pend'`, [est]);
  await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
  a = await avisos('a-mbway-pend');
  prova(`(a) estado ${est}: continua calado`, a.push + a.chamadas + a.pings + a.adminPush === 0, JSON.stringify(a));
}
await db.query(`update orders set payment_status='pending' where id='a-mbway-pend'`);

// (b) passa a paid: toca uma vez; o admin é avisado uma vez
await db.query(`update orders set payment_status='paid' where id='a-mbway-pend'`);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
a = await avisos('a-mbway-pend');
prova('(b) MB WAY pending -> paid: push da loja sai no ciclo seguinte (1 push, 1 ping, 1 chamada)', a.push === 1 && a.pings === 1 && a.chamadas === 1, JSON.stringify(a));
prova('(b) aviso do admin: 1 push + 1 Telegram, só agora', a.adminPush === 1 && a.adminTelegram === 1, JSON.stringify(a));
await db.query(`update orders set payment_status='authorized' where id='a-mbway-pend'`);
await db.query(`update orders set payment_status='paid' where id='a-mbway-pend'`);
a = await avisos('a-mbway-pend');
prova('(b) paid <-> authorized não repete o aviso do admin', a.adminPush === 1 && a.adminTelegram === 1, JSON.stringify(a));
await limpar();

// cartão: pending -> authorized (reservado) toca; failed -> paid avisa uma vez
await novo('b-card', 'r1', 'card', 'pending', 30);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
a = await avisos('b-card');
prova('cartão pending: calado', a.push + a.adminPush === 0, JSON.stringify(a));
await db.query(`update orders set payment_status='failed' where id='b-card'`);
await db.query(`update orders set payment_status='authorized' where id='b-card'`);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
a = await avisos('b-card');
prova('cartão failed -> authorized (reservado): toca 1 vez e admin 1 vez', a.push === 1 && a.adminPush === 1, JSON.stringify(a));
await limpar();

// (c) dinheiro: toca logo, mesmo pending; admin avisado na criação
await novo('c-cash', 'r1', 'cash', 'pending', 90);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
a = await avisos('c-cash');
prova('(c) dinheiro pending: push + chamada + ping + admin push e Telegram logo', a.push === 1 && a.chamadas === 1 && a.pings === 1 && a.adminPush === 1 && a.adminTelegram === 1, JSON.stringify(a));
await db.query(`update orders set payment_status='paid' where id='c-cash'`);
a = await avisos('c-cash');
prova('(c) dinheiro depois marcado pago: admin não é avisado outra vez', a.adminPush === 1, JSON.stringify(a));
await limpar();

// pedido que nasce pago (carteira/cartão): admin avisado na criação, uma vez
await novo('d-born-paid', 'r1', 'card', 'paid', 30);
await db.query(`update orders set payment_status='authorized' where id='d-born-paid'`);
a = await avisos('d-born-paid');
prova('nasce pago: admin avisado 1 vez na criação e nunca mais', a.adminPush === 1 && a.adminTelegram === 1, JSON.stringify(a));
await limpar();

// order_by_phone: pending silencioso; ao pagar o admin recebe o push mas o Telegram fica para o aviso "PAGO" próprio
await novo('e-phone', 'r2', 'mbway', 'pending', 30);
a = await avisos('e-phone');
prova('order_by_phone MB WAY pending: nenhum aviso', a.adminPush + a.adminTelegram === 0, JSON.stringify(a));
await db.query(`update orders set payment_status='paid' where id='e-phone'`);
a = await avisos('e-phone');
prova('order_by_phone ao pagar: push admin sim, Telegram suprimido (como antes)', a.adminPush === 1 && a.adminTelegram === 0, JSON.stringify(a));
await limpar();

// pedido cancelado antes de pagar não avisa quando o webhook atrasado marca paid
await novo('f-cancel', 'r1', 'mbway', 'pending', 30);
await db.query(`update orders set status='cancelled' where id='f-cancel'`);
await db.query(`update orders set payment_status='paid' where id='f-cancel'`);
a = await avisos('f-cancel');
prova('cancelado antes de pagar: sem aviso ao admin', a.adminPush === 0, JSON.stringify(a));

// o ritmo e os limites não mudaram: 2 ciclos seguidos a <4 s não repetem o push
await limpar();
await novo('g-ritmo', 'r1', 'cash', 'pending', 30);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
await db.query(`select partner_reavisar_pedidos_por_aceitar()`);
a = await avisos('g-ritmo');
prova('ritmo igual: segundo ciclo imediato não repete o push (limite de 4 s)', a.push === 1, JSON.stringify(a));

// permissões: a regra não fica aberta a anon/authenticated
const perm = await um(`select has_function_privilege('anon','_loja_pode_ser_avisada(orders)','execute') a, has_function_privilege('authenticated','_loja_pode_ser_avisada(orders)','execute') b, has_function_privilege('service_role','_loja_pode_ser_avisada(orders)','execute') c`);
prova('_loja_pode_ser_avisada fechada a anon/authenticated, aberta ao service_role', !perm.a && !perm.b && perm.c, JSON.stringify(perm));

writeFileSync(process.argv[3] ?? path.join(aqui, 'prova_pglite.json'), JSON.stringify({ falhas, total: res.length, res }, null, 2));
console.log(`\n${res.length - falhas}/${res.length} provas OK`);
process.exit(falhas ? 1 : 0);
