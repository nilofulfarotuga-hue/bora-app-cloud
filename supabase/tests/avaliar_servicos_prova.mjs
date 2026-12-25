// Prova local (PGlite) da migração 20261225150000_avaliar_servicos.sql.
// Aplica a migração tal como está por cima de tabelas mínimas e corre as regras:
// avaliar acabado, fechado e fechado sozinho; nota repetida; dono; lembrete às
// 2 h e fecho às 24 h; lavagens de antes da regra ficam como estão.
//
// Uso: node supabase/tests/avaliar_servicos_prova.mjs <pasta-com-node_modules-do-pglite>
// Anti-mentira: MUTACAO="v_b.rating IS NOT NULL=>false" tem de a fazer falhar.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(path.join(path.resolve(process.argv[2]), 'x.js'));
const { PGlite } = await import(pathToFileURL(require.resolve('@electric-sql/pglite')).href);
let migracao = readFileSync(path.join(aqui, '..', 'migrations', '20261225150000_avaliar_servicos.sql'), 'utf8');
if (process.env.MUTACAO) {
  const [de, para] = process.env.MUTACAO.split('=>');
  if (!migracao.includes(de)) throw new Error(`mutação não encontrada: ${de}`);
  migracao = migracao.split(de).join(para);
}

const db = new PGlite();
const CLI = '00000000-0000-0000-0000-0000000000c1';
const OUTRO = '00000000-0000-0000-0000-0000000000c2';
const PRO = '00000000-0000-0000-0000-0000000000a1';
await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth; CREATE SCHEMA cron;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('teste.uid', true), '')::uuid $$;
CREATE TABLE cron.job (jobname text PRIMARY KEY, schedule text, command text);
CREATE FUNCTION cron.schedule(text, text, text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO cron.job VALUES ($1, $2, $3) ON CONFLICT (jobname) DO UPDATE SET schedule = $2; SELECT 1::bigint $$;
CREATE TABLE platform_settings (key text PRIMARY KEY, value jsonb NOT NULL, description text, category text);
CREATE TABLE washers (id uuid PRIMARY KEY, user_id uuid, name text, rating_avg numeric DEFAULT 0, ratings_count int DEFAULT 0, flagged_low_rating boolean DEFAULT false);
CREATE TABLE cleaners (LIKE washers INCLUDING ALL);
CREATE TABLE casa_profissionais (LIKE washers INCLUDING ALL);
CREATE TABLE casa_servicos (id uuid PRIMARY KEY, nome text);
CREATE TABLE carwash_bookings (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_user_id uuid, washer_id uuid, status text, delivered_at timestamptz, completed_at timestamptz, cancelled_at timestamptz, created_at timestamptz DEFAULT now(), total_cents int DEFAULT 2500, payment_method text DEFAULT 'cash', rating int, rating_comment text);
CREATE TABLE cleaning_bookings (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_user_id uuid, cleaner_id uuid, status text, done_at timestamptz, completed_at timestamptz, cancelled_at timestamptz, scheduled_at timestamptz DEFAULT now(), total_cents int DEFAULT 4000, team_total_cents int, team_slot int, payment_method text DEFAULT 'cash');
CREATE TABLE ratings (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), created_at timestamptz DEFAULT now(), order_id uuid, rater_user_id uuid, stars smallint, comment text);
CREATE TABLE casa_pedidos (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), client_user_id uuid, profissional_id uuid, servico_id uuid, estado text, done_at timestamptz, confirmed_at timestamptz, cancelled_at timestamptz, scheduled_at timestamptz DEFAULT now(), total_cents int DEFAULT 3000, payment_method text DEFAULT 'cash', rating_cliente smallint, comentario_cliente text);
CREATE TABLE avisos (quem uuid, kind text, id text);
CREATE TABLE fechos (id uuid, auto boolean);
CREATE FUNCTION _carwash_setting_int(p_key text, p_default int) RETURNS int LANGUAGE sql STABLE AS $$ SELECT COALESCE((SELECT (value #>> '{}')::int FROM platform_settings WHERE key = p_key), p_default) $$;
CREATE FUNCTION _carwash_notify_user(uuid, text, text, text, text) RETURNS void LANGUAGE sql AS $$ INSERT INTO avisos VALUES ($1, $2, $5) $$;
-- Fechos de brincar com a guarda dos verdadeiros: só mexem se faltava fechar.
CREATE FUNCTION _carwash_complete(p uuid, a boolean) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  UPDATE carwash_bookings SET status = 'completed', completed_at = now() WHERE id = p AND status = 'delivered';
  IF FOUND THEN INSERT INTO fechos VALUES (p, a); END IF; END $$;
CREATE FUNCTION _cleaning_complete(p uuid, a boolean) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  UPDATE cleaning_bookings SET status = 'completed', completed_at = now() WHERE id = p AND status = 'done';
  IF FOUND THEN INSERT INTO fechos VALUES (p, a); END IF; END $$;
CREATE FUNCTION _casa_confirmar(p uuid, a boolean) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  UPDATE casa_pedidos SET estado = 'confirmado', confirmed_at = now() WHERE id = p AND estado = 'concluido';
  IF FOUND THEN INSERT INTO fechos VALUES (p, a); END IF; END $$;
CREATE FUNCTION cleaning_submit_rating(p uuid, s smallint, c text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO ratings (order_id, rater_user_id, stars, comment) VALUES (p, auth.uid(), s, NULLIF(c, '')) $$;
CREATE FUNCTION casa_avaliar(p uuid, n int, c text) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN
  IF (SELECT estado FROM casa_pedidos WHERE id = p) <> 'confirmado' THEN RAISE EXCEPTION 'estado_invalido'; END IF;
  IF (SELECT rating_cliente FROM casa_pedidos WHERE id = p) IS NOT NULL THEN RAISE EXCEPTION 'ja_avaliado'; END IF;
  UPDATE casa_pedidos SET rating_cliente = n, comentario_cliente = c WHERE id = p; RETURN '{}'; END $$;
INSERT INTO washers (id, user_id, name) VALUES ('${PRO}', '${PRO}', 'Rui');
INSERT INTO cleaners (id, user_id, name) VALUES ('${PRO}', '${PRO}', 'Ana');
INSERT INTO casa_profissionais (id, user_id, name) VALUES ('${PRO}', '${PRO}', 'Zé');
`);
await db.exec(migracao);
await db.exec(migracao); // correr duas vezes não estraga

let falhas = 0;
const ok = (c, t) => { console.log(`${c ? 'ok   ' : 'FALHA'} ${t}`); if (!c) falhas++; };
const q = async (s, p) => (await db.query(s, p)).rows;
const como = (u) => db.query(`SELECT set_config('teste.uid', $1, false)`, [u]);
const erro = async (s, p) => { try { await db.query(s, p); return 'passou'; } catch (e) { return e.message; } };
const avaliar = 'SELECT servico_avaliar($1, $2, $3, $4)';

const CATS = {
  lavagem: { t: 'carwash_bookings', pro: 'washer_id', est: 'status', acabado: 'delivered', fechado: 'completed', quando: 'delivered_at', meio: 'in_progress' },
  limpeza: { t: 'cleaning_bookings', pro: 'cleaner_id', est: 'status', acabado: 'done', fechado: 'completed', quando: 'done_at', meio: 'in_progress' },
  casa: { t: 'casa_pedidos', pro: 'profissional_id', est: 'estado', acabado: 'concluido', fechado: 'confirmado', quando: 'done_at', meio: 'em_curso' },
};
const novo = async (c, estado) => (await q(
  `INSERT INTO ${c.t} (client_user_id, ${c.pro}, ${c.est}, ${c.quando}) VALUES ($1, $2, $3, now()) RETURNING id`, [CLI, PRO, estado]))[0].id;

await como(CLI);
for (const [nome, c] of Object.entries(CATS)) {
  for (const estado of [c.acabado, c.fechado]) {
    const id = await novo(c, estado);
    const antes = (await q('SELECT count(*)::int n FROM fechos'))[0].n;
    ok((await erro(avaliar, [nome, id, 4, ' bom '])) === 'passou', `${nome} ${estado}: avalia`);
    const depois = (await q('SELECT count(*)::int n FROM fechos'))[0].n;
    ok(depois - antes === (estado === c.acabado ? 1 : 0), `${nome} ${estado}: fecha só se faltava`);
    const l = (await q('SELECT * FROM cliente_servicos_acabados(60)')).find((x) => x.id === id);
    ok(l?.nota === 4 && l.comentario === 'bom' && l.estado === 'concluido' && l.pode_avaliar === false, `${nome} ${estado}: histórico com a nota`);
    ok((await erro(avaliar, [nome, id, 1, ''])).includes('ja_avaliado'), `${nome} ${estado}: nota repetida recusada`);
  }
  const meio = await novo(c, c.meio);
  ok((await erro(avaliar, [nome, meio, 5, ''])).includes('estado_invalido'), `${nome} a meio: recusa`);
  const alheio = await novo(c, c.acabado);
  ok((await erro(avaliar, [nome, alheio, 6, ''])).includes('nota_invalida'), `${nome}: nota 6 recusada`);
  await como(OUTRO);
  ok((await erro(avaliar, [nome, alheio, 5, ''])).includes('sem_permissao'), `${nome}: outra conta recusada`);
  ok((await q('SELECT * FROM cliente_servicos_acabados(60)')).length === 0, `${nome}: outra conta não vê`);
  await como(CLI);
}
const w = (await q('SELECT rating_avg::float m, ratings_count n, flagged_low_rating f FROM washers'))[0];
ok(w.m === 4 && w.n === 2 && w.f === false, `média do lavador ${JSON.stringify(w)}`);

// App já instalada: confirmar com nota, e repetir não conta duas vezes.
const velha = await novo(CATS.lavagem, 'delivered');
await db.query('SELECT carwash_confirm_completion($1, 1, NULL)', [velha]);
ok((await erro('SELECT carwash_confirm_completion($1, 1, NULL)', [velha])).includes('ja_avaliado'), 'app antiga: repetida recusada');
ok((await q('SELECT ratings_count n, rating_avg::float m FROM washers'))[0].n === 3, 'app antiga: conta uma vez');
const semNota = await novo(CATS.lavagem, 'delivered');
await db.query('SELECT carwash_confirm_completion($1)', [semNota]);
ok((await q('SELECT status, rating FROM carwash_bookings WHERE id = $1', [semNota]))[0].status === 'completed', 'fechar sem avaliar');
ok((await erro(avaliar, ['lavagem', semNota, 5, ''])) === 'passou', 'e avaliar depois de fechado');

// Lembrete e fecho. O relógio da prova é o da máquina: recua-se a data de corte.
await db.exec('DELETE FROM carwash_bookings; DELETE FROM fechos; DELETE FROM avisos;');
const cron = migracao.match(/CREATE OR REPLACE FUNCTION public\._carwash_cron_auto_confirm[\s\S]*?END \$function\$;/)[0];
const comCorte = (h) => db.exec(cron.replace("'2026-12-25 14:30:00+00'", `'${new Date(Date.now() - h * 3600e3).toISOString()}'`));
const entregue = async (h) => (await q(`INSERT INTO carwash_bookings (client_user_id, washer_id, status, delivered_at)
  VALUES ($1, $2, 'delivered', now() - make_interval(hours => $3)) RETURNING id`, [CLI, PRO, h]))[0].id;
const [h1, h3, h25] = [await entregue(1), await entregue(3), await entregue(25)];
await comCorte(100);
await q('SELECT _carwash_cron_auto_confirm()'); await q('SELECT _carwash_cron_auto_confirm()');
const av = await q('SELECT * FROM avisos');
ok(av.length === 1 && av[0].id === h3 && av[0].kind === 'carwash_avaliar', 'lembrete às 2 h, uma vez');
const st = async (id) => (await q('SELECT status s FROM carwash_bookings WHERE id = $1', [id]))[0].s;
ok((await st(h25)) === 'completed' && (await st(h3)) === 'delivered' && (await st(h1)) === 'delivered', 'fecho às 24 h');
ok((await q('SELECT auto FROM fechos'))[0].auto === true, 'fecho marcado como automático');
ok((await erro(avaliar, ['lavagem', h25, 5, ''])) === 'passou', 'fechada sozinha: ainda se avalia');
const antiga = await entregue(50);
await comCorte(40);
await q('SELECT _carwash_cron_auto_confirm()');
ok((await st(antiga)) === 'delivered', 'lavagem de antes da regra fica como estava');
await db.exec(`UPDATE platform_settings SET value = '1' WHERE key = 'carwash_confirm_reminder_hours'`);
ok((await q(`SELECT count(*)::int n FROM cron.job WHERE jobname = 'carwash-auto-confirm'`))[0].n === 1, 'tarefa agendada uma vez');

// Etapa 3 por cima: marcações e painel.
await db.exec(`
CREATE TABLE users (id uuid PRIMARY KEY, name text, email text);
CREATE TABLE tips (servico_id uuid, target text, status text, amount_cents int, created_at timestamptz DEFAULT now());
CREATE TABLE service_providers (id text PRIMARY KEY, name text);
CREATE TABLE appointments (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), provider_id text, client_user_id uuid, status text, completed_at timestamptz DEFAULT now(), scheduled_at timestamptz DEFAULT now(), service_price_cents int DEFAULT 1200, full_payment_method text);
CREATE TABLE appointment_ratings (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), appointment_id uuid UNIQUE, provider_id text, client_user_id uuid, stars smallint, comment text, created_at timestamptz DEFAULT now());
CREATE FUNCTION is_admin() RETURNS boolean LANGUAGE sql AS $$ SELECT current_setting('teste.admin', true) = 'sim' $$;
CREATE FUNCTION avaliar_marcacao(p uuid, s smallint, c text) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO appointment_ratings (appointment_id, provider_id, client_user_id, stars, comment)
    SELECT id, provider_id, client_user_id, s, c FROM appointments WHERE id = p; RETURN '{"ok": true}'; END $$;
INSERT INTO service_providers VALUES ('navalha', 'Barbearia X');
INSERT INTO users VALUES ('${CLI}', 'Cliente Teste', 'c@boraapp.test');
`);
const etapa3 = readFileSync(path.join(aqui, '..', 'migrations', '20261225170000_avaliacoes_marcacoes_e_painel.sql'), 'utf8');
await db.exec(etapa3); await db.exec(etapa3);
const marcar = async (estado) => (await q(`INSERT INTO appointments (provider_id, client_user_id, status) VALUES ('navalha', $1, $2) RETURNING id`, [CLI, estado]))[0].id;
const feita = await marcar('completed'); const futura = await marcar('confirmed');
const nasListas = (await q('SELECT * FROM cliente_servicos_acabados(60)')).filter((x) => x.categoria === 'marcacao');
ok(nasListas.length === 1 && nasListas[0].id === feita && nasListas[0].titulo === 'Barbearia X' && nasListas[0].pode_avaliar, 'marcação concluída aparece por avaliar; a futura não');
ok((await erro(avaliar, ['marcacao', futura, 5, ''])).includes('estado_invalido'), 'marcação por fazer: recusa');
await como(OUTRO); ok((await erro(avaliar, ['marcacao', feita, 5, ''])).includes('sem_permissao'), 'marcação de outro: recusa'); await como(CLI);
ok((await erro(avaliar, ['marcacao', feita, 5, 'top'])) === 'passou', 'marcação: avalia');
ok((await erro(avaliar, ['marcacao', feita, 1, ''])).includes('ja_avaliado'), 'marcação: repetida recusada');
ok((await erro(avaliar, ['tvde', feita, 1, ''])).includes('categoria_invalida'), 'categoria desconhecida recusada');
const outraLav = await novo(CATS.lavagem, 'delivered');
ok((await erro(avaliar, ['lavagem', outraLav, 2, 'riscou'])) === 'passou', 'as três continuam a funcionar depois do remendo');
ok((await erro('SELECT * FROM admin_listar_avaliacoes_servicos()')).includes('so_admin'), 'painel: só admin');
await db.query(`SELECT set_config('teste.admin', 'sim', false)`);
await db.query(`INSERT INTO tips (servico_id, target, status, amount_cents) VALUES ($1, 'lavagem', 'succeeded', 200)`, [outraLav]);
const todas = await q('SELECT * FROM admin_listar_avaliacoes_servicos()');
ok(['lavagem', 'limpeza', 'casa', 'marcacao'].every((c) => todas.some((x) => x.categoria === c)), 'painel: as quatro categorias');
const baixas = await q(`SELECT * FROM admin_listar_avaliacoes_servicos('lavagem', 3)`);
ok(baixas.length === 1 && baixas[0].comentario === 'riscou' && baixas[0].cliente === 'Cliente Teste' && baixas[0].profissional === 'Rui' && baixas[0].gorjeta_cents === 200, 'painel: filtro, nomes e gorjeta');
console.log(falhas ? `\n${falhas} FALHAS` : '\nTUDO OK');
process.exit(falhas ? 1 : 0);
