import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../config/app_spacing.dart';
import '../models/order_model.dart';
import 'cart_screen.dart';
import 'errand_form_screen.dart';
import '../services/reorder_service.dart';
import '../services/wallet_service.dart';
import '../stores/cart_store.dart';
import '../stores/partner_product_store.dart';
import '../stores/restaurant_store.dart';
import '../stores/order_store.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/skeleton_lista.dart';
import '../widgets/bora/coming_soon.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/bora_foto_ecra_inteiro.dart';
import 'order_details_screen.dart';
import 'restaurants_screen.dart';
import 'wallet_history_screen.dart';

import '../l10n/tr.dart';
import '../widgets/confirmar_substituir_carrinho.dart';
import '../models/servico_acabado.dart';
import '../stores/servicos_acabados_store.dart';
import '../widgets/servicos_acabados.dart';
import '../widgets/servicos_em_curso.dart';
import '../utils/conta_curta_dinheiro.dart';
import '../utils/euros.dart';

/// "Pedir de novo" de um pedido antigo (padrão Uber Eats/Glovo, 04/10): enche o
/// carrinho com os mesmos produtos ao preço de hoje e abre o carrinho. Serve o
/// botão da lista de pedidos e os "meus habituais" da página inicial
/// (29/10/2026): é o mesmo fluxo, com as mesmas travas (loja fechada, loja que
/// já não existe, carrinho com artigos de outra loja).
Future<void> pedirDeNovoPedido(BuildContext context, OrderModel order) async {
  final restaurantStore = context.read<RestaurantStore>();
  if (!restaurantStore.restaurantsLoadedOnce) {
    await restaurantStore.loadRestaurantsFromSupabase();
    if (!context.mounted) return;
  }
  final loja = ReorderService.lojaDoPedido(
      order.vendorName, restaurantStore.restaurants);
  if (loja == null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Esta loja já não está disponível na Bora.'.tr),
    ));
    return;
  }
  // Loja fechada: mesmo travão do "+" — avisa e não toca no carrinho.
  if (ReorderService.lojaFechada(loja)) {
    showLojaFechadaSnackBar(context, loja.avisoLojaFechada, lojaId: loja.id);
    return;
  }
  // 26/10 (item 7): com artigos no carrinho, pergunta antes de substituir.
  if (!await confirmarSubstituirCarrinho(context, context.read<CartStore>())) {
    return;
  }
  if (!context.mounted) return;
  final changed = ReorderService.applyTo(
    cart: context.read<CartStore>(),
    order: order,
    partnerStore: context.read<PartnerProductStore>(),
    restaurantStore: restaurantStore,
  );
  final messenger = ScaffoldMessenger.of(context);
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const CartScreen()),
  );
  if (ReorderService.ficaramSemEscolhas.isNotEmpty) {
    messenger.showSnackBar(SnackBar(
      content: Text(
        'Falta escolher opções em: {0}. Abre o menu e escolhe.'
            .trArgs([ReorderService.ficaramSemEscolhas.join(', ')]),
      ),
      duration: const Duration(seconds: 6),
    ));
  }
  if (changed.isNotEmpty) {
    messenger.showSnackBar(SnackBar(
      content: Text(
        'Alguns preços foram atualizados: {0}.'.trArgs([changed.join(', ')]),
      ),
      duration: const Duration(seconds: 5),
    ));
  }
}

