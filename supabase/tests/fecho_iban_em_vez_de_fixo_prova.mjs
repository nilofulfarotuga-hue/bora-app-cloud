// Prova local (PGlite) da PROPOSTA_20270101_fecho_semanal_iban_em_vez_de_fixo.sql (fecho-2-semanas B-2).
// Põe a weekly_closeout_compile do repo em tabelas mínimas, mostra a falha (telefone fixo como MB Way),
// aplica a proposta tal como está e confirma: sai o IBAN, os valores ficam iguais.
// Números e IBAN inventados. Uso: node supabase/tests/fecho_iban_em_vez_de_fixo_prova.mjs <pasta-com-pglite>
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import assert from 'node:assert/strict';
import { fileURLToPath, pathToFileURL } from 'node:url';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(path.join(path.resolve(process.argv[2]), 'x.js'));
const { PGlite } = await import(pathToFileURL(require.resolve('@electric-sql/pglite')).href);
const ler = (f) => readFileSync(path.join(aqui, '..', 'migrations', f), 'utf8');
const proposta = ler('PROPOSTA_20270101_fecho_semanal_iban_em_vez_de_fixo.sql');
const c3 = ler('20260921092110_contas_claras_c3_parcelas_do_acerto_2026_09_21.sql');
const funcao = (nome) => c3.match(new RegExp(`CREATE OR REPLACE FUNCTION public\\.${nome}\\([\\s\\S]*?\\$function\\$[\\s\\S]*?\\$function\\$;?`))[0];

const db = new PGlite();
const pessoa = 'id text PRIMARY KEY, user_id uuid, name text, email text, phone text, mbway_phone text, iban text';
const acerto = 'week_start_at timestamptz, week_end_at timestamptz, status text, direction text, net_payout_cents int, total_jobs int, total_earnings_cents int, total_bora_fee_cents int';
await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth; CREATE TABLE auth.users (id uuid PRIMARY KEY, email text);
CREATE TABLE restaurants (${pessoa}); CREATE TABLE drivers (${pessoa}); CREATE TABLE cleaners (${pessoa});
CREATE TABLE washers (${pessoa}); CREATE TABLE service_providers (${pessoa});
CREATE TABLE cleaner_weekly_settlements (cleaner_id text, ${acerto});
CREATE TABLE washer_weekly_settlements (washer_id text, ${acerto});
CREATE TABLE appointment_payouts (provider_id text, ${acerto}, total_appointments int, total_service_revenue_cents int, total_deposits_retained_cents int, bora_booking_fees_cents int);
CREATE TABLE partner_weekly_settlements (partner_id text, week_start_at timestamptz, week_end_at timestamptz, net_balance numeric, total_orders int, gross_sales numeric, commission_total numeric, cash_kept_by_partner numeric);
CREATE TABLE driver_weekly_settlements (driver_id text, week_start_at timestamptz, week_end_at timestamptz, net_balance numeric, total_deliveries int, total_earnings numeric, tvde_rides_count int, tvde_earnings numeric, total_reimbursements numeric, tokens_converted_value numeric, total_cash_received numeric);
CREATE TABLE weekly_digest_log (id serial, week_start_at timestamptz, week_end_at timestamptz, subject_type text, subject_id text, subject_name text, subject_email text, subject_phone text, net_cents int, direction text, breakdown jsonb, email_status text, UNIQUE (week_start_at, subject_type, subject_id));
INSERT INTO restaurants VALUES
  ('fixo-com-iban', null, 'Fixo com IBAN', 'a@x.pt', '+351271000000', null, 'PT50000000000000000000001'),
  ('fixo-sem-iban', null, 'Fixo sem IBAN', 'b@x.pt', '271 000 001', '', ''),
  ('tlm-com-iban',  null, 'Telemóvel com IBAN', 'c@x.pt', '+351910000000', null, 'PT50000000000000000000002'),
  ('com-mbway',     null, 'Com MB Way', 'd@x.pt', '271000002', '920000000', 'PT50000000000000000000003'),
  ('fixo-que-deve', null, 'Fixo que deve', 'e@x.pt', '271000003', null, 'PT50000000000000000000004'),
  ('tlm-que-deve',  null, 'Telemóvel que deve', 'f@x.pt', '930000000', null, 'PT50000000000000000000005');
INSERT INTO partner_weekly_settlements SELECT id, '2026-12-21', '2026-12-27 23:59:59', CASE WHEN id LIKE '%deve' THEN -5 ELSE 8 END, 2, 20, 2, 0 FROM restaurants;
`);
await db.exec(funcao('driver_settlement_parcelas'));
await db.exec(funcao('weekly_closeout_compile'));

const correr = async () => {
  const s = (await db.query(`SELECT weekly_closeout_compile('2026-12-21') s`)).rows[0].s;
  const valores = (await db.query('SELECT subject_id, net_cents, direction, breakdown FROM weekly_digest_log ORDER BY subject_id')).rows;
  const por = (l) => Object.fromEntries(l.map((x) => [x.name, [x.mbway ?? null, x.iban ?? null]]));
  return { pagar: por(s.to_pay), receber: por(s.to_receive), valores };
};

const antes = await correr();
assert.equal(antes.pagar['Fixo com IBAN'][0], '+351271000000'); // a falha de 28/12
console.log('antes :', JSON.stringify(antes.pagar));
await db.exec(proposta);
const depois = await correr();
console.log('depois:', JSON.stringify(depois.pagar));
assert.deepEqual(depois.pagar, {
  'Fixo com IBAN': [null, 'PT50000000000000000000001'],
  'Fixo sem IBAN': [null, null],
  'Telemóvel com IBAN': [null, 'PT50000000000000000000002'],
  'Com MB Way': ['920000000', 'PT50000000000000000000003'],
});
assert.deepEqual(depois.receber, { 'Fixo que deve': [null, null], 'Telemóvel que deve': ['930000000', null] });
assert.deepEqual(depois.valores, antes.valores); // nenhum valor muda
await assert.rejects(db.exec(proposta), /mudou: rever/); // segunda vez: para, não estraga
console.log('ok: IBAN no lugar do fixo, valores iguais, segunda aplicação recusada');
