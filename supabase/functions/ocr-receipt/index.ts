// @ts-nocheck
// supabase/functions/ocr-receipt/index.ts
//
// v11 (2026-08-16 — CORRECOES 1o DIA + adendo 4): tres upgrades apos o caso
// real do Valdemir (2 talaos "nao conseguiu ler" e uma foto do SACO aceite):
//   1. RETRY com modelo mais forte (gemini-3.1-flash) quando o lite devolve
//      tudo vazio — o lite (downgrade de 2026-08-12) e fraco para talao.
//   2. `looks_like_receipt` na resposta: total+linhas+loja todos vazios =
//      isto nao parece um talao — a app avisa e pede outra foto ANTES de aceitar.
//   3. Gancho do PRECO VIVO: linhas parseadas -> RPC
//      catalog_price_update_from_receipt (nao-parceiros, guardas, auditoria).
//
// Fase 6 (Bloco 3) — Extrai talao estruturado:
//   { store, total_cents, lines[{name,qty,unit_price_cents}], datetime }
// e grava em order_receipts_v2.receipt_parsed* + receipt_match.
//
// Settings (platform_settings):
//   receipt_ocr_enabled            — kill-switch (default true)
//   receipt_divergence_alert_cents — threshold |digitado-parsed| (default 100)
//
// v14 (10/11/2026, fechar-tudo bloco H): sem Gemini (projeto bora-juiz com a conta de pagamento vencida).
// Leitura pelo _shared/ia_visao.ts: Claude primeiro (ANTHROPIC_API_KEY, porteiro ia_claude_pode, livro
// ia_gastos, robo 'edge-ocr-talao'); dados privados (NIF do cliente) → nenhum motor gratis ve o talao.
// Sem resposta: ocr_raw_response = { error: 'ia_<http>' } e { ok:false, reason:'ia_error' }.
//
// v12 (M10 b2-nif, 09/11/2026): o modelo le tambem o NIF do ADQUIRENTE impresso no talao
// (buyer_nif) e compara-se com o NIF que o estafeta tinha de dar na caixa (_nif_caixa_regra,
// loja nao-parceira / Favor com compra). Em falta ou diferente -> ocr_flagged (revisao no
// painel) + aviso nif_talao_diferente com os dois numeros. Resultado em receipt_parsed.nif_check
// e na resposta (nif). Sem a migracao 20261109010000 no servidor nao faz nada. Ver nif_talao.ts.
//
// v13 (missao volta-deposito-kfc, 09/11/2026): (1) o modelo devolve tambem o NIF da loja
// (seller_nif) e todos os NIF impressos (nifs); o NIF do cliente escolhe-se entre eles, nunca o
// da loja (talao do KFC 2190210d: "N. Contrib. 502604735" da loja + "NIF:123456789" do cliente
// davam nif_em_falta). (2) o modelo devolve as linhas a 0,00 dos menus e as linhas de deposito e
// de saco como linhas proprias — o robo do catalogo soma os menus e as caixas e o servidor trata o
// deposito Volta (gatilho trg_talao_deposito_volta).
//
// v15 (missao fechar-app-15-11, 14/11/2026 — pedido 7a3468d5): (1) o texto enviado ao modelo
// deixou de citar lojas como exemplo (lia "KFC" num talao do McDonald's) e manda copiar a loja
// do cabecalho; (2) a loja lida compara-se com a loja do pedido (store_check em receipt_parsed
// e na resposta; so vai a revisao quando e OUTRA loja conhecida); (3) uma linha repetida que
// faz a soma passar o total impresso conta uma vez (lines_check). Regras em talao_regras.ts.
// Nao muda o total do talao nem nenhum valor cobrado ou pago; nao precisa de migracao.
//
// v16 (missao fechar-tudo-15-11, 15/11/2026): (1) o texto ao modelo ja nao manda a soma das linhas
// dar o total_cents: manda copiar cada preco tal como esta impresso, mesmo sem a soma bater (os
// precos unitarios alimentam catalog_price_update_from_receipt; um acerto inventado estragava o
// catalogo). Nenhum codigo daqui mexe num preco para a soma bater: tirarLinhasRepetidas so tira uma
// linha repetida inteira ou deixa o aviso. (2) as linhas de deposito reconhecem-se com a mesma
// regra do servidor (eDeposito = public._talao_e_deposito), para nunca sair uma como "repetida".
//
// v17 (missao estafeta-nao-se-engana, 14/12/2026 — pedido be861155: pediu Pantene 225 ml, o talao
// diz PANT.CH A.CASP.500): alertas_tamanho. Para cada artigo do pedido com tamanho com numero
// (public.tamanho_do_produto) e que nao e ao peso, o mesmo modelo que le o talao diz qual e a
// linha e o tamanho impresso; a comparacao e em codigo (tamanho_talao.ts). Grava em
// receipt_parsed.alertas_tamanho e devolve na resposta. Modos novos no corpo (modo):
//   'tamanho_antes'   — a app, depois de subir a foto e ANTES de fechar o talao: le a foto
//                       (photo_path) e devolve so os alertas; nao grava nada. So o estafeta do pedido.
//   'tamanho_escolha' — a escolha do estafeta ('trocar' | 'fica') vai para order_lifecycle_errors
//                       (component 'talao_tamanho'); 'fica' manda uma linha ao Telegram do admin.
//   'tamanho_prova'   — servidor/admin: compara as linhas JA gravadas do talao; nao grava nada.
// Nao mexe no total do talao, no acerto nem em nenhum valor (finalizar_talao_nao_parceiro intacto).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { exigirCallerOk, secretKey } from '../_shared/keys.ts'
import { respostaAoPing } from '../_shared/chaves.ts'
import { avisarNifDoTalao, escolherNifCliente, limparNif, verificarNifDoTalao } from './nif_talao.ts'
import { conferirLoja, tirarLinhasRepetidas, type ConferenciaLoja } from './talao_regras.ts'
import { httpDasTentativas, pedirIa } from '../_shared/ia_visao.ts'
import { detetarMime } from '../_shared/documentos_robo.ts'
import { utilizadorDoPedido, chamadaDoServidor } from '../_shared/chaves.ts'
import {
  alertasTamanho, itensParaComparar, pedidoAoModelo, type AlertaTamanho, type ItemTamanho, type Ligacao,
} from './tamanho_talao.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const DEFAULT_DIVERGENCE_CENTS = 100 // €1.00 — Fase 1.C setting
const DEFAULT_LEGACY_FLAG_CENTS = 50 // legacy storeShopping (ocr_flagged)

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  // 16/10/2026 (chave nova): verify_jwt passa a false — quem chama tem de ser o servidor (chave secreta,
  // ou a legada confirmada no Auth) ou um utilizador com sessão válida. Ver _shared/keys.ts.
  const bloqueio = await exigirCallerOk(req, corsHeaders)
  if (bloqueio) return bloqueio
  const pong = await respostaAoPing(req, corsHeaders) // vigia diário das chaves (31/10/2026)
  if (pong) return pong

  const supabaseUrl = Deno.env.get('SUPABASE_URL')!
  const serviceKey = secretKey()!

  let orderId: string
  let body: Record<string, unknown> = {}
  try {
    body = await req.json()
    orderId = String(body.order_id ?? '')
  } catch {
    return json({ ok: false, error: 'invalid_json' }, 400)
  }
  if (!orderId) return json({ ok: false, error: 'order_id required' }, 400)

  const supabase = createClient(supabaseUrl, serviceKey)

  // Kill-switch (Fase 1.C) — desliga também o alarme de tamanho (v17).
  const settings = await loadSettings(supabase)
  if (settings.ocrEnabled === false) {
    return json({ ok: false, reason: 'ocr_disabled' })
  }

  // v17 (14/12/2026): modos do alarme de tamanho (não leem nem gravam o talão do pedido).
  const modo = typeof body.modo === 'string' ? body.modo : ''
  if (modo === 'tamanho_antes' || modo === 'tamanho_escolha' || modo === 'tamanho_prova') {
    return await modoTamanho(req, supabase, orderId, modo, body)
  }

  const { data: receipt, error: recErr } = await supabase
    .from('order_receipts_v2')
    .select('id, photo_url, driver_typed_total_cents')
    .eq('order_id', orderId)
    .maybeSingle()

  if (recErr || !receipt) {
    return json({ ok: false, reason: 'no_receipt' })
  }

  // v14 (10/11/2026): já não se exige a chave do Gemini — sem Claude, a leitura falha com erro claro.

  // Download receipt photo from Storage
  let photoBytes: Uint8Array
  try {
    let path = receipt.photo_url
    if (path.startsWith('http')) {
      const m = path.match(/\/object\/(?:public|sign|authenticated)\/receipts\/(.+?)(?:\?|$)/)
      if (m) path = m[1]
      else path = path.split('receipts/').pop() || ''
    } else {
      path = path.replace(/^receipts\//, '')
    }
    const dl = await supabase.storage.from('receipts').download(path)
    if (dl.error || !dl.data) throw dl.error || new Error('download_failed')
    photoBytes = new Uint8Array(await dl.data.arrayBuffer())
  } catch (e) {
    console.error('[ocr-receipt] storage download error:', e)
    await markFailed(supabase, receipt.id, 'storage_download_error')
    return json({ ok: false, reason: 'storage_download_error' })
  }

  // v14 (10/11/2026, fechar-tudo bloco H): o Gemini do projeto bora-juiz saiu (conta de pagamento
  // vencida, 402). Leitura pelo _shared/ia_visao.ts: Claude primeiro (Haiku; vazio -> 1x Sonnet, como o
  // retry do v11), privado=true (o talão traz o NIF do cliente: nenhum motor grátis o vê).
  const b64 = base64Encode(photoBytes)
  const mimeFoto = detetarMime(photoBytes) ?? 'image/jpeg'
  let parsed: ParsedReceipt | null = null
  let rawResponse: unknown = null
  let modelUsed: string = MODELO_TALAO_LEVE
  try {
    const first = await lerTalao(b64, mimeFoto, MODELO_TALAO_LEVE)
    parsed = first.parsed
    rawResponse = first.raw
    modelUsed = first.modelo
    if (first.erro) {
      await markFailed(supabase, receipt.id, `ia_${first.http ?? 'sem_motor'}`)
      return json({ ok: false, reason: 'ia_error', detail: first.raw })
    }
    if (isEmptyParse(parsed)) {
      console.log(`[ocr-receipt] ${MODELO_TALAO_LEVE} devolveu vazio — retry com ${MODELO_TALAO_FORTE}`)
      const second = await lerTalao(b64, mimeFoto, MODELO_TALAO_FORTE)
      if (!second.erro && !isEmptyParse(second.parsed)) {
        parsed = second.parsed
        rawResponse = second.raw
        modelUsed = second.modelo
      }
    }
  } catch (e) {
    console.error('[ocr-receipt] ia call error:', e)
    await markFailed(supabase, receipt.id, 'ia_exception')
    return json({ ok: false, reason: 'ia_exception' })
  }

  // v11: nada extraido = provavelmente NAO e um talao (caso real: foto do saco).
  const looksLikeReceipt = !isEmptyParse(parsed)

  // v15 (fechar-app-15-11, bloco 4 — pedido 7a3468d5, McDonald's lido como "KFC" e o saco em duas
  // linhas: soma 25,40 com total impresso 25,10). (1) Uma linha repetida que faz a soma passar o
  // total impresso exatamente pelo seu valor conta uma vez; sem total impresso não se tira nada e
  // as linhas de depósito nunca se tiram. (2) A loja lida compara-se com a loja do pedido: não
  // bater nunca falha a leitura, fica o aviso para o painel; só vai a revisão (ocr_flagged) quando
  // a loja lida é OUTRA loja que a Bora conhece. O total do talão (total_cents) não muda.
  let linhasCheck: Record<string, unknown> | null = null
  if (parsed) {
    const c = tirarLinhasRepetidas(parsed.lines ?? [], parsed.total_cents)
    if (c.aviso) {
      linhasCheck = {
        aviso: c.aviso,
        removidas: c.removidas,
        soma_antes_cents: c.soma_antes_cents,
        soma_depois_cents: c.soma_depois_cents,
      }
      console.log('[ocr-receipt] linhas:', JSON.stringify(linhasCheck))
    }
    parsed.lines = c.linhas
  }
  const lojaCheck = looksLikeReceipt
    ? await conferirLojaDoPedido(supabase, orderId, parsed?.store ?? null)
    : null

  // v17: o tamanho de cada artigo do pedido contra o tamanho impresso no talão (nunca lança).
  let alertasTam: AlertaTamanho[] = []
  let escolhaTam: unknown = null
  if (looksLikeReceipt && parsed && parsed.lines.length > 0) {
    alertasTam = await calcularAlertasTamanho(supabase, orderId, parsed.lines)
    if (alertasTam.length > 0) {
      escolhaTam = await ultimaEscolhaTamanho(supabase, orderId)
      console.log('[ocr-receipt] alertas_tamanho:', JSON.stringify(alertasTam))
    }
  }
  const lojaFlagged = lojaCheck?.ok === false && !!lojaCheck.outra_loja_conhecida
  if (lojaCheck?.ok === false) console.log('[ocr-receipt] loja nao bate:', JSON.stringify(lojaCheck))

  // Divergencia (Fase 6): |digitado - parsed| > receipt_divergence_alert_cents → match=false
  const parsedTotal = parsed?.total_cents ?? null
  const typedTotal = receipt.driver_typed_total_cents
  const divergenceLimit = settings.divergenceCents ?? DEFAULT_DIVERGENCE_CENTS
  const diffCents = parsedTotal != null ? typedTotal - parsedTotal : null
  const match = parsedTotal == null ? null : Math.abs(diffCents!) <= divergenceLimit
  const legacyFlagged = diffCents != null && Math.abs(diffCents) > DEFAULT_LEGACY_FLAG_CENTS

  // v12 — NIF do talao vs NIF que tinha de ser dado na caixa (nunca lanca).
  // v13: o NIF do cliente escolhe-se entre todos os impressos (nunca o da loja) — ver escolherNifCliente.
  const nifCheck = await verificarNifDoTalao(supabase, orderId, parsed?.buyer_nif ?? null, looksLikeReceipt,
    { seller: parsed?.seller_nif ?? null, nifs: parsed?.nifs ?? [] })
  const nifFlagged = nifCheck.aplica === true && nifCheck.ok === false
  const buyerNifFinal = (nifCheck as { talao?: string | null }).talao
    ?? escolherNifCliente(parsed?.buyer_nif ?? null, parsed?.seller_nif ?? null, parsed?.nifs ?? [], null)

  // O depósito Volta das linhas do talão (DEPOSITO, VALOR DE DEPOSITO, VASILHAME…) é tratado no
  // servidor pelo gatilho trg_talao_deposito_volta quando receipt_parsed muda (PARTE 2 da missão
  // volta-deposito-kfc-2026-11-09); aqui só se lê e grava.
  await supabase.from('order_receipts_v2').update({
    receipt_parsed: parsed
      ? {
          ...parsed, buyer_nif: buyerNifFinal, nif_check: nifCheck, store_check: lojaCheck, lines_check: linhasCheck,
          alertas_tamanho: alertasTam, escolha_tamanho: escolhaTam,
        }
      : parsed,
    receipt_parsed_total_cents: parsedTotal,
    receipt_parsed_store: parsed?.store ?? null,
    receipt_match: match,
    ocr_extracted_total_cents: parsedTotal,
    ocr_diff_cents: diffCents,
    ocr_flagged: legacyFlagged || !looksLikeReceipt || nifFlagged || lojaFlagged,
    ocr_raw_response: rawResponse,
    ocr_ran_at: new Date().toISOString(),
  }).eq('id', receipt.id)

  const nifAvisado = nifFlagged ? await avisarNifDoTalao(supabase, orderId, nifCheck) : false

  // v16 (07/12/2026, acerto-compra-mercado): o talão contra o pedido — comprado que não está no talão,
  // linha do talão fora do pedido (substituição ou acrescentado?), sacos do talão vs app. Avisa o
  // estafeta e grava em order_lifecycle_errors (public.talao_conferir_itens). Nunca falha a leitura.
  let conferencia: unknown = null
  if (looksLikeReceipt && parsed && Array.isArray(parsed.lines) && parsed.lines.length > 0) {
    try {
      const { data: cData, error: cErr } = await supabase.rpc('talao_conferir_itens', { p_order_id: orderId })
      conferencia = cErr ? { error: cErr.message } : cData
    } catch (e) {
      console.error('[ocr-receipt] conferencia:', e)
    }
  }

  // v11 — PRECO VIVO: linhas parseadas -> motor de atualizacao de catalogo
  // (so nao-parceiros; guardas ±30%; auditoria; kill switch proprio na RPC).
  let priceLive: unknown = null
  if (parsed && Array.isArray(parsed.lines) && parsed.lines.length > 0) {
    try {
      const { data: plData, error: plErr } = await supabase.rpc(
        'catalog_price_update_from_receipt', { p_receipt_id: receipt.id })
      priceLive = plErr ? { error: plErr.message } : plData
      console.log('[ocr-receipt] preco-vivo:', JSON.stringify(priceLive))
    } catch (e) {
      console.error('[ocr-receipt] preco-vivo exception:', e)
    }
  }

  return json({
    ok: true,
    looks_like_receipt: looksLikeReceipt,
    model_used: modelUsed,
    parsed_total_cents: parsedTotal,
    parsed_store: parsed?.store ?? null,
    parsed_lines_count: parsed?.lines?.length ?? 0,
    diff_cents: diffCents,
    match,
    divergence_limit: divergenceLimit,
    price_live: priceLive,
    nif: { ...nifCheck, avisado: nifAvisado },
    store_check: lojaCheck,
    lines_check: linhasCheck,
    conferencia,
    alertas_tamanho: alertasTam,
    escolha_tamanho: escolhaTam,
  })
})

