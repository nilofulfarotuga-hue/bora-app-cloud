// supabase/functions/vendas-whatsapp/index.ts
// v1 (16/12/2026 — missão vendas-whatsapp, ordem do Danilo 09:41/09:43 + adendo 10:15).
// O robô do WhatsApp da loja VENDE: guião de vendedor com passos fixos (opções numeradas, uma
// pergunta por mensagem, máximo 3 linhas). Quem chama é o servidor do WhatsApp do PC
// (cerebro/vendas.py) antes do cérebro de sempre (voz-cerebro): se a mensagem não é de venda,
// devolve tratou=false e o cérebro de sempre responde.
//
// PUBLICAR COM verify_jwt = false; só o servidor entra (chamadaDoServidor).
//
// Nada de preços, taxas ou comissões novas: os preços vêm da pesquisa da app
// (assistant_search_products → display_price), o resumo vem da cotação OFICIAL
// (quote_order_pricing, pela _b38_cotacao_oficial quando há conta), o pedido a dinheiro nasce pelo
// create_order da app (vendas_wa_criar_pedido) e o cartão/MB Way é o link do pedido por telefone
// (pedido_telefone_montar/cotar/confirmar → web/pagar.html → stripe-webhook com draft_id).
// Esta função NUNCA cria PaymentIntents, nunca mexe em carteiras e nunca toca no stripe-webhook.
//
// Ações (POST JSON):
//   { acao: 'mensagem', numero, texto, papel?, nome_guardado?, teste? } → { ok, tratou, textos[], passo }
//   { acao: 'estado', numero }                                          → a conversa (para provas)

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
import { secretKey } from '../_shared/keys.ts';
import { chamadaDoServidor } from '../_shared/chaves.ts';
import * as L from './logica.ts';
import { entender, type Intencao, respondeSozinha } from './intencao.ts';

const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
const LINK_APP = 'boraguarda.com/baixar';
const GUARDA: [number, number] = [40.5373, -7.2676];
const OVOS_ID = 'ovos-frescos-guarda';
const PAPEIS_SEM_VENDA = ['estafeta', 'motorista', 'parceiro', 'loja', 'equipa', 'dono', 'prestador'];

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

// deno-lint-ignore no-explicit-any
type Sb = any;
// deno-lint-ignore no-explicit-any
type Obj = Record<string, any>;

interface Conversa {
  numero: string;
  user_id: string | null;
  passo: string;
  categoria: string | null;
  loja_id: string | null;
  carrinho: L.ItemCarrinho[];
  opcoes: Obj | null;
  cadastro: Obj;
  morada: Obj | null;
  quando: string | null;
  agendar_para: string | null;
  pagamento: string | null;
  cotacao: Obj | null;
  sugestao_feita: boolean;
  pedido_id: number | null;
  teste: boolean;
  lembrete_em: string | null;
  ultima_msg_em: string;
}

interface Loja {
  id: string; name: string; category: string; is_partner: boolean;
  lat: number | null; lng: number | null; address: string | null;
}

interface Ctx {
  admin: Sb;
  conv: Conversa;
  texto: string;
  numero: string;
  teste: boolean;
  nomeGuardado: string | null;
  saidas: string[];
  motivo?: string;            // 'queixa' = vai para uma pessoa da equipa
}

// ── Definições (60 s em memória) ─────────────────────────────────────────────
const cache = new Map<string, { v: unknown; t: number }>();
async function cfg(admin: Sb, key: string): Promise<unknown> {
  const c = cache.get(key);
  if (c && Date.now() - c.t < 60_000) return c.v;
  const { data } = await admin.from('platform_settings').select('value').eq('key', key).maybeSingle();
  cache.set(key, { v: data?.value ?? null, t: Date.now() });
  return data?.value ?? null;
}

// ── Conversa ─────────────────────────────────────────────────────────────────
function conversaNova(numero: string, teste: boolean): Conversa {
  return {
    numero, user_id: null, passo: 'inicio', categoria: null, loja_id: null, carrinho: [], opcoes: null,
    cadastro: {}, morada: null, quando: null, agendar_para: null, pagamento: null, cotacao: null,
    sugestao_feita: false, pedido_id: null, teste, lembrete_em: null, ultima_msg_em: new Date().toISOString(),
  };
}

function recomecar(c: Conversa): void {
  Object.assign(c, {
    passo: 'inicio', categoria: null, loja_id: null, carrinho: [], opcoes: null, quando: null,
    agendar_para: null, pagamento: null, cotacao: null, sugestao_feita: false, lembrete_em: null,
    cadastro: { ...c.cadastro, _dados_ok: undefined },   // cada pedido volta a confirmar morada e nome
  });
}

async function lerConversa(admin: Sb, numero: string, teste: boolean): Promise<Conversa> {
  const { data } = await admin.from('vendas_whatsapp_conversas').select('*').eq('numero', numero).maybeSingle();
  if (!data) return conversaNova(numero, teste);
  return { ...data, carrinho: Array.isArray(data.carrinho) ? data.carrinho : [], cadastro: data.cadastro ?? {} } as Conversa;
}

async function guardarConversa(admin: Sb, c: Conversa): Promise<void> {
  const { error } = await admin.from('vendas_whatsapp_conversas').upsert({
    ...c, ultima_msg_em: new Date().toISOString(), atualizado_em: new Date().toISOString(),
  }, { onConflict: 'numero' });
  if (error) console.error('[vendas-whatsapp] guardar conversa:', error.message);
}

// ── Lojas e produtos ─────────────────────────────────────────────────────────
async function loja(admin: Sb, id: string): Promise<Loja | null> {
  const { data } = await admin.from('restaurants')
    .select('id, name, category, is_partner, lat, lng, address').eq('id', id).maybeSingle();
  return data ? { ...data, is_partner: data.is_partner === true } as Loja : null;
}

let lojasCache: { t: number; v: Obj[] } | null = null;
async function lojasVisiveis(admin: Sb, categoria: string | null): Promise<Obj[]> {
  if (!lojasCache || Date.now() - lojasCache.t > 30_000) {
    const { data, error } = await admin.rpc('vendas_wa_lojas', { p_categoria: null });
    if (error) { console.error('[vendas-whatsapp] lojas:', error.message); return []; }
    lojasCache = { t: Date.now(), v: (data ?? []) as Obj[] };
  }
  const todas = lojasCache.v;
  if (!categoria) return todas;
  if (categoria === 'ovos') return todas.filter((l) => l.loja_id === OVOS_ID);
  if (categoria === 'store') return todas.filter((l) => ['store', 'festas'].includes(l.categoria) && l.loja_id !== OVOS_ID);
  return todas.filter((l) => l.categoria === categoria);
}

async function estadoDaLoja(admin: Sb, id: string): Promise<Obj | null> {
  const todas = await lojasVisiveis(admin, null);
  return todas.find((l) => l.loja_id === id) ?? null;
}

interface Achado {
  product_id: string; name: string; restaurant_id: string; restaurant_name: string; is_partner: boolean;
  price: number; display_price: number; maior_18: boolean; score: number; confidence: string;
}

async function procurar(admin: Sb, texto: string, lojaId: string | null, limite = 6): Promise<Achado[]> {
  const { data, error } = await admin.rpc('assistant_search_products', {
    p_query: texto.slice(0, 120), p_restaurant_id: lojaId, p_limit: limite, p_embedding: null, p_per_store: false,
  });
  if (error) { console.error('[vendas-whatsapp] procurar:', error.message); return []; }
  let lista = ((data ?? []) as Achado[]).filter((a) => Number(a.display_price) > 0 && !a.maior_18);
  // Só lojas que a app mostra a todos.
  const visiveis = new Set((await lojasVisiveis(admin, null)).map((l) => l.loja_id));
  lista = lista.filter((a) => visiveis.has(a.restaurant_id));
  // Produtos com opções para escolher (tamanho, molho…) não entram pela conversa nesta versão.
  if (lista.length) {
    const { data: g } = await admin.from('product_option_groups').select('product_id')
      .in('product_id', lista.map((a) => a.product_id));
    const comOpcoes = new Set(((g ?? []) as Obj[]).map((x) => x.product_id));
    lista = lista.filter((a) => !comOpcoes.has(a.product_id));
  }
  return lista;
}

/** Produtos de uma loja já no formato da pesquisa (preço da app), sem os que têm opções nem +18. */
async function produtosComPreco(admin: Sb, lojaId: string, ids: string[] | null, limite = 8): Promise<Achado[]> {
  const l = await loja(admin, lojaId);
  if (!l) return [];
  let q = admin.from('products').select('id, name, price, age_restricted')
    .eq('restaurant_id', lojaId).eq('is_available', true).gt('price', 0);
  if (ids) q = q.in('id', ids);
  const { data } = await q.order('sort_order', { ascending: true }).limit(limite);
  const prods = ((data ?? []) as Obj[]).filter((p) => !p.age_restricted);
  if (!prods.length) return [];
  const { data: g } = await admin.from('product_option_groups').select('product_id').in('product_id', prods.map((p) => p.id));
  const comOpcoes = new Set(((g ?? []) as Obj[]).map((x) => x.product_id));
  const margem = Number(await cfg(admin, 'non_partner_markup_pct') ?? 0.15);
  return prods.filter((p) => !comOpcoes.has(p.id)).map((p) => ({
    product_id: p.id, name: p.name, restaurant_id: lojaId, restaurant_name: l.name, is_partner: l.is_partner,
    price: Number(p.price), display_price: L.precoApp(Number(p.price), l.is_partner, margem),
    maior_18: false, score: 1, confidence: 'alta',
  }));
}

// ── Morada (Google, a mesma chave do pedido por telefone) ────────────────────
let chaveGoogle: string | null = null;
async function obterChaveGoogle(admin: Sb): Promise<string | null> {
  if (chaveGoogle) return chaveGoogle;
  const env = Deno.env.get('GOOGLE_MAPS_SERVER_KEY');
  if (env) return (chaveGoogle = env);
  const { data } = await admin.from('server_config').select('valor').eq('chave', 'google_maps_server_key').maybeSingle();
  chaveGoogle = (data?.valor as string | undefined) ?? null;
  return chaveGoogle;
}

async function geocodificar(admin: Sb, morada: string): Promise<Obj | null> {
  const chave = await obterChaveGoogle(admin);
  if (!chave) return null;
  const url = `https://maps.googleapis.com/maps/api/geocode/json?address=${encodeURIComponent(morada)}` +
    `&components=country:PT&region=pt&language=pt-PT&bounds=40.45,-7.40|40.62,-7.15&key=${chave}`;
  try {
    const d = await (await fetch(url)).json();
    const g = d?.results?.[0];
    const loc = g?.geometry?.location;
    if (typeof loc?.lat !== 'number' || typeof loc?.lng !== 'number') return null;
    const comp = (t: string) => (g.address_components ?? []).find((c: Obj) => (c.types ?? []).includes(t))?.long_name ?? null;
    const rua = [comp('route'), comp('street_number')].filter(Boolean).join(', ');
    return {
      lat: loc.lat, lng: loc.lng, formatada: String(g.formatted_address ?? morada),
      rua: rua || null, cidade: comp('locality') ?? comp('administrative_area_level_2') ?? 'Guarda',
      codigo_postal: comp('postal_code'), parcial: g.partial_match === true,
    };
  } catch (_) {
    return null;
  }
}

async function kmEstrada(admin: Sb, de: [number, number], para: [number, number]): Promise<number | null> {
  const chave = await obterChaveGoogle(admin);
  if (!chave) return null;
  const url = `https://maps.googleapis.com/maps/api/distancematrix/json?origins=${de[0]},${de[1]}` +
    `&destinations=${para[0]},${para[1]}&mode=driving&language=pt-PT&key=${chave}`;
  try {
    const m = (await (await fetch(url)).json())?.rows?.[0]?.elements?.[0]?.distance?.value;
    return typeof m === 'number' ? Math.round(m / 10) / 100 : null;
  } catch (_) {
    return null;
  }
}

async function distancia(admin: Sb, l: Loja, destino: [number, number], exata: boolean): Promise<number> {
  const reta = L.kmLinhaReta([Number(l.lat), Number(l.lng)], destino);
  const fator = Number(await cfg(admin, 'pedido_telefone_fator_estrada') ?? 1.3) || 1.3;
  if (exata) {
    const km = await kmEstrada(admin, [Number(l.lat), Number(l.lng)], destino);
    // O create_order recusa distâncias menores que a linha reta.
    if (km !== null && km >= reta && km <= Math.max(reta * 3, 1)) return Math.max(Math.round(km * 100) / 100, 0.1);
  }
  return Math.max(Math.round(Math.max(reta * fator, reta) * 100) / 100, 0.1);
}

// ── Conta ────────────────────────────────────────────────────────────────────
async function contaDoNumero(admin: Sb, numero: string, teste: boolean): Promise<Obj | null> {
  if (teste) {
    // Número de teste: SEMPRE a conta de teste (os pedidos ficam de teste e o despacho é o de demo).
    const email = `wa${numero}@boraapp.test`;
    const { data } = await admin.from('users').select('id, name').eq('email', email).maybeSingle();
    return data ? { user_id: data.id, nome: data.name, papel: 'cliente' } : null;
  }
  const { data } = await admin.rpc('voz_identificar', { p_tel: '+' + numero });
  return data?.user_id ? data as Obj : null;
}

