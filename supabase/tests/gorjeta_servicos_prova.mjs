// Prova local (PGlite) da migração 20261225160000_gorjeta_servicos.sql, por cima
// das funções de acerto tal como estão em produção (base/acertos_producao_20261225.sql).
// O caso que interessa: a mesma pessoa é estafeta, lavador, limpa e faz trabalhos
// da Casa — cada gorjeta entra UMA vez, no acerto da categoria dela.
//
// Uso: node supabase/tests/gorjeta_servicos_prova.mjs <pasta-com-node_modules-do-pglite>
// Anti-mentira: MUTACAO="AND t.target IN ('order', 'tvde')=>" tem de a fazer falhar.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(path.join(path.resolve(process.argv[2]), 'x.js'));
const { PGlite } = await import(pathToFileURL(require.resolve('@electric-sql/pglite')).href);
const ler = (...p) => readFileSync(path.join(aqui, ...p), 'utf8').replaceAll('\r', '');
let migracao = ler('..', 'migrations', '20261225160000_gorjeta_servicos.sql');
if (process.env.MUTACAO) {
  const [de, para] = process.env.MUTACAO.split('=>');
  if (!migracao.includes(de)) throw new Error(`mutação não encontrada: ${de}`);
  migracao = migracao.split(de).join(para);
}
const historico = ler('..', 'migrations', '20261225150000_avaliar_servicos.sql')
  .match(/CREATE OR REPLACE FUNCTION public\.cliente_servicos_acabados[\s\S]*?\$function\$;/)[0];

