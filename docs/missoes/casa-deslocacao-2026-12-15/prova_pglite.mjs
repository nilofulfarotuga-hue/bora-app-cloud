// Prova da PROPOSTA-casa-deslocacao.sql num Postgres em memória (PGlite).
// Uso: node prova_pglite.mjs <caminho do PGlite node_modules> <base_de_prova.sql> <PROPOSTA-casa-deslocacao.sql>
// Sai com código 1 se alguma verificação falhar. Nada toca em produção.
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [, , modDir, baseSql, propostaSql] = process.argv;
const { PGlite } = await import(pathToFileURL(path.join(modDir, '@electric-sql/pglite/dist/index.js')).href);
const db = new PGlite();

const CLI = '11111111-1111-1111-1111-111111111111';
const U1 = '22222222-0000-0000-0000-000000000001', U2 = '22222222-0000-0000-0000-000000000002';
const P1 = 'aaaaaaaa-0000-0000-0000-000000000001', P2 = 'aaaaaaaa-0000-0000-0000-000000000002';
const S_TORNEIRA = 'bbbbbbbb-0000-0000-0000-000000000001'; // fixo 40,00 €
const S_QUADROS = 'bbbbbbbb-0000-0000-0000-000000000002';  // fixo 25,00 €
const S_COZINHA = 'bbbbbbbb-0000-0000-0000-000000000003';  // orçamento
const ROCHOSO = [40.5145329, -7.0915131]; // 23,8 km de estrada = 24,00 €
const CENTRO = [40.5373, -7.2676];        // 0 km
const PERTO = [40.6, -7.2];               // 12 km = 8,00 €
const LONGE = [41.0, -7.2];               // 40 km = fora da área

await db.exec(fs.readFileSync(baseSql, 'utf8'));
await db.exec(`
insert into platform_settings(key, value, category) values
 ('casa_enabled', 'true', 'casa'), ('casa_pagamento_app_ativo', 'true', 'casa'), ('casa_bora_pct', '15', 'casa'),
 ('max_cash_amount_cents', '4000', 'casa');
insert into users values ('${CLI}', 'Franceliane', 'f@x.pt', '912');
insert into casa_oficios(codigo, nome) values ('canalizacao', 'Canalização'), ('montagem', 'Montagem de móveis');
insert into casa_servicos(id, oficio, nome, modo, preco_cents, unidade, min_quantidade, max_quantidade, duracao_min) values
 ('${S_TORNEIRA}', 'canalizacao', 'Trocar torneira', 'fixo', 4000, 'tarefa', 1, 1, 60),
 ('${S_QUADROS}', 'montagem', 'Pendurar quadros ou espelho', 'fixo', 2500, 'tarefa', 1, 3, 60),
 ('${S_COZINHA}', 'montagem', 'Montagem grande ou cozinha', 'orcamento', null, 'tarefa', 1, 1, 240);
insert into casa_profissionais(id, user_id, name, email) values ('${P1}', '${U1}', 'Danilo', 'd@x.pt'), ('${P2}', '${U2}', 'Zé', 'z@x.pt');
`);

// Pedido ANTIGO (antes da regra): fica sem deslocação, a comissão continua a ser 15% do total.
const [{ id: ANTIGO }] = (await db.query(`insert into casa_pedidos(client_user_id, servico_id, oficio, modo, estado, payment_method, preco_cents, total_cents, profissional_id, scheduled_at)
  values ('${CLI}', '${S_TORNEIRA}', 'canalizacao', 'fixo', 'concluido', 'cash', 8000, 8000, '${P1}', now() + interval '1 day') returning id`)).rows;

// A proposta (sem GRANT/REVOKE: não há papéis no PGlite; sem NOTIFY)
let sql = fs.readFileSync(propostaSql, 'utf8');
sql = sql.replace(/^\s*REVOKE[^;]*;/gm, '').replace(/^\s*GRANT[^;]*;/gm, '').replace(/^NOTIFY[^;]*;/gm, '');
// O PGlite estoira com o ficheiro inteiro num só exec; secção a secção (os marcadores "-- ── N)") passa.
const seccoes = sql.split(/^-- ── /m);
for (let i = 1; i < seccoes.length; i++) { await db.exec("-- " + seccoes[i]); console.error("secção", i, "ok"); }
console.error("migração aplicada");

