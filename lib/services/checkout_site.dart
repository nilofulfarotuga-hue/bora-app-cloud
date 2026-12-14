// Checkout vindo do site (14/12/2026, Danilo: "o cliente preenche TUDO no site
// do clube e o botão amarelo leva direto ao pagamento da Bora").
//
// O site chama `site_checkout_criar` (servidor valida produtos e opções e
// guarda o contacto) e manda a pessoa para
//   https://app.boraguarda.com/l/loja/<loja>?checkout=<código>
// O código é de uso único e expira em 30 min; os dados pessoais nunca vão no
// link. A app troca-o aqui pelas linhas do carrinho (o mesmo formato do link
// que enche o carrinho, services/link_carrinho.dart), o contacto e a entrega.
// O contacto fica só em memória: pré-preenche o login, o registo e o "Falta
// só isto" — a pessoa só confirma.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'entrega_semanal.dart';
import 'link_carrinho.dart';

class ContactoDoSite {
  const ContactoDoSite({
    required this.nome,
    required this.email,
    required this.telefone,
    required this.morada,
    required this.codigoPostal,
  });

  final String nome;
  final String email;
  final String telefone;
  final String morada;
  final String codigoPostal;

  static ContactoDoSite? fromJson(Object? j) {
    if (j is! Map) return null;
    String t(String k) => (j[k] ?? '').toString().trim();
    final c = ContactoDoSite(
      nome: t('nome'),
      email: t('email'),
      telefone: t('telefone'),
      morada: t('morada'),
      codigoPostal: t('codigo_postal'),
    );
    return c.nome.isEmpty && c.email.isEmpty && c.telefone.isEmpty && c.morada.isEmpty ? null : c;
  }
}

/// O que o código do site devolveu.
class PedidoDoSite {
  const PedidoDoSite({required this.lojaId, required this.link, this.contacto, this.entrega});

  final String lojaId;
  final LinkCarrinho link;
  final ContactoDoSite? contacto;
  final EscolhaSemanal? entrega;
}

typedef ChamarRpcSite = Future<Object?> Function(String fn, Map<String, dynamic> params);

class CheckoutSite {
  CheckoutSite._();
  static final CheckoutSite instance = CheckoutSite._();

  /// Só para testes: faz de servidor.
  @visibleForTesting
  ChamarRpcSite? chamarParaTeste;

  ContactoDoSite? _contacto;
  String? _lojaId;

  /// O contacto que veio do site (para pré-preencher), ou `null`.
  ContactoDoSite? get contacto => _contacto;

  /// O carrinho desta loja veio do site.
  bool veioDoSite(String? lojaId) => _contacto != null && lojaId != null && lojaId == _lojaId;

  void guardar(String lojaId, ContactoDoSite? contacto) {
    _lojaId = lojaId;
    _contacto = contacto;
  }

  /// Depois do pedido criado (ou noutra loja): esquece o contacto.
  void limpar() {
    _lojaId = null;
    _contacto = null;
  }

  static final RegExp _formato = RegExp(r'^[0-9a-f]{32}$');

  static bool codigoValido(String? c) => c != null && _formato.hasMatch(c);

  /// Troca o código pelo pedido do site. Lança [ErroCheckoutSite] com o código
  /// do erro (`codigo_expirado`, `codigo_invalido`, `demasiados_pedidos`, `rede`).
  Future<PedidoDoSite> ler(String codigo) async {
    if (!codigoValido(codigo)) throw const ErroCheckoutSite('codigo_invalido');
    Object? r;
    try {
      final t = chamarParaTeste;
      r = t != null
          ? await t('site_checkout_ler', {'p_codigo': codigo})
          : await Supabase.instance.client.rpc('site_checkout_ler', params: {'p_codigo': codigo});
    } catch (e) {
      debugPrint('[CheckoutSite] ler falhou: $e');
      throw const ErroCheckoutSite('rede');
    }
    if (r is! Map || r['ok'] != true) {
      throw ErroCheckoutSite(r is Map ? (r['error']?.toString() ?? 'erro') : 'erro');
    }
    return PedidoDoSite(
      lojaId: (r['restaurant_id'] ?? '').toString(),
      link: LinkCarrinho.deItens(r['itens']),
      contacto: ContactoDoSite.fromJson(r['contacto']),
      entrega: _entrega(r['entrega']),
    );
  }

  static EscolhaSemanal? _entrega(Object? e) {
    if (e is! Map) return null;
    switch (e['modo']) {
      case 'rapida':
        return const EscolhaSemanal.rapida();
      case 'levantar':
        return const EscolhaSemanal.levantar();
      case 'terca':
        final d = e['data']?.toString();
        final j = e['janela']?.toString();
        if (d == null || j == null || d.isEmpty || j.isEmpty) return null;
        return EscolhaSemanal.terca(data: d, janelaId: j);
    }
    return null;
  }

  /// Frase para o cliente.
  static String mensagem(String erro) {
    switch (erro) {
      case 'codigo_expirado':
        return 'Este link do site já foi usado ou expirou. Volta ao site e carrega outra vez em "Pagar na Bora".';
      case 'demasiados_pedidos':
        return 'Muitas tentativas seguidas. Espera um minuto e tenta outra vez.';
      case 'rede':
        return 'Sem ligação. Verifica a internet e abre o link outra vez.';
      default:
        return 'Não foi possível abrir o pedido do site.';
    }
  }

  @visibleForTesting
  void repor() {
    limpar();
    chamarParaTeste = null;
  }
}

class ErroCheckoutSite implements Exception {
  const ErroCheckoutSite(this.codigo);
  final String codigo;
  @override
  String toString() => 'ErroCheckoutSite($codigo)';
}
