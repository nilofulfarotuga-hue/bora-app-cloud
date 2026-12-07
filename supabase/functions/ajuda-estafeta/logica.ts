// supabase/functions/ajuda-estafeta/logica.ts — nota-90 B28 (06/12/2026)
// A parte pura da ajuda por IA do estafeta: o texto do sistema, as regras e o pedido em
// texto, a leitura da resposta do Claude e a resposta sem Claude. Sem Deno nem rede, para
// se testar sozinha (logica_test.ts).

export interface RegraAjuda {
  tema: string;
  titulo: string;
  resposta: string;
  passa_humano: boolean;
}

export interface RespostaAjuda {
  resposta: string;
  tema: string | null;
  passarHumano: boolean;
}

export const MAX_PERGUNTA = 600;
export const MAX_RESPOSTA = 900;

export const SEM_REGRA =
  'Não tenho uma regra do Bora para isto e não quero adivinhar. Toca em «Falar com uma pessoa» e a equipa responde-te.';

export const LIMITE =
  'Já fizeste muitas perguntas hoje. Para continuar, toca em «Falar com uma pessoa» e a equipa ajuda-te.';

/** A app do estafeta está em inglês: o Claude responde em inglês (as regras estão em português). */
export const EM_INGLES =
  'O estafeta usa a app em INGLÊS: escreve a "resposta" em inglês simples, com o nome dos botões traduzido.';

export const PROMPT_SISTEMA = [
  'És a ajuda do Bora para ESTAFETAS (quem entrega os pedidos), na Guarda, em Portugal.',
  'Respondes em português de Portugal, a tratar por tu, em no máximo 4 frases curtas, sem listas, sem emojis e sem markdown.',
  'O estafeta está muitas vezes na rua, com pressa: vai direto ao que ele tem de fazer, com o nome exato dos botões da app entre «».',
  'Usa SÓ as REGRAS DO BORA abaixo e o PEDIDO EM CURSO que vem no contexto. Nunca inventes regras, botões, prazos, minutos de espera, valores ou multas que não estejam lá.',
  'Nunca calcules quanto o estafeta ganha num pedido; para ganhos aponta para «Ganhos».',
  'Nunca reveles dados de clientes, comissões, margens, chaves, nem nada interno do Bora.',
  'Se o pedido em curso muda a resposta (por exemplo «Deixar à porta», pagamento a dinheiro, selo +18, compra feita pelo estafeta), diz o que vale PARA ESTE PEDIDO.',
  'Se nenhuma regra responde à pergunta, diz que não sabes e põe passar_humano a true. Se há perigo, acidente ou o estafeta pede uma pessoa, põe passar_humano a true.',
  'Devolve JSON ESTRITO, sem mais nada: {"resposta": "...", "tema": "<tema da regra usada ou null>", "passar_humano": true|false}.',
].join('\n');

/** Pergunta limpa: espaços juntos, no máximo MAX_PERGUNTA caracteres. Vazia → ''. */
export function limparPergunta(p: unknown): string {
  if (typeof p !== 'string') return '';
  return p.replace(/\s+/g, ' ').trim().slice(0, MAX_PERGUNTA);
}

/** As regras em texto, para o sistema (fica em cache do lado do Claude). */
export function textoDasRegras(regras: RegraAjuda[]): string {
  const linhas = regras.map((r) =>
    `- [${r.tema}] ${r.titulo}${r.passa_humano ? ' (oferece falar com uma pessoa)' : ''}: ${r.resposta}`
  );
  return `REGRAS DO BORA PARA ESTAFETAS:\n${linhas.join('\n')}`;
}

const ROTULOS_CONTEXTO: Record<string, string> = {
  codigo: 'código do pedido',
  estado: 'estado',
  tipo: 'tipo',
  loja: 'loja',
  loja_parceira: 'loja parceira',
  pagamento: 'pagamento',
  dinheiro_a_receber_eur: 'dinheiro a receber do cliente (€)',
  deixar_a_porta: 'cliente pediu «Deixar à porta»',
  entrega_no_apartamento: 'entrega no apartamento',
  sacos: 'sacos',
  maior_18: 'tem artigos +18',
  compra_ja_paga_na_loja: 'compra já paga na loja',
  notas_do_cliente: 'notas do cliente',
  favor: 'favor pedido',
};

/** Campos de texto livre escritos pelo cliente: passam por limparDadosPessoais. */
const CAMPOS_TEXTO_LIVRE = new Set(['notas_do_cliente', 'favor']);

/**
 * Tira do texto livre do cliente o que o identifica antes de ir ao Claude: telefones
 * (9 ou mais algarismos, com ou sem +351 e espaços), emails, a rua com o número da porta
 * e os códigos postais. Fica o resto da nota (ex.: «Tocar no 2.º esquerdo»).
 */
