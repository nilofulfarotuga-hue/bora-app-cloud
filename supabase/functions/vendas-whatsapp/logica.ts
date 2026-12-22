// supabase/functions/vendas-whatsapp/logica.ts
// Partes puras do guião de venda pelo WhatsApp (missão vendas-whatsapp-2026-12-16, adendo do
// Danilo 16/12 10:15). Sem rede nem base: testadas em logica_test.ts.
//
// Regras de escrita (Danilo): no máximo 3 linhas curtas por mensagem, UMA pergunta, opções
// numeradas (máximo 6) que se respondem só com o número — mas aceita-se também a palavra,
// texto livre e áudio transcrito; nunca repetir o que o cliente disse; no máximo 1 emoji.

export interface Opcao { n: number; rotulo: string; valor: string }

export const CATEGORIAS: Opcao[] = [
  { n: 1, rotulo: 'Mercado', valor: 'supermarket' },
  { n: 2, rotulo: 'Comida', valor: 'restaurant' },
  { n: 3, rotulo: 'Farmácia', valor: 'pharmacy' },
  { n: 4, rotulo: 'Ovos frescos', valor: 'ovos' },
  { n: 5, rotulo: 'Lojas', valor: 'store' },
  { n: 6, rotulo: 'Serviços (limpeza, recados…)', valor: 'servicos' },
];

// Palavras que levam a uma categoria quando a pessoa escreve em vez do número.
const PALAVRAS_CATEGORIA: Array<[RegExp, string]> = [
  [/\b(mercado|supermercado|super|continente|pingo|lidl|mercadona|auchan|intermarch)/, 'supermarket'],
  [/\b(comida|restaurante|jantar|almo[cç]o|pizza|hamb[uú]rguer|burger|sushi|kebab|a[cç]a[ií])/, 'restaurant'],
  [/\b(farm[aá]cia|rem[eé]dio|medicamento|wells)/, 'pharmacy'],
  [/\bovos?\b/, 'ovos'],
  [/\b(lojas?|roupa|bricolage|animais|worten|zippy|kiwoko|leroy)/, 'store'],
  [/\b(servi[cç]os?|limpeza|recados?|favor(es)?)/, 'servicos'],
];

export function semAcentos(s: string): string {
  return s.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
}

export function limparEntrada(texto: string): string {
  // O PC junta "[áudio transcrito] ..." e "[imagem: ...]": fica só o que a pessoa disse/mostrou.
  return String(texto ?? '')
    .replace(/\[áudio transcrito\]\s*/gi, '')
    .replace(/\[imagem:\s*([^\]]*)\]/gi, '$1')
    .replace(/\s+\n/g, '\n')
    .trim();
}

const NUMEROS_ESCRITOS: Record<string, number> = {
  um: 1, uma: 1, dois: 2, duas: 2, tres: 3, quatro: 4, cinco: 5, seis: 6, sete: 7, oito: 8,
  nove: 9, dez: 10, onze: 11, doze: 12, primeiro: 1, primeira: 1, segundo: 2, segunda: 2,
  terceiro: 3, terceira: 3, quarto: 4, quarta: 4, quinto: 5, quinta: 5, sexto: 6, sexta: 6,
  // 20/12 (banco de frases, áudio transcrito): "trinta ovos", "sessenta ovos", "uma dúzia"
  vinte: 20, trinta: 30, quarenta: 40, cinquenta: 50, sessenta: 60, duzia: 12,
};

/** Número de opção quando a resposta é SÓ isso ("2", "2.", "o 2", "opção 2", "dois"). */
export function numeroDaResposta(texto: string): number | null {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).replace(/[.!?,;:)]+$/g, '').trim();
  let m = t.match(/^(?:o|a|opcao|opção|numero|n\.?º?)?\s*(\d{1,2})$/);
  if (m) return Number(m[1]);
  m = t.match(/^(?:o|a)?\s*([a-z]+)$/);
  if (m && NUMEROS_ESCRITOS[m[1]] !== undefined) return NUMEROS_ESCRITOS[m[1]];
  return null;
}

/** Escolhe uma opção pelo número OU pela palavra (sem acentos, contida no rótulo ou o rótulo contido). */
export function escolherOpcao(texto: string, opcoes: Opcao[]): Opcao | null {
  const n = numeroDaResposta(texto);
  if (n !== null) return opcoes.find((o) => o.n === n) ?? null;
  const t = semAcentos(limparEntrada(texto).toLowerCase()).trim();
  if (t.length < 2) return null;
  const achadas = opcoes.filter((o) => {
    const r = semAcentos(o.rotulo.toLowerCase());
    return r.includes(t) || (t.length >= 4 && t.includes(r.split(' (')[0]));
  });
  return achadas.length === 1 ? achadas[0] : null;
}

export function categoriaPorPalavras(texto: string): string | null {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  for (const [re, cat] of PALAVRAS_CATEGORIA) if (re.test(t)) return cat;
  return null;
}

export function eSim(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).replace(/[.!]+$/, '').trim();
  return /^(1|sim|s|ok|okay|pode ser|claro|confirmo|confirmado|isso|certo|bora|vamos|quero|esta bem|ta bem|ta|yes|👍)$/.test(t);
}

