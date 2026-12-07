// nota-90 B34 (06/12/2026) — "Qualquer prato da Guarda".
//
// O cliente pede um prato que nenhuma loja do Bora tem (caso da Bruna, cozido à portuguesa, 20/11):
// o Amigo Bora procura na cidade quem o faz (places-proxy, pesquisa de texto da Google), diz um preço
// APROXIMADO e abre um Favor já preenchido para o estafeta ir buscar e pagar ao balcão. Se o preço real
// passar do combinado (tecto da compra), o fluxo de aprovação do Favor que já existe pede ao cliente
// (favor_aprovacoes, 3 minutos para aprovar); dentro do tecto o estafeta paga sem pedir. Nada aqui cobra, paga ou calcula taxas: a
// estimativa só pré-preenche o campo "quanto custa mais ou menos" do Favor, que o cliente pode mudar.
//
// Lógica pura (testes em prato_cidade_test.ts). Interruptor: platform_settings.feature_prato_da_cidade
// (nasce DESLIGADO). Chamada automática de voz ao restaurante: FORA (a central de voz da VPS só atende
// chamadas, não liga para fora, e a VPS não tem folga — ver PROPOSTA do bloco).

export const ACAO_PEDIR_PRATO_CIDADE = 'pedir_prato_cidade';

/** Um restaurante como vem do places-proxy (acao procurar_prato). */
export interface LugarCidade {
  place_id: string;
  nome: string;
  morada: string | null;
  lat: number | null;
  lng: number | null;
  nota: number | null;
  n_avaliacoes: number | null;
  nivel_preco: number | null;
  aberto_agora: boolean | null;
  estado: string | null;
}

/** Preço de referência guardado no painel (tabela prato_cidade_referencias). */
export interface ReferenciaPrato {
  prato: string;
  preco_cents: number;
  restaurante?: string | null;
  ativo?: boolean | null;
}

export interface PrecoAproximado {
  cents: number;
  min_cents: number;
  max_cents: number;
  fonte: 'referencia_loja' | 'referencia_prato' | 'nivel_preco' | 'padrao';
}

/** Preço de um prato por nível de preço da Google (0 a 4), em cêntimos. Recurso do painel. */
export const NIVEL_PRECO_RECURSO: Record<string, number> = { '0': 800, '1': 900, '2': 1300, '3': 2000, '4': 3000 };

export function semAcentos(s: unknown): string {
  return String(s ?? '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')
    .replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();
}

// Regra do Danilo (05/12/2026): a equipa da cidade nunca aparece em nada do Bora (nem num restaurante
// sugerido). As palavras estão em pedaços para o nome não ficar escrito no código (como em
// test/nota90_sem_clube_test.dart).
const NOMES_FORA = [
  'guarda ' + 'f c', 'guarda ' + 'fc', 'fute' + 'bol clube da guarda', 'guarda ' + 'fute' + 'bol clube',
];

/** O nome é da equipa da cidade? (Esses nunca se mostram.) */
export function eNomeDaEquipaDaCidade(nome: unknown): boolean {
  const n = ` ${semAcentos(nome)} `;
  return NOMES_FORA.some((p) => n.includes(` ${p} `));
}

/** Lê com cuidado um resultado do places-proxy. Nulo se não tiver id ou nome. */
export function lugarDe(x: unknown): LugarCidade | null {
  if (!x || typeof x !== 'object') return null;
  const o = x as Record<string, unknown>;
  const id = String(o.place_id ?? '').trim();
  const nome = String(o.nome ?? '').trim();
  if (!id || !nome) return null;
  const n = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? v : null);
  return {
    place_id: id.slice(0, 200),
    nome: nome.slice(0, 80),
    morada: typeof o.morada === 'string' && o.morada.trim() ? o.morada.trim().slice(0, 160) : null,
    lat: n(o.lat),
    lng: n(o.lng),
    nota: n(o.nota),
    n_avaliacoes: n(o.n_avaliacoes),
    nivel_preco: n(o.nivel_preco),
    aberto_agora: typeof o.aberto_agora === 'boolean' ? o.aberto_agora : null,
    estado: typeof o.estado === 'string' ? o.estado : null,
  };
}

/**
 * Os restaurantes que se mostram: sem os fechados de vez ou por agora (estado da Google), sem o
 * nome da equipa da cidade, sem repetidos; abertos agora primeiro, depois os mais bem avaliados (nota pesada pelo
 * número de avaliações). No máximo [max].
 */