const db = new PGlite();
const CLI = '00000000-0000-0000-0000-0000000000c1';
const PRO = '00000000-0000-0000-0000-0000000000a1'; // a conta
const W = '00000000-0000-0000-0000-0000000000b1'; // os números dos papéis dela
const C = '00000000-0000-0000-0000-0000000000b2';
const H = '00000000-0000-0000-0000-0000000000b3';
await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('teste.uid', true), '')::uuid $$;
CREATE FUNCTION is_admin() RETURNS boolean LANGUAGE sql AS 'SELECT true';
CREATE FUNCTION is_demo_email(text) RETURNS boolean LANGUAGE sql AS 'SELECT false';
CREATE FUNCTION is_demo_user(uuid) RETURNS boolean LANGUAGE sql AS 'SELECT false';
CREATE FUNCTION _casa_valores_validos() RETURNS boolean LANGUAGE sql AS 'SELECT true';
CREATE FUNCTION _casa_inicio_semana(t timestamptz) RETURNS timestamptz LANGUAGE sql AS $$ SELECT date_trunc('week', t AT TIME ZONE 'Europe/Lisbon') AT TIME ZONE 'Europe/Lisbon' $$;
CREATE TABLE users (id uuid PRIMARY KEY, name text, email text);
CREATE TABLE drivers (id uuid PRIMARY KEY, user_id uuid, name text);
CREATE TABLE washers (id uuid PRIMARY KEY, user_id uuid, name text);
CREATE TABLE cleaners (LIKE washers INCLUDING ALL);
CREATE TABLE casa_profissionais (id uuid PRIMARY KEY, user_id uuid, name text, email text);
CREATE FUNCTION _casa_prof_atual() RETURNS casa_profissionais LANGUAGE sql AS 'SELECT * FROM casa_profissionais LIMIT 1';
CREATE TABLE casa_servicos (id uuid PRIMARY KEY, nome text);
CREATE TABLE ratings (id uuid, created_at timestamptz, order_id uuid, rater_user_id uuid, stars smallint, comment text);
CREATE TABLE embaixador_premios (embaixador_user_id uuid, ganho_em timestamptz, valor_cents int);
CREATE TABLE carwash_bookings (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_user_id uuid, washer_id uuid, status text, delivered_at timestamptz, completed_at timestamptz, cancelled_at timestamptz, scheduled_at timestamptz, created_at timestamptz DEFAULT now(), total_cents int, washer_earnings_cents int, bora_fee_cents int, payment_method text, rating int, rating_comment text, is_test_order boolean DEFAULT false);
CREATE FUNCTION _carwash_require_admin() RETURNS void LANGUAGE sql AS '';
CREATE FUNCTION _carwash_audit(text, uuid, jsonb) RETURNS void LANGUAGE sql AS '';
CREATE TABLE cleaning_bookings (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_user_id uuid, cleaner_id uuid, status text, done_at timestamptz, completed_at timestamptz, cancelled_at timestamptz, scheduled_at timestamptz, total_cents int, team_total_cents int, team_slot int, cleaner_earnings_cents int, bora_fee_cents int, cleaner_compensation_cents int, is_test_order boolean, payment_method text);
CREATE TABLE cleaning_tempo_extra (booking_id uuid, metodo text, cents int, pro_cents int, estado text, devolucao_pagar_pro boolean, vagas jsonb, aplicado_em timestamptz);
CREATE TABLE casa_pedidos (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_user_id uuid, profissional_id uuid, servico_id uuid, estado text, done_at timestamptz, confirmed_at timestamptz, cancelled_at timestamptz, scheduled_at timestamptz, total_cents int, comissao_cents int, ganho_cents int, is_test_order boolean DEFAULT false, reembolso_pendente boolean DEFAULT false, payment_method text, rating_cliente smallint, comentario_cliente text);
CREATE TABLE washer_weekly_settlements (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), washer_id uuid, week_start_at timestamptz, week_end_at timestamptz, total_jobs int, total_earnings_cents int, total_bora_fee_cents int, net_payout_cents int, direction text, status text, UNIQUE (washer_id, week_start_at));
CREATE TABLE cleaner_weekly_settlements (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), cleaner_id uuid, week_start_at timestamptz, week_end_at timestamptz, total_jobs int, total_earnings_cents int, total_bora_fee_cents int, net_payout_cents int, direction text, status text, UNIQUE (cleaner_id, week_start_at));
CREATE TABLE casa_acertos_semanais (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), profissional_id uuid, user_id uuid, week_start_at timestamptz, week_end_at timestamptz, total_jobs int, total_bruto_cents int, total_comissao_cents int, recebido_em_mao_cents int, net_payout_cents int, direction text, premios_cents int, status text DEFAULT 'pending', paid_at timestamptz, UNIQUE (profissional_id, week_start_at));
CREATE TABLE orders (id text PRIMARY KEY, status text, delivered_at timestamptz);
CREATE TABLE tvde_rides (id uuid PRIMARY KEY);
CREATE TABLE tips (id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target text NOT NULL CONSTRAINT tips_target_check CHECK (target IN ('order', 'tvde')),
  order_id text, tvde_ride_id uuid, client_user_id uuid NOT NULL, provider_user_id uuid NOT NULL,
  amount_cents int NOT NULL CHECK (amount_cents >= 50), method text NOT NULL, moment text NOT NULL, status text NOT NULL DEFAULT 'pending',
  stripe_payment_intent_id text, stripe_fee_cents int, created_at timestamptz NOT NULL DEFAULT now(), paid_at timestamptz, refunded_at timestamptz, refund_reason text, cobrada_junto boolean, stripe_account text NOT NULL DEFAULT 'pessoal',
  liquido_prestador_cents int GENERATED ALWAYS AS (CASE WHEN moment = 'after' AND method IN ('card', 'mbway') THEN GREATEST(0, amount_cents - COALESCE(stripe_fee_cents, 25 + CEIL(amount_cents * 0.015)::integer)) ELSE amount_cents END) STORED,
  CONSTRAINT tips_check CHECK ((target = 'order' AND order_id IS NOT NULL AND tvde_ride_id IS NULL) OR (target = 'tvde' AND tvde_ride_id IS NOT NULL AND order_id IS NULL)));
