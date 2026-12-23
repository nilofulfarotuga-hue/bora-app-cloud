// impressoes-limpeza (missão a3-guarda-16-11, parte 2 — serviço de impressão)
// Apaga do bucket privado `impressoes` os ficheiros dos pedidos de impressão e de personalizados
// que acabaram há mais de 30 dias (RGPD) e limpa a morada e o texto do pedido. Corre 1 vez por
// dia pelo pg_cron (impressoes-limpeza). Molde: prescricoes-limpeza (11/11).
// Só o servidor (service role) pode chamar. Idempotente. Nunca escreve caminhos nos logs.
import { createClient } from 'jsr:@supabase/supabase-js@2'
import { chamadaDoServidor } from '../_shared/chaves.ts'

const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { 'Content-Type': 'application/json' } })

Deno.serve(async (req) => {
  const url = Deno.env.get('SUPABASE_URL') ?? ''
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
  // 23/12/2026: qualquer chave secreta do servidor (nova ou legada confirmada), não só a "default"
  if (!(await chamadaDoServidor(req))) {
    return json({ ok: false, error: 'forbidden' }, 403)
  }
  const sb = createClient(url, serviceKey, { auth: { persistSession: false } })

  let pedidos = 0
  let ficheiros = 0
  let falhas = 0

  // pedidos parados há muito passam a expirado (para a limpeza os apanhar 30 dias depois)
  const { data: expirados, error: eExp } = await sb.rpc('impressao_expirar')
  if (eExp) return json({ ok: false, error: 'expirar' }, 500)

  // ficheiros enviados que nenhum pedido usa (o pedido falhou ou o cliente desistiu), com mais de 1 dia
  let orfaos = 0
  for (let volta = 0; volta < 5; volta++) {
    const { data, error } = await sb.rpc('impressao_orfaos', { p_limite: 500 })
    if (error) return json({ ok: false, error: 'orfaos' }, 500)
    const nomes = ((data ?? []) as unknown[]).map((x) => String(x)).filter((x) => x.length > 0)
    if (nomes.length === 0) break
    const { error: e } = await sb.storage.from('impressoes').remove(nomes)
    if (e) { falhas++; break }
    orfaos += nomes.length
    if (nomes.length < 500) break
  }

  for (let volta = 0; volta < 10; volta++) {
    const { data, error } = await sb.rpc('impressao_para_limpar', { p_limite: 200 })
    if (error) return json({ ok: false, error: 'listar', pedidos, ficheiros }, 500)
    const linhas = (data ?? []) as { id: string; caminhos: string[] | null }[]
    if (linhas.length === 0) break

    const prontos: string[] = []
    for (const l of linhas) {
      const caminhos = (l.caminhos ?? []).filter((c) => typeof c === 'string' && c.length > 0)
      if (caminhos.length > 0) {
        const { error: e } = await sb.storage.from('impressoes').remove(caminhos)
        if (e) { falhas++; continue }
        ficheiros += caminhos.length
      }
      prontos.push(l.id)
    }
    if (prontos.length > 0) {
      const { data: n, error: e2 } = await sb.rpc('impressao_marcar_dados_apagados', { p_ids: prontos })
      if (e2) return json({ ok: false, error: 'marcar', pedidos, ficheiros }, 500)
      pedidos += Number(n ?? 0)
    }
    if (linhas.length < 200) break
  }
  console.log(`[impressoes-limpeza] expirados=${expirados} orfaos=${orfaos} pedidos=${pedidos} ficheiros=${ficheiros} falhas=${falhas}`)
  return json({ ok: true, expirados, orfaos, pedidos, ficheiros, falhas })
})
