// Prova LOCAL (PGlite, base em memória; nunca toca na produção) da migração
// 20261231173000_favor_agendado_chama_na_hora.sql.
//
//   npm i @electric-sql/pglite@0.2.17   (numa pasta à parte)
//   node supabase/tests/favor_agendado_chama_na_hora.mjs <pasta onde se instalou>
//
// Corre as funções de produção (conferidas por md5) antes e depois da migração.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pasta = resolve(process.argv[2] ?? '.');
const { PGlite } = await import(
  pathToFileURL(join(pasta, 'node_modules/@electric-sql/pglite/dist/index.js')));

const MIGRACAO = new URL(
  '../migrations/20261231173000_favor_agendado_chama_na_hora.sql', import.meta.url);
const sqlNovo = readFileSync(MIGRACAO, 'utf8').replace(/\r\n/g, '\n');

// A versão de produção obtém-se desfazendo só as linhas mudadas.
const troca = (s, de, para) => {
  if (s.split(de).length !== 2) throw new Error(`não encontrei uma só vez: ${de}`);
  return s.replace(de, () => para);
};
let sqlAntigo = sqlNovo;
sqlAntigo = troca(sqlAntigo, 'restaurant_id, service_type\n', 'restaurant_id\n');
sqlAntigo = troca(sqlAntigo,
  '  -- Favor agendado: chama à hora marcada, nunca antes (Danilo, 31/12/2026).\n' +
  "  if o.service_type = 'errand' then\n    return 0;\n  end if;\n", '');
sqlAntigo = troca(sqlAntigo, 'coalesce(x.scheduled_for, x.created_at) as conta_desde', 'x.created_at');
sqlAntigo = troca(sqlAntigo,
  "       and coalesce(x.scheduled_for, x.created_at) > now() - interval '6 hours'\n",
  "       and x.scheduled_for is null\n       and x.created_at > now() - interval '6 hours'\n");
sqlAntigo = troca(sqlAntigo, 'now() - o.conta_desde', 'now() - o.created_at');

const RETEM = `
declare
  v_ant integer;
  v_pronto timestamptz;
begin
  if new.status = 'callingDriver'
     and old.status in ('created', 'preparing')
     and new.scheduled_for is not null
     and not (coalesce(new.service_type, '') = 'restaurant' and coalesce(new.is_partner_store, false))
  then
    v_ant := public._agendado_minutos_antes(new.id);
    v_pronto := coalesce(new.ready_at_promised, new.scheduled_for);
    if now() < v_pronto - make_interval(mins => v_ant) then
      new.status := 'preparing';
    end if;
  end if;
  return new;
end;
`;
const DESPACHAR = `
declare
  v_o   record;
  v_n   integer := 0;
begin
  for v_o in
    select id, status
      from public.orders
     where status in ('created', 'preparing')
       and scheduled_for is not null
       and service_type in ('restaurant', 'storeShopping', 'errand')
       and not (service_type = 'restaurant' and coalesce(is_partner_store, false))
       and not public._loja_entrega_propria(restaurant_id)
       and assigned_driver_id is null
       and driver_id is null
       and (coalesce(payment_method, 'cash') = 'cash' or payment_status in ('paid', 'authorized'))
       and now() >= coalesce(ready_at_promised, scheduled_for)
                    - make_interval(mins => public._agendado_minutos_antes(id))
     order by scheduled_for
     limit 50
     for update skip locked
  loop
    begin
      perform set_config('app.order_transition_source', 'agendados_nao_parceiros_despachar', true);
      if v_o.status = 'created' then
        update public.orders set status = 'preparing' where id = v_o.id and status = 'created';
      end if;
      update public.orders set status = 'callingDriver' where id = v_o.id and status = 'preparing';
      v_n := v_n + 1;
    exception when others then
      insert into public.order_lifecycle_errors(order_id, component, error_message)
      values (v_o.id, 'agendados_nao_parceiros_despachar', sqlerrm);
    end;
  end loop;
  return v_n;
end;
`;

