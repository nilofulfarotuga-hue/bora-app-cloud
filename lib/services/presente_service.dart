import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../models/order_service_type.dart';
import 'fatura_nif_service.dart' show ChamadaRpc;
import 'interruptores_app.dart';

/// O que o cliente escreve quando marca "É um presente" no checkout.
@immutable
class DadosPresente {
  const DadosPresente({
    required this.nome,
    required this.telefone,
    this.mensagem = '',
  });

  /// Nome de quem recebe.
  final String nome;

  /// Telemóvel de quem recebe (como o cliente o escreveu).
  final String telefone;

  /// Mensagem curta (opcional, até 200 letras).
  final String mensagem;

  static const int mensagemMaxima = 200;

  /// `912 345 678` → `+351912345678`. Número de fora só com `+` e indicativo.
  /// Devolve `null` quando não é um telemóvel que se possa usar.
  static String? telefoneNormalizado(String escrito) {
    final t = escrito.replaceAll(RegExp(r'[\s\-().]'), '');
    final pt = RegExp(r'^(?:\+351|00351|351)?([29]\d{8})$').firstMatch(t);
    if (pt != null) return '+351${pt.group(1)}';
    if (RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(t)) return t;
    return null;
  }

  /// O que falta corrigir, em frase para o cliente; `null` = está tudo bem.
  String? get erro {
    if (nome.trim().length < 2) {
      return 'Escreve o nome de quem vai receber o presente.'.tr;
    }
    if (nome.trim().length > 60) {
      return 'O nome de quem recebe é demasiado comprido.'.tr;
    }
    if (telefoneNormalizado(telefone) == null) {
      return 'Escreve um telemóvel válido de quem vai receber (9 dígitos).'.tr;
    }
    if (mensagem.trim().length > mensagemMaxima) {
      return 'A mensagem do presente tem de ter no máximo 200 letras.'.tr;
    }
    return null;
  }
}

/// O presente de um pedido, como o comprador o vê (`presente_meu`).
@immutable
class PresenteDoPedido {
  const PresenteDoPedido({
    required this.nome,
    required this.telefone,
    required this.mensagem,
    required this.url,
    required this.apagado,
  });

  final String nome;
  final String telefone;
  final String mensagem;

  /// O link público que quem recebe abre sem app nem conta.
  final String url;

  /// Os dados de quem recebeu já foram apagados (dias depois da entrega).
  final bool apagado;

  /// `null` quando o pedido não é um presente.
  static PresenteDoPedido? deMapa(Object? r) {
    if (r is! Map || r['ok'] != true || r['existe'] != true) return null;
    return PresenteDoPedido(
      nome: (r['nome'] ?? '').toString(),
      telefone: (r['telefone'] ?? '').toString(),
      mensagem: (r['mensagem'] ?? '').toString(),
      url: (r['url'] ?? '').toString(),
      apagado: r['apagado'] == true,
    );
  }
}

/// O que o estafeta do pedido vê enquanto a entrega está em curso.
@immutable
class PresenteParaEstafeta {
  const PresenteParaEstafeta({required this.nome, required this.telefone});

  final String nome;
  final String telefone;

  static PresenteParaEstafeta? deMapa(Object? r) {
    if (r is! Map || r['ok'] != true || r['e_presente'] != true) return null;
    final nome = (r['nome'] ?? '').toString().trim();
    if (nome.isEmpty) return null;
    return PresenteParaEstafeta(
        nome: nome, telefone: (r['telefone'] ?? '').toString().trim());
  }
}

/// Um presente que o cliente marcou mas que ainda não ficou guardado no pedido.
@immutable
class PresentePorGravar {
  const PresentePorGravar({required this.dados, required this.erro});

  final DadosPresente dados;

  /// Código do servidor (`desligado`, `pedido_terminado`…) ou `rede`.
  final String erro;