async function moradaGuardada(admin: Sb, userId: string): Promise<Obj | null> {
  const { data } = await admin.from('client_addresses')
    .select('address, street, city, postal_code, lat, lng, details, is_default, updated_at')
    .eq('user_id', userId).not('lat', 'is', null)
    .order('is_default', { ascending: false }).order('updated_at', { ascending: false }).limit(1);
  const a = (data ?? [])[0];
  if (!a) return null;
  return {
    texto: a.address ?? [a.street, a.postal_code, a.city].filter(Boolean).join(', '),
    rua: a.street, cidade: a.city ?? 'Guarda', codigo_postal: a.postal_code, lat: a.lat, lng: a.lng,
  };
}

async function criarConta(ctx: Ctx): Promise<{ user_id: string } | { erro: string }> {
  const { admin, conv, numero, teste } = ctx;
  const cad = conv.cadastro;
  const tel = L.telefoneE164(cad.telefone ?? numero) ?? '+' + numero;
  const emailReal = cad.email ? String(cad.email) : null;
  let email = teste ? `wa${numero}@boraapp.test` : (emailReal ?? `wa${numero}@whatsapp.boraguarda.com`);
  const meta = { bora_name: cad.nome, bora_phone: tel, bora_role: 'client', origem: 'whatsapp' };
  const tentar = (e: string, comTelefone: boolean) => admin.auth.admin.createUser({
    email: e, email_confirm: true, user_metadata: meta,
    ...(comTelefone ? { phone: tel, phone_confirm: true } : {}),
  });
  // Teste: sem telefone na conta (o número de teste do Danilo já tem a conta dele).
  let { data, error } = await tentar(email, !teste);
  if (error && emailReal && !teste) {
    email = `wa${numero}@whatsapp.boraguarda.com`;   // o email já tinha conta: fica o sintético
    ({ data, error } = await tentar(email, true));
  }
  if (error || !data?.user?.id) {
    console.error('[vendas-whatsapp] criar conta:', error?.message);
    return { erro: 'criar_conta_falhou' };
  }
  const uid = data.user.id as string;
  // A linha de public.users nasce pelo gatilho do Auth; marca-se a origem.
  for (let i = 0; i < 5; i++) {
    const { data: u } = await admin.from('users').update({ origem: 'whatsapp', platform: 'whatsapp', phone: tel, name: cad.nome })
      .eq('id', uid).select('id');
    if (u && u.length) break;
    await new Promise((r) => setTimeout(r, 300));
  }
  if (conv.morada) {
    await admin.from('client_addresses').insert({
      user_id: uid, label: 'Casa', address: conv.morada.texto, street: conv.morada.rua ?? conv.morada.texto,
      city: conv.morada.cidade ?? 'Guarda', postal_code: conv.morada.codigo_postal, lat: conv.morada.lat,
      lng: conv.morada.lng, is_default: true, details: conv.morada.detalhes ?? null,
    });
  }
  if (cad.nif) {
    await admin.from('client_billing_profile').upsert({ user_id: uid, nif: cad.nif, nome: cad.nome, updated_at: new Date().toISOString() }, { onConflict: 'user_id' });
  }
  return { user_id: uid };
}

// ── Cotação e pedido ─────────────────────────────────────────────────────────
const EMAIL_COTACAO = 'cotacao-whatsapp@boraapp.test';
let idCotacao: string | null = null;
/** Conta técnica (de teste, sem pedidos, nunca compra) só para cotar antes de a pessoa ter conta. */
async function contaDeCotacao(admin: Sb): Promise<string | null> {
  if (idCotacao) return idCotacao;
  const { data } = await admin.from('users').select('id').eq('email', EMAIL_COTACAO).maybeSingle();
  if (data?.id) return (idCotacao = String(data.id));
  const { data: c, error } = await admin.auth.admin.createUser({
    email: EMAIL_COTACAO, email_confirm: true,
    user_metadata: { bora_name: 'Cotação WhatsApp (técnica)', bora_role: 'client', origem: 'whatsapp-cotacao' },
  });
  if (error || !c?.user?.id) { console.error('[vendas-whatsapp] conta de cotação:', error?.message); return null; }
  return (idCotacao = String(c.user.id));
}

function entradaBase(conv: Conversa, l: Loja, destino: [number, number], km: number, metodo: string): Obj {
  const tipo = L.tipoDoPedido(l.category, l.is_partner);
  const m = conv.morada ?? {};
  return {
    service_type: tipo.service_type,
    order_type: tipo.order_type,
    is_partner_store: l.is_partner,
    restaurant_id: l.id,
    vendor_name: l.name,
    distance_km: km,
    apartment_delivery: false,
    payment_method: metodo,
    subtotal: L.subtotalCarrinho(conv.carrinho),
    bag_count: 1,
    requires_car: false,
    include_debt: false,
    pickup_lat: l.lat, pickup_lng: l.lng, pickup_address: l.address,
    dropoff_lat: destino[0], dropoff_lng: destino[1],
    destination_lat: destino[0], destination_lng: destino[1],
    dropoff_address: m.texto ?? null,
    dropoff_street: m.rua ?? m.texto ?? null,
    dropoff_city: m.cidade ?? 'Guarda',
    dropoff_postal_code: m.codigo_postal ?? null,
    customer_name: conv.cadastro?.nome ?? null,
    client_phone: L.telefoneE164(conv.cadastro?.telefone ?? conv.numero) ?? '+' + conv.numero,
    customer_notes: 'Pedido pelo WhatsApp' + (m.detalhes ? ' · ' + m.detalhes : ''),
    product_lines: conv.carrinho.map((i) => ({ product_id: i.product_id, quantity: i.qtd, unit_price: i.preco_base, name: i.nome })),
    items: conv.carrinho.map((i) => ({
      productId: i.product_id, name: i.nome, price: i.preco, basePrice: i.preco_base, quantity: i.qtd,
      purchaseStatus: 'pending', deposit_units: 0, selected_options: [], selected_options_priced: [],
    })),
  };
}

async function cotar(ctx: Ctx, l: Loja): Promise<Obj | null> {
  const { admin, conv } = ctx;
  const temMorada = conv.morada?.lat != null;
  const destino: [number, number] = temMorada ? [Number(conv.morada!.lat), Number(conv.morada!.lng)] : GUARDA;
  const km = await distancia(admin, l, destino, temMorada);
  const entrada = entradaBase(conv, l, destino, km, 'cash');
  // A quote_order_pricing exige uma conta (AUTH_REQUIRED). Sem conta ainda (antes do cadastro), cota-se em
  // nome de uma conta técnica SEM pedidos — igual a um cliente novo; depois do cadastro volta a cotar-se
  // com a conta verdadeira (cad_fim).
  const quem = conv.user_id ?? await contaDeCotacao(admin);
  if (!quem) return null;
  const { data, error } = await admin.rpc('_b38_cotacao_oficial', { p_user: quem, p_entrada: entrada });
  if (error || !data || data.erro_cotacao) {
    console.error('[vendas-whatsapp] cotar:', error?.message ?? data?.erro_cotacao);
    return null;
  }
  return { ...data, _km: km, _estimada: !temMorada };
}

function totalDaCotacao(q: Obj): number {
  return Number(q.customer_total ?? q.charge_total ?? 0);
}

// ── Textos de cada passo ─────────────────────────────────────────────────────
function menuInicial(_c: Conversa, ultimo: Obj | null): L.Opcao[] {
  if (!ultimo) return L.CATEGORIAS;
  return [
    { n: 1, rotulo: `Repetir o último (${ultimo.loja})`, valor: 'repetir' },
    { n: 2, rotulo: 'Mercado', valor: 'supermarket' },
    { n: 3, rotulo: 'Comida', valor: 'restaurant' },
    { n: 4, rotulo: 'Farmácia', valor: 'pharmacy' },
    { n: 5, rotulo: 'Ovos frescos', valor: 'ovos' },
    { n: 6, rotulo: 'Lojas e serviços', valor: 'store' },
  ];
}

async function ultimoPedido(admin: Sb, userId: string | null): Promise<Obj | null> {
  if (!userId) return null;
  const { data } = await admin.from('orders').select('restaurant_id, vendor_name, items, status')
    .eq('user_id', userId).eq('status', 'delivered').order('created_at', { ascending: false }).limit(1);
  const o = (data ?? [])[0];
  if (!o?.restaurant_id || !Array.isArray(o.items) || !o.items.length) return null;
  const e = await estadoDaLoja(admin, o.restaurant_id);
  if (!e) return null;
  return { loja_id: o.restaurant_id, loja: e.nome, itens: o.items };
}

async function abertura(ctx: Ctx, nomeDaConta: string | null): Promise<void> {
  const nome = L.nomeDePessoa(nomeDaConta);
  const ult = await ultimoPedido(ctx.admin, ctx.conv.user_id);
  const opcoes = menuInicial(ctx.conv, ult);
  ctx.conv.passo = 'categoria';
  ctx.conv.opcoes = { tipo: 'categorias', lista: opcoes, ultimo: ult };
  const ola = nome ? `Olá ${L.primeiroNome(nome)}! 👋 O que precisas hoje?` : 'Olá! 👋 Aqui é a Bora, entregas na Guarda.\nO que precisas hoje?';
  ctx.saidas.push(ult
    ? `${ola} Queres repetir o último pedido (${ult.loja}) ou outra coisa?`
    : `${ola} Diz-me por palavras tuas: "uma pizza", "pão e leite", "30 ovos"…`);
}

async function mostrarLojas(ctx: Ctx, categoria: string, pagina = 0): Promise<void> {
  const { admin, conv } = ctx;
  conv.categoria = categoria;
  if (categoria === 'servicos') {
    recomecar(conv);
    ctx.saidas.push(`Limpeza e recados pedes na app Bora 👉 ${LINK_APP}\nOu diz-me o que precisas e eu passo à equipa.`);
    return;
  }
  if (categoria === 'ovos') return escolherLoja(ctx, OVOS_ID);
  const lojas = await lojasVisiveis(admin, categoria);
  if (!lojas.length) {
    recomecar(conv);
    ctx.saidas.push('De momento não temos lojas dessas. Temos mercado, comida, farmácia e ovos frescos. O que te apetece?');
    conv.passo = 'categoria';
    conv.opcoes = { tipo: 'categorias', lista: L.CATEGORIAS };
    return;
  }
  if (lojas.length === 1) return escolherLoja(ctx, lojas[0].loja_id);
  const inicio = pagina * 5;
  const fatia = lojas.length <= 6 ? lojas : lojas.slice(inicio, inicio + 5);
  const lista: L.Opcao[] = fatia.map((l, i) => ({
    n: i + 1, rotulo: l.aberta ? l.nome : `${l.nome} (fechada)`, valor: l.loja_id,
  }));
  if (lojas.length > 6 && inicio + 5 < lojas.length) lista.push({ n: lista.length + 1, rotulo: 'Ver mais', valor: '__mais' });
  conv.passo = 'loja';
  conv.opcoes = { tipo: 'lojas', lista, pagina, categoria };
  const temMais = lista.some((o) => o.valor === '__mais');
  ctx.saidas.push(`Temos ${L.emFrase(lista.filter((o) => o.valor !== '__mais').map((o) => o.rotulo), 'e')}.\nDe qual queres?${temMais ? ' Há mais, é só dizeres "ver mais".' : ''}`);
}

async function escolherLoja(ctx: Ctx, lojaId: string): Promise<void> {
  const { admin, conv } = ctx;
  if (conv.loja_id && conv.loja_id !== lojaId && conv.carrinho.length) {
    // Uma loja por pedido: troca de loja esvazia o carrinho.
    conv.carrinho = [];
  }
  conv.loja_id = lojaId;
  const e = await estadoDaLoja(admin, lojaId);
  const nome = e?.nome ?? 'loja';
  const fechada = e && !e.aberta ? `A ${nome} está fechada agora${e.abre_as ? ` (abre às ${String(e.abre_as).slice(0, 5)})` : ''}, mas podes marcar.` : null;
  const prods = await produtosComPreco(admin, lojaId, null, 7);
  if (prods.length > 0 && prods.length <= 3) {
    // Loja pequena (ex.: ovos): mostra tudo já, com o preço da app.
    mostrarOpcoesProduto(ctx, prods, null, fechada ?? `Na ${nome} temos:`);
    return;
  }
  conv.passo = 'produtos';
  conv.opcoes = null;
  ctx.saidas.push(L.tresLinhas([fechada ?? '', `Diz o que queres da ${nome}, pode ser lista ou áudio 🎤`]));
}

function mostrarOpcoesProduto(ctx: Ctx, achados: Achado[], item: Obj | null, cabeca: string | null): void {
  const lista = achados.slice(0, 3).map((a, i) => ({
    n: i + 1,
    rotulo: `${a.name} ${L.eurosDeNumero(a.display_price)}${ctx.conv.loja_id ? '' : ` (${a.restaurant_name})`}`,
    valor: a.product_id,
  }));
  ctx.conv.passo = 'escolher_produto';
  ctx.conv.opcoes = { ...(ctx.conv.opcoes ?? {}), tipo: 'produtos', lista, achados: achados.slice(0, 3), item };
  ctx.saidas.push(L.tresLinhas([cabeca ?? (lista.length > 1 ? 'Encontrei isto:' : ''), L.emPontos(lista), lista.length > 1 ? 'Qual queres?' : 'É este?']));
}

