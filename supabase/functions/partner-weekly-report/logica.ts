// supabase/functions/partner-weekly-report/logica.ts
// Missão parceiros-fidelidade-relatorio-2026-12-05, BLOCO A — o texto do relatório
// semanal ao parceiro, sem rede (testado em logica_test.ts).
//
// Os números vêm TODOS da RPC partner_weekly_report_data, que lê as mesmas contas da
// app do parceiro (acerto semanal, vendas, funil dos pratos). Aqui só se escolhe o que
// dizer e em que língua: português de Portugal ou inglês (restaurants.partner_lang).
// A dica sai dos números da própria loja — nunca se inventa um facto.

export type Lingua = 'pt' | 'en'

export interface Prato {
  product_id?: string | null
  nome: string
  pedidos: number
  vistas: number
  em_destaque?: boolean
}

export interface DadosSemana {
  ok: boolean
  error?: string
  loja: {
    id: string
    nome: string
    idioma: Lingua
    email?: string | null
    whatsapp?: string | null
    is_partner: boolean
    ativa: boolean
    coming_soon?: boolean
    relatorio_ligado: boolean
  }
  semana: { inicio: string; fim: string; inicio_txt: string; fim_txt: string }
  pedidos: number
  pedidos_reais: number
  pedidos_semana_anterior: number
  vendas: number
  parte_loja: number
  embalagem?: number
  recebido_em_mao?: number
  acerto_liquido: number
  acerto_sentido: 'bora_pays_partner' | 'partner_pays_bora' | 'zero' | string
  acerto_estado?: string | null
  pratos: Prato[]
  hora_pico?: { hora: number; pedidos: number } | null
}

export interface Mensagem {
  lingua: Lingua
  assunto: string
  texto: string
  html: string
  dica: string
}

/** Vistas a partir das quais um prato visto e nunca pedido merece dica. */
export const VISTAS_SEM_PEDIDO = 10

export function eur(v: number | null | undefined): string {
  return (Math.round(Number(v ?? 0) * 100) / 100).toFixed(2).replace('.', ',') + ' €'
}

function esc(s: unknown): string {
  return String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;')
    .replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;')
}

/**
 * Só se manda a uma loja parceira ativa, com o relatório ligado e com pelo menos 1 pedido
 * entregue a sério (pedidos de teste não contam) na semana. Semana sem vendas = nada.
 */
export function deveEnviar(d: DadosSemana): { enviar: boolean; motivo: string | null } {
  if (!d || d.ok !== true) return { enviar: false, motivo: 'sem dados: ' + (d?.error ?? 'erro') }
  if (!d.loja.is_partner) return { enviar: false, motivo: 'não é loja parceira' }
  if (!d.loja.ativa) return { enviar: false, motivo: 'loja não está ativa' }
  if (!d.loja.relatorio_ligado) return { enviar: false, motivo: 'relatório desligado para esta loja' }
  if ((d.pedidos_reais ?? 0) < 1 || (d.pedidos ?? 0) < 1) {
    return { enviar: false, motivo: 'semana sem pedidos entregues' }
  }
  return { enviar: true, motivo: null }
}

export function pratoMaisVendido(d: DadosSemana): Prato | null {
  const comPedidos = (d.pratos ?? []).filter((p) => (p?.pedidos ?? 0) > 0 && p.nome)
  if (!comPedidos.length) return null
  return [...comPedidos].sort((a, b) => b.pedidos - a.pedidos || b.vistas - a.vistas || a.nome.localeCompare(b.nome))[0]
}

/**
 * UMA dica, pela ordem de prioridade (cada uma só sai se os números a sustentarem):
 *  1. um prato muito visto e nunca pedido na semana;
 *  2. menos pedidos que na semana anterior;
 *  3. o prato mais pedido ainda não está em destaque na loja;
 *  4. a hora mais forte (a loja tem de estar aberta e sem pausa a essa hora).
 */
export function dicaDaSemana(d: DadosSemana, l: Lingua): string {
  const vistoSemPedido = (d.pratos ?? [])
    .filter((p) => (p?.vistas ?? 0) >= VISTAS_SEM_PEDIDO && (p?.pedidos ?? 0) === 0 && p.nome)
    .sort((a, b) => b.vistas - a.vistas)[0]
  if (vistoSemPedido) {
    return l === 'en'
      ? `${vistoSemPedido.nome} was viewed ${vistoSemPedido.vistas} times but nobody ordered it. A better photo or a clearer description can help.`
      : `O ${vistoSemPedido.nome} foi visto ${vistoSemPedido.vistas} vezes e ninguém o pediu. Uma foto melhor ou uma descrição mais clara pode ajudar.`
  }
  const antes = d.pedidos_semana_anterior ?? 0
  if (antes > (d.pedidos ?? 0)) {
    const menos = antes - d.pedidos
    return l === 'en'
      ? `You had ${menos} fewer ${menos === 1 ? 'order' : 'orders'} than the week before (${antes}). Putting a dish in the spotlight (Menu tab) helps customers find it first.`
      : `Tiveste menos ${menos} ${menos === 1 ? 'pedido' : 'pedidos'} que na semana anterior (${antes}). Pôr um prato em destaque (separador Menu) ajuda os clientes a vê-lo primeiro.`
  }
  const top = pratoMaisVendido(d)
  if (top && top.pedidos >= 2 && !top.em_destaque) {
    return l === 'en'
      ? `${top.nome} was your best seller. Put it in the spotlight (Menu tab) so customers see it first.`
      : `O ${top.nome} foi o mais pedido. Põe-no em destaque (separador Menu) para os clientes o verem primeiro.`
  }
  const h = d.hora_pico?.hora
  if (h !== undefined && h !== null) {
    return l === 'en'
      ? `Your busiest hour was ${h}:00. Make sure the shop is open and not paused at that time.`
      : `A tua hora mais forte foi às ${h}h. Garante que a loja está aberta e sem pausa a essa hora.`
  }
  return l === 'en'
    ? 'Keep your opening hours up to date so customers can always order.'
    : 'Mantém o horário da loja certo na app para os clientes poderem sempre pedir.'
}