  /// Vale a pena tentar de novo? (falha de rede sim; recusa do servidor não.)
  bool get podeRepetir => erro == 'rede';
}

Future<dynamic> _rpcSupabase(String funcao, Map<String, dynamic> parametros) =>
    Supabase.instance.client.rpc(funcao, params: parametros);

Future<bool> _interruptorDaApp() =>
    InterruptoresApp.instance.ligado(InterruptoresApp.enviarPresente);

/// ENVIAR COMO PRESENTE (nota-90 · B14, 05/12/2026) — o lado da app.
///
/// * O interruptor `feature_enviar_presente` nasce DESLIGADO; sem resposta do
///   servidor vale desligado e nada aparece.
/// * Não mexe no preço nem no pagamento. Os dados do presente só vão para o
///   servidor DEPOIS de o pedido ter id real (`presente_gravar`), em segundo
///   plano e com 3 tentativas. Se falhar, o pedido segue na mesma e o ecrã de
///   seguimento mostra "Tentar de novo": nunca se perde o pedido.
/// * O telemóvel de quem recebe fica numa tabela à parte, que só o comprador,
///   o estafeta desse pedido (enquanto o leva) e o admin conseguem ler.
class PresenteService extends ChangeNotifier {
  PresenteService({
    ChamadaRpc? rpc,
    Future<bool> Function()? lerInterruptor,
    this.espera = const Duration(milliseconds: 700),
    this.tentativas = 3,
    this.limite = const Duration(seconds: 12),
  })  : _rpc = rpc ?? _rpcSupabase,
        _lerInterruptor = lerInterruptor ?? _interruptorDaApp;

  /// A instância da app.
  static final PresenteService instance = PresenteService();

  final ChamadaRpc _rpc;
  final Future<bool> Function() _lerInterruptor;
  final Duration espera;
  final int tentativas;

  /// Quanto se espera por cada resposta do servidor.
  final Duration limite;

  /// O presente só existe em pedidos de restaurantes e lojas (o que tem uma
  /// loja a preparar e um estafeta a entregar a alguém).
  static bool aplica(OrderServiceType tipo) =>
      tipo == OrderServiceType.restaurant ||
      tipo == OrderServiceType.storeShopping;

  /// O interruptor está ligado? Nunca lança; sem resposta vale desligado.
  Future<bool> ligado() async {
    try {
      return await _lerInterruptor();
    } catch (e) {
      debugPrint('[Presente] interruptor não lido: $e');
      return false;
    }
  }

  // ── O que está marcado no ecrã de pagamento ──────────────────────────────

  bool _marcado = false;
  DadosPresente? _pendente;
  Object? _dono;

  /// O cartão [dono] regista o que está no ecrã. [marcado] = o cliente ligou
  /// "É um presente".
  void definirPendente(Object dono,
      {required bool marcado, DadosPresente? dados}) {
    _dono = dono;
    _marcado = marcado;
    _pendente = marcado ? dados : null;
  }

  /// O cartão [dono] saiu do ecrã: só limpa se o que está marcado for dele.
  void largarPendente(Object dono) {
    if (!identical(_dono, dono)) return;
    _dono = null;
    _marcado = false;
    _pendente = null;
  }

  /// "É um presente" está ligado mas falta um dado: a frase a mostrar ANTES
  /// de cobrar. `null` = pode seguir.
  String? get erroPendente {
    if (!_marcado) return null;
    final d = _pendente;
    if (d == null) return 'Escreve o nome de quem vai receber o presente.'.tr;
    return d.erro;
  }

  /// Chamar logo que o pedido tem id real. Leva o presente marcado (uma vez),
  /// não espera e nunca lança. Sem presente marcado não faz nada.
  void gravarPendenteEmSegundoPlano(String? orderId) {
    final dados = _pendente;
    if (orderId == null || !_marcado || dados == null || dados.erro != null) {
      return;
    }
    _marcado = false;
    _pendente = null;
    unawaited(gravar(orderId, dados));
  }