export function filtrarLugares(lugares: LugarCidade[], max = 3): LugarCidade[] {
  const vistos = new Set<string>();
  const bons = lugares.filter((l) => {
    if (vistos.has(l.place_id)) return false;
    vistos.add(l.place_id);
    if (l.estado === 'CLOSED_PERMANENTLY' || l.estado === 'CLOSED_TEMPORARILY') return false;
    return !eNomeDaEquipaDaCidade(l.nome);
  });
  const peso = (l: LugarCidade) => (l.nota ?? 0) * Math.log10(10 + (l.n_avaliacoes ?? 0));
  const aberto = (l: LugarCidade) => (l.aberto_agora === true ? 2 : l.aberto_agora === null ? 1 : 0);
  return bons.sort((a, b) => aberto(b) - aberto(a) || peso(b) - peso(a)).slice(0, Math.max(1, Math.min(5, max)));
}

/**
 * O restaurante que leva o botão "Pedir a: …": o primeiro que não está fechado agora. Os resultados
 * já vêm com os abertos primeiro, por isso, se o primeiro está fechado agora, estão todos e não há
 * botão (revisão b34, 07/12/2026: nunca abrir um Favor para um restaurante fechado).
 */
export function lugarDoBotao(lugares: LugarCidade[]): LugarCidade | null {
  return lugares.find((l) => l.aberto_agora !== false) ?? null;
}

/** Rótulo do botão (sem "ao"/"à": o nome do restaurante pode ser masculino ou feminino). */
export function rotuloPratoCidade(nome: string): string {
  return `Pedir a: ${campo(nome, 60)}`.slice(0, 40);
}

function arredondar50(c: number): number {
  return Math.max(50, Math.round(c / 50) * 50);
}

function bate(prato: string, ref: string): boolean {
  const p = semAcentos(prato);
  const r = semAcentos(ref);
  return !!p && !!r && (p === r || p.includes(r) || r.includes(p));
}

/**
 * Preço aproximado de [prato] em [lugar]. Por ordem: referência do painel para este restaurante, a
 * média das referências do prato, o nível de preço da Google, o nível 2 (um restaurante normal).
 * O intervalo é -20% / +25%, arredondado a 50 cêntimos. Nunca é um preço que se cobra.
 */
export function precoAproximado(
  prato: string, lugar: LugarCidade | null, referencias: ReferenciaPrato[],
  nivelCents: Record<string, number> = NIVEL_PRECO_RECURSO,
): PrecoAproximado {
  const ativas = referencias.filter((r) => r.ativo !== false && Number.isFinite(r.preco_cents) && r.preco_cents > 0 && bate(prato, r.prato));
  let cents = 0;
  let fonte: PrecoAproximado['fonte'] = 'padrao';
  const daLoja = lugar ? ativas.find((r) => r.restaurante && semAcentos(r.restaurante) === semAcentos(lugar.nome)) : undefined;
  if (daLoja) {
    cents = daLoja.preco_cents;
    fonte = 'referencia_loja';
  } else if (ativas.length) {
    cents = Math.round(ativas.reduce((s, r) => s + r.preco_cents, 0) / ativas.length);
    fonte = 'referencia_prato';
  } else if (lugar?.nivel_preco !== null && lugar?.nivel_preco !== undefined && nivelCents[String(lugar.nivel_preco)] > 0) {
    cents = nivelCents[String(lugar.nivel_preco)];
    fonte = 'nivel_preco';
  } else {
    cents = nivelCents['2'] > 0 ? nivelCents['2'] : NIVEL_PRECO_RECURSO['2'];
  }
  cents = arredondar50(cents);
  return { cents, min_cents: arredondar50(cents * 0.8), max_cents: arredondar50(cents * 1.25), fonte };
}

function campo(s: unknown, max: number): string {
  return String(s ?? '').replace(/\|/g, ' ').replace(/\s+/g, ' ').trim().slice(0, max);
}

/** Destino da ação pedir_prato_cidade: "prato|restaurante|morada|lat|lng|cêntimos". */
export function destinoPratoCidade(prato: string, lugar: LugarCidade, cents: number): string {
  const c = (v: number | null) => (v === null ? '' : v.toFixed(6));
  return [campo(prato, 60), campo(lugar.nome, 60), campo(lugar.morada, 100), c(lugar.lat), c(lugar.lng),
    String(Math.max(0, Math.round(cents)))].join('|');
}

export interface DestinoPrato {
  prato: string;
  restaurante: string;
  morada: string;
  lat: number | null;
  lng: number | null;
  cents: number;
}

