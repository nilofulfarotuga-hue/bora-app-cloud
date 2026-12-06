import 'etiquetas_dieta.dart';

/// nota-90 B17 (06/12/2026) — IA de menu. Estado de uma sugestão da IA para um
/// prato (descrição + etiquetas). Vive em `menu_ia_sugestoes`.
enum EstadoSugestaoMenuIa {
  /// A IA sugeriu; só o parceiro (e o admin) veem. O cliente NUNCA.
  sugerido,

  /// O parceiro aprovou (com ou sem correções): já está no prato.
  aprovado,

  /// O parceiro deitou fora: o prato ficou como estava.
  rejeitado,

  /// Pediu-se outra sugestão para o mesmo prato.
  substituido;

  static EstadoSugestaoMenuIa daChave(Object? v) {
    final s = v?.toString();
    for (final e in values) {
      if (e.name == s) return e;
    }
    return sugerido;
  }
}

/// Uma sugestão da IA para um prato.
class SugestaoMenuIa {
  const SugestaoMenuIa({
    required this.id,
    required this.productId,
    required this.restaurantId,
    required this.descricaoSugerida,
    required this.etiquetasSugeridas,
    required this.estado,
    this.descricaoFinal,
    this.etiquetasFinais,
    this.motor,
    this.criadoEm,
    this.decididoEm,
    this.nomeProduto,
  });

  final String id;
  final String productId;
  final String restaurantId;
  final String descricaoSugerida;
  final List<String> etiquetasSugeridas;
  final EstadoSugestaoMenuIa estado;
  final String? descricaoFinal;
  final List<String>? etiquetasFinais;
  final String? motor;
  final DateTime? criadoEm;
  final DateTime? decididoEm;

  /// Só no painel admin (vem de `products(name)`).
  final String? nomeProduto;

  bool get pendente => estado == EstadoSugestaoMenuIa.sugerido;

  /// O cliente só vê o texto de uma sugestão APROVADA (e vê-o porque passou
  /// para `products.description`). A sugerida nunca sai do painel do parceiro.
  bool get visivelAoCliente => estado == EstadoSugestaoMenuIa.aprovado;

  factory SugestaoMenuIa.fromMap(Map<String, dynamic> m) {
    final produto = m['products'];
    return SugestaoMenuIa(
      id: m['id'].toString(),
      productId: (m['product_id'] ?? '').toString(),
      restaurantId: (m['restaurant_id'] ?? '').toString(),
      descricaoSugerida: (m['descricao_sugerida'] ?? '').toString(),
      etiquetasSugeridas: etiquetasDeLinha(m['etiquetas_sugeridas']),
      estado: EstadoSugestaoMenuIa.daChave(m['estado']),
      descricaoFinal: m['descricao_final']?.toString(),
      etiquetasFinais: m['etiquetas_finais'] == null
          ? null
          : etiquetasDeLinha(m['etiquetas_finais']),
      motor: m['motor']?.toString(),
      criadoEm: DateTime.tryParse((m['criado_em'] ?? '').toString()),
      decididoEm: DateTime.tryParse((m['decidido_em'] ?? '').toString()),
      nomeProduto: produto is Map ? produto['name']?.toString() : null,
    );
  }
}

/// A descrição que o CLIENTE vê de um prato: a que está gravada no produto.
/// Uma sugestão pendente nunca entra aqui — só uma aprovada, que já foi
/// copiada para o produto pelo servidor (`menu_ia_aprovar`).
String? descricaoParaCliente(String? descricaoDoProduto, SugestaoMenuIa? sugestao) {
  if (sugestao != null && sugestao.visivelAoCliente) {
    return sugestao.descricaoFinal ?? descricaoDoProduto;
  }
  return descricaoDoProduto;
}
