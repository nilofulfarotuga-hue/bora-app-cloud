import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/pedido_grupo.dart';
import '../models/product_option.dart';

/// O que o ecrã do pedido em grupo precisa do servidor. Os testes trocam-no
/// por um servidor a fingir.
abstract class PedidoGrupoApi {
  Future<EspreitaPedidoGrupo> espreitar(String codigo);
  Future<PedidoGrupo> criar({
    required String restaurantId,
    required String nome,
    int? prazoMinutos,
    int? limiteCents,
  });
  Future<PedidoGrupo> entrar(String codigo, String nome);
  Future<PedidoGrupo> ler(String codigo);
  Future<PedidoGrupo> porItem(
    String codigo, {
    required String productId,
    required int quantidade,
    List<SelectedOption> opcoes = const [],
    String? nota,
  });
  Future<PedidoGrupo> tirarItem(String codigo, String itemId);
  Future<void> sair(String codigo);
  Future<FechoPedidoGrupo> fechar(String codigo);
  Future<void> cancelar(String codigo);

  /// Devolve o id do pedido que o grupo gerou, ou lança
  /// [RecusaPedidoGrupo.pedidoNaoEncontrado] se ainda não existe.
  Future<String?> ligarPedido(String codigo);
}

/// Pedido em grupo (nota-90-2026-12-05 · B13): fala com as funções
/// `pedido_grupo_*` do servidor. Toda a chamada tem limite de tempo e toda a
/// recusa chega ao ecrã como [FalhaPedidoGrupo], com a frase certa.
class PedidoGrupoService implements PedidoGrupoApi {
  const PedidoGrupoService();

  static const Duration _limite = Duration(seconds: 12);

  @override
  Future<EspreitaPedidoGrupo> espreitar(String codigo) async =>
      EspreitaPedidoGrupo.doServidor(
          await _chamar('pedido_grupo_espreitar', {'p_codigo': codigo}));

  @override
  Future<PedidoGrupo> criar({
    required String restaurantId,
    required String nome,
    int? prazoMinutos,
    int? limiteCents,
  }) async =>
      PedidoGrupo.doServidor(await _chamar('pedido_grupo_criar', {
        'p_restaurant_id': restaurantId,
        'p_nome': nome,
        'p_prazo_minutos': prazoMinutos,
        'p_limite_cents': limiteCents,
      }));

  @override
  Future<PedidoGrupo> entrar(String codigo, String nome) async =>
      PedidoGrupo.doServidor(await _chamar(
          'pedido_grupo_entrar', {'p_codigo': codigo, 'p_nome': nome}));

  @override
  Future<PedidoGrupo> ler(String codigo) async => PedidoGrupo.doServidor(
      await _chamar('pedido_grupo_ler', {'p_codigo': codigo}));

  @override
  Future<PedidoGrupo> porItem(
    String codigo, {
    required String productId,
    required int quantidade,
    List<SelectedOption> opcoes = const [],
    String? nota,
  }) async =>
      PedidoGrupo.doServidor(await _chamar('pedido_grupo_por_item', {
        'p_codigo': codigo,
        'p_product_id': productId,
        'p_quantidade': quantidade,
        'p_opcoes': opcoes.map((o) => o.toJson()).toList(),
        'p_nota': nota,
      }));

  @override
  Future<PedidoGrupo> tirarItem(String codigo, String itemId) async =>
      PedidoGrupo.doServidor(await _chamar(
          'pedido_grupo_tirar_item', {'p_codigo': codigo, 'p_item_id': itemId}));

  @override
  Future<void> sair(String codigo) async {
    await _chamar('pedido_grupo_sair', {'p_codigo': codigo});
  }

  @override
  Future<FechoPedidoGrupo> fechar(String codigo) async =>
      FechoPedidoGrupo.doServidor(
          await _chamar('pedido_grupo_fechar', {'p_codigo': codigo}));

  @override
  Future<void> cancelar(String codigo) async {
    await _chamar('pedido_grupo_cancelar', {'p_codigo': codigo});
  }

  @override
  Future<String?> ligarPedido(String codigo) async {
    final r = await _chamar('pedido_grupo_ligar_pedido', {'p_codigo': codigo});
    final id = '${r['pedido_id'] ?? ''}'.trim();
    return id.isEmpty ? null : id;
  }

  Future<Map<String, dynamic>> _chamar(
      String funcao, Map<String, dynamic> params) async {
    final Object? res;
    try {
      res = await Supabase.instance.client
          .rpc(funcao, params: params)
          .timeout(_limite);
    } on TimeoutException {
      throw const FalhaPedidoGrupo(RecusaPedidoGrupo.tempoEsgotado);
    } on PostgrestException catch (e) {
      // 42501 = a função está fechada a quem não tem sessão.
      throw FalhaPedidoGrupo(
        e.code == '42501'
            ? RecusaPedidoGrupo.sessaoNecessaria
            : RecusaPedidoGrupo.outra,
        detalhe: '${e.code} ${e.message}',
      );
    } catch (e) {
      throw FalhaPedidoGrupo(RecusaPedidoGrupo.outra, detalhe: '$e');
    }
    return interpretar(res);
  }