export function eNao(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).replace(/[.!]+$/, '').trim();
  return /^(2|nao|n|nao obrigad[oa]|nada|mais nada|so isso|e so|e so isso|chega|esta bom|ta bom|nao quero|no)$/.test(t);
}

/** "É tudo", "só isso", "pode fechar": acabou de escolher, quer o resumo. (Prova de 20/12/2026: "É tudo" foi procurado
 *  como se fosse um produto e a pessoa não conseguia fechar a compra.) */
export function eFecharPedido(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).replace(/[.!,🙂😊👍🙏]+/g, '').replace(/\s+/g, ' ').trim()
    .replace(/^(nao|ok|pronto|sim|por agora|para ja|por mim)\s+/, '').replace(/\s+(obrigad[oa]|por favor|por agora|para ja|por hoje|mesmo)$/, '');
  return /^((e|era|esta|ta|acho que e|ja e) )?(so )?(tudo|so isso|isso|so|so isto|isto|(quero |preciso de )?mais nada|nada mais)$/.test(t)
    || /^((e )?(pode|podes|quero|queria|vamos|podemos) )?(fechar|fecha|fechamos|fechemos|finalizar|finaliza|concluir|terminar|acabar|pagar|encomendar)( (o |a |ja o )?(pedido|encomenda|compra|conta))?$/.test(t)
    || /^(esta|ta) (feito|completo|bom assim)$/.test(t);
}

/** "Duplicou", "veio repetido", "mandaste duas vezes": a queixa é da NOSSA mensagem. Dinheiro ou pedido repetido não é isto. */
export function eMensagemRepetida(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  if (t.length > 90 || /cobr|pag|cartao|mb ?way|encomenda|pedido|quero|queria|preciso/.test(t)) return false;
  return /\b(duplic\w*|repetid[oa]s?|repetiste|repetiu|repetiram|(duas|2|tres|3) vezes|mesma (mensagem|frase|coisa))\b/.test(t);
}

/** "afinal quero 2", "só 1", "muda para 3": o número final do produto que já está no carrinho. Um número sozinho não é isto. */
export function novaQuantidade(texto: string): number | null {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).replace(/[.!?,]+/g, ' ').replace(/\s+/g, ' ').trim();
  const m = t.match(/^(?:nao )?(?:(?:afinal|e|sao|era|eram|quero|queria|mete|poe|muda|mudar|troca|para|so|apenas|fica|ficam|com|espera|desculpa|ups|nao) )+(\d{1,2}|[a-z]+)(?: so| apenas| caixas?| unidades?)?$/);
  if (!m) return null;
  const n = /^\d/.test(m[1]) ? Number(m[1]) : NUMEROS_ESCRITOS[m[1]];
  return n !== undefined && n >= 1 && n <= 20 && !/^(primeir|segund|terceir|quart|quint|sext)/.test(m[1]) ? n : null;
}

/** O item do carrinho de que a pessoa fala ("os ovos"). Um só item no carrinho: é esse, se não disse outro nome. */
export function itemDoCarrinho(alvo: string | null, carrinho: ItemCarrinho[]): ItemCarrinho | null {
  const palavras = semAcentos(String(alvo ?? '').toLowerCase()).split(/[^a-z0-9]+/)
    .filter((p) => p.length >= 3 && !/^(dos|das|uma|uns|umas|isso|esse|essa|caixas?|produtos?)$/.test(p)).map((p) => p.replace(/s$/, ''));
  if (!palavras.length) return carrinho.length === 1 ? carrinho[0] : null;
  const pontos = carrinho.map((i) => {
    const n = semAcentos(i.nome.toLowerCase());
    return palavras.filter((p) => n.includes(p)).length;
  });
  const max = Math.max(0, ...pontos);
  return max > 0 && pontos.filter((p) => p === max).length === 1 ? carrinho[pontos.indexOf(max)] : null;
}

/** O nome só se usa se for de uma pessoa. "Teste Bora" é o nome da conta de provas: a 20/12 saiu "Olá Teste!". */
export function nomeDePessoa(n: string | null | undefined): string | null {
  const s = String(n ?? '').trim();
  const p = semAcentos(primeiroNome(s).toLowerCase());
  if (p.length < 2 || /[\d@_]/.test(p) || !/^[a-z'’-]+$/.test(p)) return null;
  return /^(teste?s?|testing|demo|cliente|client|user|utilizador|usuario|conta|bora|admin|administrador|loja|parceiro|estafeta|sem|nome|desconhecido|anonimo|convidado|guest|null|undefined|whatsapp|wa)$/.test(p) ? null : s;
}

export function eSaudacao(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).replace(/[!.?,🙂😊👋]+/g, '').trim();
  return /^(ola|oi|ola bom dia|ola boa tarde|ola boa noite|bom dia|boa tarde|boa noite|boas|hello|hi|hey|e ai|epa|ola tudo bem|oi tudo bem|tudo bem|bom dia tudo bem|boa tarde tudo bem)$/.test(t);
}

export function eSair(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).trim();
  return /^(cancelar|cancela|sair|parar|para|esquece|deixa|deixa estar|desisto|ja nao quero|afinal nao)$/.test(t);
}

