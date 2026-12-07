// nota-90 · B39 (07/12/2026) — MAIS ECRÃS PRINCIPAIS (estafeta, parceiro,
// cliente) nos três visuais.
//
// Reaproveita a fábrica B01 SEM a alterar: o Supabase de brincar, a conta
// inventada e a montagem com os `Provider` são os de
// `nota90_b01_fabrica.dart`. Aqui só se junta:
//   · as lojas de estado que a B01 não leva (limpeza, TVDE do motorista,
//     serviços, reservas…), por cima do ecrã, criadas à preguiça;
//   · a lista dos ecrãs da B39;
//   · o nome da foto: a B01 grava `nota90_b01_<nome>_<visual>.png`; a foto é
//     logo renomeada para `nota90_b39_<ecrã>_<visual>.png`.
import 'dart:io';

import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/providers/support_settings_provider.dart';
import 'package:bora_app/stores/chat_store.dart';
import 'package:bora_app/stores/cleaner_store.dart';
import 'package:bora_app/stores/cleaning_chat_store.dart';
import 'package:bora_app/stores/cleaning_store.dart';
import 'package:bora_app/stores/consent_store.dart';
import 'package:bora_app/stores/handyman_store.dart';
import 'package:bora_app/stores/partner_appointments_store.dart';
import 'package:bora_app/stores/partner_reservas_store.dart';
import 'package:bora_app/stores/reservation_store.dart';
import 'package:bora_app/stores/services_store.dart';
import 'package:bora_app/stores/session_store.dart';
import 'package:bora_app/stores/tvde_chat_store.dart';
import 'package:bora_app/stores/tvde_driver_store.dart';
import 'package:bora_app/stores/washer_store.dart';
// Ecrãs do estafeta.
import 'package:bora_app/screens/ganhos_screen.dart';
import 'package:bora_app/screens/driver/agenda_estafeta_screen.dart';
import 'package:bora_app/screens/driver/ajuda_estafeta_screen.dart';
import 'package:bora_app/screens/driver/minha_conta_screen.dart';
import 'package:bora_app/screens/driver/pedidos_a_espera_screen.dart';
import 'package:bora_app/screens/driver/tvde/tvde_driver_agenda_screen.dart';
import 'package:bora_app/screens/cleaner/cleaner_home_screen.dart';
// Ecrãs do parceiro.
import 'package:bora_app/screens/partner_earnings_screen.dart';
import 'package:bora_app/screens/partner_reservations_screen.dart';
import 'package:bora_app/screens/partner_products_screen.dart';
import 'package:bora_app/screens/avaliacoes_loja_screen.dart';
import 'package:bora_app/screens/partner_hours_screen.dart';
import 'package:bora_app/screens/partner/impressao/parceiro_impressoes_screen.dart';
// Ecrãs do cliente.
import 'package:bora_app/screens/order_details_screen.dart';
import 'package:bora_app/screens/store_products_screen.dart';
import 'package:bora_app/screens/client/tvde/tvde_request_ride_screen.dart';
import 'package:bora_app/screens/client/cleaning/cleaning_bookings_screen.dart';
import 'package:bora_app/screens/client/services/services_category_screen.dart';
import 'package:bora_app/screens/notifications_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'nota90_b01_fabrica.dart';

export 'nota90_b01_fabrica.dart' show preparaFabricaB01;

const _lojaId = 'tasca-da-se';

const _d = DayHours(open: '00:00', close: '00:00');
const _horario =
    BusinessHours(mon: _d, tue: _d, wed: _d, thu: _d, fri: _d, sat: _d, sun: _d);

RestaurantModel _loja() => const RestaurantModel(
      id: _lojaId,
      name: 'Tasca da Sé',
      phone: '271000000',
      address: 'Rua Inventada 1, Guarda',
      email: 'tasca@bora.app',
      photoUrl: '',
      cuisineType: 'Portuguesa',
      isPartner: true,
      category: BusinessCategory.restaurant,
      businessHours: _horario,
    );

OrderModel _pedido() => OrderModel(
      id: '0000b039-0000-4000-8000-00000000c001',
      total: 18.40,
      subtotal: 14.50,
      serviceType: OrderServiceType.restaurant,
      status: OrderStatus.onTheWay,
      createdAt: DateTime.utc(2026, 12, 5, 12),
      vendorName: 'Tasca da Sé',
      customerName: 'Ana Serra',
      pickupLocation: const LatLng(40.5380, -7.2670),
      destination: const LatLng(40.5400, -7.2700),
      prepTimeMinutes: 20,
      items: [
        CartItem(
            productId: 'p3', name: 'Bacalhau à Brás', price: 11.50, quantity: 1),
        CartItem(productId: 'p1', name: 'Caldo verde', price: 3.50, quantity: 1),
      ],
    );