async function perguntarMais(ctx: Ctx, prefixo: string | null): Promise<void> {
  const fila: Obj[] = ctx.conv.opcoes?.fila ?? [];
  if (fila.length) {
    const [prox, ...resto] = fila;
    ctx.conv.opcoes = { fila: resto };
    return await tratarItem(ctx, prox, prefixo);
  }
  ctx.conv.passo = 'mais';
  ctx.conv.opcoes = null;
  ctx.saidas.push(L.tresLinhas([prefixo ?? '', 'Mais alguma coisa, ou fechamos?']));
}

function juntar(ctx: Ctx, a: Achado, qtd: number): string {
  const c = ctx.conv;
  if (!c.loja_id) c.loja_id = a.restaurant_id;
  const ja = c.carrinho.find((i) => i.product_id === a.product_id);
  if (ja) ja.qtd = Math.min(ja.qtd + qtd, 20);
  else c.carrinho.push({ product_id: a.product_id, nome: a.name, qtd, preco: Number(a.display_price), preco_base: Number(a.price) });
  return `Juntei ${qtd}x ${a.name} · ${L.eurosDeNumero(Number(a.display_price) * qtd)} ✅`;
}

/** Um item pedido ("6 ovos", "pão"): procura, junta se for claro, senão pergunta. */
async function tratarItem(ctx: Ctx, item: Obj, prefixo: string | null): Promise<void> {
  const { admin, conv } = ctx;
  const achados = await procurar(admin, item.texto, conv.loja_id, 6);
  if (!achados.length) {
    const fila0: Obj[] = conv.opcoes?.fila ?? [];
    // ADENDO 3 (20/12): o que não parece produto nunca leva "Não encontrei". Num item solto sobe ao super cérebro;
    // numa lista salta-se calado e segue o resto.
    if (fila0.length && !L.pareceProduto(String(item.texto))) {
      const [prox, ...resto] = fila0; conv.opcoes = { fila: resto }; return await tratarItem(ctx, prox, prefixo);
    }
    if (!fila0.length) {
      if (prefixo || ctx.saidas.length) { await perguntarMais(ctx, prefixo); return; }
      ctx.motivo = 'subir';
      return;
    }
    const onde = conv.loja_id ? ` na ${(await estadoDaLoja(admin, conv.loja_id))?.nome ?? 'loja'}` : '';
    const fila: Obj[] = conv.opcoes?.fila ?? [];
    if (fila.length) {
      // Salta este e segue com o resto da lista.
      return perguntarMais(ctx, L.tresLinhas([prefixo ?? '', `Não encontrei "${item.texto}"${onde}.`]));
    }
    conv.passo = conv.carrinho.length ? 'mais' : 'produtos';
    ctx.saidas.push(L.tresLinhas([prefixo ?? '',
      `Não encontrei "${String(item.texto).slice(0, 40)}"${onde}. ${conv.carrinho.length
        ? 'Diz-me outro nome, ou escreve "fechar" para acabarmos o pedido.'
        : 'Diz-me outro nome, ou escreve "falar com alguém" e passo à equipa.'}`]));
    return;
  }
  // "60 ovos": se UM dos resultados tem o 60 na embalagem, é esse (a pesquisa nem sempre o põe em 1.º).
  const daEmbalagem = achados.filter((a) => L.numeroEEmbalagem(item.numeroNoTexto, a.name));
  const primeiro = daEmbalagem.length >= 1 ? daEmbalagem[0] : achados[0];
  const embalagem = daEmbalagem.length >= 1;
  const nomeBate = L.semAcentos(primeiro.name.toLowerCase()).includes(L.semAcentos(String(item.texto).toLowerCase()));
  const claro = embalagem
    || (primeiro.confidence === 'alta' && (achados.length === 1 || nomeBate && Number(primeiro.score) - Number(achados[1].score) >= 0.03));
  if (claro && (!conv.loja_id || conv.loja_id === primeiro.restaurant_id)) {
    const qtd = embalagem ? (item.caixas ?? 1) : item.qtd;
    if (qtd && qtd >= 1 && qtd <= 20) {
      return perguntarMais(ctx, L.tresLinhas([prefixo ?? '', juntar(ctx, primeiro, qtd)]));
    }
    conv.passo = 'quantidade';
    conv.opcoes = { ...(conv.opcoes ?? {}), produto: primeiro };
    ctx.saidas.push(L.tresLinhas([prefixo ?? '',
      `${primeiro.name} · ${L.eurosDeNumero(primeiro.display_price)}${conv.loja_id ? '' : ` (${primeiro.restaurant_name})`}`, 'Quantos?']));
    return;
  }
  mostrarOpcoesProduto(ctx, achados, item, prefixo);
}

/** "sim", "não" ou um número solto quando se esperava o nome de um produto: nunca vai para a pesquisa. */
async function respostaSoltaSemProduto(ctx: Ctx, texto: string): Promise<boolean> {
  const { conv } = ctx;
  const lista = (conv.opcoes?.lista ?? []) as L.Opcao[];
  if (L.eNao(texto) && L.numeroDaResposta(texto) === null) {
    if (conv.carrinho.length) { await perguntarMais(ctx, null); return true; }
    conv.passo = 'produtos';
    conv.opcoes = null;
    ctx.saidas.push('Está bem 🙂 Diz-me o nome do que procuras.');
    return true;
  }
  if (!L.eSim(texto) && !L.eNao(texto) && L.numeroDaResposta(texto) === null) return false;
  ctx.saidas.push(conv.passo === 'escolher_produto' && lista.length
    ? `Qual destes queres?\n${L.emPontos(lista)}`
    : 'Diz-me o nome do que queres, pode ser lista ou áudio 🎤');
  return true;
}

async function tratarLista(ctx: Ctx, texto: string, prefixo: string | null = null): Promise<void> {
  const itens = L.itensDaLista(texto).map((s) => L.quantidadeETexto(s)).filter((i) => i.texto.length >= 2);
  if (!itens.length) {
    ctx.conv.passo = ctx.conv.carrinho.length ? 'mais' : 'produtos';
    ctx.saidas.push('Diz o que queres, pode ser lista ou áudio 🎤');
    return;
  }
  const [primeiro, ...resto] = itens;
  ctx.conv.opcoes = { fila: resto };
  await tratarItem(ctx, primeiro, prefixo);
}

async function sugerir(ctx: Ctx): Promise<boolean> {
  const { admin, conv } = ctx;
  if (conv.sugestao_feita || !conv.loja_id) return false;
  conv.sugestao_feita = true;
  const noCarrinho = new Set(conv.carrinho.map((i) => i.product_id));
  const { data } = await admin.from('products').select('id, name, is_on_sale, is_popular')
    .eq('restaurant_id', conv.loja_id).eq('is_available', true).gt('price', 0)
    .or('is_on_sale.eq.true,is_popular.eq.true').order('is_on_sale', { ascending: false }).limit(10);
  const candidatos = ((data ?? []) as Obj[]).filter((p) => !noCarrinho.has(p.id));
  const comPreco = candidatos.length ? await produtosComPreco(admin, conv.loja_id, candidatos.map((p) => p.id), 10) : [];
  for (const p of candidatos) {
    const a = comPreco.find((x) => x.product_id === p.id);
    if (!a) continue;
    conv.passo = 'sugestao';
    conv.opcoes = { tipo: 'sugestao', produto: a };
    ctx.saidas.push(`${p.is_on_sale ? 'Está em promoção' : 'Muito pedido'}: ${a.name} por ${L.eurosDeNumero(a.display_price)}. Juntamos?`);
    return true;
  }
  return false;
}

async function resumo(ctx: Ctx): Promise<void> {
  const { admin, conv } = ctx;
  const l = conv.loja_id ? await loja(admin, conv.loja_id) : null;
  if (!l || !conv.carrinho.length) {
    recomecar(conv);
    ctx.saidas.push('O carrinho ficou vazio. O que queres pedir?');
    conv.passo = 'categoria';
    conv.opcoes = { tipo: 'categorias', lista: L.CATEGORIAS };
    return;
  }
  const q = await cotar(ctx, l);
  if (!q) {
    ctx.saidas.push('Não consegui fazer as contas agora. Tenta daqui a um minuto, ou pede pela app 👉 ' + LINK_APP);
    return;
  }
  conv.cotacao = q;
  conv.passo = 'resumo';
  // Com conta: a morada guardada e o nome vão no resumo, e o "sim" confirma tudo de uma vez.
  const dados = conv.user_id && conv.morada?.lat && L.nomeDePessoa(conv.cadastro?.nome) ? assinaturaDados(conv) : null;
  conv.opcoes = dados ? { dados } : null;
  const itens = conv.carrinho.length <= 3
    ? conv.carrinho.map(L.linhaDoItem).join('; ')
    : `${conv.carrinho.reduce((s, i) => s + i.qtd, 0)} produtos · ${L.eurosDeNumero(L.subtotalCarrinho(conv.carrinho))}`;
  const extras: string[] = [];
  extras.push(`Entrega ${q._estimada ? 'desde ' : ''}${L.eurosDeNumero(q.delivery_fee)}`);
  extras.push(`Serviço ${L.eurosDeNumero(q.service_fee)}`);
  if (Number(q.small_order_fee) > 0) extras.push(`Pedido pequeno ${L.eurosDeNumero(q.small_order_fee)}`);
  if (Number(q.bag_fee) > 0) extras.push(`Sacos ${L.eurosDeNumero(q.bag_fee)}`);
  if (Number(q.deposit_cents) > 0) extras.push(`Depósito Volta ${L.euros(Number(q.deposit_cents))}`);
  extras.push(`Total ${L.eurosDeNumero(totalDaCotacao(q))}${q.service_type === 'storeShopping' ? ' (o final é o do talão)' : ''}`);
  ctx.saidas.push(`O teu pedido (${l.name}): ${itens}\n${extras.join(' · ')}\n${dados ? `Entregamos em ${conv.morada!.texto}, em nome de ${conv.cadastro.nome}. Está tudo certo` : 'Posso avançar'}, ou queres mudar alguma coisa?`);
}

// ── Morada e nome confirmados ────────────────────────────────────────────────
const assinaturaDados = (c: Conversa): string => `${c.cadastro?.nome ?? ''}|${c.morada?.texto ?? ''}`;

/**
 * 20/12/2026 (Danilo no 931): pagou-se sem ninguém ter confirmado para onde ia nem em nome de quem. Nada chega ao
 * pagamento sem isto: nome de pessoa (nunca "Teste" nem "Cliente"), morada com coordenadas, e os dois confirmados.
 */
function dadosConfirmados(ctx: Ctx): boolean {
  const { conv } = ctx;
  if (!L.nomeDePessoa(conv.cadastro?.nome)) {
    conv.cadastro.nome = null;
    conv.passo = 'cad_nome';
    ctx.saidas.push('Em que nome fica a entrega?');
    return false;
  }
  if (!conv.morada?.lat) {
    conv.passo = 'cad_morada';
    ctx.saidas.push('Para onde levamos? Diz-me a rua, o número e o código postal.');
    return false;
  }
  if (conv.cadastro._dados_ok === assinaturaDados(conv)) return true;
  conv.passo = 'confirmar_dados';
  conv.opcoes = null;
  ctx.saidas.push(`Entregamos em ${conv.morada.texto}, em nome de ${conv.cadastro.nome}. Está certo?`);
  return false;
}

// ── Cadastro (só na 1.ª compra, uma pergunta de cada vez) ────────────────────
function perguntaCadastro(ctx: Ctx): void {
  const { conv } = ctx;
  const cad = conv.cadastro;
  if (cad.conta) {
    // Cliente com conta nunca volta a responder ao cadastro: só o nome ou a morada, se não houver.
    if (!L.nomeDePessoa(cad.nome)) { cad.nome = null; conv.passo = 'cad_nome'; ctx.saidas.push('Em que nome fica a entrega?'); return; }
    if (!conv.morada?.lat) { conv.passo = 'cad_morada'; ctx.saidas.push('A morada: rua, número e código postal?'); return; }
    conv.passo = 'cad_fim';
    return;
  }
  if (!cad.nome) { conv.passo = 'cad_nome'; ctx.saidas.push('O teu nome?'); return; }
  if (!conv.morada?.lat) { conv.passo = 'cad_morada'; ctx.saidas.push('A morada: rua, número e código postal?'); return; }
  if (!cad.telefone_ok) { conv.passo = 'cad_contacto'; ctx.saidas.push('Uso este número como teu contacto, ou preferes outro?'); return; }
  if (cad.email === undefined) { conv.passo = 'cad_email'; ctx.saidas.push('Queres receber o resumo do pedido por email? Se sim, escreve-o. Se não, diz "não".'); return; }
  conv.passo = 'cad_fim';
}

async function tratarMorada(ctx: Ctx): Promise<boolean> {
  const { admin, conv, texto } = ctx;
  const cpAntes = conv.cadastro.morada_texto ? L.codigoPostal(conv.cadastro.morada_texto) : null;
  const juntos = conv.passo === 'cad_cp' ? `${conv.cadastro.morada_texto}, ${texto}` : texto;
  const cp = L.codigoPostal(juntos);
  if (!cp) {
    conv.cadastro.morada_texto = texto;
    conv.passo = 'cad_cp';
    ctx.saidas.push('Falta só o código postal (ex.: 6300-123).');
    return false;
  }
  const g = await geocodificar(admin, /guarda/i.test(juntos) ? juntos : `${juntos}, Guarda`);
  if (!g || g.parcial && !g.rua) {
    conv.cadastro.morada_texto = null;
    conv.passo = 'cad_morada';
    ctx.saidas.push('Não encontrei essa morada. Escreve rua, número e código postal, por favor.');
    return false;
  }
  conv.morada = {
    texto: juntos.replace(/\s+/g, ' ').trim().slice(0, 200), rua: g.rua, cidade: g.cidade,
    codigo_postal: cp ?? cpAntes ?? g.codigo_postal, lat: g.lat, lng: g.lng,
  };
  conv.cadastro.morada_texto = null;
  return true;
}

