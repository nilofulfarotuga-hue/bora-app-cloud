// @ts-nocheck
// _shared/recibo_verde_robo.ts — o robô que lê o RECIBO VERDE do mês (04/12/2026, missão
// acerto-sem-teste bloco 3, pedido do Danilo). Vive dentro do robô de documentos que já existe
// (verificar-documento): o banco chama-o por _robo_documentos_chamar quando entra um recibo novo
// (gatilho em driver_monthly_invoices) ou quando o admin pede "ler de novo".
//
// O que confere (tudo no servidor, o modelo só lê):
//   • é um recibo verde / fatura-recibo legível;
//   • o NIF de quem o passou (emitente) é o NIF da conta;
//   • o adquirente é a Bora (NIF que o servidor diz para esse mês: 519686233 desde novembro/2026);
//   • a data não é anterior ao mês faturado nem do futuro; se disser o mês do serviço, é esse;
//   • o valor bate com o total do mês (±0,05 €), pelo valor base OU pelo total.
// Grava em driver_monthly_invoices.recibo_verificacao só "bate/não bate", o valor lido e o motivo
// em português simples — nunca o NIF nem o nome lidos.

import { pedirIa } from './ia_visao.ts';
import { detetarMime, MAX_BYTES, paraBase64, soDigitos } from './documentos_robo.ts';

export const ROBO_RECIBO = 'edge-recibo-verde';
export const TOLERANCIA_EUR = 0.05;

const MESES = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto',
  'setembro', 'outubro', 'novembro', 'dezembro'];

export function nomeMes(m: number): string {
  return MESES[(m - 1) % 12] ?? String(m);
}

export function euros(v: number): string {
  return `${v.toFixed(2).replace('.', ',')} €`;
}

export interface LeituraRecibo {
  e_recibo_verde: boolean;
  legivel: boolean;
  nif_emitente: string | null;
  nif_adquirente: string | null;
  data_emissao: string | null; // AAAA-MM-DD
  mes_servico: number | null; // 1-12, se o texto disser
  valor_base: number | null;
  valor_total: number | null;
  confianca: number;
}

export const PROMPT_RECIBO = [
  'És um verificador de recibos verdes portugueses (fatura-recibo ou recibo do Portal das Finanças, atos isolados incluídos).',
  'Lê o documento em anexo e responde SÓ com um objeto JSON, sem texto antes nem depois, com estas chaves:',
  'e_recibo_verde (true se for uma fatura-recibo/recibo verde das Finanças), legivel (true/false),',
  'nif_emitente (NIF de quem passou o recibo, só dígitos, ou null), nif_adquirente (NIF do cliente/adquirente, só dígitos, ou null),',
  'data_emissao (AAAA-MM-DD ou null), mes_servico (número 1-12 do mês a que o serviço se refere, se o texto o disser, senão null),',
  'valor_base (valor base/tributável em euros, número com ponto, ou null), valor_total (importância recebida/total em euros, ou null),',
  'confianca (0 a 1, quão certo estás da leitura). Não inventes: o que não conseguires ler fica null.',
].join(' ');

function num(v: unknown): number | null {
  if (typeof v === 'number' && isFinite(v)) return v;
  if (typeof v === 'string') {
    const t = v.replace(/[^\d,.-]/g, '').replace(/\.(?=\d{3}(\D|$))/g, '').replace(',', '.');
    const n = Number(t);
    return t !== '' && isFinite(n) ? n : null;
  }
  return null;
}

export function lerLeituraRecibo(o: unknown): LeituraRecibo | null {
  if (!o || typeof o !== 'object' || Array.isArray(o)) return null;
  const j = o as Record<string, unknown>;
  const mes = num(j.mes_servico);
  const data = typeof j.data_emissao === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(j.data_emissao) ? j.data_emissao : null;
  return {
    e_recibo_verde: j.e_recibo_verde === true,
    legivel: j.legivel === true,
    nif_emitente: soDigitos(j.nif_emitente as string) || null,
    nif_adquirente: soDigitos(j.nif_adquirente as string) || null,
    data_emissao: data,
    mes_servico: mes != null && mes >= 1 && mes <= 12 ? Math.round(mes) : null,
    valor_base: num(j.valor_base),
    valor_total: num(j.valor_total),
    confianca: Math.max(0, Math.min(1, num(j.confianca) ?? 0)),
  };
}

export interface EntradaRecibo {
  leitura: LeituraRecibo;
  nifConta: string | null;
  nifAdquirente: string;
  nomeAdquirente: string;
  valorEsperado: number;
  ano: number;
  mes: number;
  hoje: string; // AAAA-MM-DD (Lisboa)
  confiancaMin: number;
}

