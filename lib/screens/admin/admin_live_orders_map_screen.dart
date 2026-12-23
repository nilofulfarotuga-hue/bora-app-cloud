import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' hide LatLng;
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmap;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../models/order_model.dart';
import '../../services/admin/admin_order_service.dart';
import '../../utils/constants.dart';
import '../../widgets/admin/test_order_badge.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_cancel_order_dialog.dart';
import '_admin_rpc_errors.dart';
import 'admin_servicos_ao_vivo.dart';

/// [15/11/2026 · S1] Estados de cada grupo do mapa, por lista explícita.
/// Antes "ativos" era "tudo o que não é pendente", e o `readyForPickup`
/// (pronto na loja, ainda sem entregador) contava como em entrega.
const Set<OrderStatus> kMapaEsperandoEntregador = {
  OrderStatus.created,
  OrderStatus.preparing,
  OrderStatus.readyForPickup,
  OrderStatus.callingDriver,
};
const Set<OrderStatus> kMapaEmEntrega = {
  OrderStatus.driverAccepted,
  OrderStatus.pickedUp,
  OrderStatus.onTheWay,
};

/// Um entregador só conta como ligado com GPS dos últimos 5 minutos.
const Duration kMapaJanelaLigado = Duration(minutes: 5);

const String kLegendaMapaAoVivo =
    'Laranja = esperando entregador · Verde = em entrega · '
    'Roxo = casa do cliente · Azul = entregador ligado (GPS nos últimos 5 min)';

final Map<String, OrderStatus> _estadosPorNome = OrderStatus.values.asNameMap();

/// O `status` (texto) de `admin_live_orders` no enum; desconhecido → null.
OrderStatus? estadoDoPedidoNoMapa(Object? status) => _estadosPorNome['$status'];

/// Quantos pedidos esperam entregador e quantos estão em entrega.
({int esperando, int emEntrega}) contarPedidosNoMapa(
    Iterable<Map<String, dynamic>> pedidos) {
  var esperando = 0;
  var emEntrega = 0;
  for (final p in pedidos) {
    final estado = estadoDoPedidoNoMapa(p['status']);
    if (kMapaEsperandoEntregador.contains(estado)) esperando++;
    if (kMapaEmEntrega.contains(estado)) emEntrega++;
  }
  return (esperando: esperando, emEntrega: emEntrega);
}

/// Chave de uma pessoa nas linhas de `admin_live_drivers()`. A mesma pessoa
/// pode vir em duas linhas de `driver_locations` (uma com o `drivers.id`,
/// outra com o `user_id`): os `driver_id` são diferentes, mas o nome e o
/// telefone (vindos de `drivers`) são iguais. Por isso: telefone, senão nome,
/// senão o id.
String chaveEntregadorNoMapa(Map<String, dynamic> linha) {
  final telefone =
      '${linha['driver_phone'] ?? ''}'.replaceAll(RegExp(r'\s+'), '');
  if (telefone.isNotEmpty) return 'tel:$telefone';
  final nome = '${linha['driver_name'] ?? ''}'.trim();
  if (nome.isNotEmpty) return 'nome:$nome';
  return 'id:${linha['driver_id'] ?? ''}';
}

/// Uma linha por pessoa (a de `last_updated` mais recente) e só quem mandou
/// GPS há [kMapaJanelaLigado] ou menos. O servidor já filtra os 5 minutos;
/// isto é a defesa do painel. `agora` vem de fora para o teste.
List<Map<String, dynamic>> entregadoresLigadosNoMapa(
  Iterable<Map<String, dynamic>> linhas, {
  required DateTime agora,
}) {
  final porPessoa = <String, Map<String, dynamic>>{};
  final horaDe = <String, DateTime>{};
  for (final linha in linhas) {
    final hora = DateTime.tryParse('${linha['last_updated'] ?? ''}');
    if (hora == null) continue; // sem hora não prova que está ligado
    if (agora.difference(hora) > kMapaJanelaLigado) continue;
    final chave = chaveEntregadorNoMapa(linha);
    final anterior = horaDe[chave];
    if (anterior == null || hora.isAfter(anterior)) {
      porPessoa[chave] = linha;
      horaDe[chave] = hora;
    }
  }
  return porPessoa.values.toList();
}