/// Pedidos e serviços acabados numa lista só, do mais recente para o mais
/// antigo. Os pedidos mantêm entre si a ordem que o `OrderStore` lhes deu.
List<Object> juntarPedidosEServicos(
    List<OrderModel> pedidos, List<ServicoAcabado> servicos) {
  final resto = [...servicos]..sort((a, b) => b.quando.compareTo(a.quando));
  final linhas = <Object>[];
  for (final p in pedidos) {
    while (resto.isNotEmpty && resto.first.quando.isAfter(p.createdAt)) {
      linhas.add(resto.removeAt(0));
    }
    linhas.add(p);
  }
  return linhas..addAll(resto);
}

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  StreamSubscription<AuthState>? _authSub;
  // Sessão 3B: ids de pedidos com ajustes wallet (debit/settlement) para
  // mostrar ícone "carteira" no card.
  Map<String, List<WalletTx>> _walletByOrder = const {};

  @override
  void initState() {
    super.initState();
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedIn && mounted) {
        context.read<OrderStore>().loadOrders();
        _loadWallet();
        unawaited(context.read<ServicosAcabadosStore?>()?.carregar());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<OrderStore>().loadOrders();
        _loadWallet();
        unawaited(context.read<ServicosAcabadosStore?>()?.carregar());
      }
    });
  }

  Future<void> _loadWallet() async {
    try {
      final b = await WalletService.instance.getBalance();
      final map = <String, List<WalletTx>>{};
      for (final tx in b.lastTransactions) {
        if (tx.relatedOrderId == null) continue;
        if (tx.kind != 'debit' && tx.kind != 'settlement') continue;
        map.putIfAbsent(tx.relatedOrderId!, () => []).add(tx);
      }
      if (mounted) setState(() => _walletByOrder = map);
    } catch (_) {/* offline / sem wallet */}
  }

  /// Só pedidos já fechados (entregues ou cancelados) de restaurante/loja.
  static bool _podePedirDeNovo(OrderModel order) {
    if (!ReorderService.isReorderable(order)) return false;
    return order.status == OrderStatus.delivered ||
        order.status == OrderStatus.cancelled ||
        order.status == OrderStatus.rejected;
  }

  Future<void> _pedirDeNovo(OrderModel order) => pedirDeNovoPedido(context, order);

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<OrderStore>();
    final authStore = context.watch<AuthStore>();
    final phone = authStore.currentClient?.phone ?? '';
    final userId = authStore.userId;

    final orders = store.ordersForCurrentClient(phone: phone, userId: userId);
    // Loader só quando há fetch activo E ainda nada a mostrar — combinado
    // com o anti-wipe guard em OrderStore evita o "loading infinito".
    // Serviços acabados (Lavagem, Limpeza, Casa) na mesma lista dos pedidos de
    // comida, por data; os que faltam avaliar vão primeiro, em cartão próprio.
    final acabados = context.watch<ServicosAcabadosStore?>();
    final porAvaliar = acabados?.porAvaliar ?? const <ServicoAcabado>[];
    final linhas = juntarPedidosEServicos(
        orders, acabados?.lista ?? const <ServicoAcabado>[]);
    final showInitialLoader = store.isLoading && linhas.isEmpty;

    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraSupportFab(),
      appBar: BoraScreenAppBar(title: 'Pedidos'.tr),
      body: Column(children: [
        const ServicosEmCurso(),
        Expanded(
          child: showInitialLoader
          ? const SkeletonLista(comFoto: false)
          : RefreshIndicator(
              onRefresh: () async {
                await Future.wait([
                  store.loadOrders(force: true),
                  if (acabados != null) acabados.carregar(),
                ]);
              },
              color: context.tema.marca,
              child: linhas.isEmpty
                  ? LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: const _EmptyOrders(),
                        ),
                      ),
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                          Spacing.lg, Spacing.md, Spacing.lg, Spacing.xxl),
                      itemCount:
                          linhas.length + (porAvaliar.isEmpty ? 0 : 1),
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: Spacing.sm),
                      itemBuilder: (context, index) {
                        if (porAvaliar.isNotEmpty && index == 0) {
                          return CartoesPorAvaliar(servicos: porAvaliar);
                        }
                        final linha =
                            linhas[porAvaliar.isEmpty ? index : index - 1];
                        if (linha is ServicoAcabado) {
                          return ServicoAcabadoCartao(servico: linha);
                        }
                        final order = linha as OrderModel;
                        final card = _OrderCard(
                          order: order,
                          walletTxs: _walletByOrder[order.id] ?? const [],
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  OrderDetailsScreen(order: order),
                            ),
                          ),
                        );
                        // "Pedir de novo" (padrão Uber Eats/Glovo, 04/10):
                        // restaurantes e lojas — volta a encher o carrinho
                        // com os mesmos produtos ao preço de hoje.
                        if (_podePedirDeNovo(order)) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              card,
                              const SizedBox(height: 6),
                              OutlinedButton.icon(
                                onPressed: () => _pedirDeNovo(order),
                                icon: const Icon(Icons.refresh, size: 18),
                                label: Text('Pedir de novo'.tr),
                              ),
                            ],
                          );
                        }
                        // N3 — "Pedir de novo" para favores: pré-preenche o
                        // wizard a partir dos campos errand_* do pedido.
                        if (order.serviceType != OrderServiceType.errand) {
                          return card;
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            card,
                            const SizedBox(height: 6),
                            // [03/10] A foto do Favor vive num bucket privado.
                            // [08/10] Abre no visualizador de ecrã inteiro com
                            // zoom (assina o link sozinho).
                            if (order.errandRequestPhotoUrl?.isNotEmpty == true)
                              TextButton.icon(
                                onPressed: () => BoraFotoEcraInteiro.abrir(
                                  context,
                                  urlOrPath: order.errandRequestPhotoUrl!,
                                  titulo: 'A foto que enviaste'.tr,
                                ),
                                icon: const Icon(Icons.photo_outlined, size: 18),
                                label: Text('Ver a foto que enviaste'.tr),
                              ),
                            OutlinedButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ErrandFormScreen(
                                    prefill: ErrandPrefill(
                                      description: order.errandDescription ?? '',
                                      location: order.errandLocation ?? '',
                                      hasPurchase: order.errandHasPurchase,
                                      estimatedCents:
                                          order.errandEstimatedPurchaseCents,
                                      speed: order.errandSpeed ?? 'normal',
                                      homeStop: order.errandHomeStop,
                                      homeStopReason: order.errandHomeStopReason,
                                    ),
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.refresh, size: 18),
                              label: Text('Pedir de novo'.tr),
                            ),
                          ],
                        );
                      },
                    ),
            ),
        ),
      ]),
    );
  }
}