const q = async (s) => (await db.query(s)).rows;
const as = async (uid) => db.exec(`select set_config('t.uid','${uid}',false)`);
const out = [];
const ok = (n, c, extra = '') => { out.push((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  <- ' + extra)); if (!c) process.exitCode = 1; };
const fee = async ([lat, lng]) => (await q(`select public.casa_travel_fee(${lat}, ${lng}) j`))[0].j;
const erro = async (s) => { try { await q(s); return ''; } catch (e) { return e.message; } };
const horas = 'now() + interval \'3 hours\'';

// ── A) casa_travel_fee: a tabela da limpeza, com as chaves casa_travel_* ──
console.error("bloco A");
let f = await fee(CENTRO);  ok('centro: 0 km → 0 €', f.travel_fee_cents === 0 && f.out_of_area === false, JSON.stringify(f));
f = await fee(PERTO);       ok('12 km → 8,00 €', f.travel_fee_cents === 800, JSON.stringify(f));
f = await fee(ROCHOSO);     ok('Rochoso 23,8 km → 24,00 € (15 + 9×1)', f.travel_fee_cents === 2400 && Number(f.distance_km) === 23.8 && f.max_distance_km == 32, JSON.stringify(f));
f = await fee(LONGE);       ok('40 km → fora da área, 0 €', f.out_of_area === true && f.travel_fee_cents === 0, JSON.stringify(f));
f = (await q(`select public.casa_travel_fee(null, null) j`))[0].j; ok('sem coordenadas → 0 €, não trava', f.travel_fee_cents === 0 && f.out_of_area === false);
const chaves = (await q(`select count(*)::int n from platform_settings where key like 'casa_travel_%'`))[0].n;
ok('6 chaves casa_travel_* criadas (as da limpeza ficam de fora)', chaves === 6 && (await q(`select count(*)::int n from platform_settings where key like 'cleaning_%'`))[0].n === 0);
// mudar a chave da Casa não mexe na conta da limpeza (função separada)
await db.exec(`update platform_settings set value = '2000' where key = 'casa_travel_tier2_base_cents'`);
f = await fee(ROCHOSO); ok('chave casa_travel_tier2_base_cents a 20 € → Rochoso 29,00 €', f.travel_fee_cents === 2900, JSON.stringify(f));
await db.exec(`update platform_settings set value = '1500' where key = 'casa_travel_tier2_base_cents'`);

// ── B) preço fixo no Rochoso ──
console.error("bloco B");
await as(CLI);
let e = await erro(`select casa_criar_pedido('${S_TORNEIRA}', 1, '', '{}', 'R. da Procissão 11', 'Rochoso', '', ${ROCHOSO[0]}, ${ROCHOSO[1]}, ${horas}, 'cash', 'k-fixo-cash')`);
ok('torneira 40 € + 24 € = 64 € em dinheiro passa o limite de 40 € → dinheiro_acima_do_limite', e.includes('dinheiro_acima_do_limite'), e);
let r = (await q(`select casa_criar_pedido('${S_TORNEIRA}', 1, '', '{}', 'R. da Procissão 11', 'Rochoso', '', ${ROCHOSO[0]}, ${ROCHOSO[1]}, ${horas}, 'card', 'k-fixo-card') j`))[0].j;
ok('torneira no Rochoso (cartão): preço 40, deslocação 24, total 64, 23,8 km, aguarda_pagamento',
   r.preco_cents === 4000 && r.deslocacao_cents === 2400 && r.total_cents === 6400 && Number(r.deslocacao_km) === 23.8 && r.estado === 'aguarda_pagamento', JSON.stringify({ p: r.preco_cents, d: r.deslocacao_cents, t: r.total_cents, km: r.deslocacao_km, e: r.estado }));
const FIXO = r.id;
let pc = (await q(`select casa_pagamento_confirmado('${FIXO}', 'pi_teste1', 6400) j`))[0].j;
ok('valor retido = 64 € → vai à procura', pc.ok === true && pc.estado === 'procura', JSON.stringify(pc));
let av = await q(`select corpo from avisos where pedido = '${FIXO}' and tipo = 'casa_offer'`);
ok('oferta ao profissional diz "ganhas 58,00 €" (40 − 15% + 24 de deslocação)', av.length === 1 && av[0].corpo.includes('ganhas 58,00 €'), JSON.stringify(av));
await as(U1);
let of = (await q(`select casa_minhas_ofertas() j`))[0].j.find((o) => o.pedido_id === FIXO);
ok('casa_minhas_ofertas: ganho 5800, deslocacao_cents 2400, total 6400', of && of.ganho_cents === 5800 && of.deslocacao_cents === 2400 && of.total_cents === 6400, JSON.stringify(of));
let pj = (await q(`select _casa_pedido_json('${FIXO}', 'profissional') j`))[0].j;
ok('_casa_pedido_json devolve deslocacao_cents e km', pj.deslocacao_cents === 2400 && Number(pj.deslocacao_km) === 23.8);

// ── C) preço fixo no centro: deslocação 0, igual a antes ──
console.error("bloco C");
await as(CLI);
r = (await q(`select casa_criar_pedido('${S_QUADROS}', 1, '', '{}', 'Rua do Comércio 5', 'Guarda', '', ${CENTRO[0]}, ${CENTRO[1]}, ${horas}, 'cash', 'k-centro') j`))[0].j;
ok('quadros no centro (dinheiro): 25 € total, deslocação 0, procura', r.preco_cents === 2500 && r.deslocacao_cents === 0 && r.total_cents === 2500 && r.estado === 'procura', JSON.stringify({ p: r.preco_cents, d: r.deslocacao_cents, t: r.total_cents, e: r.estado }));
av = await q(`select corpo from avisos where pedido = '${r.id}' and tipo = 'casa_offer'`);
ok('oferta no centro diz "ganhas 21,25 €" (25 − 15%), como antes', av.length === 1 && av[0].corpo.includes('ganhas 21,25 €'), JSON.stringify(av));

// ── D) fora da área ──
console.error("bloco D");
e = await erro(`select casa_criar_pedido('${S_QUADROS}', 1, '', '{}', 'Longe 1', 'Longe', '', ${LONGE[0]}, ${LONGE[1]}, ${horas}, 'cash', 'k-longe')`);
ok('40 km → fora_da_area (não cria pedido)', e.includes('fora_da_area') && (await q(`select count(*)::int n from casa_pedidos where idempotency_key = 'k-longe'`))[0].n === 0, e);

// ── E) orçamento no Rochoso (o caso 7d87d9fc) ──
console.error("bloco E");
r = (await q(`select casa_criar_pedido('${S_COZINHA}', 1, 'Montar cozinha', '{}', 'R. da Procissão 11', 'Rochoso', '', ${ROCHOSO[0]}, ${ROCHOSO[1]}, ${horas}, 'cash', 'k-orc') j`))[0].j;
const ORC = r.id;
ok('pedido de orçamento no Rochoso: estado orcamentos, preço 0, deslocação 24, total 24', r.estado === 'orcamentos' && r.preco_cents === 0 && r.deslocacao_cents === 2400 && r.total_cents === 2400, JSON.stringify({ e: r.estado, p: r.preco_cents, d: r.deslocacao_cents, t: r.total_cents }));
await as(U1);
of = (await q(`select casa_minhas_ofertas() j`))[0].j.find((o) => o.pedido_id === ORC);
ok('convite a orçar leva deslocacao_cents 2400 (o profissional vê que ela se soma)', of && of.tipo === 'convite_orcamento' && of.deslocacao_cents === 2400, JSON.stringify(of));
const { id: Q1 } = (await q(`select casa_enviar_orcamento('${ORC}', 15000, 'Montar a cozinha toda', '', false, '', 240) j`))[0].j;
await as(U2);
const { id: Q2 } = (await q(`select casa_enviar_orcamento('${ORC}', 1000, 'Só os puxadores', '', false, '', 60) j`))[0].j;
await as(CLI);
e = await erro(`select casa_aceitar_orcamento('${Q1}', 'cash')`);
ok('aceitar 150 € + 24 € em dinheiro → dinheiro_acima_do_limite', e.includes('dinheiro_acima_do_limite'), e);
r = (await q(`select casa_aceitar_orcamento('${Q1}', 'card') j`))[0].j;
ok('aceitar 150 € (cartão): total 174 € = 150 + 24, aguarda_pagamento', r.total_cents === 17400 && r.preco_cents === 15000 && r.deslocacao_cents === 2400 && r.estado === 'aguarda_pagamento', JSON.stringify({ t: r.total_cents, p: r.preco_cents, d: r.deslocacao_cents, e: r.estado }));
pc = (await q(`select casa_pagamento_confirmado('${ORC}', 'pi_teste2', 17400) j`))[0].j;
ok('valor retido 174 € → aceite', pc.ok === true && pc.estado === 'aceite', JSON.stringify(pc));
av = await q(`select corpo from avisos where pedido = '${ORC}' and titulo = 'Orçamento aceite'`);
ok('aviso ao profissional: "ganhas 151,50 €" (150 − 15% + 24)', av.length === 1 && av[0].corpo.includes('ganhas 151,50 €'), JSON.stringify(av));
await db.exec(`update casa_pedidos set estado = 'concluido' where id = '${ORC}'`);
await db.exec(`select _casa_confirmar('${ORC}', false)`);
let p = (await q(`select comissao_cents, ganho_cents, total_cents, deslocacao_cents from casa_pedidos where id = '${ORC}'`))[0];
ok('confirmado: comissão 22,50 € (15% de 150, SEM deslocação), ganho 151,50 €', p.comissao_cents === 2250 && p.ganho_cents === 15150 && p.total_cents === 17400, JSON.stringify(p));
pj = (await q(`select _casa_pedido_json('${ORC}', 'admin') j`))[0].j;
ok('painel (vista admin): deslocacao_cents 2400, ganho 15150, comissão 2250', pj.deslocacao_cents === 2400 && pj.ganho_cents === 15150 && pj.comissao_cents === 2250);
const exp = (await q(`select admin_casa_exportar('ganhos', (now() - interval '1 day')::date, (now() + interval '1 day')::date) j`))[0].j.find((x) => x.pedido_id === ORC);
ok('exportação de ganhos leva deslocacao_cents', exp && exp.deslocacao_cents === 2400, JSON.stringify(exp));

// ── F) orçamento pequeno em dinheiro: 10 € + 24 € = 34 € ≤ 40 € passa ──
console.error("bloco F");
r = (await q(`select casa_criar_pedido('${S_COZINHA}', 1, 'Puxadores', '{}', 'R. da Procissão 11', 'Rochoso', '', ${ROCHOSO[0]}, ${ROCHOSO[1]}, ${horas}, 'cash', 'k-orc2') j`))[0].j;
const ORC2 = r.id;
await as(U2);
const { id: Q3 } = (await q(`select casa_enviar_orcamento('${ORC2}', 1000, 'Só os puxadores', '', false, '', 60) j`))[0].j;
await as(CLI);
r = (await q(`select casa_aceitar_orcamento('${Q3}', 'cash') j`))[0].j;
ok('aceitar 10 € em dinheiro no Rochoso: total 34 €, aceite', r.total_cents === 3400 && r.estado === 'aceite', JSON.stringify({ t: r.total_cents, e: r.estado }));
av = await q(`select corpo from avisos where pedido = '${ORC2}' and titulo = 'Orçamento aceite'`);
ok('aviso: "ganhas 32,50 €" (10 − 1,50 + 24)', av.length === 1 && av[0].corpo.includes('ganhas 32,50 €'), JSON.stringify(av));
// o profissional desiste: volta aos orçamentos com a deslocação ainda no total
await as(U2);
await q(`select casa_desistir('${ORC2}', 'imprevisto')`);
p = (await q(`select estado, preco_cents, total_cents, deslocacao_cents from casa_pedidos where id = '${ORC2}'`))[0];
ok('desistir: orcamentos, preço 0, total = deslocação 24 €', p.estado === 'orcamentos' && p.preco_cents === 0 && p.total_cents === 2400 && p.deslocacao_cents === 2400, JSON.stringify(p));

// ── G) pedido antigo: nada muda ──
console.error("bloco G");
await db.exec(`select _casa_confirmar('${ANTIGO}', false)`);
p = (await q(`select comissao_cents, ganho_cents, deslocacao_cents from casa_pedidos where id = '${ANTIGO}'`))[0];
ok('pedido antigo (deslocação 0): comissão 12,00 € de 80 €, ganho 68,00 € — igual a antes', p.comissao_cents === 1200 && p.ganho_cents === 6800 && p.deslocacao_cents === 0, JSON.stringify(p));

// ── H) o texto das 7 funções trocadas mudou de facto ──
console.error("bloco H");
const tem = async (fn, txt) => (await q(`select pg_get_functiondef('${fn}'::regprocedure) d`))[0].d.includes(txt);
ok('_casa_confirmar trocada', await tem('public._casa_confirmar(uuid, boolean)', 'p.total_cents - p.deslocacao_cents'));
ok('_casa_proxima_oferta trocada', await tem('public._casa_proxima_oferta(uuid)', 'b.total_cents - b.deslocacao_cents'));
ok('casa_pagamento_confirmado trocada', await tem('public.casa_pagamento_confirmado(uuid, text, integer, text, text)', 'p.total_cents - p.deslocacao_cents'));
ok('casa_desistir trocada', await tem('public.casa_desistir(uuid, text)', 'extras_cents + deslocacao_cents'));

console.log(out.join('\n'));
console.log(`\n${out.filter((l) => l.startsWith('PASS')).length}/${out.length} verificações passaram`);
