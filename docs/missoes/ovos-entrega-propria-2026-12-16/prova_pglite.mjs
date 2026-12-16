// Prova da migração 20261216130000_entrega_propria_fluxo_avisos num Postgres em memória (PGlite 0.2.17).
// Uso: node prova_pglite.mjs <pasta node_modules> base_de_prova.sql ../../../supabase/migrations/20261216130000_entrega_propria_fluxo_avisos_2026_12_16.sql
// Sai com código 1 se alguma verificação falhar. Nada toca em produção.
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [, , modDir, baseSql, migSql] = process.argv;
const { PGlite } = await import(pathToFileURL(path.join(modDir, '@electric-sql/pglite/dist/index.js')).href);
const db = new PGlite();

const DONO = '11111111-1111-1111-1111-111111111111';   // Danilo, dono dos Ovos
const CLI = '22222222-2222-2222-2222-222222222222';
const OUTRO = '44444444-4444-4444-4444-444444444444'; // dono de outra loja
const ADM = '33333333-3333-3333-3333-333333333333';
const ESTRANHO = '55555555-5555-5555-5555-555555555555';

await db.exec(fs.readFileSync(baseSql, 'utf8'));
await db.exec(`
insert into auth.users values ('${DONO}', 'danilo@x.pt'), ('${ADM}', 'admin@x.pt');
insert into public.users values ('${DONO}', 'Danilo', 'danilo@x.pt', '937'), ('${CLI}', 'Ines', 'ines@x.pt', '926'), ('${ADM}', 'Admin', 'admin@x.pt', null);
insert into public.restaurants (id, name, address, lat, lng, user_id, user_, entrega_propria) values
  ('ovos-frescos-guarda', 'Ovos Fulfaro', 'Rua do Torreão 14, 6300-610 Guarda', 40.5373, -7.2676, '${DONO}', '${DONO}', true),
  ('boom-burger', 'Boom! Burger', 'Rua X, Guarda', 40.53, -7.26, '${OUTRO}', '${OUTRO}', false);
insert into public.orders (id, user_id, restaurant_id, status, scheduled_for, payment_method, customer_name, client_phone, dropoff_address, dropoff_street, items, total, customer_total, price, cash_total_due, vendor_name) values
  ('ovo-14', '${CLI}', 'ovos-frescos-guarda', 'preparing', '2026-12-16 14:00:00+00', 'cash', 'Ines Monteiro', '+351926187750',
   'Rua dos Amores B1, Guarda, Portugal, b1 reschao esq', 'Rua dos Amores B1, Guarda, Portugal, b1 reschao esq',
   '[{"name":"Ovos grandes (classe L) — 60 ovos","quantity":1,"price":14.9}]', 15.89, 15.89, 15.89, 15.89, 'Ovos Fulfaro'),
  ('ovo-15', '${CLI}', 'ovos-frescos-guarda', 'preparing', '2026-12-16 15:00:00+00', 'cash', 'Maria', '+351911111111',
   'Rua do Comércio 5, Guarda', 'Rua do Comércio 5, Guarda', '[]', 15.89, 15.89, 15.89, 15.89, 'Ovos Fulfaro'),
  ('ovo-cartao', '${CLI}', 'ovos-frescos-guarda', 'preparing', '2026-12-16 18:30:00+00', 'card', 'Zé', '+351922222222',
   'Rua Nova 1, Guarda', 'Rua Nova 1, Guarda', '[]', 15.89, 15.89, 15.89, null, 'Ovos Fulfaro'),
  ('boom-1', '${CLI}', 'boom-burger', 'preparing', null, 'cash', 'Edgar', '+351933333333', 'Hospital, Guarda', 'Hospital, Guarda', '[]', 34.37, 34.37, 34.37, 34.37, 'Boom! Burger');
update public.orders set payment_status = 'pending' where id = 'ovo-cartao';
`);

