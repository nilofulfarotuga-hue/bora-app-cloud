// supabase/functions/_shared/sons.ts
//
// SONS DO BORA (missão sons-bora-2026-12-05). Fonte única, no servidor, de:
//   • que som toca em cada aviso (a tabela do pedido do Danilo de 05/12/2026);
//   • que aparelhos já conhecem os sons novos (coluna `app_build` das tabelas
//     de aparelhos) e o que se manda a cada um.
//
// REGRA QUE NÃO SE PARTE: um aparelho com a app antiga não tem os canais nem
// os ficheiros novos. Se lhe mandarmos `channel_id` novo, o Android cai no
// canal por omissão antigo (o das ofertas, que toca em ciclo); se mandarmos um
// `.caf` novo, o iPhone toca o som do sistema. Por isso TODA a escolha passa
// por `temSonsNovos(aparelho)`: quem não tem `app_build` recebe exactamente o
// que recebia antes desta missão (o valor "legado" que cada função passa).
//
// O gémeo na app é `lib/services/incoming_job_alert.dart` (enum SomBora):
// os nomes dos ficheiros e dos canais têm de ser iguais nos dois lados.

/** Os 8 sons. O ficheiro é `bora_<som>`; o canal Android é `bora_<som>_v1`. */
export type Som =
  | 'chamada' // ofertas a estafetas e prestadores (24 s, em ciclo, com voz "Bora!")
  | 'chamada_parceiro' // pedido/reserva/marcação/receita nova na loja (24 s, só música)
  | 'cancelado' // pedido/oferta retirado ou cancelado
  | 'mensagem' // chat e mensagens do admin
  | 'pronto' // estafeta: pedido pronto na loja; parceiro: estafeta a chegar/chegou
  | 'gorjeta' // gorjeta, recibo semanal pago, extrato do parceiro
  | 'aviso' // todos os outros avisos
  | 'ja_esta' // cliente: pedido entregue

export const SONS: readonly Som[] = [
  'chamada', 'chamada_parceiro', 'cancelado', 'mensagem', 'pronto', 'gorjeta', 'aviso', 'ja_esta',
]

export const eSom = (v: unknown): v is Som => typeof v === 'string' && (SONS as readonly string[]).includes(v)

/** Nome do recurso Android (res/raw) e do asset, sem extensão. */
export const nomeDoSom = (som: Som): string => `bora_${som}`
/** Canal Android criado pela app nova (MainActivity.kt + main.dart). */
export const canalAndroid = (som: Som): string => `bora_${som}_v1`
/** Ficheiro no bundle do iPhone (ios/Runner, IMA4, menos de 30 s). */
export const ficheiroIos = (som: Som): string => `bora_${som}.caf`

/**
 * Build mínimo, por plataforma, que traz os sons e os canais novos.
 *
 * A app só começou a gravar `app_build` na versão dos sons (RPC
 * `push_token_gravar_build`), por isso qualquer aparelho com `app_build >= 1`
 * já é uma versão com sons: o Android grava o versionCode e o iPhone o número
 * do build do CI (são contadores diferentes, daí um mínimo por plataforma).
 * Quando um som novo exigir uma versão mais recente, sobe-se AQUI o número.
 * A web não tem canais nem .caf: fica sempre no caminho de hoje.
 */
export const SONS_BUILD_MINIMO: Record<'android' | 'ios', number> = { android: 1, ios: 1 }

/** O mínimo que as funções precisam de saber de um aparelho. */
export type Aparelho = { platform?: string | null; app_build?: number | string | null }

/** Este aparelho tem a app com os sons novos? Sem `app_build` → não. */
export function temSonsNovos(t: Aparelho | null | undefined): boolean {
  if (!t) return false
  const build = Number(t.app_build)
  if (!Number.isFinite(build) || build <= 0) return false
  const plat = String(t.platform ?? '').toLowerCase()
  if (plat === 'android') return build >= SONS_BUILD_MINIMO.android
  if (plat === 'ios') return build >= SONS_BUILD_MINIMO.ios
  return false // web ou plataforma desconhecida: caminho de hoje
}

/**
 * Bloco `android.notification` (canal + som) para ESTE aparelho.
 * App nova → canal e som da tabela. App antiga → `legado`, tal e qual.
 * Só se usa nos avisos que levam bloco `notification`; as ofertas são
 * data-only no Android (é a app que monta a chamada).
 */
export function canalESomAndroid<T extends Record<string, unknown>>(
  som: Som, t: Aparelho | null | undefined, legado: T,
): T | { channel_id: string; sound: string } {
  if (!temSonsNovos(t)) return legado
  return { ...legado, channel_id: canalAndroid(som), sound: nomeDoSom(som) }
}

/** Som do alerta crítico do iPhone (toca com o botão de silêncio ligado). */
export type SomCritico = { critical: 1; name: string; volume: number }

/**
 * Valor de `aps.sound` para ESTE aparelho.
 * App nova → o `.caf` da tabela; com `critico` (interruptor
 * `ios_alerta_critico_ativo` ligado E a Apple já deu a licença) → objecto
 * critical. App antiga → `legado`, tal e qual (pode ser undefined: sem som).
 */