// ── Pagamento ────────────────────────────────────────────────────────────────
/** Lojas de entrega semanal (ovos): o cliente escolhe o dia e a janela, como na app. */
async function opcoesSemanal(admin: Sb, lojaId: string): Promise<L.Opcao[] | null> {
  const { data: semanal } = await admin.rpc('_e_loja_semanal', { p_rid: lojaId });
  if (semanal !== true) return null;
  const { data: o } = await admin.rpc('entrega_semanal_opcoes', { p_restaurant_id: lojaId });
  if (!o?.ligado) return null;
  const lista: L.Opcao[] = [];
  if (o.rapida?.disponivel) lista.push({ n: 1, rotulo: `Entrega rápida (+${L.eurosDeNumero(o.rapida.taxa)})`, valor: JSON.stringify({ modo: 'rapida' }) });
  for (const d of (o.datas ?? []) as Obj[]) {
    for (const j of (d.janelas ?? []) as Obj[]) {
      if (lista.length >= 6) break;
      const rotulo = L.rotuloJanela(String(d.data), String(j.inicio), String(j.fim), new Date());
      lista.push({ n: lista.length + 1, rotulo, valor: JSON.stringify({ modo: 'terca', data: d.data, janela: j.id, rotulo }) });
    }
  }
  if (o.levantar?.disponivel && lista.length < 6) lista.push({ n: lista.length + 1, rotulo: 'Levantar na loja', valor: JSON.stringify({ modo: 'levantar' }) });
  return lista.length ? lista : null;
}

/** Grava a escolha da entrega semanal antes de o pedido nascer (a base exige-a). */
async function prepararSemanal(ctx: Ctx): Promise<boolean> {
  const { admin, conv } = ctx;
  if (!conv.quando || !conv.quando.startsWith('{')) return true;
  const q = JSON.parse(conv.quando);
  const { data, error } = await admin.rpc('vendas_wa_preparar_entrega_semanal', {
    p_user: conv.user_id, p_restaurant_id: conv.loja_id, p_modo: q.modo, p_data: q.data ?? null, p_janela: q.janela ?? null,
  });
  if (error || data?.ok === false) {
    console.error('[vendas-whatsapp] entrega semanal:', error?.message ?? data?.error);
    conv.quando = null;
    await perguntarQuando(ctx, 'Essa hora de entrega já fechou. Escolhe outra:');
    return false;
  }
  return true;
}

async function perguntarQuando(ctx: Ctx, prefixo: string | null = null): Promise<void> {
  if (!dadosConfirmados(ctx)) return;
  const e = ctx.conv.loja_id ? await estadoDaLoja(ctx.admin, ctx.conv.loja_id) : null;
  const semanal = ctx.conv.loja_id ? await opcoesSemanal(ctx.admin, ctx.conv.loja_id) : null;
  if (semanal) {
    ctx.conv.passo = 'janela';
    ctx.conv.opcoes = { tipo: 'janelas', lista: semanal };
    ctx.saidas.push(L.tresLinhas([prefixo ?? '', `Quando queres receber? Pode ser ${L.janelasEmFrase(semanal)}.`]));
    return;
  }
  ctx.conv.passo = 'quando';
  if (e && !e.aberta) {
    ctx.conv.opcoes = { fechada: true, abre_as: e.abre_as ?? null };
    ctx.saidas.push(`A ${e.nome} está fechada agora${e.abre_as ? ` e abre às ${String(e.abre_as).slice(0, 5)}` : ''}.\nQueres marcar uma hora?`);
    return;
  }
  ctx.conv.opcoes = null;
  ctx.saidas.push('Queres já, ou preferes marcar uma hora?');
}

async function opcoesPagamento(ctx: Ctx): Promise<L.Opcao[]> {
  const { admin, conv } = ctx;
  const l = await loja(admin, conv.loja_id!);
  const q = conv.cotacao ?? {};
  const maxCash = Number(await cfg(admin, 'max_cash_amount_cents') ?? 4000);
  const dinheiroOk = Math.round(Number(q.payment_buffer_total ?? totalDaCotacao(q)) * 100) <= maxCash
    && Math.round(totalDaCotacao(q) * 100) <= maxCash;
  const link = l ? L.lojaComLink(l.category, l.is_partner) && !conv.agendar_para : false;
  const ops: L.Opcao[] = [];
  if (link) {
    ops.push({ n: 1, rotulo: 'MB Way', valor: 'mbway' });
    ops.push({ n: 2, rotulo: 'Cartão', valor: 'cartao' });
    if (dinheiroOk) ops.push({ n: 3, rotulo: 'Dinheiro na entrega', valor: 'dinheiro' });
  } else {
    if (dinheiroOk) ops.push({ n: 1, rotulo: 'Dinheiro na entrega', valor: 'dinheiro' });
    ops.push({ n: ops.length + 1, rotulo: 'Cartão ou MB Way pela app', valor: 'app' });
  }
  return ops;
}

async function linhaDeSaldo(ctx: Ctx): Promise<string | null> {
  const { admin, conv } = ctx;
  if (!conv.user_id) return null;
  const { data: w } = await admin.from('client_wallets').select('free_balance_cents').eq('user_id', conv.user_id).maybeSingle();
  const { data: t } = await admin.rpc('get_user_tokens', { p_user_id: conv.user_id });
  const saldo = Number(w?.free_balance_cents ?? 0);
  const tokens = Number(t ?? 0);
  const partes: string[] = [];
  if (saldo > 0) partes.push(`${L.euros(saldo)} de saldo`);
  if (tokens > 0) partes.push(`${tokens} tokens`);
  return partes.length ? `Tens ${partes.join(' e ')} na Bora (usam-se na app).` : null;
}

const formasDePagar = (ops: L.Opcao[]) => L.emFrase(ops.map((o) => /^MB/.test(o.rotulo) ? o.rotulo : o.rotulo[0].toLowerCase() + o.rotulo.slice(1)));

async function perguntarPagamento(ctx: Ctx, prefixo: string | null = null): Promise<void> {
  if (!dadosConfirmados(ctx)) return;
  const ops = await opcoesPagamento(ctx);
  ctx.conv.passo = 'pagamento';
  ctx.conv.opcoes = { tipo: 'pagamento', lista: ops };
  const saldo = await linhaDeSaldo(ctx);
  const total = ctx.conv.cotacao ? `Total ${L.eurosDeNumero(totalDaCotacao(ctx.conv.cotacao))}. ` : '';
  // Máximo 3 linhas: [saldo] · [prefixo + total + pergunta] · [opções].
  ctx.saidas.push(L.tresLinhas([saldo ?? '', `${prefixo ? prefixo + ' ' : ''}${total}Como preferes pagar: ${formasDePagar(ops)}?`]));
}

async function avisarEquipa(admin: Sb, teste: boolean, texto: string): Promise<void> {
  if (teste) return;
  await admin.from('porteiro_entrada').insert({ origem: 'whatsapp-bora', nivel: 'URGENTE', texto: texto.slice(0, 900) });
}

async function fecharDinheiro(ctx: Ctx): Promise<void> {
  const { admin, conv } = ctx;
  const l = await loja(admin, conv.loja_id!);
  if (!l || !conv.user_id || !conv.morada?.lat) { ctx.saidas.push('Falta-me um dado para fechar. Escreve "quero" para recomeçar.'); recomecar(conv); return; }
  if (!(await prepararSemanal(ctx))) return;
  const destino: [number, number] = [Number(conv.morada.lat), Number(conv.morada.lng)];
  const km = await distancia(admin, l, destino, true);
  const entrada = entradaBase(conv, l, destino, km, 'cash');
  const { data, error } = await admin.rpc('vendas_wa_criar_pedido', {
    p_user: conv.user_id, p_entrada: entrada, p_agendar_para: conv.agendar_para,
  });
  const orderId = data?.order_id ? String(data.order_id) : null;
  if (error || !orderId) {
    const msg = String(error?.message ?? data?.erro ?? 'sem order_id');
    console.error('[vendas-whatsapp] criar pedido:', msg);
    if (/cash|dinheiro|limit/i.test(msg)) {
      ctx.saidas.push('Em dinheiro só até 40 €. Podes pagar por cartão ou MB Way pela app 👉 ' + LINK_APP);
      conv.passo = 'pagamento';
      return;
    }
    if (/clos|fechad|schedule|agend/i.test(msg)) {
      ctx.saidas.push('A loja não aceita pedidos para essa hora. Queres marcar outra?');
      conv.passo = 'quando';
      conv.opcoes = { fechada: true };
      return;
    }
    await avisarEquipa(admin, ctx.teste, `Venda pelo WhatsApp não fechou (${conv.numero}, ${l.name}): ${msg}`);
    ctx.saidas.push('Não consegui fechar o pedido agora. Já passei à equipa e falamos contigo já já.');
    conv.passo = 'fim';
    return;
  }
  const total = Math.round(Number(data.customer_total ?? data.total ?? totalDaCotacao(conv.cotacao ?? {})) * 100);
  const { data: v } = await admin.from('vendas_whatsapp_pedidos').insert({
    numero: conv.numero, user_id: conv.user_id, restaurant_id: l.id, loja: l.name, metodo: 'dinheiro',
    total_cents: total || null, order_id: orderId, estado: 'criado', ultimo_aviso: 'criado',
    conta_criada: conv.cadastro?.conta_criada === true, teste: ctx.teste,
  }).select('id').single();
  conv.pedido_id = v?.id ?? null;
  const quando = conv.agendar_para ? ` para as ${L.horaTexto(new Date(conv.agendar_para))}` : '';
  const totalTxt = total ? L.euros(total) : L.eurosDeNumero(totalDaCotacao(conv.cotacao ?? {}));
  recomecar(conv);
  conv.passo = 'fim';
  ctx.saidas.push(`Pedido feito${quando} ✅ Pagas ${totalTxt} em dinheiro na entrega.\nVou avisando por aqui.`);
}

async function fecharLink(ctx: Ctx, metodo: 'cartao' | 'mbway'): Promise<void> {
  const { admin, conv } = ctx;
  const l = await loja(admin, conv.loja_id!);
  if (!l || !conv.user_id || !conv.morada?.lat) { ctx.saidas.push('Falta-me um dado para fechar. Escreve "quero" para recomeçar.'); recomecar(conv); return; }
  if (!(await prepararSemanal(ctx))) return;
  const destino: [number, number] = [Number(conv.morada.lat), Number(conv.morada.lng)];
  const km = await kmEstrada(admin, [Number(l.lat), Number(l.lng)], destino);
  const { data: m, error: mErr } = await admin.rpc('pedido_telefone_montar', {
    p_dados: {
      telefone: '+' + conv.numero, user_id: conv.user_id, conta_criada: conv.cadastro?.conta_criada === true,
      nome: conv.cadastro?.nome ?? null, loja_id: l.id, canal: 'whatsapp', teste: ctx.teste,
      itens: conv.carrinho.map((i) => ({ product_id: i.product_id, quantidade: i.qtd })),
      morada: conv.morada.texto, lat: destino[0], lng: destino[1], distancia_km: km,
      notas: 'Pedido pelo WhatsApp' + (conv.morada.detalhes ? ' · ' + conv.morada.detalhes : ''),
    },
  });
  const falhou = async (porque: string) => {
    console.error('[vendas-whatsapp] link:', porque);
    if (/acima_do_maximo|margem_de_pagamento|loja_nao_disponivel|prato_com_opcoes/.test(porque)) {
      ctx.saidas.push('Este pedido não dá para pagar por link. Pagas em dinheiro na entrega, ou pela app 👉 ' + LINK_APP);
      await perguntarPagamento(ctx);
      return;
    }
    if (/limite_diario/.test(porque)) {
      ctx.saidas.push('Já pediste 3 links hoje. Paga em dinheiro na entrega, ou pela app 👉 ' + LINK_APP);
      await perguntarPagamento(ctx);
      return;
    }
    await avisarEquipa(admin, ctx.teste, `Link de pagamento do WhatsApp falhou (${conv.numero}, ${l.name}): ${porque}`);
    ctx.saidas.push('Não consegui criar o link agora. Já passei à equipa e falamos contigo já já.');
    conv.passo = 'fim';
  };
  if (mErr || !m?.ok) return falhou(String(mErr?.message ?? m?.erro ?? 'montar'));
  const { data: c, error: cErr } = await admin.rpc('pedido_telefone_cotar', { p_id: m.id });
  if (cErr || !c?.ok) return falhou(String(cErr?.message ?? c?.erro ?? 'cotar'));
  const resumoTxt = conv.carrinho.map(L.linhaDoItem).join('; ');
  const { data: f, error: fErr } = await admin.rpc('pedido_telefone_confirmar', {
    p_id: m.id, p_confirmado: true, p_resumo_lido: `WhatsApp: ${resumoTxt}`.slice(0, 1000), p_pagador: 'quem_liga',
    p_pagador_nome: null, p_pagador_telefone: null, p_avisar_entrega: false,
  });
  if (fErr || !f?.ok || !f?.url) return falhou(String(fErr?.message ?? f?.erro ?? 'confirmar'));
  const { data: v } = await admin.from('vendas_whatsapp_pedidos').insert({
    numero: conv.numero, user_id: conv.user_id, restaurant_id: l.id, loja: l.name, metodo,
    total_cents: Number(c.cobrar_cents) || null, pedido_telefone_id: m.id, link: f.url, estado: 'a_pagar',
    conta_criada: conv.cadastro?.conta_criada === true, teste: ctx.teste,
  }).select('id').single();
  conv.pedido_id = v?.id ?? null;
  const link = L.linkDePagar(String(f.url));
  const minutos = Number(await cfg(admin, 'pedido_telefone_link_minutos') ?? 120);
  // ADENDO 2 (20/12): guarda o pedido, para "trocar a forma de pagar" refazer sem perguntar tudo outra vez.
  const snap = { loja_id: conv.loja_id, carrinho: conv.carrinho, morada: conv.morada, quando: conv.quando,
    agendar_para: conv.agendar_para, cotacao: conv.cotacao, metodo };
  recomecar(conv);
  conv.passo = 'a_pagar';
  conv.opcoes = { link, snap };
  ctx.saidas.push(`Aqui está o link para pagares ${L.euros(Number(c.cobrar_cents))} (vale ${minutos >= 60 ? Math.round(minutos / 60) + ' h' : minutos + ' min'}). Assim que entrar, aviso-te ✅ \n${link}`);
}

