// supabase/functions/pedido-telefone/logica.ts — partes puras da Edge pedido-telefone (B38),
// sem rede nem base, para se poderem testar à parte (docs/propostas/nota-90-2026-12-05/b38/prova_logica.mjs corre-as em Node).
import { createHash, createHmac } from 'node:crypto';
import { Buffer } from 'node:buffer';

/** Telemóvel português → +3519XXXXXXXX; null se não for um móvel português. Igual a _b38_tel. */
export function telefonePt(bruto: unknown): string | null {
  const so = String(bruto ?? '').replace(/[\s().-]/g, '');
  const n = so.startsWith('+351') ? so.slice(4) : so.startsWith('00351') ? so.slice(5) : so;
  return /^9[1236][0-9]{7}$/.test(n) ? `+351${n}` : null;
}

/** O código do link: 64 letras de 0-9a-f (dois uuid sem traços, gerados na base). */
export function codigoValido(c: unknown): boolean {
  return typeof c === 'string' && /^[0-9a-f]{64}$/.test(c);
}

/** A Zadarma quer o número internacional só com algarismos (351936000111). */
export function numeroZadarma(tel: string): string {
  return tel.replace(/\D/g, '');
}

/** O urlencode do PHP: só letras, algarismos e -_. ficam; espaço = '+'; o resto em %XX. */
export function urlencodePhp(s: string): string {
  return encodeURIComponent(s)
    .replace(/[!'()*~]/g, (c) => '%' + c.charCodeAt(0).toString(16).toUpperCase())
    .replace(/%20/g, '+');
}

/** Corpo do pedido como o http_build_query do PHP (chaves por ordem alfabética). */
export function corpoOrdenado(params: Record<string, string>): string {
  return Object.keys(params).sort()
    .map((k) => `${urlencodePhp(k)}=${urlencodePhp(params[k])}`)
    .join('&');
}

/**
 * Assinatura da API da Zadarma (documentação "API → Authorization"):
 *   sign = base64( hmac_sha1_hex( método + corpo + md5(corpo), segredo ) )
 * e o cabeçalho é `Authorization: <chave>:<sign>`.
 */
export function assinaturaZadarma(metodo: string, params: Record<string, string>, segredo: string):
  { corpo: string; assinatura: string } {
  const corpo = corpoOrdenado(params);
  const md5 = createHash('md5').update(corpo).digest('hex');
  const hex = createHmac('sha1', segredo).update(metodo + corpo + md5).digest('hex');
  return { corpo, assinatura: Buffer.from(hex).toString('base64') };
}

/**
 * Prazo do rascunho em payment_drafts. O padrão da tabela é 30 min e o cleanup_payment_drafts
 * apaga-o depois disso, mas o link vale mais (pedido_telefone_link_minutos, 120 min): quem
 * deixasse a página aberta e pagasse depois dos 30 min ficava pago sem rascunho (sem pedido).
 * Vale até ao fim do link + 30 min (o sincronizar cancela o PI quando o link expira), e nunca
 * menos de 30 min a partir de agora.
 */
export function expiraRascunho(linkExpiraEm: unknown, agoraMs: number): string {
  const margem = 30 * 60 * 1000;
  const link = Date.parse(String(linkExpiraEm ?? ''));
  const fim = Math.max(Number.isFinite(link) ? link + margem : 0, agoraMs + margem);
  return new Date(fim).toISOString();
}

/**
 * Pago na Stripe mas o rascunho continua sem pedido: o sincronizar volta a chamar a
 * finalize-order-from-intent de 2 em 2 min. Alerta a equipa uma vez aos 15 min e depois uma vez
 * por hora (o cron corre de 2 em 2 min, por isso a janela é de 2 min).
 */
export function alertarPagoSemPedido(piCriadoSeg: number, agoraMs: number): boolean {
  const min = (agoraMs / 1000 - piCriadoSeg) / 60;
  return min >= 15 && (min - 15) % 60 < 2;
}