export interface VereditoRecibo {
  ok: boolean | null; // null = dúvida (vê-se à mão)
  estado: 'aprovado' | 'recusado' | 'duvida';
  problemas: string[];
  motivo_pt: string;
  nif_bate: boolean | null;
  adquirente_bate: boolean | null;
  valor_bate: boolean | null;
  data_bate: boolean | null;
  valor_lido: number | null;
  valor_esperado: number;
  confianca: number;
}

/** Decide no servidor. Os textos são para o prestador: português simples, "tu". */
export function decidirRecibo(e: EntradaRecibo): VereditoRecibo {
  const l = e.leitura;
  const problemas: string[] = [];
  const mesTxt = `${nomeMes(e.mes)} de ${e.ano}`;
  const base = {
    nif_bate: null as boolean | null, adquirente_bate: null as boolean | null,
    valor_bate: null as boolean | null, data_bate: null as boolean | null,
    valor_lido: l.valor_total ?? l.valor_base, valor_esperado: e.valorEsperado, confianca: l.confianca,
  };

  if (!l.legivel || !l.e_recibo_verde) {
    const motivo = 'Não conseguimos ler um recibo verde neste ficheiro. Tira uma foto nítida ao recibo inteiro, '
      + 'com boa luz, ou envia o PDF que as Finanças te dão.';
    return { ...base, ok: false, estado: 'recusado', problemas: [motivo], motivo_pt: motivo };
  }

  const nifConta = soDigitos(e.nifConta);
  if (!nifConta) {
    base.nif_bate = null;
  } else if (l.nif_emitente) {
    base.nif_bate = l.nif_emitente === nifConta;
    if (!base.nif_bate) problemas.push('O recibo não foi passado com o teu NIF. Tem de ser passado por ti, nas tuas Finanças.');
  }

  if (l.nif_adquirente) {
    base.adquirente_bate = l.nif_adquirente === soDigitos(e.nifAdquirente);
    if (!base.adquirente_bate) {
      problemas.push(`O recibo tem de ser passado à Bora: ${e.nomeAdquirente}, NIF ${e.nifAdquirente}.`);
    }
  }

  const candidatos = [l.valor_base, l.valor_total].filter((v): v is number => v != null);
  if (candidatos.length) {
    // em cêntimos inteiros (24,80 − 24,75 em vírgula flutuante dá 0,0500000001)
    const esperadoC = Math.round(e.valorEsperado * 100);
    base.valor_bate = candidatos.some((v) => Math.abs(Math.round(v * 100) - esperadoC) <= Math.round(TOLERANCIA_EUR * 100));
    if (!base.valor_bate) {
      problemas.push(`O valor do recibo (${euros(candidatos[candidatos.length - 1])}) não bate com o que fizeste em `
        + `${mesTxt} (${euros(e.valorEsperado)}).`);
    }
  }

  const inicioMes = `${e.ano}-${String(e.mes).padStart(2, '0')}-01`;
  if (l.data_emissao) {
    base.data_bate = l.data_emissao >= inicioMes && l.data_emissao <= e.hoje;
    if (!base.data_bate) {
      const [a, m, d] = l.data_emissao.split('-');
      problemas.push(l.data_emissao > e.hoje
        ? `O recibo tem uma data no futuro (${d}/${m}/${a}). Confere a data.`
        : `O recibo tem data de ${d}/${m}/${a}, antes de ${mesTxt}. Tem de ser o recibo de ${mesTxt}.`);
    }
  }
  if (l.mes_servico != null && l.mes_servico !== e.mes) {
    base.data_bate = false;
    problemas.push(`O recibo diz que é de ${nomeMes(l.mes_servico)}, mas tem de ser de ${mesTxt}.`);
  }

  if (problemas.length) {
    return { ...base, ok: false, estado: 'recusado', problemas,
      motivo_pt: `${problemas.join(' ')} Passa um recibo novo e envia outra vez.` };
  }
  const faltaLer = base.nif_bate == null || base.adquirente_bate == null || base.valor_bate == null;
  if (faltaLer || l.confianca < e.confiancaMin) {
    return { ...base, ok: null, estado: 'duvida', problemas: [],
      motivo_pt: 'Recebemos o teu recibo. O robô não conseguiu confirmar tudo, por isso a nossa equipa vai ver à mão.' };
  }
  return { ...base, ok: true, estado: 'aprovado', problemas: [],
    motivo_pt: `Recibo verde de ${mesTxt} confirmado. Obrigado!` };
}

/** Lê com o Claude (privado: nenhum motor grátis vê o recibo). Haiku primeiro; pouco seguro → Sonnet. */
async function lerComIa(mime: string, b64: string, confMin: number) {
  let ultimo: { leitura: LeituraRecibo | null; modelo: string; erro: string | null } = { leitura: null, modelo: '', erro: null };
  for (const modeloClaude of ['claude-haiku-5-5', 'claude-sonnet-5-5']) {
    const r = await pedirIa({
      robo: ROBO_RECIBO, prioridade: 2, sistema: PROMPT_RECIBO,
      texto: 'O recibo vai em anexo. Responde só com o objeto JSON.',
      anexos: [{ mime, base64: b64 }], json: true, privado: true, maxTokens: 1024, modeloClaude,
      prazoMs: 45000, timeoutClaudeMs: 40000,
    });
    if (!r.ok) {
      ultimo = { leitura: null, modelo: modeloClaude, erro: r.erro };
      continue;
    }
    ultimo = { leitura: lerLeituraRecibo(r.json), modelo: `${r.motor}:${r.modelo}`, erro: null };
    if (ultimo.leitura && ultimo.leitura.confianca >= confMin) break;
  }
  return ultimo;
}