// ── Pagamento conferido na base (ADENDO 2, 20/12) ───────────────────────────
interface PagamentoAberto { vw: Obj; pt: Obj | null }

async function pagamentoDaConversa(ctx: Ctx): Promise<PagamentoAberto | null> {
  const { data } = await ctx.admin.from('vendas_whatsapp_pedidos')
    .select('id, metodo, total_cents, order_id, pedido_telefone_id, link, estado, criado_em')
    .eq('numero', ctx.numero).gt('criado_em', new Date(Date.now() - 12 * 3600_000).toISOString())
    .order('criado_em', { ascending: false }).limit(1);
  const vw = (data ?? [])[0] as Obj | undefined;
  if (!vw) return null;
  let pt: Obj | null = null;
  if (vw.pedido_telefone_id) {
    const r = await ctx.admin.from('pedidos_telefone')
      .select('id, estado, pago_em, order_id, payment_intent_id, pagamento_reservado_ate, cancelado_em')
      .eq('id', vw.pedido_telefone_id).maybeSingle();
    pt = (r.data as Obj) ?? null;
  }
  return { vw, pt };
}

function estadoDoPagamento(a: PagamentoAberto | null): L.EstadoPagamento {
  if (!a || a.vw.estado === 'cancelado') return { existe: false };
  const { vw, pt } = a;
  const total_cents = Number(vw.total_cents) || null;
  if (vw.metodo === 'dinheiro') return { existe: true, dinheiro: true, total_cents };
  const pago = Boolean(pt?.pago_em || pt?.order_id || vw.order_id || ['pago', 'paid'].includes(String(pt?.estado)));
  const reservado = pt?.pagamento_reservado_ate && new Date(String(pt.pagamento_reservado_ate)).getTime() > Date.now();
  const caducou = ['expirado', 'cancelado'].includes(String(pt?.estado ?? vw.estado));
  return { existe: true, pago, a_decorrer: !pago && Boolean(pt?.payment_intent_id && reservado), caducou: !pago && caducou, total_cents };
}

async function responderJaPago(ctx: Ctx): Promise<void> {
  const e = estadoDoPagamento(await pagamentoDaConversa(ctx));
  console.log(`[vendas-whatsapp] "já pago" conferido: ${JSON.stringify(e)}`);
  const vez = Number(ctx.conv.cadastro._jp ?? -1) + 1;
  ctx.conv.cadastro = { ...ctx.conv.cadastro, _jp: vez };
  ctx.saidas.push(L.respostaJaPago(e, vez));
}

/** "Trocar o modo de pagamento": cancela o link por pagar (só se ninguém começou a pagar) e segue para a forma nova. */
async function trocarPagamento(ctx: Ctx, forma: 'mbway' | 'cartao' | 'dinheiro' | null): Promise<boolean> {
  const { admin, conv } = ctx;
  const a = await pagamentoDaConversa(ctx);
  const e = estadoDoPagamento(a);
  if (e.pago) { ctx.saidas.push('Este pedido já está pago ✅, por isso fica como está.'); return true; }
  if (e.a_decorrer || (a?.pt?.payment_intent_id && !e.caducou)) {
    ctx.saidas.push('O pagamento pelo link já começou e está a ser confirmado. Para não pagares duas vezes, espera um pouco: assim que entrar, aviso-te. Se quiseres mesmo mudar, uma pessoa da equipa responde-te aqui.');
    await avisarEquipa(admin, ctx.teste, `WhatsApp (${conv.numero}): quer trocar a forma de pagar mas o pagamento pelo link já começou. Ver o pedido por telefone ${a?.pt?.id}.`);
    return true;
  }
  if (e.dinheiro && a?.vw.order_id) {
    ctx.saidas.push('O teu pedido já está feito para pagar em dinheiro na entrega. Para passar a cartão ou MB Way, uma pessoa da equipa responde-te aqui já já.');
    await avisarEquipa(admin, ctx.teste, `WhatsApp (${conv.numero}): pedido ${a.vw.order_id} em dinheiro, quer pagar de outra forma.`);
    return true;
  }
  if (a?.pt && ['rascunho', 'cotado', 'por_pagar'].includes(String(a.pt.estado))) {
    const agora = new Date().toISOString();
    const { data: feito } = await admin.from('pedidos_telefone')
      .update({ estado: 'cancelado', cancelado_em: agora, motivo: 'whatsapp: trocou a forma de pagar', atualizado_em: agora })
      .eq('id', a.pt.id).in('estado', ['rascunho', 'cotado', 'por_pagar']).is('payment_intent_id', null).select('id');
    if (!(feito ?? []).length) {
      ctx.saidas.push('Não consegui cancelar o link anterior. Uma pessoa da equipa responde-te aqui já já.');
      await avisarEquipa(admin, ctx.teste, `WhatsApp (${conv.numero}): trocar a forma de pagar falhou no pedido por telefone ${a.pt.id}.`);
      return true;
    }
    await admin.from('vendas_whatsapp_pedidos').update({ estado: 'cancelado' }).eq('id', a.vw.id);
  }
  const snap = conv.opcoes?.snap as Obj | undefined;
  if (!snap?.loja_id || !(snap.carrinho as unknown[] | undefined)?.length) {
    recomecar(conv);
    ctx.saidas.push('Combinado, o link anterior já não vale. Diz-me outra vez o que queres pedir e eu fecho com a forma de pagar que preferires.');
    return true;
  }
  conv.loja_id = String(snap.loja_id);
  conv.carrinho = snap.carrinho as L.ItemCarrinho[];
  conv.morada = (snap.morada as Obj) ?? conv.morada;
  conv.quando = (snap.quando as string) ?? null;
  conv.agendar_para = (snap.agendar_para as string) ?? null;
  conv.cotacao = (snap.cotacao as Obj) ?? null;
  conv.cadastro = { ...conv.cadastro, _dados_ok: assinaturaDados(conv) };
  if (forma === 'dinheiro') { ctx.saidas.push('Combinado, cancelei o link.'); await fecharDinheiro(ctx); return true; }
  if (forma && forma !== snap.metodo) { await fecharLink(ctx, forma); return true; }
  await perguntarPagamento(ctx, 'Combinado, cancelei o link anterior.');
  return true;
}

function reenviarLink(ctx: Ctx): void {
  ctx.saidas.push(`Aqui está outra vez o link para pagares (abre no navegador, também no iPhone):\n${L.linkDePagar(String(ctx.conv.opcoes?.link))}`);
}

// ── O guião ──────────────────────────────────────────────────────────────────
const PASSOS_ATIVOS = ['categoria', 'loja', 'produtos', 'escolher_produto', 'quantidade', 'mais', 'sugestao', 'resumo',
  'mudar', 'tirar', 'confirmar_dados', 'cad_nome', 'cad_morada', 'cad_cp', 'cad_contacto', 'cad_outro_tel', 'cad_email', 'cad_nif',
  'quando', 'janela', 'marcar_hora', 'pagamento'];

/** Volta a fazer a pergunta do passo em que a pessoa estava (depois do lembrete). */
async function repetirPergunta(ctx: Ctx): Promise<void> {
  const c = ctx.conv;
  if (c.passo.startsWith('cad_')) { c.passo = 'cad'; perguntaCadastro(ctx); return; }
  if (c.passo === 'resumo' || c.passo === 'sugestao' || c.passo === 'mais') return await resumo(ctx);
  if (c.passo === 'pagamento' || c.passo === 'confirmar_dados' && c.quando) return perguntarPagamento(ctx);
  if (c.passo === 'confirmar_dados' || c.passo === 'quando' || c.passo === 'janela' || c.passo === 'marcar_hora') return await perguntarQuando(ctx);
  if (c.loja_id) return escolherLoja(ctx, c.loja_id);
  return abertura(ctx, null);
}

async function avaliar(ctx: Ctx): Promise<boolean> {
  const n = L.numeroDaResposta(ctx.texto);
  if (n === null || n < 1 || n > 5) return false;
  const { data } = await ctx.admin.from('vendas_whatsapp_pedidos').select('id')
    .eq('numero', ctx.numero).is('avaliacao', null).not('pedir_estrelas_em', 'is', null)
    .gt('pedir_estrelas_em', new Date(Date.now() - 24 * 3600_000).toISOString())
    .order('pedir_estrelas_em', { ascending: false }).limit(1);
  const p = (data ?? [])[0];
  if (!p) return false;
  await ctx.admin.from('vendas_whatsapp_pedidos').update({ avaliacao: n, avaliado_em: new Date().toISOString() }).eq('id', p.id);
  if (n <= 3) {
    await avisarEquipa(ctx.admin, ctx.teste, `Cliente do WhatsApp (${ctx.numero}) deu ${n} estrelas ao pedido.`);
    ctx.saidas.push('Obrigado por dizeres. Vou passar à equipa para fazermos melhor 🙏');
  } else {
    ctx.saidas.push('Obrigado! ⭐ Quando precisares, é só escrever.');
  }
  return true;
}

const PASSOS_DE_ESCOLHA = ['categoria', 'loja', 'produtos', 'escolher_produto', 'quantidade', 'mais', 'sugestao'];

const carrinhoEmTexto = (c: L.ItemCarrinho[]) => c.map((i) => `${i.qtd}x ${i.nome}, ${L.eurosDeNumero(i.preco * i.qtd)}`).join('; ');

const MUDANCAS: L.Opcao[] = [
  { n: 1, rotulo: 'Juntar produtos', valor: 'juntar' }, { n: 2, rotulo: 'Tirar um produto', valor: 'tirar' },
  { n: 3, rotulo: 'Trocar a morada', valor: 'morada' }, { n: 4, rotulo: 'Cancelar tudo', valor: 'cancelar' },
  { n: 5, rotulo: 'Trocar o nome', valor: 'nome' },
];

function perguntarMudanca(ctx: Ctx): void {
  ctx.conv.passo = 'mudar';
  ctx.conv.opcoes = { lista: MUDANCAS };
  ctx.saidas.push('O que queres mudar? Posso juntar ou tirar produtos, trocar a morada ou o nome, ou cancelar.');
}

/** A mesma pergunta por outras palavras: nunca se diz a mesma frase duas vezes seguidas. */
function outraForma(ctx: Ctx): string {
  const c = ctx.conv;
  const lista = (c.opcoes?.lista ?? []) as L.Opcao[];
  switch (c.passo) {
    case 'categoria': return 'Diz-me só o que queres comer ou comprar, e eu procuro. Por exemplo: "hambúrguer", "leite e pão" ou "30 ovos".';
    case 'loja': return 'Diz-me o nome da loja, ou então o que te apetece e eu procuro.';
    case 'produtos': return 'Diz-me o nome de um produto e eu procuro. Se preferires uma pessoa, escreve "falar com alguém".';
    case 'escolher_produto': return `Diz-me o nome do que preferes${lista.length > 1 ? ', ou "o primeiro"' : ''}. Se não é nada disto, escreve outro produto.`;
    case 'quantidade': return 'Quantas unidades ponho? Basta o número.';
    case 'mais': return `Para já tens ${carrinhoEmTexto(c.carrinho)}. Junto mais alguma coisa ou fecho o pedido?`;
    case 'sugestao': return 'Junto esse, ou seguimos sem ele?';
    case 'resumo': return `Está assim: ${carrinhoEmTexto(c.carrinho)}${c.cotacao ? `, total ${L.eurosDeNumero(totalDaCotacao(c.cotacao))}` : ''}. Está certo?`;
    case 'mudar': return 'Diz-me por exemplo "tira os ovos", "junta leite", "outra morada" ou "cancelar".';
    case 'tirar': return 'Diz-me o nome do produto que queres tirar.';
    case 'confirmar_dados': return `A entrega fica em ${c.morada?.texto ?? 'que morada'}, em nome de ${c.cadastro?.nome ?? 'quem'}? Se não, escreve já o certo.`;
    case 'cad_nome': return 'Só me falta o teu nome, para a entrega.';
    case 'cad_morada': case 'cad_cp': return 'Escreve a morada completa, por favor. Por exemplo: Rua do Comércio 10, 6300-123.';
    case 'cad_contacto': case 'cad_outro_tel': return 'A que número ligamos se for preciso?';
    case 'cad_email': return 'Se quiseres o resumo do pedido por email, escreve-o. Se não, diz "não".';
    case 'cad_nif': return 'Escreve os 9 números do NIF, ou "não" para seguir sem ele.';
    case 'quando': return 'É para agora ou para mais tarde?';
    case 'janela': return 'Diz-me o dia e a altura. Por exemplo: "amanhã de manhã" ou "ao fim do dia".';
    case 'marcar_hora': return 'A que horas queres receber? Por exemplo 19:30, ou amanhã 12h.';
    case 'pagamento': return `Falta só o pagamento. Diz-me: ${formasDePagar(lista)}.`;
    default: return '';   // ADENDO 3: nunca "diz-me por outras palavras"; sem pergunta do passo, sobe ao super cérebro
  }
}