/** Quer falar com uma pessoa ou é um problema com um pedido: a venda larga, o robô de sempre responde. */
export function eAssuntoDeEquipa(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  if (/\b(falar com (ele|ela|o dono|o gerente|o patrao|o chefe|a gerencia)|e pessoal|assunto pessoal|(sou|e) (amig[oa]|familia|familiar|irma[o]?|mae|pai|primo|prima) d[oa]|amigo do responsavel)\b/.test(t)) return true;
  return /\b(falar com (alguem|uma pessoa|o responsavel|humano)|pessoa real|reclama|reclamacao|problema|nao chegou|atrasad|onde esta (o|a) (meu|minha)|estafeta|reembolso|devolu|cobrad|cobraram|errad|faltou|falta(m)? (um|uma|o|a)|cancelar (o|a) (meu|minha)? ?pedido|fatura do pedido)\b/.test(t);
}

/** Reclamação ou dinheiro mal cobrado: vai sempre para uma pessoa da equipa (regra do Danilo). */
export function eQueixa(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  if (/\b((estou|ainda estou|ja estou) a espera|a espera (ha|desde)|demora(r)? (tanto|muito)|tanto tempo)\b/.test(t)) return true;
  if (/\b(dinheiro de volta|devolver o (meu )?dinheiro|devolvam o (meu )?dinheiro|cobraram (duas|2) vezes|pagu?ei (duas|2) vezes)\b/.test(t)) return true;
  return /\b(reclama\w*|reembols\w*|devolvam|devolucao|cobraram|cobrad[oa]|enganaram|pessim[oa]|horrivel|vergonha|inadmissivel|burla)\b/.test(t)
    || /\b(veio|vieram|chegou|chegaram|entregaram|mandaram|trouxeram|estava|pedido)\b.*\b(errad[oa]s?|trocad[oa]s?|fri[oa]s?|abert[oa]s?|estragad[oa]s?|partid[oa]s?|podres?|incomplet[oa]s?)\b/.test(t)
    || /\b(faltou|faltaram|faltava|nao chegou|nunca chegou|ainda nao chegou|nao veio|nao vieram|muito atrasad[oa])\b/.test(t);
}

/** "quero 60 ovos", "preciso de pão", "queria encomendar" — vontade de comprar. */
export function eVontadeDeComprar(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  if (eAssuntoDeEquipa(t)) return false;
  // Perguntas de informação ("a que horas abre?", "entregam em Gouveia?") ficam para o cérebro de sempre.
  if (/\b(horario|que horas|quanto tempo|demora|entregam em|onde fica|abre|fecha|aberto|aberta)\b/.test(t)) return false;
  return /\b(quero|queria|queriamos|preciso|precisava|precisamos|encomendar|encomenda|comprar|compra(s)?|pedir|fazer (um )?pedido|manda(-me|m)?|mandem|traz(er|em)?|tens|vendem|vendes)\b/.test(t)
    && !/\b(trabalhar|estafeta|parceir|emprego|vaga|inscrever|registar a (minha )?loja)\b/.test(t);
}

/** "quero ir ao mercado", "farmácia", "comida": pede só a categoria (não um produto). */
export function soPedeCategoria(texto: string): boolean {
  const itens = itensDaLista(texto);
  if (itens.length === 0) return categoriaPorPalavras(texto) !== null;
  if (itens.length > 1) return false;
  const so = semAcentos(quantidadeETexto(itens[0]).texto.toLowerCase());
  return /^(ir |ir ao |ao |a |uma |um |o )?(mercado|supermercado|comida|farmacia|lojas?|servicos?|limpeza|recados?|fazer compras|compras|algo|alguma coisa|(fazer )?(um |uma )?(pedido|encomenda)|encomendar|comprar)$/.test(so);
}

/** Itens de uma lista: "pão, leite e 6 ovos" / uma linha por item. */
export function itensDaLista(texto: string): string[] {
  let t = limparEntrada(texto)
    .replace(/^(ol[aá]|oi|bom dia|boa tarde|boa noite)[,!. ]+/i, '')
    .replace(/^(eu )?(quero|queria|preciso( de)?|precisava( de)?|manda(-me)?|traz(-me)?|tens|t[eê]m|h[aá])\s+/i, '');
  t = t.replace(/\b(por favor|se faz favor|pf|obrigad[oa])\b/gi, ' ');
  // 20/12 (banco de frases): "olá outra vez, afinal quero sim, 30 ovos", "queria encomendar ovos para amanhã de manhã"
  for (let k = 0; k < 4; k++) {
    t = t.replace(/^\s*(ol[aá]|oi|outra vez|ent[aã]o|afinal|sim|pronto|ok|n[aã]o[, ]+[eé] isso|deixa estar|mete( antes)?|p[oõ]e|antes|encomendar|fazer uma encomenda( de)?|pedir|eu|quero|queria|manda(-me)?)[,!. ]+/i, '');
  }
  t = t.replace(/\s+(para|pra|at[eé])\s+(hoje|amanh[aã]|logo|j[aá]|agora|segunda|ter[cç]a|quarta|quinta|sexta|s[aá]bado|domingo|o fim de semana)\b.*$/i, '')
    .replace(/\s+(hoje|amanh[aã])( de manh[aã]| [aà] tarde| [aà] noite| ao fim do dia)?\s*$/i, '');
  const partes = t.split(/\n|;|,|\s+e\s+(?=\d|um |uma |dois |duas |[a-zà-ú]{3,})/i)
    .map((s) => s.replace(/^\s*(?:[-•*]|\d+[.)])\s+/, '').trim())
    .map((s) => s.replace(/[.!?]+$/, '').trim())
    .filter((s) => s.length >= 2);
  return partes.slice(0, 15);
}