function hojeLisboa(): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Lisbon' }).format(new Date());
}

/** Corre o robô para (user, ano, mês) e grava o veredito. `admin` = cliente com a chave do servidor. */
export async function verificarRecibo(admin: any, userId: string, ano: number, mes: number) {
  if (!(ano >= 2024 && ano <= 2100 && mes >= 1 && mes <= 12)) return { ok: false, error: 'mes_invalido' };
  const { data: row } = await admin.from('driver_monthly_invoices')
    .select('recibo_pdf_path,total_faturar,recibo_verificacao').eq('user_id', userId).eq('ano', ano).eq('mes', mes)
    .maybeSingle();
  if (!row?.recibo_pdf_path) return { ok: false, error: 'sem_recibo' };
  const path = row.recibo_pdf_path as string;

  // O que se espera: o NIF da conta e o adquirente certo para esse mês (a mesma fonte do ecrã).
  let nifConta: string | null = null;
  let nifAdq = '519686233';
  let nomeAdq = 'Danilo Fulfaro da Silva - Unipessoal Lda';
  const { data: resumo } = await admin.rpc('driver_monthly_invoice_summary', { p_year: ano, p_month: mes });
  const eu = (resumo?.estafetas ?? []).find((x: any) => String(x.user_id) === userId);
  if (eu?.nif) nifConta = String(eu.nif);
  if (resumo?.adquirente?.nif) nifAdq = String(resumo.adquirente.nif);
  if (resumo?.adquirente?.nome) nomeAdq = String(resumo.adquirente.nome);
  if (!nifConta) {
    const { data: fs } = await admin.from('driver_fiscal_status').select('nif').eq('user_id', userId).maybeSingle();
    const { data: d } = await admin.from('drivers').select('nif').eq('user_id', userId).maybeSingle();
    nifConta = fs?.nif ?? d?.nif ?? null;
  }

  const gravar = async (v: Record<string, unknown>) => {
    const verificacao = { ...v, path, por: 'robo', conferido_em: new Date().toISOString() };
    await admin.from('driver_monthly_invoices').update({ recibo_verificacao: verificacao })
      .eq('user_id', userId).eq('ano', ano).eq('mes', mes).eq('recibo_pdf_path', path);
    await admin.from('e2e_log').insert({
      fluxo: 'robo-recibo-verde', passo: 'verificar', estado: String(v.estado ?? '?'),
      detalhe: `u=${userId.slice(0, 8)} ${ano}-${String(mes).padStart(2, '0')} ${String(v.motivo_pt ?? '').slice(0, 300)}`,
      device: 'edge-verificar-documento',
    });
    return { ok: true, verificacao };
  };

  const dl = await admin.storage.from('recibos-verdes').download(path);
  if (dl.error || !dl.data) {
    return gravar({ ok: null, estado: 'duvida', problemas: [], motivo_pt: 'Não encontrámos o ficheiro do recibo. A nossa equipa vai ver.' });
  }
  const bytes = new Uint8Array(await dl.data.arrayBuffer());
  const mime = detetarMime(bytes);
  if (!mime || bytes.length > MAX_BYTES) {
    return gravar({ ok: false, estado: 'recusado', problemas: ['formato'],
      motivo_pt: 'Não conseguimos abrir este ficheiro. Envia o PDF das Finanças ou uma foto (JPG ou PNG).' });
  }
  const { data: cfg } = await admin.rpc('_robo_documentos_cfg');
  const confMin = Number(cfg?.confianca_min ?? 0.85);
  const ia = await lerComIa(mime, paraBase64(bytes), confMin);
  if (!ia.leitura) {
    return gravar({ ok: null, estado: 'duvida', problemas: [], modelo: ia.modelo, erro_ia: (ia.erro ?? '').slice(0, 200),
      motivo_pt: 'Recebemos o teu recibo. O robô não o conseguiu ler agora, por isso a nossa equipa vai ver à mão.' });
  }
  const v = decidirRecibo({
    leitura: ia.leitura, nifConta, nifAdquirente: nifAdq, nomeAdquirente: nomeAdq,
    valorEsperado: Number(row.total_faturar ?? 0), ano, mes, hoje: hojeLisboa(), confiancaMin: confMin,
  });
  return gravar({ ...v, modelo: ia.modelo });
}