const db = new PGlite();
const um = async (sql) => Object.values((await db.query(sql)).rows[0])[0];
let falhas = 0;
const confere = (nome, veio, quero) => {
  const ok = JSON.stringify(veio) === JSON.stringify(quero);
  if (!ok) falhas++;
  console.log(`${ok ? 'OK   ' : 'FALHA'} ${nome}: ${JSON.stringify(veio)}` +
    (ok ? '' : ` (esperado ${JSON.stringify(quero)})`));
};

await db.exec(`
create table public.orders(
  id text primary key, service_type text, status text default 'preparing',
  scheduled_for timestamptz, ready_at_promised timestamptz, created_at timestamptz default now(),
  is_partner_store boolean, restaurant_id text, assigned_driver_id text, driver_id text,
  payment_method text default 'cash', payment_status text,
  pickup_lat float8, pickup_lng float8, dropoff_lat float8, dropoff_lng float8, distance_km float8,
  customer_name text, errand_description text, errand_location text, errand_speed text,
  is_test_order boolean);
create table public.drivers(id uuid, user_id uuid, name text, is_online boolean,
  approval_status text, deleted_at timestamptz, lat float8, lng float8, vehicle_type text);
create table public.restaurants(id text primary key, order_by_phone boolean, is_partner boolean,
  phone_prep_minutes int);
create table public.platform_settings(key text primary key, value jsonb);
create table public.favor_lembretes_enviados(order_id text, tipo text, primary key(order_id, tipo));
create table public.order_lifecycle_errors(order_id text, component text, error_message text);
create table public.avisos(para text, order_id text, titulo text);
create function public.get_setting(k text) returns jsonb language sql stable as
  $f$ select value from public.platform_settings where key = k $f$;
create function public._e_pedido_demo_loja(p text) returns boolean language sql as $f$ select false $f$;
create function public._loja_entrega_propria(p text) returns boolean language sql as $f$ select false $f$;
create function public._notify_driver_assigned_http(d text, o text, t text, a text, b text)
  returns void language sql as $f$ insert into public.avisos values ('estafeta', o, a) $f$;
create function public.notify_admin_urgent_push(t text, m text, k text, o text, j jsonb, u text)
  returns void language sql as $f$ insert into public.avisos values ('admin', o, m) $f$;
create function public.agendados_nao_parceiros_despachar() returns integer
  language plpgsql as $f$${DESPACHAR}$f$;
`);
await db.exec(sqlAntigo);
await db.exec(`create function public._orders_agendado_retem() returns trigger
  language plpgsql as $f$${RETEM}$f$;
create trigger retem before update on public.orders
  for each row execute function public._orders_agendado_retem();`);

const md5Prod = {
  _agendado_minutos_antes: '8ffb21f4227168133202227ece176f33',
  favor_lembretes_tick: '0f71b221751312e2c782aae7908c34eb',
  _orders_agendado_retem: '5228819461bdcd4b2883568f518ee749',
  agendados_nao_parceiros_despachar: '175c38c31ddb2c30b329049bd4a050cb',
};
for (const [nome, md5] of Object.entries(md5Prod)) {
  const src = await um(`select prosrc from pg_proc where proname = '${nome}'`);
  confere(`${nome} igual à produção`, createHash('md5').update(src).digest('hex'), md5);
}

const estado = (id) => um(`select status from public.orders where id = '${id}'`);
const chamar = (id) => db.exec(`update public.orders set status = 'callingDriver' where id = '${id}'`);
const tick = () => um('select public.agendados_nao_parceiros_despachar()');
const semear = () => db.exec(`
delete from public.orders; delete from public.avisos; delete from public.favor_lembretes_enviados;
insert into public.orders(id, service_type, scheduled_for, distance_km) values
  ('favor-daqui-10', 'errand', now() + interval '10 minutes', 2),
  ('favor-na-hora',  'errand', now(), 2),
  ('favor-agora',    'errand', null, 2),
  ('mercado-daqui-10', 'storeShopping', now() + interval '10 minutes', 2),
  ('mercado-daqui-90', 'storeShopping', now() + interval '90 minutes', 2);`);

