import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/carwash_models.dart';
import '../models/cleaning_models.dart';
import '../stores/carwash_store.dart';
import '../stores/casa_store.dart';
import '../stores/servicos_acabados_store.dart';
import 'casa_aviso_destino.dart';
import 'cleaner/cleaner_home_screen.dart';
import 'client/avaliar_servico_screen.dart';
import 'client/carwash/carwash_tracking_screen.dart';
import 'client/casa/casa_pedido_screen.dart';
import 'client/cleaning/cleaning_tracking_screen.dart';
import 'client/services/my_appointments_screen.dart';
import 'washer/washer_home_screen.dart';

/// Tocar num aviso (no telemóvel ou no sino) abre o serviço certo, do lado
/// certo: o CLIENTE vai ao acompanhamento dele, onde estão as mensagens e o
/// telefone; o profissional vai à casa do papel dele.
///
/// Cicatriz (23/12/2026): a cliente da Casa recebeu "Nova mensagem", tocou no
/// sino e nada abriu — o sino só sabia procurar em `orders`. Na limpeza e na
/// lavagem o aviso levava o cliente ao ecrã do profissional.
///
/// CATEGORIA NOVA = mais um caso aqui (PADRAO_BORA 1.30).
String? categoriaDoAviso(String? kind) {
  final k = kind ?? '';
  if (k.startsWith('casa_')) return 'casa';
  if (k.startsWith('cleaning_')) return 'limpeza';
  if (k.startsWith('carwash_')) return 'lavagem';
  if (k.startsWith('appointment')) return 'marcacao';
  return null;
}

/// Abre a partir do push (gancho único do `main.dart`). Nunca fica sem efeito:
/// se não for do cliente, abre a casa do profissional.
Future<void> abrirServicoDoPush(
    BuildContext context, String categoria, String id) async {
  final nav = Navigator.of(context);
  if (categoria == 'casa') {
    final acabados = context.read<ServicosAcabadosStore?>();
    await abrirCasaPeloAviso(context, id);
    // Só traz pedidos do CLIENTE: ao profissional nunca abre estrelas.
    if (acabados != null) await _pedirNota(nav, acabados, categoria, id);
    return;
  }
  final aberto =
      await abrirServicoDoCliente(context, categoria, id, pedirNota: true);
  if (aberto || !nav.mounted) return;
  unawaited(nav.push(MaterialPageRoute<void>(
      builder: (_) => categoria == 'limpeza'
          ? const CleanerHomeScreen()
          : const WasherHomeScreen())));
}

/// Abre a partir do sino. [categoria] nula = o tipo do aviso não o diz:
/// procura o id em cada categoria. Devolve false se não é nenhum serviço.
Future<bool> abrirServicoDoSino(
    BuildContext context, String? categoria, String id) async {
  if (categoria == 'marcacao') {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const MyAppointmentsScreen()));
    return true;
  }
  if (id.isEmpty) return false;
  if (categoria != null) {
    await abrirServicoDoPush(context, categoria, id);
    return true;
  }
  for (final c in const ['casa', 'limpeza', 'lavagem']) {
    if (!context.mounted) return true;
    if (await abrirServicoDoCliente(context, c, id, pedirNota: true)) {
      return true;
    }
  }
  return false;
}

/// Abre o acompanhamento do CLIENTE. false = não existe ou não é dele.
/// [pedirNota]: vindo de um aviso, com o serviço acabado e por avaliar, abre
/// também as estrelas por cima (25/12/2026).
Future<bool> abrirServicoDoCliente(
    BuildContext context, String categoria, String id,
    {bool pedirNota = false}) async {
  if (id.isEmpty) return false;
  if (categoria == 'marcacao') {
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const MyAppointmentsScreen())));
    return true;
  }
  final nav = Navigator.of(context);
  final acabados = context.read<ServicosAcabadosStore?>();
  Widget? destino;
  try {
    if (categoria == 'casa') {
      final p = await context.read<CasaStore>().pedido(id);
      if (p != null && p.cliente == null) destino = CasaPedidoScreen(pedido: p);
    } else {
      final sb = Supabase.instance.client;
      final uid = sb.auth.currentUser?.id;
      if (uid == null) return false;
      final lavagem = categoria == 'lavagem';
      final carwash = lavagem ? context.read<CarwashStore>() : null;
      final linha = await sb
          .from(lavagem ? 'carwash_bookings' : 'cleaning_bookings')
          .select(lavagem ? kCarwashColunasCliente : '*')
          .eq('id', id)
          .eq('client_user_id', uid)
          .maybeSingle()
          .timeout(const Duration(seconds: 5));
      if (linha == null) return false;
      if (carwash != null) {
        carwash.trackBooking(CarwashBooking.fromSupabase(linha));
        destino = const CarwashTrackingScreen();
      } else {
        destino =
            CleaningTrackingScreen(booking: CleaningBooking.fromSupabase(linha));
      }
    }
  } catch (e) {
    debugPrint('abrirServicoDoCliente($categoria) => $e');
  }
  if (destino == null || !nav.mounted) return false;
  final ecra = destino;
  unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => ecra)));
  if (pedirNota && acabados != null) {
    unawaited(_pedirNota(nav, acabados, categoria, id));
  }
  return true;
}

Future<void> _pedirNota(NavigatorState nav, ServicosAcabadosStore acabados,
    String categoria, String id) async {
  await acabados.carregar();
  if (!nav.mounted) return;
  for (final s in acabados.porAvaliar) {
    if (s.categoria != categoria || s.id != id) continue;
    await AvaliarServicoScreen.abrir(nav.context,
        categoria: categoria,
        id: id,
        profissional: s.profissional,
        porConfirmar: s.porConfirmar);
    return;
  }
}