/** Muda a quantidade (ou tira, com 0) e volta à pergunta certa. */
async function mudarQuantidade(ctx: Ctx, item: L.ItemCarrinho, qtd: number): Promise<void> {
  const { conv } = ctx;
  if (qtd === 0) conv.carrinho = conv.carrinho.filter((x) => x.product_id !== item.product_id);
  else item.qtd = qtd;
  const feito = qtd === 0 ? `Tirei ${item.nome} ✅` : `Ficou ${L.linhaDoItem(item)} ✅`;
  if (conv.carrinho.length && PASSOS_DE_ESCOLHA.includes(conv.passo)) {
    conv.opcoes = null;
    return await perguntarMais(ctx, feito);
  }
  ctx.saidas.push(feito);
  await resumo(ctx);
}

/**
 * O que fazer com cada intenção. true = respondido · false = é para o cérebro de sempre (perguntas, queixas, pessoa) ·
 * null = segue o guião (é mesmo a resposta ao que se perguntou).
 */
async function tratarIntencao(ctx: Ctx, i: Intencao): Promise<boolean | null> {
  const { conv, texto } = ctx;
  const aEscolher = PASSOS_DE_ESCOLHA.includes(conv.passo);
  switch (i.intencao) {
    case 'sim': case 'nao':
      ctx.texto = i.intencao === 'sim' ? 'sim' : 'não';
      return null;

    case 'resposta': {
      // "quero 2 caixas de 30 ovos" no menu das categorias é um produto com quantidade, não é a opção "Ovos frescos".
      if (conv.passo === 'categoria' && L.eVontadeDeComprar(texto) && !L.soPedeCategoria(texto)) {
        return await tratarIntencao(ctx, { ...i, intencao: 'produto', produtos: texto });
      }
      // "terça às 18h" com as janelas à frente: vale o número dessa opção (só se foi mesmo mostrada).
      const lista = (conv.opcoes?.lista ?? []) as L.Opcao[];
      if (i.opcao && lista.some((o) => o.n === i.opcao)) {
        ctx.texto = String(i.opcao);
        return null;
      }
      // Nestes passos o guião já teria reconhecido a resposta: o que sobra não é produto, não se pesquisa.
      if (['mais', 'sugestao', 'resumo'].includes(conv.passo)) return await tratarIntencao(ctx, { ...i, intencao: 'conversa' });
      return null;
    }

    case 'produto':
      if (!PASSOS_ATIVOS.includes(conv.passo)) recomecar(conv);
      if (conv.passo === 'loja') return null;         // pode ser o nome de uma loja: o guião confere primeiro
      await tratarLista(ctx, i.produtos ?? texto);
      return true;

    case 'fechar':
      if (conv.carrinho.length && aEscolher) {
        if (conv.passo === 'mais' && await sugerir(ctx)) return true;
        await resumo(ctx);
        return true;
      }
      if (!conv.carrinho.length) { ctx.saidas.push('Ainda não tens nada no carrinho 🙂 O que queres pedir?'); return true; }
      if (conv.passo === 'resumo') { ctx.texto = 'sim'; return await guiao(ctx, null); }
      ctx.saidas.push('Estamos quase 🙂');
      await repetirPergunta(ctx);
      return true;

    case 'repetida':
      if (!conv.carrinho.length) {
        ctx.saidas.push('Desculpa, a mensagem saiu-te repetida 🙏 Não mudou nada no pedido. O que queres pedir?');
        return true;
      }
      if (aEscolher) {
        conv.passo = 'mais';
        conv.opcoes = null;
        ctx.saidas.push(`Desculpa, a mensagem saiu-te repetida 🙏\nNo carrinho só tens ${carrinhoEmTexto(conv.carrinho)}.\nQueres juntar mais alguma coisa, ou fechamos?`);
        return true;
      }
      ctx.saidas.push(`Desculpa, a mensagem saiu-te repetida 🙏\n${conv.passo === 'resumo' ? '' : `No pedido só tens ${carrinhoEmTexto(conv.carrinho)}.\n`}${outraForma(ctx)}`);
      return true;

    case 'quantidade': {
      if (conv.passo === 'quantidade') {              // "só uma" quando se perguntou "Quantos?"
        if (!i.quantidade) return null;
        ctx.texto = String(i.quantidade);
        return null;
      }
      if (!conv.carrinho.length) return null;
      const item = L.itemDoCarrinho(i.alvo, conv.carrinho);
      if (item && i.quantidade !== null) { await mudarQuantidade(ctx, item, i.quantidade); return true; }
      if (item) { ctx.saidas.push(`Quantos queres de ${item.nome}? Escreve assim: "quero 2".`); if (aEscolher) conv.passo = 'mais'; return true; }
      const lista = conv.carrinho.map((x, k) => ({ n: k + 1, rotulo: `${x.qtd}x ${x.nome}`, valor: x.product_id })).slice(0, 6);
      conv.passo = 'tirar';
      conv.opcoes = { lista, qtd: i.quantidade };
      ctx.saidas.push(`De qual queres mudar a quantidade?\n${L.emPontos(lista)}`);
      return true;
    }

    case 'tirar': {
      if (!conv.carrinho.length) { ctx.saidas.push('O carrinho ainda está vazio 🙂 O que queres pedir?'); return true; }
      const item = L.itemDoCarrinho(i.alvo, conv.carrinho);
      if (item) { await mudarQuantidade(ctx, item, 0); return true; }
      const lista = conv.carrinho.map((x, k) => ({ n: k + 1, rotulo: `${x.qtd}x ${x.nome}`, valor: x.product_id })).slice(0, 6);
      conv.passo = 'tirar';
      conv.opcoes = { lista };
      ctx.saidas.push(`Qual tiro?\n${L.emPontos(lista)}`);
      return true;
    }

    case 'ja_pago':
      await responderJaPago(ctx);
      return true;

    case 'pagamento':
      if (conv.passo === 'pagamento') {
        if (i.forma) ctx.texto = i.forma === 'mbway' ? 'mb way' : i.forma === 'cartao' ? 'cartão' : 'dinheiro';
        return null;
      }
      if (conv.passo === 'a_pagar') return await trocarPagamento(ctx, i.forma ?? null);
      return null;

    case 'link':
      if (conv.opcoes?.link) { reenviarLink(ctx); return true; }
      return null;

    case 'morada':
      if (conv.passo.startsWith('cad_') || conv.passo === 'confirmar_dados') return null;
      if (!conv.carrinho.length) conv.opcoes = { so_morada: true };
      conv.passo = 'cad_morada';
      if (i.valor) { ctx.texto = i.valor; return null; }
      ctx.saidas.push('Qual é a morada? Rua, número e código postal.');
      return true;

    case 'nome': {
      const nome = i.valor ? L.nomeDePessoa(L.nomeValido(i.valor)) : null;
      if (!nome) return null;
      conv.cadastro = { ...conv.cadastro, nome };
      ctx.saidas.push(`Fica em nome de ${nome} ✅`);
      if (PASSOS_ATIVOS.includes(conv.passo)) await repetirPergunta(ctx);
      return true;
    }

    case 'carrinho':
      if (!conv.carrinho.length) { ctx.saidas.push('O carrinho ainda está vazio 🙂 O que queres pedir?'); return true; }
      await resumo(ctx);
      return true;

    case 'cancelar':
      recomecar(conv);
      ctx.saidas.push('Combinado, larguei o carrinho. Quando quiseres, é só escrever 🙂');
      return true;

    case 'conversa':
      if (L.eSaudacao(texto)) return conv.passo === 'categoria' ? null : (await repetirPergunta(ctx), true);
      if (L.perguntaNaConversa(texto)) return false;   // 22/12: "Você tá ouvindo aí?" -> o cérebro de sempre responde
      {
        // 20/12 20:38 (Claude.ai): "hmm" duas vezes dava "Com calma 🙂" duas vezes. Roda as frases.
        const frases = conv.carrinho.length ? L.FRASES_CALMA_COM_CARRINHO : L.FRASES_CALMA_SEM_CARRINHO;
        const n = (Number(conv.cadastro._calma ?? -1) + 1) % frases.length;
        conv.cadastro._calma = n;
        ctx.saidas.push(frases[n]);
      }
      return true;

    case 'queixa':
      ctx.motivo = 'queixa';
      return false;

    case 'pergunta':
    case 'pessoa':
      return false;                                    // o cérebro de sempre responde e o carrinho fica guardado
  }
}