function linhaAcerto(d: DadosSemana, l: Lingua): [string, string] {
  const v = Math.abs(Number(d.acerto_liquido ?? 0))
  if (d.acerto_sentido === 'bora_pays_partner') {
    return [l === 'en' ? 'Bora pays you at settlement' : 'A Bora paga-te no acerto', eur(v)]
  }
  if (d.acerto_sentido === 'partner_pays_bora') {
    return [l === 'en' ? 'You hand over to Bora at settlement' : 'Entregas à Bora no acerto', eur(v)]
  }
  return [l === 'en' ? 'Settlement this week' : 'Acerto desta semana', eur(0)]
}

/** As linhas do resumo (rótulo, valor), na língua da loja. */
export function linhas(d: DadosSemana, l: Lingua): Array<[string, string]> {
  const top = pratoMaisVendido(d)
  const h = d.hora_pico?.hora
  const out: Array<[string, string]> = [
    [l === 'en' ? 'Orders delivered' : 'Pedidos entregues', String(d.pedidos)],
    [l === 'en' ? 'Sales' : 'Vendas', eur(d.vendas)],
    linhaAcerto(d, l),
  ]
  if (top) out.push([l === 'en' ? 'Best seller' : 'Prato mais vendido', `${top.nome} (${top.pedidos})`])
  if (h !== undefined && h !== null) {
    out.push([l === 'en' ? 'Busiest hour' : 'Hora com mais pedidos', l === 'en' ? `${h}:00` : `${h}h`])
  }
  return out
}

export function mensagem(d: DadosSemana): Mensagem {
  const l: Lingua = d.loja.idioma === 'en' ? 'en' : 'pt'
  const nome = d.loja.nome
  const periodo = `${d.semana.inicio_txt}–${d.semana.fim_txt}`
  const dica = dicaDaSemana(d, l)
  const ls = linhas(d, l)
  const assunto = l === 'en'
    ? `Your week on Bora (${periodo}) · ${nome}`
    : `A tua semana na Bora (${periodo}) · ${nome}`
  const ola = l === 'en' ? `Hi ${nome}! Here is your week on Bora (${periodo}):` : `Olá ${nome}! Aqui está a tua semana na Bora (${periodo}):`
  const rotuloDica = l === 'en' ? 'Tip' : 'Dica'
  const fim = l === 'en'
    ? 'You can see every detail in the app, in Earnings.'
    : 'Vês tudo ao pormenor na app, em Ganhos.'
  const texto = [ola, '', ...ls.map(([k, v]) => `• ${k}: ${v}`), '', `${rotuloDica}: ${dica}`, '', fim].join('\n')

  const td = 'padding:6px 0;border-bottom:1px solid #f1f1f1'
  const tabela = ls.map(([k, v]) =>
    `<tr><td style="${td}">${esc(k)}</td><td style="${td};text-align:right;font-weight:700">${esc(v)}</td></tr>`).join('')
  const html = '<meta charset="utf-8"><div style="font-family:Inter,system-ui,Arial,sans-serif;max-width:560px;margin:auto">' +
    '<div style="background:#16A34A;color:#fff;padding:18px 20px;border-radius:12px 12px 0 0">' +
    '<div style="font-size:20px;font-weight:800">Bora</div>' +
    `<div style="opacity:.9">${esc(l === 'en' ? 'Your week' : 'A tua semana')} · ${esc(periodo)}</div></div>` +
    '<div style="border:1px solid #eee;border-top:0;border-radius:0 0 12px 12px;padding:20px">' +
    `<p style="margin:0 0 12px">${esc(ola)}</p>` +
    `<table style="width:100%;border-collapse:collapse;font-size:15px">${tabela}</table>` +
    '<div style="margin-top:16px;padding:12px 14px;background:#FFF7ED;border-left:4px solid #F97316;border-radius:8px">' +
    `<b>${esc(rotuloDica)}:</b> ${esc(dica)}</div>` +
    `<p style="font-size:13px;color:#555;margin-top:16px">${esc(fim)}</p>` +
    `<p style="font-size:11px;color:#999;margin-top:8px">${esc(l === 'en' ? 'Bora App · weekly summary' : 'Bora App · resumo semanal')}</p>` +
    '</div></div>'
  return { lingua: l, assunto, texto, html, dica }
}

/** Segunda-feira às 9h em Lisboa (o pg_cron dispara às 08 e 09 UTC; só uma das duas passa). */
export function horaDoEnvio(agora: Date = new Date()): boolean {
  const p = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Lisbon', weekday: 'short', hour: '2-digit', hour12: false,
  }).formatToParts(agora)
  const dia = p.find((x) => x.type === 'weekday')?.value
  const hora = Number(p.find((x) => x.type === 'hour')?.value) % 24
  return dia === 'Mon' && hora === 9
}
