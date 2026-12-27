// Regra do Danilo (18/12/2026): a loja só recebe o pedido DEPOIS de a Stripe aprovar o pagamento. A dinheiro continua como está.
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