/** Separa a quantidade do produto: "6 ovos" → {qtd 6, texto "ovos"}; "dois pães" → 2. */
/** "uma caixa de 30 ovos", "2 tabuleiros de 60": N embalagens de um tamanho. Procura-se "ovos", nunca "caixa". */
const RE_EMBALAGEM = /^(?:(\d{1,2}|[a-zçãéê]+)\s+)?(?:caixas?|tabuleiros?|embalage(?:m|ns)|pacotes?|packs?)\s+(?:de|com)\s+(\d{1,3})\s+(.+)$/i;

export function quantidadeETexto(item: string): { qtd: number | null; numeroNoTexto: number | null; texto: string; caixas?: number } {
  const e = item.trim().match(RE_EMBALAGEM);
  if (e) {
    const caixas = !e[1] ? 1 : /^\d/.test(e[1]) ? Number(e[1]) : NUMEROS_ESCRITOS[semAcentos(e[1].toLowerCase())];
    if (caixas && caixas <= 20) return { qtd: caixas, numeroNoTexto: Number(e[2]), texto: e[3].replace(/^(de|do|da|dos|das)\s+/i, '').trim(), caixas };
  }
  const t = item.trim();
  let m = t.match(/^(\d{1,3})\s*(x|un|unid(ades)?|uni)?\s+(.+)$/i);
  if (m) return { qtd: Number(m[1]), numeroNoTexto: Number(m[1]), texto: m[4].replace(/^(de|do|da|dos|das)\s+/i, '').trim() };
  m = t.match(/^([a-zçãéê]+)\s+(.+)$/i);
  if (m) {
    const n = NUMEROS_ESCRITOS[semAcentos(m[1].toLowerCase())];
    if (n !== undefined && !/^(primeir|segund|terceir|quart|quint|sext)/.test(semAcentos(m[1].toLowerCase()))) {
      return { qtd: n, numeroNoTexto: n, texto: m[2].replace(/^(de|do|da|dos|das)\s+/i, '').trim() };
    }
  }
  m = t.match(/^(.+?)\s+(x\s*)?(\d{1,2})$/i);
  if (m) return { qtd: Number(m[3]), numeroNoTexto: Number(m[3]), texto: m[1].trim() };
  return { qtd: null, numeroNoTexto: null, texto: t.replace(/^(de|do|da|dos|das|um|uma|uns|umas)\s+/i, '').trim() };
}

/** "60 ovos" e o produto "Ovos grandes — 60 ovos": o número é a embalagem, a quantidade é 1. */
export function numeroEEmbalagem(numero: number | null, nomeProduto: string): boolean {
  if (numero === null || numero < 2) return false;
  return new RegExp(`(^|[^\\d,.])${numero}([^\\d,.]|$)`).test(nomeProduto);
}

export function euros(cents: number): string {
  const v = Math.round(Number(cents) || 0) / 100;
  return v.toFixed(2).replace('.', ',') + ' €';
}

export function eurosDeNumero(v: number | string | null | undefined): string {
  return euros(Math.round(Number(v ?? 0) * 100));
}

/** Opções numa linha só (como o Danilo escreveu): "1 Mercado · 2 Comida · 3 Farmácia". */
export function listaNumerada(opcoes: Opcao[]): string {
  return opcoes.map((o) => `${o.n} ${o.rotulo}`).join(' · ');
}

/** "Mercado, Comida ou Farmácia": as opções ditas numa frase, sem números (o Danilo quer conversa, não menus). */
export function emFrase(partes: string[], ultimo = 'ou'): string {
  const p = partes.filter(Boolean);
  return p.length <= 1 ? p.join('') : `${p.slice(0, -1).join(', ')} ${ultimo} ${p[p.length - 1]}`;
}

/** Os produtos, um por linha. */
export function emPontos(opcoes: Opcao[]): string {
  return opcoes.map((o) => `• ${o.rotulo}`).join('\n');
}

const DIAS_LONGOS: Record<string, string> = { dom: 'domingo', seg: 'segunda', ter: 'terça', qua: 'quarta', qui: 'quinta', sex: 'sexta', sab: 'sábado' };

/** As janelas numa frase: "amanhã ou terça (22/12), das 10 às 12h, das 14 às 16h ou das 18 às 20h". */
export function janelasEmFrase(opcoes: Opcao[]): string {
  const dias = new Map<string, string[]>();
  for (const o of opcoes) {
    const m = o.rotulo.match(/^(.*?)\s+(\d{1,2}(?::\d{2})?)\s*[–-]\s*(\d{1,2}(?::\d{2})?)h?$/);
    if (!m) return emFrase(opcoes.map((x) => x.rotulo));
    const [d, data] = m[1].split(' ');
    const curto = semAcentos(d.toLowerCase());
    const dia = data ? `${DIAS_LONGOS[curto] ?? d} (${data})` : d.toLowerCase();
    dias.set(dia, [...(dias.get(dia) ?? []), `das ${m[2]} às ${m[3]}h`]);
  }
  const grupos = new Map<string, string[]>();
  for (const [dia, horas] of dias) grupos.set(emFrase(horas), [...(grupos.get(emFrase(horas)) ?? []), dia]);
  return [...grupos].map(([horas, ds]) => `${emFrase(ds)}, ${horas}`).join('; ou ');
}

