import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_service_type.dart';
import 'definicoes_publicas.dart';

/// EMBALAGEM DA LOJA (23/11/2026): a chave que esta versão da app manda no
/// `p_input` do `quote_order_pricing` e do `create_order` para o servidor
/// aplicar a embalagem (`app_mostra_embalagem`). Sem ela fica o saco normal.
const String kMostraEmbalagemChave = 'mostra_embalagem';

/// O interruptor ÚNICO da embalagem nesta versão da app.
///
/// Fica `false` enquanto o `create_order` (lib/stores/order_store.dart, zona
/// vermelha — a tranca recusou a edição a 23/11/2026) não mandar a mesma
/// chave. Ligar só na cotação faria o cliente ver "Embalagem 2,00 €" e o
/// pedido ser criado com o saco de 0,30 €: o total mostrado deixava de bater
/// com o cobrado. Com `false`, a cotação não manda a chave e a conta local não
/// troca o saco — tudo igual ao servidor sem a chave (saco normal).
/// Para ligar: acrescentar `kMostraEmbalagemChave: true` ao `rpcInput` do
/// `createOrder` em order_store.dart e pôr isto a `true`.
// 23/11/2026 13:14: ligado (Danilo "pode mexer"); o createOrder em order_store.dart já manda a chave.
const bool kAppMostraEmbalagem = true;

/// TAXA DE PEDIDO PEQUENO (2026-08-27).
///
/// Vale para TODAS as lojas e todas as categorias de ENTREGA: quando o
/// subtotal de produtos fica abaixo do mínimo, o cliente paga uma taxa, em
/// linha própria e visível.
///
/// **Os valores nunca estão no código.** Vêm de `platform_settings`
/// (`min_order_cents`, `small_order_fee_cents`, `small_order_fee_enabled`) e,
/// quando a loja tem acordo próprio, das colunas de override em `restaurants`.
/// A regra aqui é o espelho exacto da função `small_order_fee_calc` do
/// servidor — mudar uma obriga a mudar a outra, senão cliente e servidor
/// deixam de bater ao cêntimo.
@immutable
class SmallOrderFeeConfig {
  const SmallOrderFeeConfig({
    required this.enabled,
    required this.minCents,
    required this.feeCents,
  });

  /// Estado seguro: nada é cobrado e nada é mostrado.
  static const desligado =
      SmallOrderFeeConfig(enabled: false, minCents: 0, feeCents: 0);

  final bool enabled;
  final int minCents;
  final int feeCents;

  bool get _ativa => enabled && minCents > 0 && feeCents > 0;

  double get minEur => minCents / 100;
  double get feeEur => feeCents / 100;

  /// Só as categorias de entrega com subtotal de produtos.
  static bool _cobreServico(OrderServiceType t) =>
      t == OrderServiceType.restaurant || t == OrderServiceType.storeShopping;

  /// A taxa a cobrar por este subtotal, em euros. 0 quando não se aplica.
  double taxaPara(OrderServiceType serviceType, double subtotal) {
    if (!_ativa || !_cobreServico(serviceType) || subtotal <= 0) return 0;
    if ((subtotal * 100).round() >= minCents) return 0;
    return feeEur;
  }

  /// Quanto falta para deixar de pagar a taxa, em euros. 0 quando já não paga.
  /// É isto que a Uber e a Glovo mostram no carrinho — e é o que faz o ticket
  /// subir em vez de o cliente desistir.
  double faltaPara(OrderServiceType serviceType, double subtotal) {
    if (taxaPara(serviceType, subtotal) <= 0) return 0;
    return (minCents - (subtotal * 100).round()) / 100;
  }
}

/// Lê a configuração da taxa do servidor e guarda-a em memória.
///
/// Uma leitura por sessão para o global, mais uma por loja visitada. Sem
/// configuração lida (offline, erro), fica no estado seguro: taxa nenhuma.
class SmallOrderFeeService {
  SmallOrderFeeService._();

  static SmallOrderFeeConfig _global = SmallOrderFeeConfig.desligado;
  static final Map<String, SmallOrderFeeConfig> _porLoja = {};
  static bool _globalCarregado = false;

  /// ENTREGA GRÁTIS POR LOJA (23/10/2026, ordem do Danilo): subtotal mínimo,
  /// em cêntimos, a partir do qual a loja não cobra entrega
  /// (`restaurants.free_delivery_min_cents`). Sem entrada = sem entrega grátis.
  /// Espelho do `pricing_calculate_loja` do servidor.
  static final Map<String, int> _entregaGratisMin = {};