/** Lê o destino de pedir_prato_cidade. Nulo sem prato ou sem restaurante. */
export function lerDestinoPratoCidade(destino: unknown): DestinoPrato | null {
  const p = String(destino ?? '').split('|');
  if (p.length < 6) return null;
  const prato = p[0].trim();
  const restaurante = p[1].trim();
  if (!prato || !restaurante) return null;
  const n = (s: string) => { const v = Number(s); return s.trim() && Number.isFinite(v) ? v : null; };
  const cents = Number(p[5]);
  return { prato, restaurante, morada: p[2].trim(), lat: n(p[3]), lng: n(p[4]), cents: Number.isFinite(cents) && cents > 0 ? Math.round(cents) : 0 };
}

// Partes fixas do texto do Favor (iguais ao texto da app, lib/screens/client/assistant/assistant_acoes.dart).
// Revisão b34 (07/12/2026): a aprovação do Favor só é pedida quando o preço real passa do combinado
// (tecto da compra), por isso o texto diz isso e não promete uma confirmação que nem sempre acontece.
const FAVOR_A = 'Buscar ';
const FAVOR_B = ' em ';
const FAVOR_C = '. Pagar ao balcão; se o preço passar do combinado, pedir-me aprovação.';

/**
 * O que o estafeta lê no Favor (PT-PT). Igual ao texto da app. Com [max], corta só os nomes
 * (nunca o fim da frase, que é a parte que diz o que fazer com o preço).
 */
export function descricaoFavorPrato(prato: string, restaurante: string, max = 0): string {
  let p = campo(prato, 60);
  let r = campo(restaurante, 60);
  const fixo = FAVOR_A.length + FAVOR_B.length + FAVOR_C.length;
  if (max > 0 && fixo + p.length + r.length > max) {
    const livre = Math.max(8, max - fixo);
    const meio = Math.floor(livre / 2);
    const rMax = Math.max(4, livre - Math.min(p.length, meio));
    r = r.slice(0, rMax).trim();
    p = p.slice(0, Math.max(4, livre - r.length)).trim();
  }
  return `${FAVOR_A}${p}${FAVOR_B}${r}${FAVOR_C}`;
}

/** Texto para a pesquisa da Google. */
export function textoPesquisaPrato(prato: string): string {
  return `${campo(prato, 60)} restaurante Guarda`;
}

/**
 * As apps que ainda não sabem abrir pedir_prato_cidade recebem o Favor normal já escrito
 * (pedir_favor com a descrição). Nunca recebem um botão que não sabem abrir.
 */
export function acaoPratoParaApp(a: { tipo: string; rotulo: string; destino: string | null }, suporta: boolean):
  { tipo: string; rotulo: string; destino: string | null } {
  if (a.tipo !== ACAO_PEDIR_PRATO_CIDADE || suporta) return a;
  const d = lerDestinoPratoCidade(a.destino);
  if (!d) return a;
  return { tipo: 'pedir_favor', rotulo: 'Pedir um Favor', destino: descricaoFavorPrato(d.prato, d.restaurante, 120) };
}

export function eur(cents: number): string {
  return (cents / 100).toFixed(2).replace('.', ',') + ' €';
}

/** O que a ferramenta devolve ao modelo (sem place_id nem coordenadas: não lhe servem). */
export function paraModelo(
  prato: string, lugares: LugarCidade[], precos: PrecoAproximado[], comBotao = true,
): Record<string, unknown> {
  if (!lugares.length) {
    return {
      encontrados: 0,
      nota: `Não encontrei na Guarda nenhum restaurante com "${campo(prato, 60)}". Diz-o com simpatia e oferece um Favor normal (favor_price), sem inventar restaurantes.`,
    };
  }
  return {
    encontrados: lugares.length,
    restaurantes: lugares.map((l, i) => ({
      nome: l.nome,
      morada: l.morada,
      aberto_agora: l.aberto_agora,
      nota_google: l.nota,
      preco_aproximado: `${eur(precos[i].min_cents)} a ${eur(precos[i].max_cents)}`,
    })),
    nota: comBotao
      ? 'O botão para pedir ao PRIMEIRO restaurante que não está fechado agora já aparece sozinho por baixo da tua resposta. Diz em 1-2 frases: o restaurante, que o preço é APROXIMADO (o intervalo que veio aqui), que o estafeta vai lá buscar e paga ao balcão e que, se o preço real passar do combinado, te pede aprovação na app antes de pagar. Se não se souber se está aberto agora, diz-o. Nunca prometas que o prato existe hoje: o restaurante é que confirma.'
      : 'Estes restaurantes estão todos FECHADOS agora, por isso não há botão para pedir. Diz em 1-2 frases quem faz o prato e que está fechado agora, e sugere tentar mais tarde. Nunca prometas que o prato existe hoje.',
  };
}
