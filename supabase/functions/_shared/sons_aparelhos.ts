// supabase/functions/_shared/sons_aparelhos.ts
//
// SONS DO BORA (missão sons-bora-2026-12-05) — os aparelhos de uma pessoa, com a
// plataforma e a versão da app (`app_build`), para as funções que juntavam só os
// tokens num `Set` (notify-cleaner, notify-washer, notify-handyman, settlement-receipt).
//
// Regra (a mesma de _shared/sons.ts): aparelho sem `app_build` = app antiga = recebe o
// aviso de sempre. O token antigo de um só aparelho (users.fcm_token, drivers.fcm_token)
// não diz a versão; só passa a contar como app nova quando o MESMO token está numa das
// tabelas de aparelhos com `app_build` gravado (`completarAparelhos`).
import type { Aparelho } from './sons.ts'

/** As quatro tabelas de aparelhos (todas têm fcm_token, platform, active, app_build). */
export const TABELAS_DE_APARELHOS: readonly string[] = [
  'provider_push_tokens', 'client_push_tokens', 'driver_push_tokens', 'partner_push_tokens',
]

/**
 * Junta um aparelho ao mapa (token → plataforma e versão), sem trocar a ordem de
 * chegada. Token repetido: fica a primeira linha que diz a versão.
 */
export function juntarAparelho(mapa: Map<string, Aparelho>, token: unknown, a: Aparelho | null = null): void {
  if (typeof token !== 'string' || token.length === 0) return
  const ja = mapa.get(token)
  if (!ja) {
    mapa.set(token, { platform: a?.platform ?? null, app_build: a?.app_build ?? null })
    return
  }
  if (ja.app_build == null && a?.app_build != null) {
    ja.app_build = a.app_build
    ja.platform = a.platform ?? ja.platform
  } else if (ja.platform == null && a?.platform != null) {
    ja.platform = a.platform
  }
}

/**
 * Para os tokens do mapa que ainda não têm versão, procura o mesmo token nas tabelas de
 * aparelhos. Só lê. Um erro fica no log e o aparelho continua como app antiga — nunca
 * impede o envio.
 */
// deno-lint-ignore no-explicit-any
export async function completarAparelhos(
  supabase: any, mapa: Map<string, Aparelho>, tabelas: readonly string[] = TABELAS_DE_APARELHOS,
): Promise<void> {
  const emFalta = [...mapa].filter(([, a]) => a.app_build == null).map(([t]) => t)
  if (emFalta.length === 0) return
  await Promise.all(tabelas.map(async (tabela) => {
    try {
      const { data, error } = await supabase.from(tabela).select('fcm_token,platform,app_build')
        .in('fcm_token', emFalta).eq('active', true).not('app_build', 'is', null)
      if (error) {
        console.warn(`[sons] ${tabela}: não deu para ler a versão da app: ${error.message ?? JSON.stringify(error)}`)
        return
      }
      for (const l of data ?? []) if (mapa.has(l?.fcm_token)) juntarAparelho(mapa, l.fcm_token, l)
    } catch (e) {
      console.warn(`[sons] ${tabela}: não deu para ler a versão da app:`, e)
    }
  }))
}