// A migração, secção a secção (os marcadores "-- ── N)"), sem GRANT/REVOKE/NOTIFY (não há papéis no PGlite).
let sql = fs.readFileSync(migSql, 'utf8');
sql = sql.replace(/^\s*REVOKE[^;]*;/gm, '').replace(/^\s*GRANT[^;]*;/gm, '').replace(/^NOTIFY[^;]*;/gm, '');
const seccoes = sql.split(/^-- ── /m);
for (let i = 1; i < seccoes.length; i++) await db.exec('-- ' + seccoes[i]);

const q = async (s) => (await db.query(s)).rows;
const as = async (uid) => db.exec(`select set_config('t.uid','${uid ?? ''}',false)`);
const out = [];
const ok = (n, c, extra = '') => { out.push((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  <- ' + extra)); if (!c) process.exitCode = 1; };
const estado = async (id) => (await q(`select status, assigned_driver_id, driver_id, payment_status, delivered_at from public.orders where id = '${id}'`))[0];
const erro = async (s) => { try { await q(s); return ''; } catch (e) { return e.message; } };

// ── A) o gatilho desfaz qualquer tentativa de chamar estafeta numa loja de entrega própria ──
await as(null);
await q(`update public.orders set status = 'callingDriver' where id = 'ovo-14'`);
let e = await estado('ovo-14');
ok('UPDATE para callingDriver fica em preparing', e.status === 'preparing', JSON.stringify(e));
ok('o despacho nunca foi chamado para o pedido dos Ovos', (await q(`select count(*)::int n from public.despacho_chamadas where order_id = 'ovo-14'`))[0].n === 0);
let logs = await q(`select component, error_message from public.order_lifecycle_errors where order_id = 'ovo-14'`);
ok('fica registado em order_lifecycle_errors (entrega_propria_guarda)', logs.length === 1 && logs[0].component === 'entrega_propria_guarda' && logs[0].error_message.includes('callingDriver'), JSON.stringify(logs));
await q(`update public.orders set assigned_driver_id = '${OUTRO}', current_driver_offer_id = '${OUTRO}' where id = 'ovo-14'`);
e = await estado('ovo-14');
ok('dar um estafeta ao pedido (reatribuição, oferta) fica a NULL', e.assigned_driver_id === null, JSON.stringify(e));
ok('pedido novo já a chamar estafeta nasce em created', (await q(`insert into public.orders (id, user_id, restaurant_id, status, scheduled_for) values ('ovo-novo', '${CLI}', 'ovos-frescos-guarda', 'callingDriver', '2026-12-17 10:30:00+00') returning status`))[0].status === 'created');

// ── B) as funções respondem com erro claro ──
await as(DONO);
let r = (await q(`select public.partner_mark_ready('ovo-14') j`))[0].j;
ok('partner_mark_ready (marcar pronto → chamar estafeta) → entrega_propria', r.ok === false && r.error === 'entrega_propria', JSON.stringify(r));
r = (await q(`select public.partner_chamar_estafeta('ovos-frescos-guarda', '[]'::jsonb, 'x', 'y', 'Rua Z') j`))[0].j;
ok('partner_chamar_estafeta (ecrã Chamar estafeta) → entrega_propria', r.error === 'entrega_propria', JSON.stringify(r));
await as(ADM);
await q(`insert into public.encomendas_telefone (order_id, restaurant_id) values ('ovo-15', 'ovos-frescos-guarda')`);
r = (await q(`select public.admin_chamar_estafeta_ja('ovo-15') j`))[0].j;
ok('admin_chamar_estafeta_ja → loja_entrega_propria', r.ok === false && r.motivo === 'loja_entrega_propria', JSON.stringify(r));
await as(null);
await q(`select public.agendados_nao_parceiros_despachar()`);
ok('agendados_nao_parceiros_despachar não mexe nos Ovos', (await estado('ovo-14')).status === 'preparing' && (await estado('ovo-15')).status === 'preparing');

// ── C) as outras lojas continuam iguais ──
await q(`update public.orders set status = 'callingDriver' where id = 'boom-1'`);
ok('Boom! Burger: callingDriver passa e o despacho é chamado', (await estado('boom-1')).status === 'callingDriver' && (await q(`select count(*)::int n from public.despacho_chamadas where order_id = 'boom-1'`))[0].n === 1);
let msg = await erro(`update public.orders set status = 'onTheWay' where id = 'boom-1'`);
ok('Boom! Burger: onTheWay sem estafeta continua proibido (guarda intacto)', msg.includes('order_driver_required'), msg);

// ── D) o dono avança o pedido: a caminho → entregue, sem estafeta, dinheiro recebido ──
await as(ESTRANHO);
r = (await q(`select public.entrega_propria_marcar('ovo-14', 'a_caminho') j`))[0].j;
ok('estranho não marca (forbidden)', r.ok === false && r.error === 'forbidden', JSON.stringify(r));
await as(DONO);
r = (await q(`select public.entrega_propria_marcar('ovo-14', 'a_caminho') j`))[0].j;
e = await estado('ovo-14');
ok('dono: a_caminho → onTheWay sem estafeta', r.ok === true && e.status === 'onTheWay' && e.assigned_driver_id === null && e.driver_id === null, JSON.stringify({ r, e }));
let push = await q(`select body from public.net_chamadas where url like '%notify-client' and body->>'orderId' = 'ovo-14' order by id`);
ok('UM push ao cliente, assinado Bora: "A tua encomenda de ovos está a caminho." (e o gatilho geral não duplica)',
   push.length === 1 && push[0].body.type === 'entrega_propria_saiu' && push[0].body.title === 'Bora' && push[0].body.body === 'A tua encomenda de ovos está a caminho.', JSON.stringify(push));
// Adendo 16/12 11:13: dois pedidos na mesma janela (ovo-14 e ovo-15, Tarde) — só o carregado muda e só esse cliente é avisado.
ok('o outro pedido da mesma janela (ovo-15) fica em preparing e sem nenhum push', (await estado('ovo-15')).status === 'preparing' &&
   (await q(`select count(*)::int n from public.net_chamadas where url like '%notify-client' and body->>'orderId' = 'ovo-15'`))[0].n === 0);
// Posição ao vivo de quem entrega: só o dono/admin, só a caminho, só até 90 min; vai para orders.driver_lat/lng (o que o mapa do cliente lê).
r = (await q(`select public.entrega_propria_posicao('ovo-14', 40.54, -7.27) j`))[0].j;
let pos = (await q(`select driver_lat, driver_lng from public.orders where id = 'ovo-14'`))[0];
ok('dono envia a posição do telemóvel → orders.driver_lat/lng', r.ok === true && Number(pos.driver_lat) === 40.54 && Number(pos.driver_lng) === -7.27, JSON.stringify({ r, pos }));
ok('a posição não deu estafeta ao pedido nem mudou o estado', (await estado('ovo-14')).assigned_driver_id === null && (await estado('ovo-14')).status === 'onTheWay');
r = (await q(`select public.entrega_propria_posicao('ovo-15', 40.54, -7.27) j`))[0].j;
ok('posição para o pedido que ainda não saiu → estado_invalido (o outro cliente não vê mapa a mexer)', r.ok === false && r.error === 'estado_invalido', JSON.stringify(r));
await as(ESTRANHO);
r = (await q(`select public.entrega_propria_posicao('ovo-14', 1, 1) j`))[0].j;
ok('estranho não envia posição (forbidden)', r.error === 'forbidden', JSON.stringify(r));
await as(DONO);
r = (await q(`select public.entrega_propria_posicao('ovo-14', 95, 0) j`))[0].j;
ok('coordenada impossível é recusada', r.error === 'posicao_invalida', JSON.stringify(r));
await db.exec(`update public.orders set status_updated_at = now() - interval '91 minutes' where id = 'ovo-14'`);
r = (await q(`select public.entrega_propria_posicao('ovo-14', 40.55, -7.28) j`))[0].j;
ok('passados 90 min a partilha expira (expirou) e a posição não muda', r.error === 'expirou' && Number((await q(`select driver_lat from public.orders where id = 'ovo-14'`))[0].driver_lat) === 40.54, JSON.stringify(r));
await db.exec(`update public.orders set status_updated_at = now() where id = 'ovo-14'`);
ok('o sininho dentro da app recebeu o mesmo aviso', (await q(`select count(*)::int n from public.avisos_in_app where related_id = 'ovo-14' and kind = 'entrega_propria_saiu'`))[0].n === 1);
r = (await q(`select public.entrega_propria_marcar('ovo-14', 'entregue') j`))[0].j;
e = await estado('ovo-14');
ok('dono: entregue → delivered, dinheiro fica pago, delivered_at preenchido', r.ok === true && e.status === 'delivered' && e.payment_status === 'paid' && e.delivered_at !== null, JSON.stringify({ r, e }));
r = (await q(`select public.entrega_propria_posicao('ovo-14', 40.56, -7.29) j`))[0].j;
ok('depois de "Entregue" a posição já não entra (estado_invalido)', r.error === 'estado_invalido', JSON.stringify(r));
r = (await q(`select public.entrega_propria_marcar('ovo-14', 'entregue') j`))[0].j;
ok('entregue outra vez é idempotente', r.ok === true && r.idempotent === true, JSON.stringify(r));
ok('histórico: 2 linhas no admin_audit_log (a_caminho, entregue) pelo dono', (await q(`select count(*)::int n from public.admin_audit_log where entity_id_text = 'ovo-14' and action like 'entrega_propria_%'`))[0].n === 2);
r = (await q(`select public.entrega_propria_marcar('ovo-cartao', 'a_caminho') j`))[0].j;
ok('pago na app sem confirmação não avança (pagamento_por_confirmar)', r.ok === false && r.error === 'pagamento_por_confirmar', JSON.stringify(r));
await as(ADM);
r = (await q(`select public.entrega_propria_marcar('ovo-15', 'entregue') j`))[0].j;
e = await estado('ovo-15');
ok('admin: entregue direto de preparing → delivered', r.ok === true && e.status === 'delivered' && e.payment_status === 'paid', JSON.stringify({ r, e }));
await as(OUTRO);
r = (await q(`select public.entrega_propria_marcar('boom-1', 'entregue') j`))[0].j;
ok('loja sem entrega própria não usa este caminho (nao_e_entrega_propria)', r.error === 'nao_e_entrega_propria', JSON.stringify(r));

// ── E) o aviso por horário (30 min antes, uma vez só, só com pedidos) ──
await as(null);
// repor o ovo-14 e ovo-15 como por entregar para contar a tarde
await db.exec(`update public.orders set status = 'preparing', delivered_at = null, payment_status = 'pending' where id in ('ovo-14', 'ovo-15')`);
let n = (await q(`select public.entrega_propria_avisos_cron('2026-12-16 13:00:00+00') n`))[0].n;
ok('às 13:00 (mais de 30 min antes das 14h) não envia', n === 0, String(n));
n = (await q(`select public.entrega_propria_avisos_cron('2026-12-16 13:40:00+00') n`))[0].n;
let av = await q(`select * from public.entrega_propria_avisos where restaurant_id = 'ovos-frescos-guarda' order by id`);
ok('às 13:40 envia 1 aviso da tarde', n === 1 && av.length === 1 && av[0].janela_inicio === '14:00:00', JSON.stringify(av));
ok('texto: "Ovos Fulfaro — Tarde 14h–16h: 2 entregas: Rua dos Amores B1, Rua do Comércio 5"', av[0].titulo === 'Ovos Fulfaro — Tarde 14h–16h' && av[0].texto === '2 entregas: Rua dos Amores B1, Rua do Comércio 5', JSON.stringify(av[0]));
let tg = await q(`select origem, nivel, texto from public.porteiro_entrada`);
ok('Telegram ao Danilo pela fila do porteiro', tg.length === 1 && tg[0].origem === 'entrega-propria' && tg[0].texto === 'Ovos Fulfaro — Tarde 14h–16h: 2 entregas: Rua dos Amores B1, Rua do Comércio 5', JSON.stringify(tg));
let pp = await q(`select body from public.net_chamadas where url like '%notify-partner'`);
ok('push à loja (notify-partner) com o mesmo texto', pp.length === 1 && pp[0].body.restaurantId === 'ovos-frescos-guarda' && pp[0].body.customBody === '2 entregas: Rua dos Amores B1, Rua do Comércio 5', JSON.stringify(pp));
n = (await q(`select public.entrega_propria_avisos_cron('2026-12-16 13:45:00+00') n`))[0].n;
ok('5 minutos depois não repete', n === 0 && (await q(`select count(*)::int c from public.porteiro_entrada`))[0].c === 1);
n = (await q(`select public.entrega_propria_avisos_cron('2026-12-16 09:40:00+00') n`))[0].n;
ok('manhã sem pedidos: nada', n === 0);
n = (await q(`select public.entrega_propria_avisos_cron('2026-12-16 17:35:00+00') n`))[0].n;
av = await q(`select texto from public.entrega_propria_avisos where janela_inicio = '18:00:00'`);
ok('noite: 1 entrega (o do cartão) com a rua certa', n === 1 && av.length === 1 && av[0].texto === '1 entrega: Rua Nova 1', JSON.stringify(av));
ok('o cron ficou agendado de 5 em 5 min', (await q(`select schedule from cron.job where jobname = 'entrega-propria-avisos'`))[0]?.schedule === '*/5 * * * *');

// ── F) o painel ──
await as(ADM);
let painel = (await q(`select public.admin_entregas_proprias(2) j`))[0].j;
let p14 = painel.pedidos.find((p) => p.id === 'ovo-14');
ok('admin_entregas_proprias: loja com 3 horários', painel.lojas.length === 1 && painel.lojas[0].janelas.length === 3 && painel.lojas[0].janelas[1].inicio === '14:00');
ok('pedido das 14h com janela Tarde 14:00–16:00, cliente, telefone, morada e quanto cobrar', p14 && p14.janela.nome === 'Tarde' && p14.janela.inicio === '14:00' && p14.janela.fim === '16:00' && p14.customer_name === 'Ines Monteiro' && p14.client_phone === '+351926187750' && p14.dropoff_address.startsWith('Rua dos Amores B1') && Number(p14.cash_total_due) === 15.89, JSON.stringify(p14));
ok('o pedido novo de amanhã (10:30) entra com janela Manhã', painel.pedidos.some((p) => p.id === 'ovo-novo' && p.janela.nome === 'Manhã'));
ok('avisos de hoje aparecem', painel.avisos.length === 2);
await as(ESTRANHO);
painel = (await q(`select public.admin_entregas_proprias(2) j`))[0].j;
ok('estranho vê tudo vazio', painel.lojas.length === 0 && painel.pedidos.length === 0);
await as(DONO);
painel = (await q(`select public.admin_entregas_proprias(2) j`))[0].j;
ok('o dono da loja vê a sua loja (para a app do parceiro)', painel.lojas.length === 1 && painel.pedidos.length >= 3);

// ── G) as versões antigas ficaram guardadas ──
ok('6 definições antigas guardadas em bkp_fn_entrega_propria_20261216', (await q(`select count(*)::int n from public.bkp_fn_entrega_propria_20261216`))[0].n === 6);

console.log(out.join('\n'));
console.log(`\n${out.filter((l) => l.startsWith('PASS')).length}/${out.length} verificações passaram`);