console.log('\n--- como está hoje em produção');
await semear();
await tick();
confere('Favor marcado para daqui a 10 min chama cedo (o erro)', await estado('favor-daqui-10'), 'callingDriver');
const minutosMercado = await um(`select public._agendado_minutos_antes('mercado-daqui-90')`);

console.log('\n--- com a migração');
await db.exec(sqlNovo);
await semear();
await chamar('favor-daqui-10');
confere('Favor antes da hora: um pedido de chamar é travado', await estado('favor-daqui-10'), 'preparing');
await tick();
confere('Favor antes da hora: o relógio não o chama', await estado('favor-daqui-10'), 'preparing');
confere('Favor à hora marcada: o relógio chama', await estado('favor-na-hora'), 'callingDriver');
await db.exec(`update public.orders set scheduled_for = now() where id = 'favor-daqui-10'`);
await tick();
confere('o mesmo Favor, chegada a hora, chama', await estado('favor-daqui-10'), 'callingDriver');
await chamar('favor-agora');
confere('Favor "Agora" chama logo', await estado('favor-agora'), 'callingDriver');
confere('mercado: a antecedência não mudou', await um(`select public._agendado_minutos_antes('mercado-daqui-90')`), minutosMercado);
confere('mercado daqui a 10 min continua a chamar antes', await estado('mercado-daqui-10'), 'callingDriver');
confere('mercado daqui a 90 min continua parado', await estado('mercado-daqui-90'), 'preparing');
confere('sem erros do relógio', await um('select count(*)::int from public.order_lifecycle_errors'), 0);

console.log('\n--- lembretes');
const est = '11111111-1111-1111-1111-111111111111';
const semearLembretes = () => db.exec(`
delete from public.orders; delete from public.avisos; delete from public.favor_lembretes_enviados;
insert into public.orders(id, service_type, status, scheduled_for, created_at, assigned_driver_id) values
  ('ag-antes',  'errand', 'preparing', now() + interval '1 hour', now() - interval '5 hours', null),
  ('ag-125',    'errand', 'driverAccepted', now() - interval '125 minutes', now() - interval '20 hours', '${est}'),
  ('ag-155',    'errand', 'callingDriver', now() - interval '155 minutes', now() - interval '20 hours', null),
  ('ag-velho',  'errand', 'driverAccepted', now() - interval '7 hours', now() - interval '9 hours', '${est}'),
  ('sem-125',   'errand', 'driverAccepted', null, now() - interval '125 minutes', '${est}'),
  ('sem-novo',  'errand', 'driverAccepted', null, now() - interval '30 minutes', '${est}');`);
const avisos = async () => (await db.query('select para, order_id from public.avisos order by 2, 1')).rows
  .map((l) => `${l.order_id}>${l.para}`);
await db.exec(sqlAntigo);
await semearLembretes();
await um('select public.favor_lembretes_tick()');
confere('hoje: só o Favor sem hora recebe lembrete', await avisos(), ['sem-125>estafeta']);
await db.exec(sqlNovo);
await semearLembretes();
await um('select public.favor_lembretes_tick()');
confere('com a migração', await avisos(), ['ag-125>estafeta', 'ag-155>admin', 'sem-125>estafeta']);
await um('select public.favor_lembretes_tick()');
confere('segunda volta não repete', (await avisos()).length, 3);
console.log((await db.query('select titulo from public.avisos order by order_id')).rows);

console.log(falhas ? `\n${falhas} FALHA(S)` : '\nTUDO CERTO');
process.exit(falhas ? 1 : 0);
