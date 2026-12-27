export type Som =
  | 'chamada' | 'chamada_parceiro' | 'cancelado' | 'mensagem' | 'pronto' | 'gorjeta' | 'aviso' | 'ja_esta'

export const SONS: readonly Som[] = [
  'chamada', 'chamada_parceiro', 'cancelado', 'mensagem', 'pronto', 'gorjeta', 'aviso', 'ja_esta',
]

export const nomeDoSom = (som: Som): string => `bora_${som}`
export const ficheiroIos = (som: Som): string => `bora_${som}.caf`

export const SONS_BUILD_MINIMO: Record<'android' | 'ios', number> = { android: 1, ios: 1 }

export type Aparelho = { platform?: string | null; app_build?: number | string | null }

export function temSonsNovos(t: Aparelho | null | undefined): boolean {
  if (!t) return false
  const build = Number(t.app_build)
  if (!Number.isFinite(build) || build <= 0) return false
  const plat = String(t.platform ?? '').toLowerCase()
  if (plat === 'android') return build >= SONS_BUILD_MINIMO.android
  if (plat === 'ios') return build >= SONS_BUILD_MINIMO.ios
  return false
}

export type SomCritico = { critical: 1; name: string; volume: number }

export function somAps(
  som: Som, t: Aparelho | null | undefined, legado: string | undefined, opts: { critico?: boolean } = {},
): string | SomCritico | undefined {
  if (!temSonsNovos(t) || String(t?.platform ?? '').toLowerCase() !== 'ios') return legado
  if (opts.critico && (som === 'chamada' || som === 'chamada_parceiro')) {
    return { critical: 1, name: ficheiroIos(som), volume: 1.0 }
  }
  return ficheiroIos(som)
}

const temCancel = (v: unknown): boolean => /cancel|unassign|retirad|recusad|rejeit|reject|expired|expirad|no_show/i.test(String(v ?? ''))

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

let cacheCritico: { valor: boolean; lidoEm: number } | null = null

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