/// Admin Live Operations — Pedidos & Drivers em Tempo Real (B1).
///
/// Backend: `admin_live_orders` + `admin_live_drivers` RPCs (SECURITY DEFINER).
/// Pinos:
///   - laranja → pickup de pedido esperando entregador
///               ([kMapaEsperandoEntregador])
///   - verde   → pickup de pedido em entrega ([kMapaEmEntrega])
///   - roxo    → dropoff (casa do cliente)
///   - azul    → entregador ligado (GPS nos últimos 5 min, uma vez por pessoa)
///
/// Polling 5s para orders + driver_locations (Realtime channels seriam ideais
/// mas exigem RLS público nas tabelas — preferimos polling via RPC com guard
/// admin para não vazar locations dos drivers a outros utilizadores).
class AdminLiveOrdersMapScreen extends StatefulWidget {
  const AdminLiveOrdersMapScreen({super.key});

  @override
  State<AdminLiveOrdersMapScreen> createState() =>
      _AdminLiveOrdersMapScreenState();
}

class _AdminLiveOrdersMapScreenState extends State<AdminLiveOrdersMapScreen> {
  GoogleMapController? _mapController;
  Timer? _pollTimer;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _orders = const [];
  List<Map<String, dynamic>> _drivers = const [];

  /// 23/12/2026: casa, limpeza e lavagem (`admin_live_servicos`).
  List<Map<String, dynamic>> _servicos = const [];
  String? _erroServicos;
  Map<String, dynamic>? _selected;

  /// 7-alpha-ADMIN-FILTER: toggle de inclusao de pedidos de teste.
  /// Default false (so reais). Re-fetch ao alternar.
  bool _incluirTeste = false;