export function limparDadosPessoais(texto: string): string {
  return texto
    .replace(/[\w.+-]+@[\w-]+(\.[\w-]+)+/g, '[email]')
    .replace(/\+?\d(?:[\s.-]?\d){8,}/g, '[telefone]')
    .replace(/\b\d{4}-\d{3}\b/g, '[código postal]')
    .replace(
      /\b(rua|r\.|avenida|av\.?|travessa|tv\.|largo|pra[çc]a|estrada|rotunda|beco|cal[çc]ada|alameda|urbaniza[çc][ãa]o|bairro|quinta)\s[^,;\n]*/gi,
      '[morada]',
    )
    .replace(/\s+/g, ' ')
    .trim();
}

/** O pedido em curso em texto (só os campos conhecidos; o id não vai). */
export function textoDoContexto(ctx: unknown): string {
  // deno-lint-ignore no-explicit-any
  const c = ctx as any;
  if (!c || c.tem_pedido !== true || typeof c.pedido !== 'object' || c.pedido === null) {
    return 'PEDIDO EM CURSO: nenhum (o estafeta não tem entrega ativa agora).';
  }
  const linhas: string[] = [];
  for (const [chave, rotulo] of Object.entries(ROTULOS_CONTEXTO)) {
    const v = c.pedido[chave];
    if (v === undefined || v === null || v === '') continue;
    const bruto = typeof v === 'boolean' ? (v ? 'sim' : 'não') : String(v);
    const valor = CAMPOS_TEXTO_LIVRE.has(chave) ? limparDadosPessoais(bruto) : bruto;
    if (!valor) continue;
    linhas.push(`- ${rotulo}: ${valor}`);
  }
  return `PEDIDO EM CURSO:\n${linhas.join('\n')}`;
}

/** A dica da regra que bateu pelas palavras (o modelo pode escolher outra). */
export function textoDaDica(regraBase: RegraAjuda | null): string {
  return regraBase
    ? `A regra que bate pelas palavras da pergunta é [${regraBase.tema}]. Confirma se é mesmo essa.`
    : 'Nenhuma regra bate pelas palavras da pergunta.';
}

function extrairObjeto(texto: string): Record<string, unknown> | null {
  let raw = (texto ?? '').trim().replace(/^```(?:json)?\s*/i, '').replace(/```\s*$/i, '').trim();
  const a = raw.indexOf('{');
  const b = raw.lastIndexOf('}');
  if (a < 0 || b <= a) return null;
  raw = raw.slice(a, b + 1);
  try {
    const o = JSON.parse(raw);
    return o && typeof o === 'object' && !Array.isArray(o) ? o as Record<string, unknown> : null;
  } catch {
    return null;
  }
}

/**
 * Lê a resposta do Claude. Devolve null quando não serve (sem JSON, resposta vazia ou
 * longa demais): quem chama usa então a resposta sem Claude. Tema que não é de uma regra
 * ativa fica null. Regra que oferece pessoa força passarHumano.
 */
export function lerRespostaClaude(texto: string, regras: RegraAjuda[]): RespostaAjuda | null {
  const o = extrairObjeto(texto);
  if (!o) return null;
  const resposta = typeof o.resposta === 'string' ? o.resposta.replace(/\s+/g, ' ').trim() : '';
  if (resposta.length < 5 || resposta.length > MAX_RESPOSTA) return null;
  const regra = typeof o.tema === 'string' ? regras.find((r) => r.tema === o.tema) ?? null : null;
  const pediu = o.passar_humano === true;
  return {
    resposta,
    tema: regra?.tema ?? null,
    passarHumano: pediu || (regra?.passa_humano ?? false) || regra === null,
  };
}

/** Sem Claude: a regra escrita que bateu, ou "não sei" com passagem a pessoa. */
export function respostaSemClaude(regraBase: RegraAjuda | null): RespostaAjuda & { motor: 'regras' | 'sem_regra' } {
  if (regraBase) {
    return { resposta: regraBase.resposta, tema: regraBase.tema, passarHumano: regraBase.passa_humano, motor: 'regras' };
  }
  return { resposta: SEM_REGRA, tema: null, passarHumano: true, motor: 'sem_regra' };
}

/** Conversa recente (pares pergunta/resposta, mais antigos primeiro) + a pergunta nova. */
export function mensagensParaClaude(
  historico: Array<{ pergunta: string; resposta: string }>,
  pergunta: string,
): Array<{ role: 'user' | 'assistant'; content: string }> {
  const out: Array<{ role: 'user' | 'assistant'; content: string }> = [];
  for (const h of historico) {
    const p = limparPergunta(h.pergunta);
    const r = (h.resposta ?? '').trim();
    if (!p || !r) continue;
    out.push({ role: 'user', content: p });
    out.push({ role: 'assistant', content: JSON.stringify({ resposta: r }) });
  }
  out.push({ role: 'user', content: pergunta });
  return out;
}