/** Para comparar duas mensagens nossas (sem acentos, emojis nem pontuação). */
export function paraComparar(t: string): string {
  return semAcentos(String(t ?? '').toLowerCase()).replace(/[^a-z0-9]+/g, ' ').trim();
}

/** 20/12 (Claude.ai): nunca a mesma frase duas vezes seguidas. Tira o que já foi dito agora ou na vez anterior. */
export function tirarRepetidas(saidas: string[], antes: string[]): string[] {
  const ditas = new Set(antes);
  return saidas.filter((s) => { const k = paraComparar(s); if (ditas.has(k)) return false; ditas.add(k); return true; });
}

/** Telefone em E.164; +351 por defeito para 9 dígitos portugueses; qualquer país com indicativo. */
export function telefoneE164(t: string): string | null {
  const d = String(t ?? '').replace(/[^\d+]/g, '').replace(/^00/, '+');
  if (/^\+\d{8,15}$/.test(d)) return d;
  if (/^9\d{8}$/.test(d) || /^2\d{8}$/.test(d)) return '+351' + d;
  if (/^351\d{9}$/.test(d)) return '+' + d;
  if (/^\d{10,15}$/.test(d)) return '+' + d;
  return null;
}

export function codigoPostal(texto: string): string | null {
  const m = String(texto ?? '').match(/\b(\d{4})\s*-\s*(\d{3})\b|\b(\d{4})(\d{3})\b/);
  if (!m) return null;
  return m[1] ? `${m[1]}-${m[2]}` : `${m[3]}-${m[4]}`;
}

export function emailValido(t: string): string | null {
  const e = String(t ?? '').trim().toLowerCase();
  return /^[^@\s]+@[^@\s]+\.[a-z]{2,}$/.test(e) && e.length <= 120 ? e : null;
}

export function nifValido(t: string): string | null {
  const d = String(t ?? '').replace(/\D/g, '');
  if (!/^[125689]\d{8}$/.test(d)) return null;
  let soma = 0;
  for (let i = 0; i < 8; i++) soma += Number(d[i]) * (9 - i);
  const resto = soma % 11;
  const control = resto < 2 ? 0 : 11 - resto;
  return control === Number(d[8]) ? d : null;
}

/** Link de pagamento sem ".html" (a página redirecionava) e sempre com o código em minúsculas. */
export function linkDePagar(url: string): string {
  return String(url ?? '').replace('/pagar.html?', '/pagar?');
}

/** "Não, é na Rua X 3, 6300-123" → a morada; "o nome é Ana Silva" → o nome; "a morada" / "o nome" → só qual dos dois. */
export function correcaoDosDados(texto: string): { campo: 'morada' | 'nome' | null; valor: string | null } {
  const t = limparEntrada(texto).replace(/^(n[aã]o|errad[oa]|est[aá] mal)\b[\s,.;:!-]*/i, '').trim();
  const s = semAcentos(t.toLowerCase());
  if (codigoPostal(t) || /\b(rua|avenida|av|travessa|largo|praca|bairro|estrada|urbanizacao|quinta|lote)\b.*\d/.test(s)) {
    return { campo: 'morada', valor: t.replace(/^(a morada (certa )?)?([eé]|fica)?\s*(na|no|em|para a|para o)?\s+(?=\S)/i, '').trim() };
  }
  const n = t.match(/\b(?:o (?:meu )?nome (?:certo )?(?:é|e)|chamo-me|sou o|sou a|em nome d[eoa])\s+(.+)$/i);
  if (n && nomeValido(n[1])) return { campo: 'nome', valor: nomeValido(n[1]) };
  if (/\bmorada|endereco|\brua\b/.test(s)) return { campo: 'morada', valor: null };
  if (/\bnome\b/.test(s)) return { campo: 'nome', valor: null };
  return { campo: null, valor: null };
}

/** "quero mudar a morada", "tenho outra morada": é a morada, não um produto nem conversa. */
export function querMudarMorada(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  return /\b(mudar|trocar|alterar|atualizar|corrigir)\b.*\b(morada|endereco)\b|\b(outra|nova|minha nova) (morada|endereco)\b|\b(morada|endereco) (nova|errada|mudou)\b|\bmudei de casa\b/.test(t);
}

/** "Já está pago", "já paguei", "o pagamento entrou?": nunca se acredita, confere-se (ADENDO 2, 20/12). */
export function eJaPago(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  return /\b(ja (esta |ta |foi |ficou )?pag[oa]s?|ja paguei|paguei( ja)?|ja fiz o pagamento|fiz o pagamento|pagamento (feito|efetuado|enviado|concluido)|ja transferi|transferi|ja mandei o (dinheiro|mb ?way)|(recebeste|receberam|entrou|chegou) o pagamento|ja (esta|ta) tudo pago|(esta|ta) pago)\b/.test(t)
    && !/\b(nao|ainda nao) (paguei|esta pago|consegui)\b/.test(t);
}