  /// BLOCO D (2026-05-18) — toggle heatmap geográfico (client-side, agrupa
  /// pickup lat/lng dos pedidos visíveis em células ~200m e desenha Circles
  /// coloridos por densidade).
  bool _heatmapEnabled = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _refreshServicos();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (t) {
      _refresh();
      if (t.tick % 3 == 0) _refreshServicos(); // a posição chega a cada 30 s
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final supa = Supabase.instance.client;
      final results = await Future.wait([
        // 7-alpha-ADMIN-FILTER: passa toggle como param para a RPC filtrar.
        supa.rpc('admin_live_orders',
            params: {'p_include_test_orders': _incluirTeste}),
        supa.rpc('admin_live_drivers'),
      ]);
      if (!mounted) return;
      setState(() {
        _orders = (results[0] as List)
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        _drivers = (results[1] as List)
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = humanizeAdminRpcError(e);
        _loading = false;
      });
    }
  }

  /// À parte dos pedidos: se falhar, o mapa das entregas continua.
  Future<void> _refreshServicos() async {
    try {
      final r = await Supabase.instance.client.rpc('admin_live_servicos',
          params: {'p_include_test': _incluirTeste});
      if (!mounted) return;
      setState(() {
        _servicos = (r as List)
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        _erroServicos = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erroServicos = humanizeAdminRpcError(e));
    }
  }

  void _abrirServicos() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.6,
          child: _erroServicos != null
              ? Padding(
                  padding: const EdgeInsets.all(Spacing.lg),
                  child: Text('Serviços: $_erroServicos'))
              : ServicosAoVivoLista(
                  servicos: _servicos,
                  agora: DateTime.now(),
                  onVerNoMapa: (s) {
                    Navigator.pop(ctx);
                    final lat = (s['pro_lat'] ?? s['lat']) as num;
                    final lng = (s['pro_lng'] ?? s['lng']) as num;
                    _mapController?.animateCamera(CameraUpdate.newLatLngZoom(
                        gmap.LatLng(lat.toDouble(), lng.toDouble()), 16));
                  },
                ),
        ),
      ),
    );
  }

  /// [ligados]: já sem repetidos e só com GPS recente
  /// ([entregadoresLigadosNoMapa]).
  Set<Marker> _buildMarkers(List<Map<String, dynamic>> ligados) {
    final markers = <Marker>{};

    for (final o in _orders) {
      final id = o['id'] as String;
      final isActive =
          kMapaEmEntrega.contains(estadoDoPedidoNoMapa(o['status']));
      final pickupLat = (o['pickup_lat'] as num?)?.toDouble();
      final pickupLng = (o['pickup_lng'] as num?)?.toDouble();
      final dropLat = (o['dropoff_lat'] as num?)?.toDouble();
      final dropLng = (o['dropoff_lng'] as num?)?.toDouble();

      // 7-alpha-ADMIN-FILTER: prefixo [TESTE] no titulo quando is_test_order.
      final isTest = o['is_test_order'] == true;
      final testPrefix = isTest ? '[TESTE] ' : '';

      if (pickupLat != null && pickupLng != null) {
        markers.add(Marker(
          markerId: MarkerId('pickup_$id'),
          position: gmap.LatLng(pickupLat, pickupLng),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            isActive ? BitmapDescriptor.hueGreen : BitmapDescriptor.hueOrange,
          ),
          infoWindow: InfoWindow(
            title: '$testPrefix${o['vendor_name'] as String? ?? 'Coleta'}',
            snippet: '${o['service_type']} · €${o['total']}',
          ),
          onTap: () => setState(() => _selected = o),
        ));
      }

      if (dropLat != null && dropLng != null) {
        markers.add(Marker(
          markerId: MarkerId('drop_$id'),
          position: gmap.LatLng(dropLat, dropLng),
          icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueViolet),
          infoWindow: InfoWindow(
            title: '$testPrefix${o['customer_name'] as String? ?? 'Cliente'}',
            snippet: o['dropoff_address'] as String? ?? '',
          ),
          onTap: () => setState(() => _selected = o),
        ));
      }
    }

    for (final d in ligados) {
      final id = '${d['driver_id']}';
      final lat = (d['latitude'] as num?)?.toDouble();
      final lng = (d['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      markers.add(Marker(
        markerId: MarkerId('driver_$id'),
        position: gmap.LatLng(lat, lng),
        rotation: (d['heading'] as num?)?.toDouble() ?? 0,
        icon:
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(
          title: d['driver_name'] as String? ?? 'Entregador',
          snippet: d['active_order_id'] != null
              ? 'Em entrega · #${(d['active_order_id'] as String).substring(0, 6)}'
              : 'Disponível',
        ),
        onTap: () => setState(() => _selected = d),
      ));
    }

    return markers;
  }

  /// BLOCO D — agrupa pickup lat/lng em células ~200m e devolve Circles.
  /// Cores por densidade: amarelo (1-2) → laranja (3-4) → vermelho (5+).
  Set<Circle> _buildHeatmapCircles() {
    if (!_heatmapEnabled || _orders.isEmpty) return const {};

    // Tamanho da célula em graus (aprox 0.002° ≈ ~220m em latitude).
    const cellSize = 0.002;
    final Map<String, _HeatCell> cells = {};

    for (final o in _orders) {
      final lat = (o['pickup_lat'] as num?)?.toDouble();
      final lng = (o['pickup_lng'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      final binLat = (lat / cellSize).floor() * cellSize;
      final binLng = (lng / cellSize).floor() * cellSize;
      final key = '$binLat,$binLng';
      final cell = cells.putIfAbsent(
        key,
        () => _HeatCell(
          centerLat: binLat + cellSize / 2,
          centerLng: binLng + cellSize / 2,
          count: 0,
        ),
      );
      cell.count++;
    }

    final out = <Circle>{};
    for (final c in cells.values) {
      final Color color;
      final double alpha;
      if (c.count >= 5) {
        color = Colors.red;
        alpha = 0.45;
      } else if (c.count >= 3) {
        color = Colors.orange;
        alpha = 0.35;
      } else {
        color = Colors.yellow;
        alpha = 0.25;
      }
      out.add(Circle(
        circleId: CircleId('heat_${c.centerLat}_${c.centerLng}'),
        center: gmap.LatLng(c.centerLat, c.centerLng),
        radius: 150,
        fillColor: color.withValues(alpha: alpha),
        strokeColor: color.withValues(alpha: alpha + 0.15),
        strokeWidth: 1,
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final contagem = contarPedidosNoMapa(_orders);
    final ligados = entregadoresLigadosNoMapa(_drivers, agora: DateTime.now());

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Pedidos ao Vivo',
        actions: [
          // 7-alpha-ADMIN-FILTER: switch para incluir pedidos de teste.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Incluir testes',
                    style: TextStyle(fontSize: 12, color: Colors.white)),
                Switch(
                  value: _incluirTeste,
                  activeThumbColor: Colors.orange.shade800,
                  onChanged: (v) {
                    setState(() => _incluirTeste = v);
                    _refresh();
                    _refreshServicos();
                  },
                ),
              ],
            ),
          ),
          // BLOCO D (2026-05-18) — toggle heatmap geográfico.
          IconButton(
            icon: Icon(
              _heatmapEnabled
                  ? Icons.layers
                  : Icons.layers_outlined,
              color: _heatmapEnabled ? Colors.amber : null,
            ),
            tooltip: _heatmapEnabled
                ? 'Desligar heatmap'
                : 'Ligar heatmap (densidade de pedidos)',
            onPressed: () =>
                setState(() => _heatmapEnabled = !_heatmapEnabled),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar',
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: AppColors.surface2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Aqui você vê no mapa os pedidos em andamento e os '
                  'entregadores ligados agora; a tela se atualiza sozinha a '
                  'cada 5 segundos.',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _stat('Pendentes', contagem.esperando, AppColors.warning),
                    _stat('Ativos', contagem.emEntrega, AppColors.success),
                    _stat('Entregadores ligados', ligados.length,
                        AppColors.info),
                    _stat('Total', _orders.length, AppColors.textPrimary),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  '$kLegendaMapaAoVivo · $kLegendaServicosAoVivo',
                  style:
                      TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('abrir_servicos_ao_vivo'),
                    onPressed: _abrirServicos,
                    icon: const Icon(Icons.handyman, size: 18),
                    label: Text(_erroServicos != null
                        ? 'Serviços: não carregou'
                        : 'Casa, limpeza e lavagem (${_servicos.length})'),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              color: AppColors.error.withValues(alpha: 0.12),
              child: Text(_error!,
                  style: const TextStyle(color: AppColors.error)),
            ),
          Expanded(
            child: Stack(
              children: [
                GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: gmap.LatLng(kGuardaCenter.latitude,
                        kGuardaCenter.longitude),
                    zoom: 13,
                  ),
                  markers: {
                    ..._buildMarkers(ligados),
                    ...servicosMarcadores(_servicos, agora: DateTime.now()),
                  },
                  // BLOCO D (2026-05-18) — overlay heatmap quando activo.
                  circles: _buildHeatmapCircles(),
                  myLocationButtonEnabled: false,
                  zoomControlsEnabled: true,
                  onMapCreated: (c) => _mapController = c,
                  onTap: (_) => setState(() => _selected = null),
                ),
                if (_loading)
                  const Positioned(
                    top: 16,
                    right: 16,
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                if (!_loading && _error == null && _orders.isEmpty)
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 60,
                    child: Material(
                      elevation: 2,
                      borderRadius: BorderRadius.circular(Radii.md),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Text('Nenhum pedido em andamento agora.'),
                      ),
                    ),
                  ),
                if (_selected != null)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: _SidePanel(
                      data: _selected!,
                      onClose: () => setState(() => _selected = null),
                      onCancelOrder: () async {
                        // Q3 (2026-05-17) — Cancelar pedido directamente do mapa.
                        final order = _selected!;
                        final result =
                            await showDialog<AdminCancelOrderResult>(
                          context: context,
                          builder: (_) =>
                              AdminCancelOrderDialog(order: order),
                        );
                        if (result != null) {
                          if (mounted) {
                            setState(() => _selected = null);
                          }
                          await _refresh();
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, int value, Color color) {
    // Expanded: "Entregadores ligados" quebra em duas linhas num telefone
    // estreito em vez de estourar a linha.
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$value',
              style: TextStyle(
                  fontSize: 18, color: color, fontWeight: FontWeight.bold)),
          Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}

// BLOCO D (2026-05-18) — célula de heatmap (interno).
class _HeatCell {
  _HeatCell({
    required this.centerLat,
    required this.centerLng,
    required this.count,
  });
  final double centerLat;
  final double centerLng;
  int count;
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.data,
    required this.onClose,
    this.onCancelOrder,
  });
  final Map<String, dynamic> data;
  final VoidCallback onClose;
  // Q3 (2026-05-17) — null para drivers (sem cancel applicable).
  final VoidCallback? onCancelOrder;

  bool get _isDriver => data.containsKey('driver_id');

  // Q3 — apenas estados cancelable.
  static const _cancelableStates = {
    'created',
    'preparing',
    'readyForPickup',
    'callingDriver',
    'driverAccepted',
  };

  bool get _isCancelable {
    if (_isDriver) return false;
    final status = data['status'] as String? ?? '';
    return _cancelableStates.contains(status);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(Radii.lg),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(_isDriver ? Icons.two_wheeler : Icons.shopping_bag,
                    color: _isDriver ? Colors.blue : Colors.orange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _isDriver
                        ? (data['driver_name'] as String? ?? 'Entregador')
                        : (data['vendor_name'] as String? ?? 'Pedido'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                // 7-alpha-ADMIN-FILTER: badge teste no sidepanel (so para pedidos).
                if (!_isDriver && data['is_test_order'] == true) ...[
                  const SizedBox(width: 6),
                  const TestOrderBadge(),
                  const SizedBox(width: 6),
                ],
                IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose),
              ],
            ),
            const Divider(),
            if (_isDriver) ..._driverDetails() else ..._orderDetails(),
            // Q3 (2026-05-17) — botão "Cancelar pedido" só para estados
            // cancelable. Reusa AdminCancelOrderDialog (callback handler do
            // parent state faz o refresh + reset selection).
            if (_isCancelable && onCancelOrder != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.cancel_outlined,
                      color: AppColors.error, size: 18),
                  label: const Text(
                    'Cancelar pedido',
                    style: TextStyle(color: AppColors.error),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.error),
                  ),
                  onPressed: onCancelOrder,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _driverDetails() {
    final phone = data['driver_phone'] as String?;
    final vehicle = data['vehicle_type'] as String?;
    final speed = (data['speed_kmh'] as num?)?.toDouble();
    final activeOrder = data['active_order_id'] as String?;
    return [
      if (phone != null) _row(Icons.phone, phone),
      if (vehicle != null) _row(Icons.directions_bike, vehicle),
      if (speed != null)
        _row(Icons.speed, '${speed.toStringAsFixed(0)} km/h'),
      _row(
          Icons.local_shipping,
          activeOrder != null
              ? 'Em entrega · #${activeOrder.substring(0, 6)}'
              : 'Disponível'),
    ];
  }

  List<Widget> _orderDetails() {
    final status = data['status'] as String? ?? '';
    final total = (data['total'] as num?)?.toDouble() ?? 0;
    final customer = data['customer_name'] as String? ?? 'Cliente';
    final pickup = data['pickup_address'] as String?;
    final drop = data['dropoff_address'] as String?;
    return [
      _row(Icons.flag, status),
      _row(Icons.person, customer),
      _row(Icons.euro, total.toStringAsFixed(2)),
      if (pickup != null) _row(Icons.store, pickup),
      if (drop != null) _row(Icons.location_on, drop),
    ];
  }

  Widget _row(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(icon, size: 16, color: AppColors.textSecondary),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          ],
        ),
      );
}