  static int? entregaGratisMinCents(String? restaurantId) =>
      restaurantId == null ? null : _entregaGratisMin[restaurantId];

  /// TAXA BASE DA ENTREGA (`platform_settings.delivery_base_fee_cents`).
  /// Numa loja PARCEIRA com entrega grátis (28/10/2026) só esta parcela sai —
  /// os km a mais continuam a pagar-se. Espelho do ramo parceiro do
  /// `pricing_calculate_loja`. `null` = ainda não lida (o carrinho usa então a
  /// taxa base do `PricingService`, que é o mesmo número).
  static int? _deliveryBaseFeeCents;

  static int? get deliveryBaseFeeCents => _deliveryBaseFeeCents;

  // ── FARMÁCIAS PARCEIRAS (14/11/2026, AUTORIZO do Danilo) ──────────────────
  // Espelho do ramo farmácia do `pricing_calculate_loja` e do
  // `small_order_fee_calc`: taxa de serviço = fixo
  // (`pharmacy_service_fee_fixed_cents`) + `client_service_fee_pct` do
  // subtotal, sem saco, e a taxa de pedido pequeno conta (as outras lojas
  // parceiras não a levam). O servidor manda; isto é só a conta antes do quote.
  static final Set<String> _farmacias = {};
  // 31/12/2026: mercados sem contrato têm taxa de serviço própria (RemoteFeesService).
  static final Set<String> _mercados = {};
  // 23/11/2026 (AUTORIZO do Danilo 23/11 13:36, Farmácia Rêgo): farmácia com margem dentro do
  // preço (`restaurants.app_markup_pct > 0`) leva só a % da taxa de serviço, sem o fixo.
  static final Set<String> _farmaciasComMargem = {};
  static int? _farmaciaTaxaFixaCents;
  static double? _taxaServicoPct;

  /// `true` quando a loja é uma farmácia parceira (`category = 'pharmacy'` e
  /// `is_partner`), lida em [carregarLoja].
  static bool ehFarmacia(String? restaurantId) =>
      restaurantId != null && _farmacias.contains(restaurantId);

  /// `true` quando a loja é um mercado sem contrato (`category =
  /// 'supermarket'`), lida em [carregarLoja]. Mesma condição do servidor.
  static bool ehMercadoNaoParceiro(String? restaurantId) =>
      restaurantId != null && _mercados.contains(restaurantId);

  /// Só para testes: marca/desmarca uma loja como mercado sem contrato.
  @visibleForTesting
  static void definirMercadoParaTeste(String restaurantId, bool mercado) {
    mercado ? _mercados.add(restaurantId) : _mercados.remove(restaurantId);
  }

  /// Taxa de serviço da farmácia para este subtotal, em euros, arredondada ao
  /// cêntimo. `null` enquanto as definições não foram lidas (o carrinho fica
  /// então com o valor do `PricingService` até chegar o quote).
  /// Com [restaurantId] de uma farmácia com margem, o fixo não entra.
  static double? taxaServicoFarmacia(double subtotal, {String? restaurantId}) {
    final semFixo = restaurantId != null && _farmaciasComMargem.contains(restaurantId);
    final fixo = semFixo ? 0 : _farmaciaTaxaFixaCents;
    final pct = _taxaServicoPct;
    if (fixo == null || pct == null) return null;
    return (fixo + subtotal * pct * 100).round() / 100;
  }

  // ── EMBALAGEM DA LOJA (23/11/2026, AUTORIZO do Danilo 10:44) ──────────────
  // Espelho do `embalagem_loja_valor` do servidor: numa loja com
  // `restaurants.embalagem_cents`, o saco de restaurante dá lugar à
  // "Embalagem" (100 % da loja). Com `embalagem_escalao_cents` o valor sobe
  // a cada escalão de subtotal (Boom! Burger: 1 € a cada 30 €); sem ele é
  // fixo. O servidor manda; isto é só a conta antes do quote.
  static final Map<String, ({int cents, int? escalaoCents})> _embalagem = {};

  static bool _appMostraEmbalagem = kAppMostraEmbalagem;

  /// Esta versão manda `mostra_embalagem` ao servidor? Ver
  /// [kAppMostraEmbalagem]. Sem isto o servidor cobra o saco normal, e a
  /// conta local também.
  static bool get appMostraEmbalagem => _appMostraEmbalagem;