async function guiao(ctx: Ctx, papel: string | null): Promise<boolean> {
  const { admin, conv } = ctx;
  let texto = ctx.texto;
  const ativo = PASSOS_ATIVOS.includes(conv.passo);

  // Conversa parada há mais de 3 h: recomeça.
  if (ativo && Date.now() - new Date(conv.ultima_msg_em).getTime() > 3 * 3600_000) recomecar(conv);

  if (!PASSOS_ATIVOS.includes(conv.passo) && await avaliar(ctx)) return true;

  if (L.eQueixa(texto)) { ctx.motivo = 'queixa'; return false; }   // reclamação: uma pessoa da equipa
  if (L.eAssuntoDeEquipa(texto)) return false;   // problema com um pedido / falar com pessoa: o cérebro de sempre

  if (PASSOS_ATIVOS.includes(conv.passo) && L.eSair(texto)) {
    recomecar(conv);
    ctx.saidas.push('Combinado, larguei o carrinho. Quando quiseres, é só escrever 🙂');
    return true;
  }

  // Resposta ao lembrete dos 15 min.
  if (conv.lembrete_em && PASSOS_ATIVOS.includes(conv.passo)) {
    conv.lembrete_em = null;
    if (L.eSim(texto)) { await repetirPergunta(ctx); return true; }
    if (L.eNao(texto)) { recomecar(conv); ctx.saidas.push('Combinado, fica para outra vez 🙂'); return true; }
  }

  // Conta do número (uma vez por conversa).
  if (!conv.user_id) {
    const c = await contaDoNumero(admin, ctx.numero, ctx.teste);
    if (c?.user_id) {
      if (!ctx.teste && c.papel && PAPEIS_SEM_VENDA.includes(String(c.papel))) return false;
      conv.user_id = String(c.user_id);
      conv.cadastro = { ...conv.cadastro, nome: L.nomeDePessoa(conv.cadastro.nome) ?? L.nomeDePessoa(c.nome), conta: true };
      if (!conv.morada) conv.morada = await moradaGuardada(admin, conv.user_id);
    }
  }
  if (!ctx.teste && papel && PAPEIS_SEM_VENDA.includes(papel) && !conv.user_id) return false;

  // ADENDO 2 (20/12 20:50): "já está pago" confere-se SEMPRE na base; "trocar o modo de pagamento" muda mesmo.
  if (L.eJaPago(texto)) { await responderJaPago(ctx); return true; }
  if (conv.passo === 'a_pagar' && L.eTrocarPagamento(texto)) return await trocarPagamento(ctx, L.formaDePagar(texto));
  if (conv.passo === 'a_pagar' && conv.opcoes?.link && L.eProblemaComLink(texto)) { reenviarLink(ctx); return true; }
  if (L.eProblemaComLink(texto) && conv.passo !== 'a_pagar') { ctx.motivo = 'subir'; return false; }   // sem link nosso: o super cérebro vê o que é

  // 20/12 20:38: "quero mudar a morada" com o carrinho vazio dava "Com calma". A morada trata-se aqui.
  if (L.querMudarMorada(texto) && !conv.passo.startsWith('cad_') && conv.passo !== 'confirmar_dados') {
    if (conv.carrinho.length) { conv.morada = null; conv.passo = 'cad_morada'; ctx.saidas.push('Qual é a morada nova? Rua, número e código postal.'); return true; }
    const { data: emCurso } = await admin.from('vendas_whatsapp_pedidos').select('id')
      .eq('numero', ctx.numero).in('estado', ['criado', 'a_pagar', 'pago']).gt('criado_em', new Date(Date.now() - 6 * 3600_000).toISOString()).limit(1);
    if ((emCurso ?? []).length) { ctx.motivo = 'queixa'; return false; }   // é sobre um pedido a caminho: vai a uma pessoa
    conv.passo = 'cad_morada';
    conv.opcoes = { so_morada: true };
    ctx.saidas.push('Claro 🙂 Diz-me a morada nova (rua, número e código postal) e fica guardada para os próximos pedidos.');
    return true;
  }

  // 20/12/2026: texto livre passa primeiro pela intenção, em todos os passos. Só 'produto' chega à pesquisa.
  const comprarSolto = ['inicio', 'fim'].includes(conv.passo) && L.eVontadeDeComprar(texto) && !L.soPedeCategoria(texto);
  if ((PASSOS_ATIVOS.includes(conv.passo) || comprarSolto) && !respondeSozinha(conv.passo, texto, conv.opcoes?.lista ?? [])) {
    const i = await entender(texto, {
      passo: conv.passo, carrinho: conv.carrinho,
      loja: conv.loja_id ? (await estadoDaLoja(admin, conv.loja_id))?.nome ?? null : null,
      opcoes: ((conv.opcoes?.lista ?? []) as L.Opcao[]).map((o) => `${o.n} ${o.rotulo}`),
      ultimaNossa: (conv.cadastro._ultima as string) ?? null, morada: conv.morada?.texto ?? null,
      nome: (conv.cadastro.nome as string) ?? null, pagamento: conv.pagamento ?? null,
    });
    console.log(`[vendas-whatsapp] intenção ${i ? `${i.intencao} (${i.fonte})${i.opcao ? ` opção ${i.opcao}` : ''}` : 'sem cérebro'} no passo ${conv.passo}`);
    const feito = i ? await tratarIntencao(ctx, i) : null;
    if (feito !== null) return feito;
    texto = ctx.texto;
  }

  switch (conv.passo) {
    case 'inicio':
    case 'fim':
    case 'a_pagar': {
      if (conv.passo === 'a_pagar' && L.eSair(texto)) {
        recomecar(conv);
        ctx.saidas.push('Sem problema. Não pagues o link, que ele deixa de valer sozinho. Quando quiseres, é só escrever 🙂');
        return true;
      }
      // Só fala do link a quem fala do pagamento: qualquer outra pergunta tem a sua própria resposta.
      if (conv.passo === 'a_pagar' && conv.opcoes?.link && /\b(link|pag\w*|mb ?way|multibanco|cart[aã]o|abre|abrir)\b/i.test(texto)) {
        reenviarLink(ctx);
        return true;
      }
      if (L.eSaudacao(texto)) { await abertura(ctx, conv.cadastro?.conta ? conv.cadastro.nome : null); return true; }
      if (!L.eVontadeDeComprar(texto)) return false;
      recomecar(conv);
      const cat = L.categoriaPorPalavras(texto);
      if (L.soPedeCategoria(texto)) {
        if (cat) { await mostrarLojas(ctx, cat); return true; }
        await abertura(ctx, conv.cadastro?.conta ? conv.cadastro.nome : null);
        return true;
      }
      await tratarLista(ctx, texto);
      return true;
    }

    case 'categoria': {
      const lista: L.Opcao[] = conv.opcoes?.lista ?? L.CATEGORIAS;
      const op = L.escolherOpcao(texto, lista);
      // "quero 60 ovos" com o menu à frente: são produtos, não a categoria (vai direto ao produto).
      const soCategoria = !L.eVontadeDeComprar(texto) || L.soPedeCategoria(texto);
      const valor = op?.valor ?? (soCategoria ? L.categoriaPorPalavras(texto) : null);
      if (!op && conv.opcoes?.ultimo && (L.eNao(texto) || /\boutra\b/i.test(texto))) { ctx.saidas.push('Claro. O que te apetece?'); return true; }
      if ((valor === 'repetir' || !op && L.eSim(texto)) && conv.opcoes?.ultimo) {
        const ult = conv.opcoes.ultimo;
        conv.loja_id = ult.loja_id;
        conv.carrinho = [];
        const itensAntes = (ult.itens as Obj[]).filter((it) => it.productId).slice(0, 15);
        const comPreco = await produtosComPreco(admin, ult.loja_id, itensAntes.map((it) => String(it.productId)), 15);
        for (const it of itensAntes) {
          const a = comPreco.find((x) => x.product_id === it.productId);
          if (a) conv.carrinho.push({ product_id: a.product_id, nome: a.name, qtd: Math.min(Number(it.quantity) || 1, 20), preco: Number(a.display_price), preco_base: Number(a.price) });
        }
        if (!conv.carrinho.length) { await escolherLoja(ctx, ult.loja_id); return true; }
        await resumo(ctx);
        return true;
      }
      if (valor) { await mostrarLojas(ctx, valor); return true; }
      if (L.eVontadeDeComprar(texto) || texto.length > 3 && L.numeroDaResposta(texto) === null) { await tratarLista(ctx, texto); return true; }
      ctx.saidas.push(outraForma(ctx));
      return true;
    }

    case 'loja': {
      const lista: L.Opcao[] = conv.opcoes?.lista ?? [];
      const op = L.escolherOpcao(texto, lista);
      if (op?.valor === '__mais') { await mostrarLojas(ctx, conv.opcoes?.categoria, (conv.opcoes?.pagina ?? 0) + 1); return true; }
      if (op) { await escolherLoja(ctx, op.valor); return true; }
      const outra = (await lojasVisiveis(admin, null)).find((l) =>
        L.semAcentos(String(l.nome).toLowerCase()).includes(L.semAcentos(texto.toLowerCase())) && texto.length >= 3);
      if (outra) { await escolherLoja(ctx, outra.loja_id); return true; }
      if (L.numeroDaResposta(texto) === null && texto.length > 3) { await tratarLista(ctx, texto); return true; }
      ctx.saidas.push(`De qual queres? Temos ${L.emFrase(lista.filter((o) => o.valor !== '__mais').map((o) => o.rotulo), 'e')}.`);
      return true;
    }

    case 'produtos': {
      if (await respostaSoltaSemProduto(ctx, texto)) return true;
      await tratarLista(ctx, texto);
      return true;
    }

    case 'escolher_produto': {
      const lista: L.Opcao[] = conv.opcoes?.lista ?? [];
      const op = L.escolherOpcao(texto, lista);
      if (!op) {
        if (await respostaSoltaSemProduto(ctx, texto)) return true;
        await tratarLista(ctx, texto);
        return true;
      }
      const a = (conv.opcoes?.achados as Achado[]).find((x) => x.product_id === op.valor)!;
      if (conv.loja_id && conv.loja_id !== a.restaurant_id && conv.carrinho.length) {
        // Produto de outra loja: um pedido é sempre de uma loja só.
        const atual = (await estadoDaLoja(admin, conv.loja_id))?.nome ?? 'outra loja';
        ctx.saidas.push(`Esse é de outra loja e o teu carrinho é da ${atual}. Diz outra coisa da ${atual}, ou "não" para fechar.`);
        conv.passo = 'mais';
        return true;
      }
      const item = conv.opcoes?.item as Obj | null;
      const qtd = item?.qtd && !L.numeroEEmbalagem(item.numeroNoTexto, a.name) ? item.qtd : null;
      if (qtd) { await perguntarMais(ctx, juntar(ctx, a, qtd)); return true; }
      if (L.numeroEEmbalagem(item?.numeroNoTexto ?? null, a.name)) { await perguntarMais(ctx, juntar(ctx, a, item?.caixas ?? 1)); return true; }
      conv.passo = 'quantidade';
      conv.opcoes = { ...(conv.opcoes ?? {}), produto: a };
      ctx.saidas.push(`${a.name} · ${L.eurosDeNumero(a.display_price)}\nQuantos?`);
      return true;
    }

    case 'quantidade': {
      const n = L.numeroDaResposta(texto.replace(/^\s*(s[oó]|apenas|quero|queria|mete|p[oõ]e)\s+/i, '')) ?? L.quantidadeETexto(texto).qtd;
      const a = conv.opcoes?.produto as Achado | undefined;
      if (!a) { conv.passo = 'produtos'; ctx.saidas.push('Diz o que queres, pode ser lista ou áudio 🎤'); return true; }
      if (!n || n < 1 || n > 20) { ctx.saidas.push('Quantos? (um número de 1 a 20)'); return true; }
      await perguntarMais(ctx, juntar(ctx, a, n));
      return true;
    }

    case 'mais': {
      if (L.eNao(texto)) {
        if (await sugerir(ctx)) return true;
        await resumo(ctx);
        return true;
      }
      if (L.eSim(texto)) { conv.passo = 'produtos'; ctx.saidas.push('Diz o que queres, pode ser lista ou áudio 🎤'); return true; }
      await tratarLista(ctx, texto);
      return true;
    }

    case 'sugestao': {
      const a = conv.opcoes?.produto as Achado | undefined;
      if (L.eSim(texto) && a) { juntar(ctx, a, 1); await resumo(ctx); return true; }
      if (L.eNao(texto) || !a) { await resumo(ctx); return true; }
      await tratarLista(ctx, texto);
      return true;
    }

    case 'resumo': {
      const op = L.numeroDaResposta(texto);
      if (op === 1 || L.eSim(texto)) {
        if (conv.opcoes?.dados) conv.cadastro._dados_ok = conv.opcoes.dados;
        if (!conv.user_id || !conv.morada?.lat) {
          perguntaCadastro(ctx);
          const passoAgora = conv.passo as string;   // perguntaCadastro mudou-o
          if (!conv.user_id && passoAgora === 'cad_nome') {
            // "Para entregar só preciso de 3 coisas rápidas" + a 1.ª pergunta, na mesma mensagem.
            ctx.saidas[ctx.saidas.length - 1] = 'Para entregar só preciso de 3 coisas rápidas, é só desta vez 🙂\n' +
              ctx.saidas[ctx.saidas.length - 1];
          }
          if (passoAgora !== 'cad_fim') return true;
          break;   // tudo preenchido: cria a conta lá em baixo
        }
        await perguntarQuando(ctx);
        return true;
      }
      if (op === 2 || /mudar|alterar|trocar/i.test(texto)) {
        conv.passo = 'mudar';
        perguntarMudanca(ctx);
        return true;
      }
      if (L.eNao(texto)) {
        conv.passo = 'mudar';
        perguntarMudanca(ctx);
        return true;
      }
      if (L.numeroDaResposta(texto) !== null) { await resumo(ctx); return true; }
      await tratarLista(ctx, texto);
      return true;
    }

    case 'mudar': {
      const op = L.escolherOpcao(texto, MUDANCAS)?.n ?? (/morada|endere[cç]o|\brua\b/i.test(texto) ? 3 : /\bjuntar|acrescentar|p[oô]r mais/i.test(texto) ? 1 : /\btirar|remover/i.test(texto) ? 2 : /\bnome\b/i.test(texto) ? 5 : null);
      if (op === 1) { conv.passo = 'produtos'; ctx.saidas.push('Diz o que queres juntar 🙂'); return true; }
      if (op === 2) {
        const lista = conv.carrinho.map((i, k) => ({ n: k + 1, rotulo: `${i.qtd}x ${i.nome}`, valor: i.product_id })).slice(0, 6);
        conv.passo = 'tirar';
        conv.opcoes = { lista };
        ctx.saidas.push(`Qual tiro?\n${L.emPontos(lista)}`);
        return true;
      }
      if (op === 3) { conv.morada = null; conv.passo = 'cad_morada'; ctx.saidas.push('A morada: rua, número e código postal?'); return true; }
      if (op === 5) { conv.cadastro.nome = null; conv.passo = 'cad_nome'; ctx.saidas.push('Em que nome fica a entrega?'); return true; }
      if (op === 4) { recomecar(conv); ctx.saidas.push('Combinado, larguei o carrinho. Quando quiseres, é só escrever 🙂'); return true; }
      ctx.saidas.push(outraForma(ctx));
      return true;
    }

    case 'tirar': {
      const op = L.escolherOpcao(texto, conv.opcoes?.lista ?? []);
      const mudado = op ? conv.carrinho.find((i) => i.product_id === op.valor) : undefined;
      if (mudado && conv.opcoes?.qtd) { await mudarQuantidade(ctx, mudado, Number(conv.opcoes.qtd)); return true; }
      if (op) conv.carrinho = conv.carrinho.filter((i) => i.product_id !== op.valor);
      await resumo(ctx);
      return true;
    }

    case 'cad_nome': {
      const n = L.nomeDePessoa(L.nomeValido(texto));
      if (!n) { ctx.saidas.push('Só o teu nome, por favor 🙂'); return true; }
      conv.cadastro.nome = n;
      perguntaCadastro(ctx);
      break;
    }

    case 'confirmar_dados': {
      if (L.eSim(texto)) {
        conv.cadastro._dados_ok = assinaturaDados(conv);
        if (conv.quando) await perguntarPagamento(ctx);
        else await perguntarQuando(ctx);
        return true;
      }
      const c = L.correcaoDosDados(texto);
      if (c.campo === 'nome') {
        if (c.valor && L.nomeDePessoa(c.valor)) { conv.cadastro.nome = c.valor; conv.passo = 'cad_fim'; break; }
        conv.passo = 'cad_nome';
        ctx.saidas.push('Em que nome fica a entrega?');
        return true;
      }
      if (c.campo === 'morada') {
        conv.passo = 'cad_morada';
        conv.cadastro.morada_texto = null;
        if (!c.valor) { ctx.saidas.push('Qual é a morada certa? Rua, número e código postal.'); return true; }
        ctx.texto = c.valor;
        return await guiao(ctx, papel);
      }
      ctx.saidas.push(L.eNao(texto) ? 'O que está errado, a morada ou o nome? Escreve já o certo.' : outraForma(ctx));
      return true;
    }

    case 'cad_morada':
    case 'cad_cp': {
      if (!(await tratarMorada(ctx))) return true;
      const soMorada = !conv.carrinho.length;
      if (conv.user_id && conv.cadastro?.conta) {
        // Cliente com conta a mudar a morada: guarda e volta ao resumo com a entrega certa.
        await admin.from('client_addresses').insert({
          user_id: conv.user_id, label: 'WhatsApp', address: conv.morada!.texto, street: conv.morada!.rua ?? conv.morada!.texto,
          city: conv.morada!.cidade ?? 'Guarda', postal_code: conv.morada!.codigo_postal, lat: conv.morada!.lat, lng: conv.morada!.lng,
          is_default: soMorada,
        });
        if (soMorada) { recomecar(conv); ctx.saidas.push(`Guardei a morada nova: ${conv.morada!.texto} ✅ Queres pedir alguma coisa?`); return true; }
        await resumo(ctx);
        return true;
      }
      if (soMorada) { recomecar(conv); ctx.saidas.push(`Guardei a morada: ${conv.morada!.texto} ✅ O que queres pedir?`); return true; }
      perguntaCadastro(ctx);
      break;
    }

    case 'cad_contacto': {
      if (L.eSim(texto)) { conv.cadastro.telefone = '+' + ctx.numero; conv.cadastro.telefone_ok = true; perguntaCadastro(ctx); }
      else if (L.numeroDaResposta(texto) === 2 || /outro/i.test(texto)) { conv.passo = 'cad_outro_tel'; ctx.saidas.push('Qual é o número?'); return true; }
      else {
        const t = L.telefoneE164(texto);
        if (t) { conv.cadastro.telefone = t; conv.cadastro.telefone_ok = true; perguntaCadastro(ctx); }
        else { ctx.saidas.push('Uso este número como teu contacto, ou preferes outro?'); return true; }
      }
      break;
    }

    case 'cad_outro_tel': {
      const t = L.telefoneE164(texto);
      if (!t) { ctx.saidas.push('Não percebi o número. Escreve-o com o indicativo se não for português (ex.: +33 6…).'); return true; }
      conv.cadastro.telefone = t;
      conv.cadastro.telefone_ok = true;
      perguntaCadastro(ctx);
      break;
    }

    case 'cad_email': {
      const e = L.emailValido(texto);
      const querNif = /\bnif\b|contribuinte/i.test(texto);
      if (e) conv.cadastro.email = e;
      else if (L.eNao(texto) || /^(salta|saltar|nao tenho|não tenho|sem email)$/i.test(texto.trim())) conv.cadastro.email = null;
      else if (!querNif) { ctx.saidas.push('Não percebi o email. Escreve-o, ou "não" para saltar.'); return true; }
      if (querNif) {
        const nif = L.nifValido(texto);
        if (nif) conv.cadastro.nif = nif;
        else { if (conv.cadastro.email === undefined) conv.cadastro.email = null; conv.passo = 'cad_nif'; ctx.saidas.push('Qual é o NIF para a fatura?'); return true; }
      }
      perguntaCadastro(ctx);
      break;
    }

    case 'cad_nif': {
      const nif = L.nifValido(texto);
      if (!nif && !L.eNao(texto)) { ctx.saidas.push('Esse NIF não bate certo. Escreve os 9 números, ou "não" para saltar.'); return true; }
      if (nif) conv.cadastro.nif = nif;
      perguntaCadastro(ctx);
      break;
    }

    case 'quando': {
      const op = L.numeroDaResposta(texto);
      if (conv.opcoes?.fechada) {
        if (op === 1 || L.eSim(texto)) { conv.passo = 'marcar_hora'; ctx.saidas.push('Para que hora? (ex.: 19:30 ou amanhã 12h)'); return true; }
        if (op === 2 || L.eNao(texto)) { recomecar(conv); ctx.saidas.push('Combinado, fica para outra vez 🙂'); return true; }
        const h = L.horaPedida(texto, new Date());
        if (h) { conv.passo = 'marcar_hora'; return guiao(ctx, papel); }
        ctx.saidas.push('Queres que marque para outra hora? Diz-me qual (ex.: 19:30 ou amanhã 12h).');
        return true;
      }
      if (op === 1 || /\b(ja|agora|mais rapido|hoje mesmo)\b/.test(L.semAcentos(texto.toLowerCase()))) { conv.quando = 'ja'; conv.agendar_para = null; await perguntarPagamento(ctx); return true; }
      if (op === 2 || /marcar|mais tarde|logo|amanh/i.test(texto)) {
        const h = L.horaPedida(texto, new Date());
        if (h) { conv.passo = 'marcar_hora'; return guiao(ctx, papel); }
        conv.passo = 'marcar_hora';
        ctx.saidas.push('Para que hora? (ex.: 19:30 ou amanhã 12h)');
        return true;
      }
      ctx.saidas.push('Queres já, ou preferes marcar uma hora?');
      return true;
    }

    case 'janela': {
      const lista: L.Opcao[] = conv.opcoes?.lista ?? [];
      // "terça" e a seguir "de manhã": a segunda resposta junta-se à primeira; se não bater, vale a lista toda.
      const antes = L.janelasPorPalavras(texto, (conv.opcoes?.certas ?? []) as L.Opcao[], new Date());
      const certas = antes.length ? antes : L.janelasPorPalavras(texto, lista, new Date());
      // "terça" serve para 3 janelas: diz só essas. "segunda" aqui é o dia, nunca a opção 2.
      if (certas.length > 1) {
        conv.opcoes = { ...conv.opcoes, certas };
        ctx.saidas.push(`Pode ser ${L.janelasEmFrase(certas)}. Qual te dá mais jeito?`);
        return true;
      }
      const op = certas[0] ?? L.escolherOpcao(/\b(segunda|ter[cç]a|quarta|quinta|sexta)\b/i.test(texto) ? '' : texto, lista);
      if (!op) { ctx.saidas.push(outraForma(ctx)); return true; }
      const q = JSON.parse(op.valor);
      conv.quando = op.valor;
      conv.agendar_para = null;
      await perguntarPagamento(ctx, q.rotulo ? `Fica para ${q.rotulo} 👍` : null);
      return true;
    }

    case 'marcar_hora': {
      const h = L.horaPedida(texto, new Date());
      if (!h) { ctx.saidas.push('Não percebi a hora. Escreve assim: 19:30, ou amanhã 12h.'); return true; }
      const sched = (await admin.rpc('_sched_cfg')).data as Obj | null;
      const minLead = Number(sched?.min_lead_minutes ?? 60);
      const maxDias = Number(sched?.max_days ?? 7);
      if (h.getTime() < Date.now() + minLead * 60_000) { ctx.saidas.push(`Tem de ser daqui a pelo menos ${minLead} min. Que hora?`); return true; }
      if (h.getTime() > Date.now() + maxDias * 86_400_000) { ctx.saidas.push(`Só dá para marcar até ${maxDias} dias. Que hora?`); return true; }
      const { data: aberto } = await admin.rpc('is_partner_open', { p_restaurant_id: conv.loja_id, p_at: h.toISOString() });
      if (aberto && aberto.is_open === false) {
        ctx.saidas.push(`A loja está fechada às ${L.horaTexto(h)}${aberto.opens_at ? ` (abre às ${String(aberto.opens_at).slice(0, 5)})` : ''}. Outra hora?`);
        return true;
      }
      conv.quando = 'marcado';
      conv.agendar_para = h.toISOString();
      await perguntarPagamento(ctx, `Fica para as ${L.horaTexto(h)} 👍`);
      return true;
    }

    case 'pagamento': {
      const lista: L.Opcao[] = conv.opcoes?.lista ?? await opcoesPagamento(ctx);
      let op = L.escolherOpcao(texto, lista);
      if (!op && /mb ?way/i.test(texto)) op = lista.find((o) => o.valor === 'mbway') ?? null;
      if (!op && /cart[aã]o/i.test(texto)) op = lista.find((o) => o.valor === 'cartao' || o.valor === 'app') ?? null;
      if (!op && /dinheiro|cash|na entrega/i.test(texto)) op = lista.find((o) => o.valor === 'dinheiro') ?? null;
      if (!op) { ctx.saidas.push(`Como preferes pagar: ${formasDePagar(lista)}?`); return true; }
      if (op.valor === 'dinheiro') { await fecharDinheiro(ctx); return true; }
      if (op.valor === 'app') {
        ctx.saidas.push(`Com cartão ou MB Way pedes na app Bora 👉 ${LINK_APP} (entras com este número).${lista.some((o) => o.valor === 'dinheiro') ? '\nOu pagas em dinheiro na entrega, é só dizeres "dinheiro".' : ''}`);
        return true;
      }
      await fecharLink(ctx, op.valor as 'cartao' | 'mbway');
      return true;
    }
  }

  // Fim do cadastro: cria a conta e segue para "quando".
  if (conv.passo === 'cad_fim') {
    if (!conv.user_id) {
      const r = await criarConta(ctx);
      if ('erro' in r) {
        await avisarEquipa(admin, ctx.teste, `Venda pelo WhatsApp: não consegui criar a conta de ${conv.numero}.`);
        ctx.saidas.push('Não consegui criar a tua conta agora. Já passei à equipa e falamos contigo já já.');
        conv.passo = 'fim';
        return true;
      }
      conv.user_id = r.user_id;
      conv.cadastro.conta_criada = true;
      conv.cadastro.conta = true;
      ctx.saidas.push('Pronto, já tens conta Bora ✅ Da próxima vez é só pedir.');
    }
    // A morada pode ter mudado a entrega: volta a cotar antes de perguntar o pagamento.
    const l = await loja(admin, conv.loja_id!);
    if (l) conv.cotacao = await cotar(ctx, l) ?? conv.cotacao;
    if (conv.quando) await perguntarPagamento(ctx);
    else await perguntarQuando(ctx);
  }
  return true;
}

