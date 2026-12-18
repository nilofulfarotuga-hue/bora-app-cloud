// Regra do Danilo (18/12/2026): a loja só recebe o pedido (ecrã, push, toque, chamada) DEPOIS de a Stripe aprovar o
// pagamento. A dinheiro continua como está. Espelha public._loja_pode_ser_avisada (SQL) e OrderModel.lojaPodeVer (app).
// pending / processing / requires_action / failed / cancelled_* nunca avisam a loja; paid e authorized (cartão
// reservado) sim.

export interface PagamentoDoPedido {
  payment_method?: string | null
  payment_status?: string | null
}

export function lojaPodeSerAvisada(o: PagamentoDoPedido | null | undefined): boolean {
  if (!o) return false
  const metodo = String(o.payment_method ?? 'cash').toLowerCase()
  if (metodo === 'cash' || metodo === 'dinheiro') return true
  const estado = String(o.payment_status ?? '').toLowerCase()
  return estado === 'paid' || estado === 'authorized'
}