/** "Trocar o modo de pagamento", "prefiro pagar em dinheiro", "afinal pago com cartão". */
export function eTrocarPagamento(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  return /\b(troc|mud|alter)\w*( (a|o|de))? (forma|modo|metodo|meio|tipo)( de)? pag/.test(t)
    || /\b(outra|outro) (forma|modo|maneira|metodo|meio)( de pag\w*)?\b/.test(t)
    || /\b(prefiro|quero|vou|posso|afinal|antes) (pagar )?(em|com|na|no|por) (dinheiro|cartao|mb ?way|multibanco|entrega|maos)\b/.test(t)
    || /\bpag(ar|o)\b.*\b(em dinheiro|na entrega|com cartao|por cartao|com mb ?way|por mb ?way|em maos)\b/.test(t);
}

export function formaDePagar(texto: string): 'mbway' | 'cartao' | 'dinheiro' | null {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  if (/\bmb ?way\b|\bmbw\b/.test(t)) return 'mbway';
  if (/\bcartao|cartão|\bvisa\b|mastercard|multibanco|debito|credito\b/.test(t)) return 'cartao';
  if (/\bdinheiro|cash|na entrega|em maos|notas\b|trocos\b/.test(t)) return 'dinheiro';
  return null;
}

/** O que se sabe do último pedido desta conversa, lido da base (nunca da palavra do cliente). */
export interface EstadoPagamento {
  existe: boolean;
  dinheiro?: boolean;
  pago?: boolean;
  a_decorrer?: boolean;
  caducou?: boolean;
  total_cents?: number | null;
}

const OUTRA_FORMA = 'cartão, MB Way ou dinheiro na entrega';

/** "Já está pago": a resposta depende só do estado real do pagamento (ADENDO 2, 20/12). */
export function respostaJaPago(e: EstadoPagamento, vez = 0): string {
  const total = e.total_cents ? euros(e.total_cents) : null;
  if (!e.existe) return vez % 2 === 0 ? 'Não encontro nenhum pagamento por fazer nesta conversa 🙂 Queres fazer um pedido?'
    : 'Confirmei outra vez e continuo sem ver nenhum pagamento nem pedido neste número. Se pagaste noutro sítio, manda-me o comprovativo e uma pessoa da equipa confirma.';
  if (e.pago) return `Recebemos o pagamento${total ? ` de ${total}` : ''} ✅ O pedido já seguiu para a loja. Vou avisando por aqui.`;
  if (e.dinheiro) return `Este pedido é para pagar${total ? ` ${total}` : ''} em dinheiro na entrega, por isso não há nada a pagar antes 🙂`;
  if (e.a_decorrer) return 'O pagamento ainda está a ser confirmado pelo banco. Assim que entrar, aviso-te aqui ✅';
  if (e.caducou) return `Esse link já não vale e não recebemos nenhum pagamento por ele. Queres que faça um novo, ou preferes pagar de outra forma (${OUTRA_FORMA})?`;
  return `Ainda não recebemos o pagamento. Queres que te mande o link outra vez, ou preferes pagar de outra forma (${OUTRA_FORMA})?`;
}

/** O link não abre, não chegou, ou pede-o outra vez. */
export function eProblemaComLink(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  return /\b(link|ligacao|pagina)\b.*\b(nao (abre|funciona|da|carrega|entra|esta a dar)|invalid\w*|erro|em branco|expir\w*)\b/.test(t)
    || /\bnao (recebi|chegou|tenho|vejo) o link\b|\b(manda|envia|reenvia|repete)(-me)? (o|outra vez o|de novo o) link\b|\bo link outra vez\b|\bonde (esta|pago)\b/.test(t);
}

/** O fragmento parece mesmo um produto (curto, sem perguntas, horas, pagamento ou conversa). Fora disto, nunca
 * se diz "Não encontrei X": a mensagem sobe ao super cérebro (ADENDO 3). */
export function pareceProduto(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).trim();
  if (!t || t.includes('?') || t.split(/\s+/).length > 5) return false;
  // pelo menos uma palavra a sério ("os de", "só" não são produto)
  if (!t.split(/[^a-z0-9]+/).some((w) => w.length >= 3 && !/^(os|as|de|do|da|dos|das|um|uma|uns|umas|so|com|sem|mais|tambem|que)$/.test(w))) return false;
  return !/\b(pag\w*|pago|mb ?way|cartao|dinheiro|amanha|hoje|manha|tarde|noite|sabado|domingo|segunda|terca|cedo|possivel|horas?|dia|semana|fatura|nif|email|loja|restaurante|app|conta|que|qual|quais|vendem|vendes|tem|tens|mota|carro|candidat\w*|document\w*|alguem|aqui|isso|isto|nada|vez|afinal|deixa|estar|tira|tirar|custo|cobram|preco|quanto|como|quem|onde|quando|porque|posso|pode|fazem|mandam|preciso|encomend\w*|pedido|bora|entreg\w*|trabalh\w*|sim|nao|ja|obrigad\w*|ate|saber|perguntar|quero|queria|estou|esta|tenho|total|link|morada|rua|telefone|numero|nome)\b/.test(t);
}

