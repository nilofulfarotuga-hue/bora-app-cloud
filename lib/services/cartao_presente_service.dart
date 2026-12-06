import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../models/cartao_presente.dart';
import '../utils/euros.dart';
import 'definicoes_publicas.dart';
import 'fatura_nif_service.dart' show ChamadaRpc;
import 'interruptores_app.dart';
import 'payment_service.dart';
import 'stripe_contas.dart';

/// Chama uma Edge Function e devolve o corpo da resposta. Em recusa (4xx/5xx)
/// lança [CartaoPresenteErro] com o motivo que o servidor deu.
typedef InvocarEdge = Future<Map<String, dynamic>> Function(
    String funcao, Map<String, dynamic> corpo);

/// O servidor (ou a rede) disse "não". [codigo] é o motivo do servidor
/// (`valor_invalido`, `limite_diario`, `ja_resgatado`…) ou `rede`.
class CartaoPresenteErro implements Exception {
  const CartaoPresenteErro(this.codigo,
      [this.dados = const <String, dynamic>{}]);

  final String codigo;
  final Map<String, dynamic> dados;

  /// A frase para o cliente (PT-PT).
  String get mensagem => CartaoPresenteService.mensagemDeErro(codigo, dados);

  @override
  String toString() => 'CartaoPresenteErro($codigo)';
}

Future<dynamic> _rpcSupabase(String funcao, Map<String, dynamic> parametros) =>
    Supabase.instance.client.rpc(funcao, params: parametros);

Future<Map<String, dynamic>> _edgeSupabase(
    String funcao, Map<String, dynamic> corpo) async {
  try {
    final r =
        await Supabase.instance.client.functions.invoke(funcao, body: corpo);
    final d = r.data;
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  } on FunctionException catch (e) {
    final d = e.details;
    if (d is Map && d['error'] != null) {
      throw CartaoPresenteErro(
          d['error'].toString(), Map<String, dynamic>.from(d));
    }
    throw const CartaoPresenteErro('rede');
  }
}

Future<void> _pagarComFolha(CartaoPresenteCompra c) =>
    PaymentService().processPayment(
      c.clientSecret ?? '',
      vertical: 'cartao_presente',
      referenciaId: c.cartaoId,
      paymentIntentId: c.paymentIntentId,
      publishableKey: c.publishableKey,
    );

/// CARTÃO-PRESENTE BORA (nota-90 · B14, 05/12/2026) — o lado da app.
///
/// ⚠️ Mexe em dinheiro, mas a app NÃO decide nada: os limites, o valor, o
/// "pago" e o crédito na Carteira são todos do servidor.
/// * comprar  → Edge `cartao-presente-pagamento` (cria o pagamento);
/// * confirmar → Edge `cartao-presente-confirmar` (lê o estado na Stripe);
/// * resgatar → função `cartao_presente_resgatar` (credita UMA vez).
/// O interruptor `feature_cartao_presente` nasce DESLIGADO.
class CartaoPresenteService {
  CartaoPresenteService({
    ChamadaRpc? rpc,
    InvocarEdge? edge,
    Future<void> Function(CartaoPresenteCompra compra)? pagar,
    Future<bool> Function()? lerInterruptor,
    Future<Map<String, dynamic>> Function(List<String> chaves)? lerDefinicoes,
    this.limite = const Duration(seconds: 20),
  })  : _rpc = rpc ?? _rpcSupabase,
        _edge = edge ?? _edgeSupabase,
        _pagar = pagar ?? _pagarComFolha,
        _lerInterruptor = lerInterruptor ??
            (() => InterruptoresApp.instance
                .ligado(InterruptoresApp.cartaoPresente)),
        _lerDefinicoes = lerDefinicoes ?? lerDefinicoesPublicas;

  /// A instância da app.
  static final CartaoPresenteService instance = CartaoPresenteService();

  final ChamadaRpc _rpc;
  final InvocarEdge _edge;
  final Future<void> Function(CartaoPresenteCompra compra) _pagar;
  final Future<bool> Function() _lerInterruptor;
  final Future<Map<String, dynamic>> Function(List<String> chaves)
      _lerDefinicoes;