// ── v17 (14/12/2026): alarme de tamanho ────────────────────────────────────────────

/** O utilizador da chamada é o estafeta deste pedido (ou é o servidor). */
async function estafetaDoPedido(req: Request, supabase: any, orderId: string): Promise<string | null | 'servidor'> {
  if (await chamadaDoServidor(req)) return 'servidor'
  const u = await utilizadorDoPedido(req)
  if (!u) return null
  const { data: o } = await supabase.from('orders')
    .select('driver_id, assigned_driver_id, helper_driver_id').eq('id', orderId).maybeSingle()
  if (!o) return null
  const ids = [o.driver_id, o.assigned_driver_id, o.helper_driver_id].map((x: unknown) => String(x ?? ''))
  return ids.includes(u.id) ? u.id : null
}

async function modoTamanho(req: Request, supabase: any, orderId: string, modo: string, body: Record<string, unknown>):
  Promise<Response> {
  if (modo === 'tamanho_prova') {
    const servidor = await chamadaDoServidor(req)
    const u = servidor ? null : await utilizadorDoPedido(req)
    if (!servidor && u?.app_metadata?.role !== 'admin') return json({ ok: false, error: 'forbidden' }, 403)
    const { data: rec } = await supabase.from('order_receipts_v2')
      .select('receipt_parsed').eq('order_id', orderId).maybeSingle()
    const linhas = Array.isArray(rec?.receipt_parsed?.lines) ? rec.receipt_parsed.lines : []
    const alertas = await calcularAlertasTamanho(supabase, orderId, linhas)
    return json({ ok: true, modo, linhas: linhas.length, alertas_tamanho: alertas })
  }

  const quem = await estafetaDoPedido(req, supabase, orderId)
  if (!quem) return json({ ok: false, error: 'forbidden' }, 403)

  if (modo === 'tamanho_escolha') {
    const escolha = body.escolha === 'fica' ? 'fica' : body.escolha === 'trocar' ? 'trocar' : null
    if (!escolha) return json({ ok: false, error: 'escolha invalida' }, 400)
    const alertas = Array.isArray(body.alertas) ? (body.alertas as unknown[]).slice(0, 20) : []
    const driverId = quem === 'servidor' ? null : quem
    const { error } = await supabase.from('order_lifecycle_errors').insert({
      order_id: orderId,
      component: 'talao_tamanho',
      error_message: escolha === 'fica'
        ? 'Talão com tamanho diferente do pedido: o estafeta deixou ficar assim'
        : 'Talão com tamanho diferente do pedido: o estafeta vai trocar',
      context: { escolha, alertas, driver_id: driverId, em: new Date().toISOString() },
    })
    if (error) return json({ ok: false, error: error.message }, 500)
    if (escolha === 'fica') {
      try {
        const linhas = alertas.map((a: any) => `${a?.item ?? '?'}: pedido ${a?.pedido ?? '?'}, talão ${a?.talao ?? '?'}`)
        await supabase.rpc('_telegram_admin', {
          p_text: `Troca de tamanho NÃO feita (pedido ${orderId.slice(0, 8)}): ${linhas.join('; ')}`,
        })
      } catch (e) {
        console.error('[ocr-receipt] telegram admin:', e)
      }
    }
    return json({ ok: true, modo, escolha })
  }

  // tamanho_antes: lê a foto acabada de subir, antes de fechar o talão. Não grava nada.
  const itens = await itensDoPedido(supabase, orderId)
  if (itensParaComparar(itens).length === 0) return json({ ok: true, modo, alertas_tamanho: [], lido: false })
  const path = String(body.photo_path ?? '').replace(/^receipts\//, '')
  if (!path || !path.includes(orderId)) return json({ ok: false, error: 'photo_path invalido' }, 400)
  const dl = await supabase.storage.from('receipts').download(path)
  if (dl.error || !dl.data) return json({ ok: false, reason: 'storage_download_error' })
  const bytes = new Uint8Array(await dl.data.arrayBuffer())
  const lido = await lerTalao(base64Encode(bytes), detetarMime(bytes) ?? 'image/jpeg', MODELO_TALAO_LEVE)
  if (lido.erro || !lido.parsed || lido.parsed.lines.length === 0) {
    return json({ ok: true, modo, alertas_tamanho: [], lido: false })
  }
  const alertas = await calcularAlertasTamanho(supabase, orderId, lido.parsed.lines, itens)
  return json({ ok: true, modo, alertas_tamanho: alertas, lido: true })
}

/** Os artigos do pedido com o tamanho do servidor (public.tamanho_do_produto) e a marca de ao peso. */
async function itensDoPedido(supabase: any, orderId: string): Promise<ItemTamanho[]> {
  try {
    const { data: o } = await supabase.from('orders').select('items').eq('id', orderId).maybeSingle()
    const itens: any[] = Array.isArray(o?.items) ? o.items : []
    const ids = [...new Set(itens.map((it) => String(it?.productId ?? '')).filter((x) => x))]
    const prods = new Map<string, any>()
    if (ids.length > 0) {
      const { data: ps } = await supabase.from('products').select('id, name, variable_weight').in('id', ids)
      for (const p of ps ?? []) prods.set(String(p.id), p)
    }
    const out: ItemTamanho[] = []
    for (let i = 0; i < itens.length; i++) {
      const it = itens[i] ?? {}
      const pid = String(it.productId ?? '')
      const p = prods.get(pid)
      const nome = String(p?.name ?? it.name ?? '')
      let tamanho: string | null = null
      try {
        const { data: t } = await supabase.rpc('tamanho_do_produto', { p: nome })
        tamanho = typeof t === 'string' && t.length > 0 ? t : null
      } catch (_e) { tamanho = null }
      const base = typeof it.basePrice === 'number' ? it.basePrice : (typeof it.price === 'number' ? it.price : null)
      out.push({
        i,
        product_id: pid,
        nome: String(it.name ?? nome),
        tamanho,
        ao_peso: p?.variable_weight === true,
        qty: typeof it.quantity === 'number' ? it.quantity : Number(it.quantity ?? 1) || 1,
        base_cents: base != null ? Math.round(base * 100) : null,
      })
    }
    return out
  } catch (e) {
    console.error('[ocr-receipt] itens do pedido:', e)
    return []
  }
}

/** O mesmo modelo que lê o talão liga cada artigo à sua linha e diz o tamanho impresso. */
async function ligarItensAoTalao(itens: ItemTamanho[], linhas: { name: string }[]): Promise<Ligacao[]> {
  const instrucoes =
    'Recebes os artigos de um pedido de supermercado/loja (com o tamanho pedido) e as linhas de um ' +
    'talão de compra, abreviadas como as caixas as imprimem (ex.: "PANT.CH A.CASP.500" = Pantene Champô ' +
    'Anticaspa 500). Para cada artigo, diz qual é a linha do talão desse artigo (copia o texto da linha ' +
    'tal e qual) e o tamanho impresso NESSA linha (só o número e a unidade como estão: "500", "50CL", ' +
    '"1KG"). Se a linha não mostra tamanho, ou o artigo não está no talão, usa null. Não adivinhes. ' +
    'Devolve JSON ESTRITO: {"ligacoes":[{"i":number,"linha":string|null,"tamanho_talao":string|null}]}.'
  const resposta = await pedirIa({
    robo: 'edge-ocr-talao',
    prioridade: 3,
    sistema: instrucoes,
    texto: pedidoAoModelo(itens, linhas),
    json: true,
    privado: true,
    maxTokens: 1024,
    modeloClaude: MODELO_TALAO_LEVE,
    timeoutClaudeMs: 30_000,
    prazoMs: 40_000,
  })
  if (!resposta.ok) return []
  const l = (resposta.json as any)?.ligacoes
  return Array.isArray(l) ? l.slice(0, 100) : []
}

/** Alertas de tamanho para estas linhas do talão. Nunca lança: em erro devolve []. */
async function calcularAlertasTamanho(
  supabase: any, orderId: string, linhas: ParsedLine[], itensJa?: ItemTamanho[],
): Promise<AlertaTamanho[]> {
  try {
    const itens = itensJa ?? await itensDoPedido(supabase, orderId)
    if (itensParaComparar(itens).length === 0 || linhas.length === 0) return []
    const ligacoes = await ligarItensAoTalao(itens, linhas)
    return alertasTamanho(itens, ligacoes, linhas)
  } catch (e) {
    console.error('[ocr-receipt] alertas tamanho:', e)
    return []
  }
}

/** A última escolha do estafeta (modo tamanho_escolha) para este pedido, se houver. */
async function ultimaEscolhaTamanho(supabase: any, orderId: string): Promise<unknown> {
  try {
    const { data } = await supabase.from('order_lifecycle_errors')
      .select('context, occurred_at').eq('order_id', orderId).eq('component', 'talao_tamanho')
      .order('occurred_at', { ascending: false }).limit(1)
    const c = Array.isArray(data) && data[0]?.context
    return c ? { escolha: c.escolha ?? null, driver_id: c.driver_id ?? null, em: data[0].occurred_at } : null
  } catch (_e) {
    return null
  }
}

/**
 * v15: a loja lida no talão contra a loja do pedido. Nunca lança (um erro aqui não pode
 * estragar a leitura). Favor com compra não tem loja certa no pedido: não se compara.
 */
async function conferirLojaDoPedido(supabase: any, orderId: string, lida: string | null):
  Promise<ConferenciaLoja | null> {
  if (!lida) return null
  try {
    const { data: pedido } = await supabase
      .from('orders').select('vendor_name, service_type').eq('id', orderId).maybeSingle()
    const doPedido = typeof pedido?.vendor_name === 'string' ? pedido.vendor_name.trim() : ''
    if (!doPedido || pedido?.service_type === 'errand') return null
    const { data: lojas } = await supabase.from('restaurants').select('name').limit(500)
    const nomes: string[] = Array.isArray(lojas)
      ? lojas.map((l: any) => String(l?.name ?? '').trim()).filter((n: string) => n.length > 0)
      : []
    return conferirLoja(lida, doPedido, nomes)
  } catch (e) {
    console.error('[ocr-receipt] conferir loja:', e)
    return null
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────────────

type ParsedLine = { name: string; qty: number; unit_price_cents: number }
type ParsedReceipt = {
  store: string | null
  total_cents: number | null
  lines: ParsedLine[]
  datetime: string | null
  buyer_nif: string | null // v12: NIF do adquirente impresso no talao (9 digitos) ou null
  seller_nif?: string | null // v13: NIF/NIPC da loja (cabecalho)
  nifs?: string[] // v13: todos os NIF de 9 digitos impressos no talao
}

function isEmptyParse(p: ParsedReceipt | null): boolean {
  return !p || (p.total_cents == null && (!p.lines || p.lines.length === 0) && !p.store)
}

const MODELO_TALAO_LEVE = 'claude-haiku-5-5'
const MODELO_TALAO_FORTE = 'claude-sonnet-5-5'

/** Uma leitura do talão pelo _shared/ia_visao.ts (Claude primeiro; dados privados). */
async function lerTalao(b64: string, mime: string, modeloClaude: 'claude-haiku-5-5' | 'claude-sonnet-5-5'):
  Promise<{ parsed: ParsedReceipt | null; raw: unknown; erro: string | null; http: number | null; modelo: string }> {
  const sistema =
    'Lê este talão de compra e devolve JSON ESTRITO (sem markdown, sem prosa). ' +
    'Schema: {"store": string|null, "total_cents": integer|null, ' +
    '"lines": [{"name": string, "qty": number, "unit_price_cents": integer}], ' +
    '"datetime": "YYYY-MM-DDTHH:MM" or null, "buyer_nif": string|null, ' +
    '"seller_nif": string|null, "nifs": [string]}. ' +
    'Regras: total_cents é o total final em cêntimos de euro (€12.34 → 1234). ' +
    'lines são TODAS as linhas de artigos pela ordem impressa, uma por linha do talão: qty é a quantidade ' +
    'e unit_price_cents o preço de UMA unidade (se só houver o total da linha, divide pela quantidade). ' +
    'Inclui as linhas a 0,00 (a linha de um menu a 0,00 seguida das sublinhas desse menu), as linhas ' +
    'de depósito de embalagens (DEPOSITO, VALOR DE DEPOSITO, VASILHAME, SDR, VOLTA) e de sacos, cada ' +
    'uma como linha própria; ignora linhas de traços. lines pode ser [] se não conseguires distinguir produtos. ' +
    'Cada linha impressa entra UMA só vez: não repitas a mesma linha, e uma linha que só explica outra ' +
    '(a taxa de um saco que já está contado na linha do saco) não é um artigo. ' +
    'Copia cada preço exatamente como está impresso no talão, mesmo que a soma de qty × unit_price_cents ' +
    'das lines não dê o total_cents: nunca alteres nem inventes um preço para a soma bater. ' +
    'store é o nome da loja/farmácia/supermercado (sem morada), copiado tal como está impresso no ' +
    'cabeçalho do talão; nunca o adivinhes pelos artigos nem por este texto; se não se lê, null. ' +
    'datetime usa hora local do talão se visível. ' +
    'seller_nif é o NIF/NIPC da LOJA (no cabeçalho, junto ao nome/morada, muitas vezes "N. Contrib.", ' +
    '"Contribuinte", "NIPC"). nifs são TODOS os números de 9 dígitos impressos junto a "NIF", "Contrib", ' +
    '"Contribuinte" ou "NIPC", em qualquer parte do talão. ' +
    'buyer_nif é o NIF do CLIENTE/adquirente (linhas como "NIF:", "NIF Cliente", "NIF Adquirente", ' +
    '"Contribuinte:"), só os 9 dígitos; NUNCA o NIF/NIPC da loja. Atenção: há talões com os dados da ' +
    'empresa e "N. Contrib." da loja e, logo a seguir, uma linha "NIF:" com OUTRO número — esse é o do ' +
    'cliente. Se diz "Consumidor final" ou não há NIF do cliente, null. ' +
    'Se não conseguires ler o talão, devolve {"store":null,"total_cents":null,"lines":[],"datetime":null,' +
    '"buyer_nif":null,"seller_nif":null,"nifs":[]}.'
  const r = await pedirIa({
    robo: 'edge-ocr-talao',
    prioridade: 3,
    sistema,
    texto: 'O talão vai em anexo. Responde só com o objeto JSON.',
    anexos: [{ mime, base64: b64 }],
    json: true,
    privado: true,
    maxTokens: 2048,
    modeloClaude,
    timeoutClaudeMs: 45_000,
    prazoMs: 60_000,
  })
  if (!r.ok) {
    return { parsed: null, raw: { erro: r.erro, tentativas: r.tentativas }, erro: r.erro, http: httpDasTentativas(r.tentativas), modelo: modeloClaude }
  }
  let parsed: ParsedReceipt | null = null
  try { parsed = sanitizeParsed(r.json) } catch { parsed = null }
  return {
    parsed,
    raw: { motor: r.motor, modelo: r.modelo, texto: r.texto.slice(0, 8000), tentativas: r.tentativas },
    erro: null,
    http: 200,
    modelo: r.modelo,
  }
}

function sanitizeParsed(raw: any): ParsedReceipt {
  const store = typeof raw?.store === 'string' && raw.store.trim().length
    ? String(raw.store).trim().slice(0, 200) : null
  const total = typeof raw?.total_cents === 'number' && raw.total_cents > 0
    ? Math.round(raw.total_cents) : null
  const datetime = typeof raw?.datetime === 'string' ? raw.datetime.slice(0, 32) : null
  const buyerNif = limparNif(raw?.buyer_nif)
  const sellerNif = limparNif(raw?.seller_nif)
  const nifs: string[] = Array.isArray(raw?.nifs)
    ? [...new Set(raw.nifs.map(limparNif).filter((n: string | null): n is string => !!n))].slice(0, 10) as string[]
    : []
  const lines: ParsedLine[] = Array.isArray(raw?.lines)
    ? raw.lines
        .filter((l: any) => l && typeof l.name === 'string')
        .slice(0, 100) // hard-cap defensivo
        .map((l: any) => ({
          name: String(l.name).slice(0, 200),
          qty: typeof l.qty === 'number' && l.qty > 0 ? l.qty : 1,
          unit_price_cents: typeof l.unit_price_cents === 'number' && l.unit_price_cents >= 0
            ? Math.round(l.unit_price_cents)
            : 0,
        }))
    : []
  return { store, total_cents: total, lines, datetime, buyer_nif: buyerNif, seller_nif: sellerNif, nifs }
}

async function loadSettings(supabase: any): Promise<{ ocrEnabled: boolean; divergenceCents: number }> {
  try {
    const { data } = await supabase
      .from('platform_settings')
      .select('key, value')
      .in('key', ['receipt_ocr_enabled', 'receipt_divergence_alert_cents'])
    let ocrEnabled = true
    let divergenceCents = DEFAULT_DIVERGENCE_CENTS
    for (const row of data ?? []) {
      if (row.key === 'receipt_ocr_enabled') ocrEnabled = parseJsonBool(row.value)
      if (row.key === 'receipt_divergence_alert_cents') {
        const v = parseJsonInt(row.value)
        if (v != null && v > 0) divergenceCents = v
      }
    }
    return { ocrEnabled, divergenceCents }
  } catch {
    return { ocrEnabled: true, divergenceCents: DEFAULT_DIVERGENCE_CENTS }
  }
}

function parseJsonBool(v: any): boolean {
  if (typeof v === 'boolean') return v
  if (typeof v === 'string') return v === 'true' || v === '"true"'
  return Boolean(v)
}

function parseJsonInt(v: any): number | null {
  if (typeof v === 'number') return Math.round(v)
  if (typeof v === 'string') {
    const s = v.replace(/"/g, '')
    const n = Number.parseInt(s, 10)
    return Number.isFinite(n) ? n : null
  }
  return null
}

async function markFailed(supabase: any, receiptId: string, reason: string) {
  try {
    await supabase.from('order_receipts_v2').update({
      ocr_ran_at: new Date().toISOString(),
      ocr_raw_response: { error: reason },
    }).eq('id', receiptId)
  } catch (_e) {}
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })
}

function base64Encode(bytes: Uint8Array): string {
  let s = ''
  for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i])
  return btoa(s)
}