  // ── Guardar no pedido ────────────────────────────────────────────────────

  final Map<String, PresentePorGravar> _porGravar =
      <String, PresentePorGravar>{};

  /// O presente deste pedido que ainda não ficou guardado, ou `null`.
  PresentePorGravar? porGravarDe(String orderId) => _porGravar[orderId];

  /// Guarda o presente no pedido (3 tentativas). Devolve o link público, ou
  /// `null` se não ficou guardado (fica em [porGravarDe]). Nunca lança.
  Future<String?> gravar(String orderId, DadosPresente dados) async {
    var erro = 'rede';
    for (var i = 1; i <= tentativas; i++) {
      try {
        final r = await _rpc('presente_gravar', {
          'p_order_id': orderId,
          'p_nome': dados.nome.trim(),
          'p_telefone': DadosPresente.telefoneNormalizado(dados.telefone) ??
              dados.telefone.trim(),
          'p_mensagem':
              dados.mensagem.trim().isEmpty ? null : dados.mensagem.trim(),
        }).timeout(limite);
        if (r is Map && r['ok'] == true) {
          _porGravar.remove(orderId);
          notifyListeners();
          return (r['url'] ?? '').toString();
        }
        // O servidor respondeu "não": repetir não adianta.
        erro = r is Map ? (r['erro'] ?? 'recusado').toString() : 'recusado';
        break;
      } catch (e) {
        debugPrint('[Presente] tentativa $i/$tentativas falhou: $e');
        if (i < tentativas) await Future<void>.delayed(espera * i);
      }
    }
    _porGravar[orderId] = PresentePorGravar(dados: dados, erro: erro);
    notifyListeners();
    return null;
  }

  /// "Tentar de novo" do ecrã de seguimento. `true` = ficou guardado.
  Future<bool> tentarDeNovo(String orderId) async {
    final p = _porGravar[orderId];
    if (p == null) return true;
    return await gravar(orderId, p.dados) != null;
  }

  /// O presente deste pedido (só o comprador). `null` = não é presente ou não
  /// deu para ler. Nunca lança.
  Future<PresenteDoPedido?> meu(String orderId) async {
    try {
      return PresenteDoPedido.deMapa(
          await _rpc('presente_meu', {'p_order_id': orderId}).timeout(limite));
    } catch (e) {
      debugPrint('[Presente] presente_meu falhou: $e');
      return null;
    }
  }

  /// Nome e telemóvel de quem recebe, para o estafeta DESTE pedido e só
  /// enquanto o leva. `null` = não é presente (ou já não pode ver).
  Future<PresenteParaEstafeta?> paraEstafeta(String orderId) async {
    try {
      return PresenteParaEstafeta.deMapa(
          await _rpc('presente_para_estafeta', {'p_order_id': orderId})
              .timeout(limite));
    } catch (e) {
      debugPrint('[Presente] presente_para_estafeta falhou: $e');
      return null;
    }
  }

  /// A frase para o cliente quando o presente não ficou guardado.
  static String mensagemDeErro(String erro) {
    switch (erro) {
      case 'rede':
        return 'Não conseguimos guardar os dados do presente. O teu pedido segue normalmente.'
            .tr;
      case 'pedido_terminado':
        return 'Este pedido já terminou, por isso já não dá para o marcar como presente.'
            .tr;
      case 'telefone_invalido':
        return 'O telemóvel de quem recebe não é válido, por isso o presente não ficou guardado.'
            .tr;
      default:
        return 'Não foi possível marcar este pedido como presente. O pedido segue normalmente.'
            .tr;
    }
  }

  /// O texto que o comprador envia a quem recebe, com o link.
  static String textoDePartilha(PresenteDoPedido p) =>
      'Tens um presente a caminho! Segue a entrega e vê o código para dares ao estafeta: {0}'
          .trArgs([p.url]);
}
