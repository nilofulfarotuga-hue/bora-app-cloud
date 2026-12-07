/// [servidor-leve · 07/12/2026] A app não pede a mesma definição várias vezes.
///
/// **A cicatriz:** `get_setting` era chamada ~1400 vezes em 3 h no servidor
/// Micro (60 ligações). Cada ecrã lia a mesma chave de cada vez que abria —
/// "não há cache central no app" (comentário antigo do TvdeStore).
///
/// Regra:
///  - cada chave de `get_setting` fica em memória [validade] (5 min);
///  - dois ecrãs a pedir a mesma chave ao mesmo tempo partilham UM pedido;
///  - um erro NÃO fica guardado (a próxima leitura tenta de novo);
///  - quando a app volta ao primeiro plano esquece tudo e relê
///    ([instalarRelerAoVoltar]) — o admin muda uma chave e a app vê-a logo
///    que o estafeta/cliente volta à app;
///  - chaves de DINHEIRO (preços, taxas, comissões, tokens, Stripe, cartão,
///    pagamentos, gorjetas, carteira) passam SEMPRE ao servidor: esta missão
///    não toca em preços ([chaveDeDinheiro]).
library;

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DefinicoesCache {
  DefinicoesCache._();

  static const Duration validade = Duration(minutes: 5);

  static final Map<String, _Entrada> _valores = {};
  static final Map<String, Future<dynamic>> _emVoo = {};

  /// Relógio injetável para os testes.
  static DateTime Function() relogio = DateTime.now;

  /// Quantos pedidos foram mesmo ao servidor (para testes e diagnóstico).
  static int pedidosAoServidor = 0;

  static final RegExp _dinheiro = RegExp(
    r'(cents|fee|price|preco|preço|commission|comissao|comissão|markup|'
    r'stripe|token|card|cartao|cartão|payment|pagamento|tip|gorjeta|wallet|'
    r'carteira|refund|reembolso|earning|ganho|payout|mbway|cash|dinheiro|'
    r'taxa|tarifa|desconto|discount|promo|charge|cobranca|cobrança)',
    caseSensitive: false,
  );

  /// `true` quando a chave mexe com dinheiro — nunca vem da memória.
  static bool chaveDeDinheiro(String chave) => _dinheiro.hasMatch(chave);

  /// Lê [chave] com [carregar] (o pedido real), guardando 5 min. Pura o
  /// suficiente para testar sem Supabase.
  static Future<dynamic> ler(String chave, Future<dynamic> Function() carregar) {
    if (chaveDeDinheiro(chave)) {
      pedidosAoServidor++;
      return carregar();
    }
    final agora = relogio();
    final e = _valores[chave];
    if (e != null && agora.difference(e.em) < validade) {
      return Future<dynamic>.value(e.valor);
    }
    final emVoo = _emVoo[chave];
    if (emVoo != null) return emVoo;
    pedidosAoServidor++;
    final f = Future<dynamic>.sync(carregar).then((v) {
      _valores[chave] = _Entrada(v, relogio());
      return v;
    }).whenComplete(() {
      // Bloco, não seta: `remove` devolve o próprio `f`, e um Future devolvido
      // aqui faz o whenComplete esperar por si mesmo (ficava pendurado).
      _emVoo.remove(chave);
    });
    _emVoo[chave] = f;
    return f;
  }

  /// Esquece tudo: a próxima leitura de cada chave vai ao servidor.
  static void esquecerTudo() => _valores.clear();

  /// Esquece uma chave (ex.: depois de o próprio utilizador a alterar).
  static void esquecer(String chave) => _valores.remove(chave);

  static _ObservadorPrimeiroPlano? _observador;

  /// Liga o "reler quando a app volta ao primeiro plano". Idempotente.
  static void instalarRelerAoVoltar() {
    if (_observador != null) return;
    try {
      final o = _ObservadorPrimeiroPlano();
      WidgetsBinding.instance.addObserver(o);
      _observador = o;
    } catch (_) {/* sem binding (testes puros): fica só a validade */}
  }
}

class _Entrada {
  _Entrada(this.valor, this.em);
  final dynamic valor;
  final DateTime em;
}

class _ObservadorPrimeiroPlano with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) DefinicoesCache.esquecerTudo();
  }
}

/// `get_setting` com memória de 5 min. Troca direta de
/// `sb.rpc('get_setting', params: {'p_key': chave})`.
Future<dynamic> lerDefinicao(SupabaseClient sb, String chave) {
  DefinicoesCache.instalarRelerAoVoltar();
  return DefinicoesCache.ler(
    chave,
    () => sb.rpc('get_setting', params: {'p_key': chave}),
  );
}