/** "tira os de 30", "remove o pão" → o que tirar. */
export function tirarDoTexto(texto: string): string | null {
  const m = semAcentos(limparEntrada(texto).toLowerCase()).match(/^(tira|tirar|retira|remove|sem)\s+(o |a |os |as )?(.+)$/);
  return m ? m[3].trim() : null;
}

export function eDesistir(texto: string): boolean {
  return /\b(ja nao quero( nada| o pedido| a encomenda)?|nao quero nada|desisto|esquece( isso| o pedido)?)\b/.test(semAcentos(limparEntrada(texto).toLowerCase()))
    && !/\bmais nada\b/.test(semAcentos(texto.toLowerCase()));
}

export function perguntaOTotal(texto: string): boolean {
  return /\b(quanto (fica|e|da|custa|vai ficar)( tudo| no total| o total| ao todo)?|qual (e )?o total|o total)\b/.test(semAcentos(limparEntrada(texto).toLowerCase()));
}

/** "hmm", "ya", "ok", "👍", "kkk": conversa, nunca nome de produto (o banco de frases apanhou "Não encontrei hmm"). */
export function eConversaCurta(texto: string): boolean {
  const t = semAcentos(limparEntrada(texto).toLowerCase()).replace(/[!.?,;:]+/g, ' ').trim();
  if (!t || !/[a-z0-9]/.test(t)) return true;                     // só emojis ou sinais
  return /^(h+m+|hum+|uhm+|ok+|okay|okey|ya+|yah|sim sim|ta bem|esta bem|certo|espera( ai| um pouco| la)?|um momento|ja vejo|deixa ver|deixa-me ver|kk+|ah+|ah+ ok|aha+|lol|boa|fixe|top|obg|obrigad[oa]|thanks|ty)$/.test(t);
}

/** 22/12 (Danilo): "Você tá ouvindo aí?" por áudio veio como conversa e levou "Com calma, quando souberes o que queres".
 *  Uma pergunta que não seja conversa curta ("ok?", "hmm?") vai ao cérebro de sempre (o carrinho fica guardado). */
export function perguntaNaConversa(texto: string): boolean {
  return /[?？]/.test(texto ?? '') && !eConversaCurta(texto);
}

/** Respostas a "hmm", "ok", "espera": nunca a mesma duas vezes seguidas. */
export const FRASES_CALMA_COM_CARRINHO = [
  'Com calma 🙂 Diz-me mais um produto, ou escreve "fechar" para acabarmos o pedido.',
  'Estou aqui 🙂 Queres juntar mais alguma coisa, ou fechamos?',
  'Sem pressa. Quando quiseres, diz "fechar" e eu faço as contas.',
];
export const FRASES_CALMA_SEM_CARRINHO = [
  'Com calma 🙂 Quando souberes o que queres, é só dizer.',
  'Estou por aqui 🙂 Podes dizer-me o que procuras, por exemplo "ovos" ou "pizza".',
  'Sem pressa. Quando quiseres, diz-me o que te apetece.',
];

export function nomeValido(t: string): string | null {
  const n = limparEntrada(t).replace(/^(o meu nome e|o meu nome é|chamo-me|sou o|sou a|sou|eu sou)\s+/i, '')
    .replace(/[.!]+$/, '').trim();
  if (n.length < 2 || n.length > 60 || /\d{3,}/.test(n) || /@/.test(n)) return null;
  return n.split(/\s+/).map((p) => p.charAt(0).toUpperCase() + p.slice(1)).join(' ');
}

export function primeiroNome(n: string | null | undefined): string {
  return String(n ?? '').trim().split(/\s+/)[0] ?? '';
}

/** Hora pedida: "19:30", "19h", "às 8", "amanhã 12h". Devolve ISO em Lisboa ou null. */
export function horaPedida(texto: string, agora: Date): Date | null {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  const m = t.match(/(\d{1,2})\s*(?:h|:|horas?)\s*(\d{2})?|as\s+(\d{1,2})(?::(\d{2}))?/);
  if (!m) return null;
  const h = Number(m[1] ?? m[3]);
  const min = Number(m[2] ?? m[4] ?? 0);
  if (h > 23 || min > 59) return null;
  const lisboa = new Date(agora.toLocaleString('en-US', { timeZone: 'Europe/Lisbon' }));
  const desvioMs = agora.getTime() - lisboa.getTime();
  const alvo = new Date(lisboa);
  alvo.setHours(h, min, 0, 0);
  if (/amanha/.test(t) || alvo.getTime() <= lisboa.getTime()) alvo.setDate(alvo.getDate() + 1);
  return new Date(alvo.getTime() + desvioMs);
}

/** Janela de entrega semanal em poucas palavras: "Hoje 14–16h", "Amanhã 10–12h", "Sex 18/12 18–20h". */
export function rotuloJanela(data: string, inicio: string, fim: string, agora: Date): string {
  const hoje = agora.toLocaleDateString('sv-SE', { timeZone: 'Europe/Lisbon' });   // AAAA-MM-DD
  const amanha = new Date(agora.getTime() + 86_400_000).toLocaleDateString('sv-SE', { timeZone: 'Europe/Lisbon' });
  const h = (s: string) => String(s).slice(0, 5).replace(/:00$/, '');
  const horas = `${h(inicio)}–${h(fim)}h`;
  if (data === hoje) return `Hoje ${horas}`;
  if (data === amanha) return `Amanhã ${horas}`;
  const d = new Date(`${data}T12:00:00Z`);
  const dia = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'][d.getUTCDay()];
  return `${dia} ${data.slice(8, 10)}/${data.slice(5, 7)} ${horas}`;
}

