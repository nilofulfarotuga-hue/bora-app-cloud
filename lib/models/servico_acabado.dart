/// Um serviço do cliente que já acabou (Lavagem, Limpeza ou Casa), tal como o
/// servidor o conta em `cliente_servicos_acabados` (25/12/2026).
///
/// CATEGORIA NOVA = mais um bloco nessa função SQL e em [ServicoCategoria].
class ServicoAcabado {
  const ServicoAcabado({
    required this.categoria,
    required this.id,
    required this.estado,
    required this.quando,
    this.titulo = '',
    this.profissional = '',
    this.totalCents = 0,
    this.paymentMethod = '',
    this.nota,
    this.comentario = '',
    this.podeAvaliar = false,
    this.gorjetaCents = 0,
  });

  final String categoria;
  final String id;

  /// 'por_confirmar', 'concluido' ou 'cancelado'.
  final String estado;
  final DateTime quando;

  /// Nome do serviço (só a Casa o tem; as outras usam o nome da categoria).
  final String titulo;
  final String profissional;
  final int totalCents;
  final String paymentMethod;
  final int? nota;
  final String comentario;
  final bool podeAvaliar;
  final int gorjetaCents;

  bool get cancelado => estado == 'cancelado';
  bool get porConfirmar => estado == 'por_confirmar';
  String get chave => '$categoria:$id';

  static ServicoAcabado? fromMap(Map<String, dynamic> m) {
    final quando = DateTime.tryParse('${m['quando']}');
    final id = '${m['id'] ?? ''}';
    if (quando == null || id.isEmpty) return null;
    int inteiro(Object? v) => (v as num?)?.toInt() ?? 0;
    return ServicoAcabado(
      categoria: '${m['categoria']}',
      id: id,
      estado: '${m['estado']}',
      quando: quando,
      titulo: (m['titulo'] as String?)?.trim() ?? '',
      profissional: (m['profissional'] as String?)?.trim() ?? '',
      totalCents: inteiro(m['total_cents']),
      paymentMethod: (m['payment_method'] as String?) ?? '',
      nota: (m['nota'] as num?)?.toInt(),
      comentario: (m['comentario'] as String?)?.trim() ?? '',
      podeAvaliar: m['pode_avaliar'] == true,
      gorjetaCents: inteiro(m['gorjeta_cents']),
    );
  }

  ServicoAcabado comNota(int novaNota, String novoComentario) => ServicoAcabado(
        categoria: categoria,
        id: id,
        estado: 'concluido',
        quando: quando,
        titulo: titulo,
        profissional: profissional,
        totalCents: totalCents,
        paymentMethod: paymentMethod,
        nota: novaNota,
        comentario: novoComentario,
        gorjetaCents: gorjetaCents,
      );
}
