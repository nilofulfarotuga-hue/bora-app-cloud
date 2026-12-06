import 'partner_product.dart';

/// Uma secção de uma loja grande aberta "por partes" (03/12/2026, missão
/// app-leve-sem-fechar, Bloco 3).
///
/// Ao abrir o Continente vêm só as secções com os primeiros 12 produtos de
/// cada (RPC `loja_secoes`); cada secção carrega mais ao rolar
/// (`loja_secao_pagina`, por cursor). [chave] é a categoria em minúsculas —
/// a mesma que os ecrãs montavam em memória (category_root, senão category,
/// senão a 1.ª palavra do nome); [nome] põe a 1.ª letra em maiúscula, igual ao
/// `_categoryOf` dos ecrãs, para as categorias não partirem (build 288).
class SecaoLoja {
  SecaoLoja({
    required this.chave,
    required this.total,
    this.foto,
    this.subcategorias = const [],
    required this.porPagina,
  });

  final String chave;

  /// Produtos disponíveis na secção inteira (no servidor).
  final int total;

  /// Foto da secção (1.º popular com foto, senão 1.º com foto).
  final String? foto;

  /// Até 3 sub-categorias, pela ordem da loja.
  final List<String> subcategorias;

  /// Quantos vieram na 1.ª página (para voltar a ela ao sair da loja).
  final int porPagina;

  final List<({PartnerProduct produto, int? sortOrder})> _itens = [];
  final Set<String> _ids = {};

  bool carregando = false;
  bool _semMais = false;

  String get nome => nomeDaChave(chave);

  List<PartnerProduct> get produtos =>
      List.unmodifiable(_itens.map((e) => e.produto));

  int get carregados => _itens.length;

  /// Já não há mais nada para pedir ao servidor.
  bool get esgotada => _semMais || _itens.length >= total;

  /// Última linha recebida, para pedir a página seguinte.
  ({int? sortOrder, String id})? get cursor => _itens.isEmpty
      ? null
      : (sortOrder: _itens.last.sortOrder, id: _itens.last.produto.id);

  /// Junta uma página. Devolve quantos produtos novos entraram.
  int juntar(Iterable<({PartnerProduct produto, int? sortOrder})> pagina,
      {required bool ultimaPagina}) {
    var novos = 0;
    for (final item in pagina) {
      if (!_ids.add(item.produto.id)) continue;
      _itens.add(item);
      novos++;
    }
    if (ultimaPagina || novos == 0) _semMais = true;
    return novos;
  }

  /// Troca um produto já carregado pela versão nova (realtime).
  void substituir(PartnerProduct novo) {
    final i = _itens.indexWhere((e) => e.produto.id == novo.id);
    if (i == -1) return;
    _itens[i] = (produto: novo, sortOrder: _itens[i].sortOrder);
  }

  /// Ao sair da loja: fica só a 1.ª página (o resto sai da memória).
  void voltarAPrimeiraPagina() {
    if (_itens.length <= porPagina) return;
    final cortados = _itens.sublist(porPagina);
    _itens.removeRange(porPagina, _itens.length);
    for (final c in cortados) {
      _ids.remove(c.produto.id);
    }
    _semMais = false;
  }

  /// "talho e peixaria" → "Talho e peixaria" (igual ao `_capitalize` dos ecrãs).
  static String nomeDaChave(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();
}