  /// Quanto se espera por cada resposta do servidor.
  final Duration limite;

  /// O interruptor está ligado? Nunca lança; sem resposta vale desligado.
  Future<bool> ligado() async {
    try {
      return await _lerInterruptor();
    } catch (e) {
      debugPrint('[CartaoPresente] interruptor não lido: $e');
      return false;
    }
  }

  /// Valores, mínimo, máximo e validade. Nunca lança (cai nos de recurso; o
  /// servidor valida sempre o valor antes de cobrar).
  Future<CartaoPresenteConfig> config() async {
    try {
      return CartaoPresenteConfig.deDefinicoes(
          await _lerDefinicoes(CartaoPresenteConfig.chaves).timeout(limite));
    } catch (e) {
      debugPrint('[CartaoPresente] definições não lidas: $e');
      return const CartaoPresenteConfig();
    }
  }

  Future<Map<String, dynamic>> _chamarEdge(
      String funcao, Map<String, dynamic> corpo) async {
    try {
      return await _edge(funcao, corpo).timeout(limite);
    } on CartaoPresenteErro {
      rethrow;
    } catch (e) {
      debugPrint('[CartaoPresente] $funcao falhou: $e');
      throw const CartaoPresenteErro('rede');
    }
  }

  Future<Map<String, dynamic>> _chamarRpc(
      String funcao, Map<String, dynamic> parametros) async {
    final Object? r;
    try {
      r = await _rpc(funcao, parametros).timeout(limite);
    } catch (e) {
      debugPrint('[CartaoPresente] $funcao falhou: $e');
      throw const CartaoPresenteErro('rede');
    }
    if (r is! Map) throw const CartaoPresenteErro('rede');
    final m = Map<String, dynamic>.from(r);
    if (m['ok'] != true) {
      throw CartaoPresenteErro((m['erro'] ?? 'recusado').toString(), m);
    }
    return m;
  }

  /// Cria o cartão por pagar e o pagamento. Lança [CartaoPresenteErro].
  /// [metodo] = `card` ou `mbway` ([telefoneMbway] com 9 dígitos).
  Future<CartaoPresenteCompra> iniciarCompra({
    required int valorCents,
    required String metodo,
    String? telefoneMbway,
    String? paraNome,
    String? mensagem,
  }) async {
    final corpo = <String, dynamic>{
      'valor_cents': valorCents,
      'payment_method': metodo,
      StripeContas.campoBandeira: true,
      if (metodo == 'mbway' && telefoneMbway != null)
        'mbway_phone': '+351${telefoneMbway.replaceAll(RegExp(r'\D'), '')}',
      if ((paraNome ?? '').trim().isNotEmpty) 'para_nome': paraNome!.trim(),
      if ((mensagem ?? '').trim().isNotEmpty) 'mensagem': mensagem!.trim(),
    };
    final d = await _chamarEdge('cartao-presente-pagamento', corpo);
    final compra = CartaoPresenteCompra.deMapa(d);
    if (compra.cartaoId.isEmpty || compra.codigo.isEmpty) {
      throw const CartaoPresenteErro('rede');
    }
    return compra;
  }

  /// Abre a folha do cartão bancário. `false` = o cliente fechou ou o banco
  /// recusou (o cartão-presente continua por pagar). Nunca lança.
  Future<bool> pagarComCartao(CartaoPresenteCompra compra) async {
    try {
      await _pagar(compra);
      return true;
    } catch (e) {
      debugPrint('[CartaoPresente] pagamento não concluído: $e');
      return false;
    }
  }

  /// Pergunta ao servidor (que pergunta à Stripe) em que estado está o cartão:
  /// `pago`, `por_pagar`, `cancelado`, `por_rever`… Com [desistir] pede para
  /// anular um pagamento que ainda não foi feito. Lança [CartaoPresenteErro].
  Future<String> confirmar(String cartaoId, {bool desistir = false}) async {
    final d = await _chamarEdge('cartao-presente-confirmar', <String, dynamic>{
      'cartao_id': cartaoId,
      if (desistir) 'action': 'desistir',
    });
    return (d['status'] ?? 'por_pagar').toString();
  }