  /// Só para testes: liga/desliga o interruptor da embalagem.
  @visibleForTesting
  static void definirAppMostraEmbalagemParaTeste(bool valor) {
    _appMostraEmbalagem = valor;
  }

  /// Valor da embalagem desta loja para este subtotal, em euros. `null` =
  /// a loja não cobra embalagem (fica o saco normal), ou esta versão ainda
  /// não manda `mostra_embalagem` (o servidor cobra então o saco).
  static double? embalagemEur(String? restaurantId, double subtotal) {
    if (!_appMostraEmbalagem) return null;
    final e = restaurantId == null ? null : _embalagem[restaurantId];
    if (e == null || e.cents <= 0) return null;
    final escalao = e.escalaoCents;
    if (escalao == null || escalao <= 0) return e.cents / 100;
    final subCents = (subtotal * 100).round();
    final escaloes = (subCents / escalao).ceil();
    return e.cents * (escaloes < 1 ? 1 : escaloes) / 100;
  }

  /// Espelho do `e_embalagem_da_loja` do servidor: o `bag_fee` deste pedido
  /// é a embalagem da loja (e não o saco)? Só responde com a loja já lida.
  static bool ehEmbalagemDaLoja(String? restaurantId, double bagFee) {
    final e = restaurantId == null ? null : _embalagem[restaurantId];
    if (e == null || e.cents <= 0 || bagFee <= 0) return false;
    return (bagFee * 100).round() % e.cents == 0;
  }

  /// Só para testes: a embalagem desta loja (`cents == null` = sem embalagem).
  @visibleForTesting
  static void definirEmbalagemParaTeste(String restaurantId, int? cents,
      {int? escalaoCents}) {
    if (cents == null) {
      _embalagem.remove(restaurantId);
    } else {
      _embalagem[restaurantId] = (cents: cents, escalaoCents: escalaoCents);
    }
  }

  /// Só para testes: marca/desmarca uma loja como farmácia parceira e fixa as
  /// definições da taxa de serviço.
  @visibleForTesting
  static void definirFarmaciaParaTeste(String restaurantId,
      {bool farmacia = true, int? taxaFixaCents, double? taxaPct, bool comMargem = false}) {
    if (farmacia) {
      _farmacias.add(restaurantId);
    } else {
      _farmacias.remove(restaurantId);
    }
    if (farmacia && comMargem) {
      _farmaciasComMargem.add(restaurantId);
    } else {
      _farmaciasComMargem.remove(restaurantId);
    }
    _farmaciaTaxaFixaCents = taxaFixaCents;
    _taxaServicoPct = taxaPct;
  }

  /// Só para testes: a entrega grátis desta loja (`null` = sem oferta).
  @visibleForTesting
  static void definirEntregaGratisParaTeste(String restaurantId, int? cents) {
    if (cents == null) {
      _entregaGratisMin.remove(restaurantId);
    } else {
      _entregaGratisMin[restaurantId] = cents;
    }
  }

  /// Só para testes: a taxa base lida do servidor.
  @visibleForTesting
  static void definirTaxaBaseParaTeste(int? cents) {
    _deliveryBaseFeeCents = cents;
  }

  static SmallOrderFeeConfig get global => _global;

  /// Configuração em vigor para uma loja: o override dela, se existir; senão
  /// o valor global.
  static SmallOrderFeeConfig para(String? restaurantId) {
    if (restaurantId == null) return _global;
    return _porLoja[restaurantId] ?? _global;
  }