class _EmptyOrders extends StatelessWidget {
  const _EmptyOrders();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.xxl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 72,
            color: context.tema.textoSecundario.withValues(alpha: 0.4),
          ),
          const SizedBox(height: Spacing.lg),
          Text(
            'Ainda não fizeste pedidos'.tr,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: context.tema.texto,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Spacing.sm),
          Text(
            'Explora os restaurantes e lojas disponíveis na tua área.'.tr,
            style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Spacing.xl),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const RestaurantsScreen()),
            ),
            icon: const Icon(Icons.restaurant_menu),
            label: Text('Ver restaurantes'.tr),
            style: OutlinedButton.styleFrom(
              foregroundColor: context.tema.marcaTexto,
              side: BorderSide(color: context.tema.marca, width: 1.5),
              padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.xl, vertical: Spacing.md),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(context.tema.raioMd),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.onTap,
    this.walletTxs = const [],
  });

  final OrderModel order;
  final VoidCallback onTap;
  /// Sessão 3B: transactions wallet (debit/settlement) deste pedido.
  final List<WalletTx> walletTxs;

  @override
  Widget build(BuildContext context) {
    // 13/10: com dívida anterior, o total do cartão já a inclui (o mesmo
    // número que o estafeta cobra) e uma linha pequena diz quanto é.
    final hasDebt = order.debtCollectedCents > 0;
    final totalLabel = hasDebt
        ? eur(order.totalWithDebt)
        : order.isPurchaseFinalized && order.finalTotal != null
            ? eur(order.finalTotal!)
            : eur(order.total);
    final hasWalletAdjust = walletTxs.isNotEmpty;
    final dinheiro = dinheiroDoCliente(order);

    return Material(
      color: context.tema.superficie,
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.lg, vertical: Spacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(context.tema.raioLg),
            boxShadow: context.tema.sombraCartao,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          order.orderCode,
                          style: TextStyle(
                            fontSize: 13,
                            color: context.tema.textoSecundario,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          totalLabel,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: context.tema.texto,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Spacing.xs),
                    if (order.vendorName != null &&
                        order.vendorName!.isNotEmpty)
                      Text(
                        order.vendorName!,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: context.tema.texto,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (hasDebt)
                      Text(
                        'Inclui {0} € de dívida anterior'.trArgs([
                          (order.debtCollectedCents / 100).toStringAsFixed(2).replaceAll('.', ',')
                        ]),
                        style: TextStyle(
                          fontSize: 12,
                          color: context.tema.textoSecundario,
                        ),
                      ),
                    // 28/10/2026 (C3): o total fica em cima; quanto paga em
                    // dinheiro (com saldo/tokens já descontados) vai à parte.
                    if (dinheiro != null)
                      Text(
                        '${'Paga em dinheiro'.tr}: ${eur(dinheiro.emDinheiro)}'
                        ' · ${'Já pago com saldo/tokens'.tr}: ${eur(dinheiro.jaPago)}',
                        key: const Key('cliente_paga_em_dinheiro'),
                        style: TextStyle(
                          fontSize: 12,
                          color: context.tema.textoSecundario,
                        ),
                      ),
                    const SizedBox(height: Spacing.sm),
                    Row(
                      children: [
                        // 24/12/2026: estado que o cliente vê.
                        _StatusChip(status: order.clientVisibleStatus),
                        if (hasWalletAdjust) ...[
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () => _showWalletAdjustModal(context, walletTxs),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: context.tema.marcaLavada,
                                borderRadius: BorderRadius.circular(context.tema.raioMd),
                                border: Border.all(
                                    color: context.tema.marcaSuave),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.account_balance_wallet,
                                      size: 12,
                                      color: AppColors.primaryDark),
                                  const SizedBox(width: 4),
                                  Text('Carteira'.tr,
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.primaryDark,
                                          fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Spacing.sm),
              Icon(
                Icons.chevron_right,
                color: context.tema.textoSecundario.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal Sessão 3B: detalhes dos ajustes wallet ligados a um pedido.
void _showWalletAdjustModal(BuildContext context, List<WalletTx> txs) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.account_balance_wallet,
                  color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Text('Ajustes na carteira'.tr,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 4),
            Text(
              'Movimentos relacionados com este pedido.'.tr,
              style: TextStyle(fontSize: 12, color: ctx.tema.tintaMedia),
            ),
            const SizedBox(height: 12),
            ...txs.map((tx) {
              final sign = tx.isCredit ? '+' : '−';
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  tx.kind == 'settlement'
                      ? Icons.swap_horiz
                      : Icons.shopping_basket,
                  color: tx.kind == 'settlement'
                      ? ctx.tema.marcaTexto
                      : ctx.tema.erroTexto,
                ),
                title: Text(tx.kindLabel),
                subtitle: Text(tx.reason),
                trailing: Text(
                  // app-15-11: formato de Portugal ("−1,20 €")
                  '$sign${eurCents(tx.amountCents.abs())}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: tx.isCredit ? ctx.tema.sucessoVivo : ctx.tema.erroVivo,
                  ),
                ),
              );
            }),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                icon: const Icon(Icons.history),
                label: Text('Ver histórico completo'.tr),
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const WalletHistoryScreen()));
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final OrderStatus status;

  Color _color() {
    switch (status) {
      case OrderStatus.delivered:
        return AppColors.success;
      case OrderStatus.readyForPickup:
        return AppColors.success; // takeaway pronto = positivo
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return AppColors.error;
      case OrderStatus.driverAccepted:
        return AppColors.info;
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return AppColors.accent;
      case OrderStatus.preparing:
      case OrderStatus.callingDriver:
        return AppColors.warning;
      case OrderStatus.created:
        return AppColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: Spacing.sm, vertical: Spacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            status.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