  /// Espera pelo pagamento (MB WAY: até o cliente aceitar na app do banco).
  /// Devolve o último estado visto; falhas de rede a meio não interrompem.
  Future<String> esperarPagamento(
    String cartaoId, {
    int tentativas = 60,
    Duration intervalo = const Duration(seconds: 4),
    bool Function()? parar,
  }) async {
    var estado = 'por_pagar';
    for (var i = 0; i < tentativas; i++) {
      if (parar?.call() == true) return estado;
      try {
        estado = await confirmar(cartaoId);
      } on CartaoPresenteErro catch (e) {
        debugPrint('[CartaoPresente] confirmar $i: $e');
      }
      if (estado != 'por_pagar') return estado;
      if (i < tentativas - 1) await Future<void>.delayed(intervalo);
    }
    return estado;
  }

  /// Desiste de um cartão por pagar (deixa de contar para o limite do dia).
  /// Devolve o estado final: `cancelado`, ou `pago` se afinal o banco já
  /// tinha cobrado. Nunca lança (sem resposta devolve `por_pagar`).
  Future<String> desistir(String cartaoId) async {
    try {
      return await confirmar(cartaoId, desistir: true);
    } catch (e) {
      debugPrint('[CartaoPresente] desistir falhou: $e');
      return 'por_pagar';
    }
  }

  /// Ver o cartão de um código (precisa de sessão). Lança [CartaoPresenteErro].
  Future<CartaoPresenteVisto> ver(String codigo) async =>
      CartaoPresenteVisto.deMapa(
          await _chamarRpc('cartao_presente_ver', {'p_codigo': codigo}));

  /// Junta o valor à Carteira Bora de quem está com sessão. O servidor só o
  /// faz UMA vez por cartão. Devolve o valor creditado em cêntimos.
  Future<int> resgatar(String codigo) async {
    final m =
        await _chamarRpc('cartao_presente_resgatar', {'p_codigo': codigo});
    final v = m['valor_cents'];
    return v is num ? v.toInt() : 0;
  }

  /// Os cartões que eu comprei. Lança [CartaoPresenteErro] sem rede.
  Future<List<CartaoPresenteMeu>> meus() async {
    final Object? r;
    try {
      r = await _rpc('cartoes_presente_meus', const <String, dynamic>{})
          .timeout(limite);
    } catch (e) {
      debugPrint('[CartaoPresente] meus falhou: $e');
      throw const CartaoPresenteErro('rede');
    }
    if (r is! List) return const <CartaoPresenteMeu>[];
    return r
        .whereType<Map>()
        .map((m) => CartaoPresenteMeu.deMapa(Map<String, dynamic>.from(m)))
        .toList();
  }

  /// Perdi o link: gera um código novo (o antigo deixa de funcionar).
  Future<({String codigo, String url})> novoLink(String cartaoId) async {
    final m =
        await _chamarRpc('cartao_presente_regenerar_codigo', {'p_id': cartaoId});
    return (
      codigo: (m['codigo'] ?? '').toString(),
      url: (m['url'] ?? '').toString(),
    );
  }

  /// Tira o código de um link colado (`…/#/cartao/ABCD…`) ou devolve o próprio
  /// texto sem espaços nem traços, em maiúsculas.
  static String codigoDe(String texto) {
    var t = texto.trim();
    final i = t.lastIndexOf('/cartao/');
    if (i >= 0) {
      // Num link, o código acaba no primeiro espaço ou separador. Escrito à
      // mão pode vir com espaços no meio ("ABCD EFGH"), por isso só aqui corta.
      t = t.substring(i + '/cartao/'.length).split(RegExp(r'[?#&\s]')).first;
    }
    return t.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
  }

  /// O código em grupos de 4, para se ler bem: `ABCD-EFGH-…`.
  static String codigoLegivel(String codigo) {
    final partes = <String>[];
    for (var i = 0; i < codigo.length; i += 4) {
      partes.add(codigo.substring(i, i + 4 > codigo.length ? codigo.length : i + 4));
    }
    return partes.join('-');
  }