  /// Resposta do servidor → mapa, ou [FalhaPedidoGrupo] com a razão. `ok`
  /// diferente de `true` é sempre uma recusa: nunca se mostra um estado que
  /// o servidor não confirmou.
  static Map<String, dynamic> interpretar(Object? res) {
    if (res is! Map) {
      throw const FalhaPedidoGrupo(RecusaPedidoGrupo.outra,
          detalhe: 'resposta_inesperada');
    }
    final m = Map<String, dynamic>.from(res);
    if (m['ok'] != true) {
      throw FalhaPedidoGrupo(RecusaPedidoGrupo.daChave(m['reason']),
          dados: m, detalhe: '${m['reason']}');
    }
    return m;
  }
}

/// Grupo do anfitrião que o servidor dá como "expirado": ele pode ter pago
/// dentro da janela de 2 horas e a ligação ao pedido ter ficado por fazer (app
/// fechada ou sem rede logo a seguir ao checkout). Antes de o esquecer, pede
/// UMA vez ao servidor para o ligar ao pedido; se ligou, devolve o grupo
/// relido ("pago"). Se o servidor diz que não há pedido, devolve [g] como
/// estava. Sem rede (ou sem resposta), lança a falha: quem chama não esquece.
/// Com [tambemFechado], faz o mesmo a um grupo "fechado": o servidor dá
/// "fechado" (não "expirado") a um grupo pago na janela e ainda por ligar.
Future<PedidoGrupo> ligarSeExpirouDoAnfitriao(
    PedidoGrupoApi api, PedidoGrupo g,
    {bool tambemFechado = false}) async {
  final porLigar = g.estado == EstadoPedidoGrupo.expirado ||
      (tambemFechado && g.estado == EstadoPedidoGrupo.fechado);
  if (!porLigar || !g.souAnfitriao) return g;
  try {
    if (await api.ligarPedido(g.codigo) != null) return await api.ler(g.codigo);
  } on FalhaPedidoGrupo catch (f) {
    if (f.recusa == RecusaPedidoGrupo.tempoEsgotado ||
        f.recusa == RecusaPedidoGrupo.outra) {
      rethrow;
    }
    debugPrint('[PedidoGrupo] ${g.estado.name} sem pedido para ligar: $f');
  }
  return g;
}

/// O grupo em que esta pessoa está, guardado no telemóvel para o carrinho e a
/// app saberem voltar a ele. Um de cada vez.
class PedidoGrupoAtivo {
  PedidoGrupoAtivo._();
  static final PedidoGrupoAtivo instance = PedidoGrupoAtivo._();

  static const String _chave = 'bora_app.pedido_grupo_ativo';

  /// O código do grupo ativo (ou `null`). Os ecrãs ouvem-no.
  final ValueNotifier<String?> codigo = ValueNotifier<String?>(null);
  bool _lido = false;

  Future<String?> ler() async {
    if (_lido) return codigo.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      codigo.value = PedidoGrupoLink.codigoDe(prefs.getString(_chave));
    } catch (e) {
      debugPrint('[PedidoGrupoAtivo] ler falhou: $e');
    }
    _lido = true;
    return codigo.value;
  }

  Future<void> guardar(String novo) async {
    _lido = true;
    codigo.value = novo;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_chave, novo);
    } catch (e) {
      debugPrint('[PedidoGrupoAtivo] guardar falhou: $e');
    }
  }

  /// Pergunta ao servidor se o grupo guardado ainda está a decorrer. Se acabou
  /// (pago, cancelado, expirado) ou esta pessoa já não está nele, esquece-o,
  /// para o carrinho não mostrar para sempre "Tens um pedido em grupo a
  /// decorrer". Sem rede, fica como está. Ao anfitrião, um grupo "expirado"
  /// ainda tenta ligar-se ao pedido antes de ser esquecido, e um "fechado"
  /// também (pode já estar pago e por ligar: assim a faixa não fica a dizer
  /// "a decorrer") ([ligarSeExpirouDoAnfitriao]).
  Future<void> conferir(PedidoGrupoApi api) async {
    final c = await ler();
    if (c == null) return;
    try {
      final g = await ligarSeExpirouDoAnfitriao(api, await api.ler(c),
          tambemFechado: true);
      if (g.estado.acabou) await limpar(so: c);
    } on FalhaPedidoGrupo catch (f) {
      if (f.recusa.grupoAcabou) await limpar(so: c);
    }
  }

  /// Esquece o grupo [so] (ou qualquer um, sem argumento).
  Future<void> limpar({String? so}) async {
    if (so != null && codigo.value != so) return;
    _lido = true;
    codigo.value = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_chave);
    } catch (e) {
      debugPrint('[PedidoGrupoAtivo] limpar falhou: $e');
    }
  }

  @visibleForTesting
  void esquecerParaTeste() {
    _lido = false;
    codigo.value = null;
  }
}