// ── Servidor ─────────────────────────────────────────────────────────────────
async function acaoMensagem(admin: Sb, b: Obj): Promise<Response> {
  const numero = String(b.numero ?? '').replace(/\D/g, '');
  if (numero.length < 8) return json({ ok: false, erro: 'numero_invalido' }, 400);
  const texto = L.limparEntrada(String(b.texto ?? ''));
  if (!texto) return json({ ok: true, tratou: false, motivo: 'sem_texto' });

  const ligado = (await cfg(admin, 'vendas_whatsapp_ligado')) === true;
  const testes = (await cfg(admin, 'vendas_whatsapp_numeros_teste')) as unknown;
  const deTeste = Array.isArray(testes) && testes.map(String).includes(numero);
  const teste = deTeste || b.teste === true;
  if (!ligado && !deTeste) return json({ ok: true, tratou: false, motivo: 'desligado' });

  const conv = await lerConversa(admin, numero, teste);
  conv.teste = teste;
  const ctx: Ctx = { admin, conv, texto, numero, teste, nomeGuardado: b.nome_guardado ?? null, saidas: [] };
  let tratou = false;
  try {
    tratou = await guiao(ctx, b.papel ? String(b.papel) : null);
  } catch (e) {
    console.error('[vendas-whatsapp] guião:', String(e));
    await avisarEquipa(admin, teste, `Venda pelo WhatsApp deu erro (${numero}): ${String(e).slice(0, 300)}`);
    return json({ ok: false, tratou: false, erro: 'erro_interno' });
  }
  let textos = ctx.saidas;
  if (tratou) {
    // Nunca a mesma frase duas vezes seguidas, também aqui (não só no envio): diz de outra forma; à terceira, outra ajuda.
    const dito = conv.cadastro._dito as { t?: string[]; em?: number } | undefined;
    const antes = dito && Date.now() - Number(dito.em ?? 0) < 3600_000 ? dito.t ?? [] : [];
    textos = L.tirarRepetidas(ctx.saidas.filter(Boolean), antes);
    if (!textos.length && ctx.motivo !== 'subir') textos = L.tirarRepetidas([outraForma(ctx)].filter(Boolean), antes);
    // ADENDO 3 (20/12): o vendedor não sabe o que dizer → sobe ao super cérebro (voz-cerebro, Opus, livro e ferramentas).
    if (!textos.length) { tratou = false; ctx.motivo = ctx.motivo ?? 'subir'; }
    else conv.cadastro = { ...conv.cadastro, _dito: { t: textos.map(L.paraComparar), em: Date.now() }, _ultima: textos.join(' / ').slice(0, 400) };
    conv.lembrete_em = null;
    await guardarConversa(admin, conv);
  }
  return json({ ok: true, tratou, textos, passo: conv.passo, teste, motivo: ctx.motivo });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  if (!supabaseUrl) return json({ error: 'server_misconfigured' }, 500);
  if (!(await chamadaDoServidor(req))) return json({ ok: false, erro: 'forbidden' }, 403);
  let b: Obj;
  try { b = await req.json(); } catch (_) { return json({ ok: false, erro: 'json_invalido' }, 400); }
  const admin = createClient(supabaseUrl, secretKey(), { auth: { persistSession: false } });
  const acao = String(b?.acao ?? '');
  if (acao === 'mensagem') return await acaoMensagem(admin, b);
  if (acao === 'estado') {
    const { data } = await admin.from('vendas_whatsapp_conversas').select('*').eq('numero', String(b.numero ?? '').replace(/\D/g, '')).maybeSingle();
    return json({ ok: true, conversa: data });
  }
  return json({ ok: false, erro: 'acao_desconhecida' }, 400);
});
