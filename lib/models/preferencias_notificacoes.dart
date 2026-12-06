/// Notificações à escolha (nota-90-2026-12-05 · B12).
///
/// As categorias de aviso que o cliente escolhe em Perfil → Notificações. A
/// chave é a que o servidor usa (`pode_receber_push(user_id, categoria)`).
enum CategoriaNotificacao {
  /// Estado do pedido e avisos da conta. Sempre ligado: não se desliga.
  pedidos('pedidos'),
  promocoes('promocoes'),
  lojasFavoritas('lojas_favoritas'),
  checkin('checkin'),
  restauranteDoDia('restaurante_do_dia');

  const CategoriaNotificacao(this.chave);

  /// Nome da categoria no servidor.
  final String chave;

  /// Os avisos dos pedidos nunca se desligam.
  bool get sempreLigada => this == CategoriaNotificacao.pedidos;

  static CategoriaNotificacao? daChave(String? chave) {
    for (final c in values) {
      if (c.chave == chave) return c;
    }
    return null;
  }
}

/// O que o cliente tem ligado, tal como o servidor respondeu.
class PreferenciasNotificacoes {
  const PreferenciasNotificacoes(this._ligadas);

  final Map<CategoriaNotificacao, bool> _ligadas;

  /// Lê a resposta de `minhas_preferencias_notificacoes` /
  /// `definir_preferencia_notificacao`. Uma categoria de marketing que não
  /// venha na resposta conta como desligada (nunca se assume consentimento).
  factory PreferenciasNotificacoes.doServidor(Map<dynamic, dynamic> json) {
    return PreferenciasNotificacoes({
      for (final c in CategoriaNotificacao.values)
        if (!c.sempreLigada) c: json[c.chave] == true,
    });
  }

  bool ligada(CategoriaNotificacao c) =>
      c.sempreLigada || (_ligadas[c] ?? false);

  PreferenciasNotificacoes com(CategoriaNotificacao c, bool ligado) {
    if (c.sempreLigada) return this;
    return PreferenciasNotificacoes({..._ligadas, c: ligado});
  }
}