  /// Lê as três chaves globais. Idempotente — repetir não custa nada.
  static Future<void> carregarGlobal({bool forcar = false}) async {
    if (_globalCarregado && !forcar) return;
    try {
      // 26/10: sem sessão lê-se pela get_setting (aberta a anon).
      final valores = await lerDefinicoesPublicas(const [
        'min_order_cents',
        'small_order_fee_cents',
        'small_order_fee_enabled',
        'delivery_base_fee_cents',
        'pharmacy_service_fee_fixed_cents',
        'client_service_fee_pct',
      ]);
      if (valores.isEmpty) {
        // `platform_settings` só se lê autenticado: sem sessão a resposta é
        // HTTP 200 com `[]` — não é erro, o `catch` nunca dispara. Marcar como
        // carregado aqui fechava a porta para o resto da sessão e deixava a
        // taxa invisível ao cliente enquanto o servidor a cobrava. Não se
        // marca: tenta-se outra vez depois de entrar (ver `main.dart`).
        debugPrint('[SmallOrderFee] ainda não é legível (sem sessão?) — '
            'tenta-se outra vez depois de entrar.');
        return;
      }

      _global = SmallOrderFeeConfig(
        enabled: _comoBool(valores['small_order_fee_enabled']),
        minCents: _comoInt(valores['min_order_cents']),
        feeCents: _comoInt(valores['small_order_fee_cents']),
      );
      final base = _comoInt(valores['delivery_base_fee_cents']);
      _deliveryBaseFeeCents = base > 0 ? base : null;
      // Farmácias (14/11/2026): só com as duas chaves lidas; senão fica null.
      final fixo = valores['pharmacy_service_fee_fixed_cents'];
      final pct = valores['client_service_fee_pct'];
      _farmaciaTaxaFixaCents = fixo == null ? null : _comoInt(fixo);
      _taxaServicoPct =
          pct == null ? null : (pct is num ? pct.toDouble() : double.tryParse('$pct'));
      _globalCarregado = true;
      debugPrint('[SmallOrderFee] global: enabled=${_global.enabled} '
          'min=${_global.minCents} fee=${_global.feeCents}');
    } catch (e) {
      // Estado seguro: sem leitura, não se inventa taxa nenhuma.
      debugPrint('[SmallOrderFee] falhou a ler as definições globais: $e');
    }
  }

  /// Lê o override desta loja. `null` nas colunas = herda o global.
  static Future<void> carregarLoja(String restaurantId) async {
    await carregarGlobal();
    if (_porLoja.containsKey(restaurantId)) return;
    try {
      final linha = await Supabase.instance.client
          .from('restaurants')
          .select('min_order_cents_override, small_order_fee_cents_override, '
              'free_delivery_min_cents, category, is_partner, app_markup_pct, '
              'embalagem_cents, embalagem_escalao_cents')
          .eq('id', restaurantId)
          .maybeSingle();
      if (linha == null) return;
      final emb = (linha['embalagem_cents'] as num?)?.toInt();
      if (emb != null && emb > 0) {
        _embalagem[restaurantId] = (
          cents: emb,
          escalaoCents: (linha['embalagem_escalao_cents'] as num?)?.toInt(),
        );
      } else {
        _embalagem.remove(restaurantId);
      }
      if (linha['category'] == 'pharmacy' && linha['is_partner'] == true) {
        _farmacias.add(restaurantId);
        if (((linha['app_markup_pct'] as num?) ?? 0) > 0) {
          _farmaciasComMargem.add(restaurantId);
        } else {
          _farmaciasComMargem.remove(restaurantId);
        }
      } else {
        _farmacias.remove(restaurantId);
        _farmaciasComMargem.remove(restaurantId);
      }
      if (linha['category'] == 'supermarket' && linha['is_partner'] != true) {
        _mercados.add(restaurantId);
      } else {
        _mercados.remove(restaurantId);
      }
      final gratis = (linha['free_delivery_min_cents'] as num?)?.toInt();
      if (gratis != null) {
        _entregaGratisMin[restaurantId] = gratis;
      } else {
        _entregaGratisMin.remove(restaurantId);
      }
      final min = (linha['min_order_cents_override'] as num?)?.toInt();
      final fee = (linha['small_order_fee_cents_override'] as num?)?.toInt();
      if (min == null && fee == null) return; // herda o global
      _porLoja[restaurantId] = SmallOrderFeeConfig(
        enabled: _global.enabled,
        minCents: min ?? _global.minCents,
        feeCents: fee ?? _global.feeCents,
      );
      debugPrint('[SmallOrderFee] override $restaurantId: '
          'min=${_porLoja[restaurantId]!.minCents} '
          'fee=${_porLoja[restaurantId]!.feeCents}');
    } catch (e) {
      debugPrint('[SmallOrderFee] falhou a ler o override de $restaurantId: $e');
    }
  }

  /// Usado pelo painel admin depois de gravar, para a app não ficar a mostrar
  /// o valor antigo.
  static void esquecerCache() {
    _globalCarregado = false;
    _porLoja.clear();
    _entregaGratisMin.clear();
    _farmacias.clear();
    _farmaciasComMargem.clear();
    _embalagem.clear();
  }

  static int _comoInt(dynamic v) {
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  static bool _comoBool(dynamic v) {
    if (v is bool) return v;
    return '$v'.toLowerCase() == 'true';
  }
}