CREATE TABLE avisos (quem uuid, kind text, corpo text, id text);
CREATE FUNCTION _carwash_notify_user(uuid, text, text, text, text) RETURNS void LANGUAGE sql AS $$ INSERT INTO avisos VALUES ($1, $2, $4, $5) $$;
CREATE FUNCTION _cleaning_notify_user(uuid, text, text, text, text) RETURNS void LANGUAGE sql AS $$ INSERT INTO avisos VALUES ($1, $2, $4, $5) $$;
CREATE FUNCTION _casa_notificar(uuid, text, text, text, text, uuid) RETURNS void LANGUAGE sql AS $$ INSERT INTO avisos VALUES ($1, $3, $5, $6::text) $$;
INSERT INTO users VALUES ('${CLI}', 'Cliente', 'c@boraapp.test'), ('${PRO}', 'Conta', 'p@boraapp.test');
INSERT INTO drivers VALUES (gen_random_uuid(), '${PRO}', 'Rui Estafeta');
INSERT INTO washers VALUES ('${W}', '${PRO}', 'Rui Lavador');
INSERT INTO cleaners VALUES ('${C}', '${PRO}', 'Rui Limpa');
INSERT INTO casa_profissionais VALUES ('${H}', '${PRO}', 'Rui Casa', 'p@boraapp.test');
`);
await db.exec(ler('base', 'acertos_producao_20261225.sql'));
await db.exec(historico);

let falhas = 0;
const ok = (c, t) => { console.log(`${c ? 'ok   ' : 'FALHA'} ${t}`); if (!c) falhas++; };
const q = async (s, p) => (await db.query(s, p)).rows;
const um = async (s, p) => Object.values((await q(s, p))[0])[0];
const erro = async (s, p) => { try { await db.query(s, p); return 'passou'; } catch (e) { return e.message; } };

// Trabalhos da semana passada: um pago na app e um em dinheiro por categoria.
const quando = `(now() - interval '7 days')`;
const lav = await um(`INSERT INTO carwash_bookings (client_user_id, washer_id, status, delivered_at, completed_at, scheduled_at, total_cents, washer_earnings_cents, bora_fee_cents, payment_method)
  VALUES ($1, $2, 'completed', ${quando}, ${quando}, ${quando}, 2500, 2000, 500, 'card') RETURNING id`, [CLI, W]);
await q(`INSERT INTO carwash_bookings (client_user_id, washer_id, status, completed_at, total_cents, washer_earnings_cents, bora_fee_cents, payment_method) VALUES ($1, $2, 'completed', ${quando}, 2500, 2000, 500, 'cash')`, [CLI, W]);
const lim = await um(`INSERT INTO cleaning_bookings (client_user_id, cleaner_id, status, done_at, completed_at, total_cents, cleaner_earnings_cents, bora_fee_cents, payment_method) VALUES ($1, $2, 'completed', ${quando}, ${quando}, 4000, 3400, 600, 'cash') RETURNING id`, [CLI, C]);
const casa = await um(`INSERT INTO casa_pedidos (client_user_id, profissional_id, estado, done_at, confirmed_at, total_cents, comissao_cents, ganho_cents, payment_method) VALUES ($1, $2, 'confirmado', ${quando}, ${quando}, 3000, 450, 2550, 'card') RETURNING id`, [CLI, H]);
await q(`INSERT INTO orders VALUES ('ped1', 'delivered', ${quando})`);
await q(`INSERT INTO tips (target, order_id, client_user_id, provider_user_id, amount_cents, method, moment, status, stripe_fee_cents, paid_at) VALUES ('order', 'ped1', $1, $2, 300, 'card', 'after', 'succeeded', 30, ${quando})`, [CLI, PRO]);

const semana = await um(`SELECT week_start FROM driver_settlement_week_bounds(${quando})`);
const acertos = async () => ({
  estafeta: Math.round(100 * Number(await um(`SELECT gorjetas_online_do_prestador($1, b.week_start, b.week_end) FROM driver_settlement_week_bounds(${quando}) b`, [PRO]))),
  lavagem: (await um(`SELECT compute_washer_weekly_settlement($1, ${quando}, false)`, [W])).net_payout_cents,
  limpeza: (await um(`SELECT compute_cleaner_weekly_settlement($1, ${quando}, false)`, [C])).net_payout_cents,
  casa: await (async () => { const r = await um('SELECT casa_calcular_acerto($1, $2, false)', [H, semana]); return r.direction === 'handyman_to_bora' ? -r.net_payout_cents : r.net_payout_cents; })(),
});
const antes = await acertos();
ok(JSON.stringify(antes) === JSON.stringify({ estafeta: 270, lavagem: 1500, limpeza: -600, casa: 2550 }), `antes: ${JSON.stringify(antes)}`);

await db.exec(migracao);
ok(JSON.stringify(await acertos()) === JSON.stringify(antes), 'a migração sozinha não muda nenhum acerto');

const dar = `INSERT INTO tips (target, servico_id, client_user_id, provider_user_id, amount_cents, method, moment, status, stripe_fee_cents, paid_at)
  VALUES ($1, $2, '${CLI}', '${PRO}', $3, $4, $5, $6, $7, ${quando})`;
ok((await erro(dar, ['lavagem', lav, 200, 'cash', 'after', 'succeeded', null])).includes('tips_check'), 'dinheiro não entra');
ok((await erro(dar, ['lavagem', lav, 200, 'card', 'checkout', 'succeeded', null])).includes('tips_check'), 'só depois do serviço');
ok((await erro(dar, ['lavagem', null, 200, 'card', 'after', 'succeeded', null])).includes('tips_check'), 'sem o serviço não entra');
ok((await erro(dar, ['order', lav, 200, 'card', 'after', 'succeeded', null])).includes('tips_check'), 'alvo trocado não entra');
ok((await erro(dar, ['barbearia', lav, 200, 'card', 'after', 'succeeded', null])).includes('tips_'), 'categoria desconhecida não entra');

await q(dar, ['lavagem', lav, 200, 'card', 'after', 'failed', null]); // falhada não prende o serviço
await q(dar, ['lavagem', lav, 200, 'card', 'after', 'pending', 28]);
ok(JSON.stringify(await acertos()) === JSON.stringify(antes), 'por pagar não conta');
ok((await erro(dar, ['lavagem', lav, 100, 'mbway', 'after', 'pending', null])).includes('tips_uma_viva_por_servico'), 'uma por serviço');
await q(`UPDATE tips SET status = 'succeeded' WHERE servico_id = $1 AND status = 'pending'`, [lav]);
let a = await acertos();
ok(a.lavagem === antes.lavagem + 172 && a.estafeta === antes.estafeta && a.limpeza === antes.limpeza && a.casa === antes.casa,
  `gorjeta da lavagem só no acerto da lavagem: ${JSON.stringify(a)}`);
await q(dar, ['limpeza', lim, 500, 'mbway', 'after', 'succeeded', 40]);
await q(dar, ['casa', casa, 100, 'card', 'after', 'succeeded', null]); // taxa por ler: estimativa 27
a = await acertos();
const soma = (o) => o.estafeta + o.lavagem + o.limpeza + o.casa;
ok(a.limpeza === antes.limpeza + 460 && a.casa === antes.casa + 73 && a.estafeta === antes.estafeta, `limpeza e Casa: ${JSON.stringify(a)}`);
ok(soma(a) - soma(antes) === 172 + 460 + 73, 'somando os quatro acertos, cada gorjeta entra uma vez');

// O que fica gravado, com os recálculos de todos.
ok((await um('SELECT compute_all_washer_weekly_settlements()')) >= 0, 'recálculo de todos os lavadores corre');
await q(`SELECT compute_washer_weekly_settlement($1, ${quando}, true)`, [W]);
await q(`SELECT compute_washer_weekly_settlement($1, ${quando}, true)`, [W]);
const s = (await q('SELECT * FROM washer_weekly_settlements WHERE week_start_at = $1', [semana]));
ok(s.length === 1 && s[0].net_payout_cents === 1672 && s[0].total_earnings_cents === 4172 && s[0].total_bora_fee_cents === 1000, 'acerto gravado uma vez; comissão igual');

// Semana só com gorjeta (o trabalho foi noutra): também se acerta, nas três.
await db.exec('UPDATE carwash_bookings SET completed_at = now() - interval \'40 days\'; UPDATE cleaning_bookings SET completed_at = now() - interval \'40 days\'; UPDATE casa_pedidos SET confirmed_at = now() - interval \'40 days\'; DELETE FROM washer_weekly_settlements;');
await db.exec(`UPDATE tips SET paid_at = now() - interval '1 day' WHERE servico_id IS NOT NULL AND target <> 'casa'`);
await q('SELECT compute_all_washer_weekly_settlements()'); await q('SELECT compute_all_cleaner_weekly_settlements()'); await q('SELECT casa_calcular_acertos_todos($1)', [semana]);
ok((await um('SELECT net_payout_cents FROM washer_weekly_settlements')) === 172, 'lavador só com gorjeta');
ok((await um('SELECT net_payout_cents FROM cleaner_weekly_settlements')) === 460, 'limpeza só com gorjeta');
ok((await um('SELECT net_payout_cents FROM casa_acertos_semanais')) === 73, 'Casa só com gorjeta');

await db.exec(`UPDATE tips SET paid_at = now() WHERE target = 'casa'`);
const g = (await um('SELECT casa_meus_ganhos()')).semana;
ok(g.gorjetas_cents === 73 && g.ganho_cents === 73 && g.a_receber_cents === 73, 'ganhos da Casa mostram a gorjeta');

const av = await q('SELECT * FROM avisos ORDER BY kind');
ok(av.length === 3 && av.every((x) => x.quem === PRO), 'um aviso por gorjeta paga');
ok(av.find((x) => x.kind === 'carwash_gorjeta')?.corpo === 'Recebeste uma gorjeta de 1,72 €', `aviso com o líquido: ${av.find((x) => x.kind === 'carwash_gorjeta')?.corpo}`);

const lista = await q(`SELECT * FROM admin_listar_gorjetas()`);
const da = (alvo) => lista.find((x) => x.alvo === alvo && x.estado === 'succeeded');
ok(da('lavagem').pedido === lav && da('lavagem').prestador_nome === 'Rui Lavador' && da('limpeza').prestador_nome === 'Rui Limpa'
  && da('casa').prestador_nome === 'Rui Casa' && da('order').prestador_nome === 'Rui Estafeta' && da('order').pedido === 'ped1', 'painel: categoria, pedido e nome certos');

await q(`SELECT set_config('teste.uid', $1, false)`, [CLI]);
const h = await q('SELECT * FROM cliente_servicos_acabados(60)');
ok(h.find((x) => x.id === lav).gorjeta_cents === 200 && h.find((x) => x.id === lim).gorjeta_cents === 500 && h.find((x) => x.id === casa).gorjeta_cents === 100, 'histórico do cliente mostra a gorjeta');
await q(`UPDATE tips SET status = 'refunded' WHERE servico_id = $1 AND status = 'succeeded'`, [lav]);
ok((await q('SELECT * FROM cliente_servicos_acabados(60)')).find((x) => x.id === lav).gorjeta_cents === null, 'reembolsada sai do histórico');

// Reembolso: o acerto pendente dessa semana desce sozinho, nas três; o pago não mexe.
const pendentes = async () => ({
  lavagem: await um('SELECT sum(net_payout_cents)::int FROM washer_weekly_settlements'),
  limpeza: await um('SELECT sum(net_payout_cents)::int FROM cleaner_weekly_settlements'),
  casa: await um('SELECT sum(net_payout_cents)::int FROM casa_acertos_semanais') });
ok((await pendentes()).lavagem === 0, 'reembolsada: o acerto da lavagem desce sozinho');
await q(`SELECT casa_calcular_acerto($1, _casa_inicio_semana(now()), true)`, [H]);
await db.exec(`DELETE FROM casa_acertos_semanais WHERE week_start_at < _casa_inicio_semana(now())`);
ok((await pendentes()).casa === 73, 'acerto da Casa só com a gorjeta');
await q(`UPDATE tips SET stripe_fee_cents = 30 WHERE target = 'casa'`);
ok((await pendentes()).casa === 70, 'taxa lida depois: acerto refeito com a taxa exata');
await q(`UPDATE tips SET status = 'refunded' WHERE servico_id IS NOT NULL AND status = 'succeeded'`);
ok(JSON.stringify(await pendentes()) === JSON.stringify({ lavagem: 0, limpeza: 0, casa: 0 }), `reembolsadas: acertos a zero ${JSON.stringify(await pendentes())}`);
const avisosAntes = await um('SELECT count(*)::int FROM avisos');
await q(`UPDATE tips SET status = 'succeeded' WHERE servico_id = $1 AND status = 'refunded'`, [lav]);
ok((await um('SELECT count(*)::int FROM avisos')) === avisosAntes && (await pendentes()).lavagem === 172, 'reembolso que falhou: repõe o acerto e não avisa outra vez');

// Botão "Recalcular" do painel da lavagem: não perde a gorjeta.
const seg = await um(`SELECT (date_trunc('week', max(paid_at) AT TIME ZONE 'Europe/Lisbon'))::date::text FROM tips WHERE servico_id = '${lav}' AND status = 'succeeded'`);
ok((await um('SELECT admin_carwash_recalc_settlement($1, $2::date)', [W, seg])).net_payout_cents === 172, 'recalcular no painel mantém a gorjeta');

// Mudança da hora: cada instante cai numa semana e só numa.
const semanas = async (paga) => {
  await q(`UPDATE tips SET paid_at = $2::timestamptz WHERE servico_id = $1 AND status = 'succeeded'`, [lav, paga]);
  let n = 0;
  for (const d of [-7, 0, 7]) {
    const s = await um(`SELECT compute_washer_weekly_settlement($1, (date_trunc('week', $2::timestamptz AT TIME ZONE 'Europe/Lisbon') + make_interval(days => $3 + 2)) AT TIME ZONE 'Europe/Lisbon', false)`, [W, paga, d]);
    n += s.gorjetas_cents === 172 ? 1 : 0;
  }
  return n;
};
for (const paga of ['2027-03-28 23:30+00', '2027-03-28 22:30+00', '2027-10-31 23:30+00', '2027-11-01 00:30+00']) ok((await semanas(paga)) === 1, `paga a ${paga}: conta numa semana só`);

const fim = await acertos();
await db.exec(migracao);
ok(JSON.stringify(await acertos()) === JSON.stringify(fim), 'correr a migração duas vezes não soma a dobrar');
console.log(falhas ? `\n${falhas} FALHAS` : '\nTUDO OK');
process.exit(falhas ? 1 : 0);
