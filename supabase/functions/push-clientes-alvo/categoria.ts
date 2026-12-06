// Notificações à escolha (nota-90-2026-12-05 · B12).
// Decide, sem tocar na rede, se um push é de marketing (e de que categoria) e quem o
// pode receber depois de a base responder. A pergunta "esta pessoa quer?" é feita no
// servidor por public.pode_receber_push (uma só função para a Edge e para os robôs).
//
// Pedidos e avisos operacionais NUNCA passam pelo filtro: categoria null = enviar a todos.

export type CategoriaPush = 'promocoes' | 'lojas_favoritas' | 'checkin' | 'restaurante_do_dia'

export const CATEGORIAS_MARKETING: readonly CategoriaPush[] = [
  'promocoes', 'lojas_favoritas', 'checkin', 'restaurante_do_dia',
]

// Tipos que os robôs já mandam hoje. Só entram aqui os que seguem a regra de
// pode_receber_push tal e qual:
//   restaurante_do_dia  restaurante do dia (17:30) e loja da manhã (10:00)
//   checkin_diario      lembrete diário do check-in
// Ficam de fora, de propósito:
//   checkin_premio      prémio que a pessoa ganhou (operacional)
//   receita_do_dia      tem escolha própria no ecrã da receita (tabela receita_avisos)
//   reativacao          a regra vive no SQL (_reativacao_candidatos), com a chave
//                       reativacao_so_opt_in do painel; filtrar aqui outra vez anulava essa chave
const POR_TIPO: Record<string, CategoriaPush> = {
  restaurante_do_dia: 'restaurante_do_dia',
  checkin_diario: 'checkin',
}

function limpo(v: unknown): string {
  return typeof v === 'string' ? v.trim().toLowerCase() : ''
}

/**
 * Categoria de marketing de um push, ou null quando é operacional.
 * Quem chama pode dizer a categoria no corpo (`categoria`); se não disser, vale o `type`.
 * Dizer uma categoria que não é de marketing NÃO tira o filtro a um tipo que o tem.
 */
export function categoriaDoPush(tipo: unknown, categoriaPedida?: unknown): CategoriaPush | null {
  const pedida = limpo(categoriaPedida)
  if ((CATEGORIAS_MARKETING as readonly string[]).includes(pedida)) return pedida as CategoriaPush
  return POR_TIPO[limpo(tipo)] ?? null
}

export type DecisaoEnvio =
  | { enviar: true; userIds: string[]; filtrados: number; motivo: 'operacional' | 'preferencias' | 'preferencias_por_aplicar' }
  | { enviar: false; erro: string }

/**
 * O que fazer depois de perguntar à base quem pode receber.
 *  - push operacional: vai a todos os pedidos, sem perguntar.
 *  - a função ainda não existe na base (migração por aplicar): envia como hoje, porque o
 *    robô que chamou já filtrou pelas regras antigas.
 *  - a base falhou por outro motivo: NÃO envia (marketing nunca sai sem confirmar a escolha).
 *  - resposta boa: só quem foi pedido E a base deixou; nunca acrescenta ninguém.
 */
export function decidirEnvio(args: {
  categoria: CategoriaPush | null
  pedidos: string[]
  permitidos?: unknown
  erro?: { code?: string | null; message?: string | null } | null
}): DecisaoEnvio {
  const pedidos = [...new Set(args.pedidos.map(String))]
  if (args.categoria === null) {
    return { enviar: true, userIds: pedidos, filtrados: 0, motivo: 'operacional' }
  }
  if (args.erro) {
    const codigo = String(args.erro.code ?? '')
    if (codigo === 'PGRST202' || codigo === '42883') {
      return { enviar: true, userIds: pedidos, filtrados: 0, motivo: 'preferencias_por_aplicar' }
    }
    return { enviar: false, erro: 'preferencias_indisponiveis' }
  }
  if (!Array.isArray(args.permitidos)) {
    return { enviar: false, erro: 'preferencias_indisponiveis' }
  }
  const deixa = new Set(args.permitidos.map(String))
  const userIds = pedidos.filter((id) => deixa.has(id))
  return { enviar: true, userIds, filtrados: pedidos.length - userIds.length, motivo: 'preferencias' }
}
