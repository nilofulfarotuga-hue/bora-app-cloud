// nota-90 B22 (06/12/2026) — "Depois da entrega": a loja agradece ao cliente
// de um pedido entregue e cria cupões pagos por ela para quem já comprou.
// Os dados vêm das funções parceiro_* da PROPOSTA do bloco (nunca de tabelas
// escritas pela app). O cupão é pago pela loja: sai do acerto semanal numa
// linha própria ('cupao_loja').
import '../utils/euros.dart' as euros;

enum TipoCupaoLoja { valor, pct }

TipoCupaoLoja tipoCupaoDeTexto(String? t) =>
    t == 'pct' ? TipoCupaoLoja.pct : TipoCupaoLoja.valor;

int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

DateTime? _data(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// Um cupão da loja, como a loja (ou o admin) o vê: nunca quem o recebeu,
/// só quantos.
class CupaoLoja {
  const CupaoLoja({
    required this.id,
    required this.tipo,
    this.titulo,
    this.valorCents,
    this.pct,
    this.minPedidoCents = 0,
    this.publicoDias = 30,
    this.validoAte,
    this.ativo = true,
    this.enviados = 0,
    this.usados = 0,
    this.descontadoCents = 0,
    this.restaurantId,
    this.loja,
  });

  final String id;
  final TipoCupaoLoja tipo;
  final String? titulo;
  final int? valorCents;
  final int? pct;
  final int minPedidoCents;
  final int publicoDias;
  final DateTime? validoAte;
  final bool ativo;
  final int enviados;
  final int usados;
  final int descontadoCents;
  final String? restaurantId;
  final String? loja;

  factory CupaoLoja.fromMap(Map<String, dynamic> m) => CupaoLoja(
        id: '${m['id'] ?? ''}',
        tipo: tipoCupaoDeTexto(m['tipo']?.toString()),
        titulo: (m['titulo'] as String?)?.trim().isEmpty ?? true
            ? null
            : (m['titulo'] as String).trim(),
        valorCents: _int(m['valor_cents']),
        pct: _int(m['pct']),
        minPedidoCents: _int(m['min_pedido_cents']) ?? 0,
        publicoDias: _int(m['publico_dias']) ?? 30,
        validoAte: _data(m['valido_ate']),
        ativo: m['ativo'] != false,
        enviados: _int(m['enviados']) ?? 0,
        usados: _int(m['usados']) ?? 0,
        descontadoCents: _int(m['descontado_cents']) ?? 0,
        restaurantId: m['restaurant_id']?.toString(),
        loja: m['loja']?.toString(),
      );

  /// "2,50 €" ou "10 %". Valores passam intactos (não se traduzem).
  String get valorTexto => tipo == TipoCupaoLoja.pct
      ? '${pct ?? 0} %'
      : euros.eurCents(valorCents ?? 0);

  /// Ainda vale hoje? (ativo e dentro da validade)
  bool valeAgora([DateTime? agora]) =>
      ativo &&
      (validoAte == null || validoAte!.isAfter(agora ?? DateTime.now()));
}

/// Um pedido entregue que a loja ainda pode agradecer.
class PedidoParaAgradecer {
  const PedidoParaAgradecer({
    required this.orderId,
    this.cliente,
    this.total = 0,
    this.entregueEm,
    this.agradecido = false,
  });

  final String orderId;

  /// Só o primeiro nome (a função da base nunca devolve o nome inteiro).
  final String? cliente;
  final double total;
  final DateTime? entregueEm;
  final bool agradecido;

  factory PedidoParaAgradecer.fromMap(Map<String, dynamic> m) =>
      PedidoParaAgradecer(
        orderId: '${m['order_id'] ?? ''}',
        cliente: (m['cliente'] as String?)?.trim().isEmpty ?? true
            ? null
            : (m['cliente'] as String).trim(),
        total: (m['total'] is num)
            ? (m['total'] as num).toDouble()
            : double.tryParse('${m['total'] ?? ''}') ?? 0,
        entregueEm: _data(m['entregue_em']),
        agradecido: m['agradecido'] == true,
      );
}

/// Limites iguais aos da função parceiro_criar_cupao (o servidor volta a
/// conferir; isto só evita mandar um pedido que vai ser recusado).
const int kCupaoValorMinCents = 50;
const int kCupaoPctMin = 5;
const int kCupaoValidadeMaxDias = 60;

/// Valida o cupão antes de o mandar. Devolve o motivo (mesmos nomes do
/// servidor) ou null se está bom.
String? validarCupaoLoja({
  required TipoCupaoLoja tipo,
  int? valorCents,
  int? pct,
  int minPedidoCents = 0,
  required int validadeDias,
  int maxValorCents = 1000,
  int maxPct = 30,
}) {
  if (tipo == TipoCupaoLoja.valor) {
    if (valorCents == null ||
        valorCents < kCupaoValorMinCents ||
        valorCents > maxValorCents) {
      return 'valor_invalido';
    }
  } else {
    if (pct == null || pct < kCupaoPctMin || pct > maxPct) {
      return 'valor_invalido';
    }
  }
  if (minPedidoCents < 0 || minPedidoCents > 10000) return 'dados_invalidos';
  if (validadeDias < 1 || validadeDias > kCupaoValidadeMaxDias) {
    return 'dados_invalidos';
  }
  return null;
}

/// Texto do agradecimento (até 300 letras, mínimo 2), como o servidor.
bool textoAgradecimentoValido(String t) {
  final s = t.trim();
  return s.length >= 2 && s.length <= 300;
}

/// A frase que aparece já escrita (o parceiro pode mudar).
String agradecimentoSugerido({String? cliente, required String loja}) {
  final nome = (cliente == null || cliente.isEmpty) ? '' : ', $cliente';
  return 'Obrigado pelo seu pedido$nome! Esperamos que tenha gostado. '
      'Até à próxima — equipa $loja';
}

/// Frase PT-PT para cada motivo de recusa (o ecrã passa-a por `.tr`).
String fraseMotivoDepoisEntrega(String? motivo) {
  switch (motivo) {
    case 'desligado':
      return 'Esta função está desligada de momento.';
    case 'sem_permissao':
      return 'Só o dono da loja pode fazer isto.';
    case 'texto_invalido':
      return 'A mensagem tem de ter entre 2 e 300 letras.';
    case 'ja_agradecido':
      return 'Já agradeceste este pedido.';
    case 'fora_de_prazo':
      return 'Este pedido já passou o prazo para agradecer.';
    case 'nao_entregue':
      return 'Só dá para agradecer pedidos entregues.';
    case 'limite_diario':
      return 'Chegaste ao limite de mensagens de hoje.';
    case 'valor_invalido':
      return 'O valor do cupão está fora dos limites.';
    case 'dados_invalidos':
      return 'Confirma o pedido mínimo e a validade.';
    case 'demasiados_ativos':
      return 'Já tens o máximo de cupões ativos. Desliga um primeiro.';
    case 'pagamento_desligado':
      return 'Os cupões abrem quando o desconto no pagamento estiver ligado.';
    case 'sem_clientes':
      return 'Ainda ninguém comprou na loja nesse período.';
    default:
      return 'Não deu para gravar. Tenta outra vez.';
  }
}

String _csv(Object? v) {
  final s = '${v ?? ''}';
  return s.contains(RegExp('[;"\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// Lista de cupões em CSV (planilha) para o painel admin.
String csvCupoesLoja(List<CupaoLoja> cupoes) {
  final linhas = <String>[
    'id;loja;titulo;tipo;valor;pedido_minimo_cents;publico_dias;valido_ate;ativo;enviados;usados;descontado_cents',
    for (final c in cupoes)
      [
        c.id,
        c.loja ?? c.restaurantId ?? '',
        c.titulo ?? '',
        c.tipo.name,
        c.tipo == TipoCupaoLoja.pct ? '${c.pct ?? 0}%' : '${c.valorCents ?? 0}',
        c.minPedidoCents,
        c.publicoDias,
        c.validoAte?.toIso8601String() ?? '',
        c.ativo ? 'sim' : 'não',
        c.enviados,
        c.usados,
        c.descontadoCents,
      ].map(_csv).join(';'),
  ];
  return linhas.join('\n');
}
