export async function contasDaLojaParaChamar(supabase: any, restaurantId: string, restaurant: any): Promise<string[]> {
  const contas = new Set<string>()
  for (const c of [restaurant?.user_, restaurant?.user_id]) if (c) contas.add(String(c))
  try {
    const { data: sw } = await supabase.from('platform_settings').select('value')
      .eq('key', 'feature_equipa_lojas').maybeSingle()
    const ligada = sw?.value === true || sw?.value === 'true'
    if (ligada) {
      const { data: membros } = await supabase.from('restaurant_members')
        .select('user_id').eq('restaurant_id', String(restaurantId)).eq('estado', 'ativo')
        .eq('pode_pedidos', true).not('user_id', 'is', null).limit(20)
      for (const m of membros ?? []) if (m?.user_id) contas.add(String(m.user_id))
    }
  } catch (_) { /* sem equipa: fica o dono */ }
  return [...contas]
}

export async function tokenEstaNoutraConta(supabase: any, token: string, contasDaLoja: string[]): Promise<boolean> {
  const fora = (ids: unknown[]) => ids.some((u) => u && !contasDaLoja.includes(String(u)))
  try {
    const [p, d, c] = await Promise.all([
      supabase.from('partner_push_tokens').select('partner_id').eq('fcm_token', token).eq('active', true).limit(5),
      supabase.from('driver_push_tokens').select('user_id').eq('fcm_token', token).eq('active', true).limit(5),
      supabase.from('client_push_tokens').select('user_id').eq('fcm_token', token).eq('active', true).limit(5),
    ])
    type L = { partner_id?: unknown; user_id?: unknown }
    const ids = (rs: L[] | null, col: keyof L) => (rs ?? []).map((r: L) => r[col])
    return fora(ids(p.data, 'partner_id')) || fora(ids(d.data, 'user_id')) || fora(ids(c.data, 'user_id'))
  } catch (_) {
    return false
  }
}