export function horaTexto(d: Date): string {
  return d.toLocaleTimeString('pt-PT', { timeZone: 'Europe/Lisbon', hour: '2-digit', minute: '2-digit' });
}

/** Tipo de pedido como a app o faz (lido dos pedidos reais de 45 dias, 16/12/2026). */
export function tipoDoPedido(categoria: string, parceira: boolean): { service_type: string; order_type: string } {
  if (parceira) return { service_type: 'restaurant', order_type: 'partnerRestaurant' };
  if (categoria === 'restaurant') return { service_type: 'restaurant', order_type: 'nonPartnerPurchase' };
  return { service_type: 'storeShopping', order_type: 'nonPartnerPurchase' };
}

/** O link de cartão/MB Way (pedido por telefone) serve restaurantes e lojas parceiras de preço fixo. */
export function lojaComLink(categoria: string, parceira: boolean): boolean {
  return categoria === 'restaurant' || (parceira && ['store', 'pharmacy', 'festas'].includes(categoria));
}

export function kmLinhaReta(a: [number, number], b: [number, number]): number {
  const R = 6371;
  const dLat = (b[0] - a[0]) * Math.PI / 180;
  const dLng = (b[1] - a[1]) * Math.PI / 180;
  const x = Math.sin(dLat / 2) ** 2 +
    Math.cos(a[0] * Math.PI / 180) * Math.cos(b[0] * Math.PI / 180) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(x));
}

/** No máximo 3 linhas: corta o que passar (a pergunta fica sempre na última). */
export function tresLinhas(linhas: string[]): string {
  const l = linhas.map((s) => s.trim()).filter(Boolean);
  if (l.length <= 3) return l.join('\n');
  return [...l.slice(0, 2), l[l.length - 1]].join('\n');
}

export interface ItemCarrinho {
  product_id: string;
  nome: string;
  qtd: number;
  preco: number;        // preço que a app mostra (display_price)
  preco_base: number;   // products.price
}

export function linhaDoItem(i: ItemCarrinho): string {
  return `${i.qtd}x ${i.nome} · ${eurosDeNumero(i.preco * i.qtd)}`;
}

/** O preço que a app mostra (igual à assistant_search_products): parceira = preço; não-parceira = +margem. */
export function precoApp(preco: number, parceira: boolean, margem: number): number {
  return parceira ? Math.round(preco * 100) / 100 : Math.round(preco * (1 + margem) * 100) / 100;
}

export function subtotalCarrinho(c: ItemCarrinho[]): number {
  return Math.round(c.reduce((s, i) => s + i.preco * i.qtd, 0) * 100) / 100;
}

const DIAS_CURTOS = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sab'];

/** "terça às 18h", "amanhã de manhã" -> as janelas mostradas que batem certo (vazio = não falou de
 *  dia nem de hora, ou não há nenhuma). Os rótulos são os de
 *  rotuloJanela: "Amanhã 10–12h", "Ter 22/12 18–20h". */
export function janelasPorPalavras(texto: string, opcoes: Opcao[], agora: Date): Opcao[] {
  const t = semAcentos(limparEntrada(texto).toLowerCase());
  if (/\b(nao|nunca|menos|excepto|exceto)\b/.test(t)) return [];
  const diaDe = (mais: number) =>
    DIAS_CURTOS[new Date(new Date(agora.getTime() + mais * 864e5).toLocaleDateString('sv-SE', { timeZone: 'Europe/Lisbon' }) + 'T12:00:00Z').getUTCDay()];
  const semana = t.match(/\b(domingo|segunda|terca|quarta|quinta|sexta|sabado)\b/);
  const dia = semana ? semana[1].slice(0, 3) : /\bhoje\b/.test(t) ? diaDe(0) : /\bamanha\b/.test(t) ? diaDe(1) : null;
  const h = t.match(/\b(\d{1,2})\s*(?:h|:|horas?)/) ?? t.match(/\b(?:as|pelas)\s+(\d{1,2})\b/);
  const hora = h ? Number(h[1]) : null;
  const parte = /\b(de|pela|a) manha\b|\bmanha cedo\b/.test(t) ? [0, 13] : /\btarde\b/.test(t) ? [13, 18] : /\b(noite|fim do dia)\b/.test(t) ? [18, 24] : null;
  if (!dia && hora === null && !parte) return [];
  return opcoes.filter((o) => {
    const r = semAcentos(o.rotulo.toLowerCase());
    const m = r.match(/(\d{1,2})(?::\d{2})?\s*[–-]\s*(\d{1,2})/);
    if (!m) return false;
    const dela = r.startsWith('hoje') ? diaDe(0) : r.startsWith('amanha') ? diaDe(1) : r.slice(0, 3);
    const [ini, fim] = [Number(m[1]), Number(m[2])];
    return (!dia || dela === dia) && (hora === null || (hora >= ini && hora < fim)) && (!parte || (ini >= parte[0] && ini < parte[1]));
  });
}