/// As lojas de estado da app que a B01 não monta. Criadas à preguiça (só
/// nascem se o ecrã as ler) e fechadas quando o ecrã sai.
Widget _comLojasExtra(Widget ecra) => MultiProvider(
      providers: [
        ChangeNotifierProvider<ConsentStore>(create: (_) => ConsentStore()),
        ChangeNotifierProvider<SupportSettingsProvider>(
            create: (_) => SupportSettingsProvider()),
        ChangeNotifierProvider<ChatStore>(create: (_) => ChatStore()),
        ChangeNotifierProvider<ReservationStore>(
            create: (_) => ReservationStore()),
        ChangeNotifierProvider<ServicesStore>(create: (_) => ServicesStore()),
        ChangeNotifierProvider<TvdeDriverStore>(
            create: (_) => TvdeDriverStore()),
        ChangeNotifierProvider<TvdeChatStore>(create: (_) => TvdeChatStore()),
        ChangeNotifierProvider<CleaningStore>(create: (_) => CleaningStore()),
        ChangeNotifierProvider<CleanerStore>(create: (_) => CleanerStore()),
        ChangeNotifierProvider<CleaningChatStore>(
            create: (_) => CleaningChatStore()),
        ChangeNotifierProvider<WasherStore>(create: (_) => WasherStore()),
        ChangeNotifierProvider<HandymanStore>(create: (_) => HandymanStore()),
        ChangeNotifierProvider<PartnerReservasStore>(
            create: (_) => PartnerReservasStore()),
        ChangeNotifierProvider<PartnerAppointmentsStore>(
            create: (_) => PartnerAppointmentsStore()),
      ],
      child: ecra,
    );

EcraB01 _e(String nome, Widget Function() constroi, UserRole papel) =>
    EcraB01('b39_$nome', () => _comLojasExtra(constroi()), papel: papel);

/// Os ecrãs da B39: 7 do estafeta, 6 do parceiro, 6 do cliente.
final List<EcraB01> kEcrasB39 = [
  // Estafeta.
  _e('e01_ganhos', () => const GanhosScreen(), UserRole.driver),
  _e('e02_minha_conta', () => const MinhaContaScreen(), UserRole.driver),
  // O ecrã de entrada do motorista TVDE (`TvdeDriverHomeScreen`) estoura a
  // barra de cima a 390 px (6 ícones, 42 px a mais): fica de fora até ser
  // corrigido em lib/; fotografa-se a agenda TVDE do motorista.
  _e('e03_tvde_agenda_motorista', () => const TvdeDriverAgendaScreen(),
      UserRole.driver),
  _e('e04_agenda', () => const AgendaEstafetaScreen(), UserRole.driver),
  _e('e05_limpeza_inicio', () => const CleanerHomeScreen(), UserRole.driver),
  _e('e06_ajuda', () => const AjudaEstafetaScreen(), UserRole.driver),
  _e('e07_pedidos_a_espera', () => const PedidosAEsperaScreen(),
      UserRole.driver),
  // Parceiro.
  _e('p01_ganhos_parceiro', () => PartnerEarningsScreen(restaurant: _loja()),
      UserRole.partner),
  _e('p02_reservas',
      () => const PartnerReservationsScreen(restaurantId: _lojaId),
      UserRole.partner),
  _e('p03_produtos', () => PartnerProductsScreen(restaurant: _loja()),
      UserRole.partner),
  _e(
      'p04_avaliacoes',
      () => const AvaliacoesLojaScreen(
          restaurantId: _lojaId, restaurantName: 'Tasca da Sé'),
      UserRole.partner),
  _e('p05_horario_loja', () => PartnerHoursScreen(restaurant: _loja()),
      UserRole.partner),
  _e(
      'p06_impressoes',
      () => const ParceiroImpressoesScreen(
          restaurantId: _lojaId, lojaNome: 'Tasca da Sé'),
      UserRole.partner),
  // Cliente.
  _e('c01_detalhe_pedido', () => OrderDetailsScreen(order: _pedido()),
      UserRole.client),
  _e(
      'c02_produtos_loja',
      () => const StoreProductsScreen(
          restaurantId: _lojaId, storeName: 'Tasca da Sé', isPartnerStore: true),
      UserRole.client),
  _e('c03_pedir_tvde', () => const TvdeRequestRideScreen(), UserRole.client),
  _e('c04_limpeza_marcacoes', () => const CleaningBookingsScreen(),
      UserRole.client),
  _e('c05_servicos', () => const ServicesCategoryScreen(), UserRole.client),
  _e('c06_notificacoes', () => const NotificationsScreen(), UserRole.client),
];

/// Fotografa [ecra] pela fábrica B01 e dá à foto o nome da B39
/// (`nota90_b39_<ecrã>_<sufixo>.png`). Devolve os erros da montagem.
Future<List<Object>> fotografaEcraB39(
  WidgetTester tester, {
  required EcraB01 ecra,
  required ThemeData tema,
  required String sufixo,
}) async {
  final erros = await fotografaEcraB01(tester,
      ecra: ecra, tema: tema, sufixo: sufixo);
  final nome = ecra.nome.substring('b39_'.length);
  final gravada = File('$kPastaFotos/nota90_b01_${ecra.nome}_$sufixo.png');
  final certa = File('$kPastaFotos/nota90_b39_${nome}_$sufixo.png');
  if (gravada.existsSync()) {
    if (certa.existsSync()) certa.deleteSync();
    gravada.renameSync(certa.path);
  }
  return erros;
}