  /// O texto que o comprador envia a quem recebe.
  static String textoDePartilha(
          {required int valorCents, required String url}) =>
      'Tens um cartão-presente Bora de {0}! Abre este link para o juntares à tua Carteira Bora: {1}'
          .trArgs([eurCents(valorCents), url]);

  /// A frase para o cliente (PT-PT) de cada recusa do servidor.
  static String mensagemDeErro(String codigo,
      [Map<String, dynamic> dados = const <String, dynamic>{}]) {
    int n(String chave) {
      final v = dados[chave];
      return v is num ? v.toInt() : 0;
    }

    switch (codigo) {
      case 'rede':
        return 'Não conseguimos falar com o servidor. Verifica a ligação e tenta outra vez.'
            .tr;
      case 'desligado':
        return 'Os cartões-presente não estão disponíveis neste momento.'.tr;
      case 'sem_sessao':
      case 'unauthorized':
      case 'missing_token':
        return 'Entra na tua conta para usares os cartões-presente.'.tr;
      case 'conta_convidado':
      case 'conta_demonstracao':
        return 'Cria a tua conta Bora para usares os cartões-presente.'.tr;
      case 'valor_invalido':
        final min = n('min_cents');
        final max = n('max_cents');
        if (min > 0 && max > 0) {
          return 'Escolhe um valor entre {0} e {1}.'
              .trArgs([eurCents(min), eurCents(max)]);
        }
        return 'Esse valor não é válido para um cartão-presente.'.tr;
      case 'limite_diario':
        return 'Já compraste o número máximo de cartões-presente por hoje. Tenta amanhã.'
            .tr;
      case 'limite_global':
        return 'Por hoje já não é possível vender mais cartões-presente. Tenta amanhã.'
            .tr;
      case 'nome_invalido':
        return 'O nome de quem recebe é demasiado comprido.'.tr;
      case 'mensagem_longa':
        return 'A mensagem tem de ter no máximo 200 letras.'.tr;
      case 'mbway_phone_required_e164_pt':
        return 'Escreve o teu número MB WAY com 9 dígitos.'.tr;
      case 'mbway_confirm_failed':
        return 'O MB WAY não aceitou o pedido para este número. Confere o número e tenta outra vez.'
            .tr;
      case 'codigo_invalido':
        final resto = n('tentativas_restantes');
        if (dados.containsKey('tentativas_restantes')) {
          return 'Esse código não existe. Confere-o com quem to enviou. Tentativas que te restam: {0}.'
              .trArgs(['$resto']);
        }
        return 'Esse código não existe. Confere-o com quem to enviou.'.tr;
      case 'bloqueado':
        return 'Demasiadas tentativas com códigos errados. Tenta de novo daqui a uma hora.'
            .tr;
      case 'ja_resgatado':
        return dados['resgatado_por_mim'] == true
            ? 'Já juntaste este cartão à tua Carteira.'.tr
            : 'Este cartão-presente já foi usado.'.tr;
      case 'expirado':
        return 'Este cartão-presente já passou do prazo de validade.'.tr;
      case 'nao_pago':
        return 'Este cartão-presente ainda não foi pago por quem o comprou.'.tr;
      case 'reembolsado':
        return 'Este cartão-presente foi devolvido a quem o comprou e já não pode ser usado.'
            .tr;
      case 'em_revisao':
        return 'Este cartão-presente está a ser analisado pela nossa equipa. Fala com o Suporte.'
            .tr;
      case 'proprio_nao_permitido':
        return 'Não podes usar um cartão-presente que tu próprio compraste. Envia o link a outra pessoa.'
            .tr;
      case 'por_rever':
        return 'Houve um problema com este pagamento e a nossa equipa já foi avisada. Fala com o Suporte.'
            .tr;
      default:
        return 'Não foi possível concluir. Tenta outra vez daqui a pouco.'.tr;
    }
  }
}
