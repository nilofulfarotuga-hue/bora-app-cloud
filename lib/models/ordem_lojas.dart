/// As ordens que o cliente pode dar às listas de lojas (restaurantes, mercados,
/// lojas e farmácias). nota-90-2026-12-05, bloco B7.
///
/// A [chave] é o texto fixo que se guarda no aparelho e que o painel admin
/// grava em `platform_settings.discovery_filters.default_sort`. Nunca se
/// compara pelo nome do enum nem por texto solto.
enum OrdemLojas {
  maisPerto('mais_perto'),
  maisRapido('mais_rapido'),
  maisBarato('mais_barato'),
  melhorNota('melhor_nota'),
  maisPedidos('mais_pedidos');

  const OrdemLojas(this.chave);

  final String chave;

  /// A ordem de uma chave guardada; null se não for nenhuma das cinco.
  static OrdemLojas? daChave(Object? bruto) {
    if (bruto is! String) return null;
    for (final o in OrdemLojas.values) {
      if (o.chave == bruto) return o;
    }
    return null;
  }
}