export function somAps(
  som: Som, t: Aparelho | null | undefined, legado: string | undefined, opts: { critico?: boolean } = {},
): string | SomCritico | undefined {
  // O iPhone antigo e a web recebem o de hoje. Um aparelho Android ignora o
  // bloco apns, por isso para ele tanto faz — fica o legado.
  if (!temSonsNovos(t) || String(t?.platform ?? '').toLowerCase() !== 'ios') return legado
  if (opts.critico && (som === 'chamada' || som === 'chamada_parceiro')) {
    return { critical: 1, name: ficheiroIos(som), volume: 1.0 }
  }
  return ficheiroIos(som)
}

/** `data.som` para a app nova escolher o canal (ex.: testar-toque). */
export const dadoSom = (som: Som): string => nomeDoSom(som)

// ── A tabela: tipo de aviso → som ───────────────────────────────────────────

const temCancel = (v: unknown): boolean => /cancel|unassign|retirad|recusad|rejeit|reject|expired|expirad|no_show/i.test(String(v ?? ''))

/** notify-client, fluxo do pedido: estado → som. */
export function somDoEstadoDoPedido(status: unknown): Som {
  const s = String(status ?? '')
  if (s === 'delivered') return 'ja_esta'
  if (temCancel(s)) return 'cancelado'
  return 'aviso'
}

/** notify-client: `type` + `status`/`kind` → som. */
export function somDoAvisoAoCliente(type: unknown, status: unknown, kind: unknown): Som {
  const t = String(type ?? 'order_status')
  if (t === 'order_status') return temCancel(kind) ? 'cancelado' : somDoEstadoDoPedido(status)
  if (t === 'cancellation') return 'cancelado'
  if (temCancel(status) || temCancel(kind)) return 'cancelado'
  return 'aviso'
}

/** notify-partner: `kind` → som. */
export function somDoAvisoAoParceiro(kind: unknown): Som {
  const k = String(kind ?? 'new_order')
  if (
    k === 'new_order' || k === 'scheduled_prep_reminder' ||
    k === 'reservation_new_pending' || k === 'reservation_pending_alert' ||
    k === 'prescricao_nova' || k === 'prescricao_lembrete' || k === 'impressao_nova'
  ) return 'chamada_parceiro'
  if (k === 'driver_arriving' || k === 'driver_arrived' || k === 'farmacia_chegada') return 'pronto'
  if (k === 'partner_statement' || k === 'settlement_receipt') return 'gorjeta'
  if (temCancel(k)) return 'cancelado'
  return 'aviso'
}

/** notify-driver-assigned: `kind` → som. */
export function somDoAvisoAoEstafeta(kind: unknown): Som {
  const k = String(kind ?? '')
  if (k === 'order_reassigned' || k === 'order_preassigned') return 'chamada'
  if (k === 'order_ready') return 'pronto'
  if (k === 'tip_received') return 'gorjeta'
  if (temCancel(k)) return 'cancelado'
  return 'aviso' // driver_offline, driver_wake e o resto
}

/** notify-cleaner / notify-washer / notify-handyman: oferta ou estado. */
export function somDoAvisoDeTrabalho(isOffer: boolean, kind: unknown): Som {
  if (isOffer) return 'chamada'
  const k = String(kind ?? '')
  if (k === 'tip_received' || /gorjeta|tip/i.test(k)) return 'gorjeta'
  if (temCancel(k)) return 'cancelado'
  return 'aviso'
}

/** notify-service-provider (marcações do parceiro de serviços): `type` → som. */
export function somDaMarcacao(type: unknown): Som {
  const t = String(type ?? '')
  if (t === 'appointment_new') return 'chamada_parceiro'
  if (temCancel(t)) return 'cancelado'
  return 'aviso'
}

/**
 * notify-admin-message: `kind` → som. `null` = não mexer (TVDE está fechado:
 * a compensação de corrida cancelada continua como estava).
 */
export function somDaMensagemDoAdmin(kind: unknown): Som | null {
  const k = String(kind ?? '')
  if (k.startsWith('tvde')) return null
  if (k === 'tip_received') return 'gorjeta'
  if (k === 'order_ready') return 'pronto'
  return 'mensagem'
}

// ── Alerta crítico do iPhone (B7) ───────────────────────────────────────────

let cacheCritico: { valor: boolean; lidoEm: number } | null = null

/**
 * Lê o interruptor `ios_alerta_critico_ativo` (platform_settings, nasce
 * falso). Guarda 60 s em memória. Qualquer erro → falso (nunca crítico por
 * engano: sem a licença da Apple o aviso crítico é recusado).
 */
// deno-lint-ignore no-explicit-any
export async function alertaCriticoAtivo(supabase: any, agora: number = Date.now()): Promise<boolean> {
  if (cacheCritico && agora - cacheCritico.lidoEm < 60_000) return cacheCritico.valor
  let valor = false
  try {
    const { data } = await supabase.from('platform_settings').select('value')
      .eq('key', 'ios_alerta_critico_ativo').maybeSingle()
    const v = data?.value
    valor = v === true || v === 'true' || v === 1 || v === '1'
  } catch (_) {
    valor = false
  }
  cacheCritico = { valor, lidoEm: agora }
  return valor
}

/** Só para os testes. */
export const _esquecerCacheCritico = (): void => { cacheCritico = null }
