import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/carwash_models.dart';
import '../models/cleaning_models.dart';
import '../stores/carwash_store.dart';
import '../stores/casa_store.dart';
import 'casa_aviso_destino.dart';
import 'cleaner/cleaner_home_screen.dart';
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
  if (categoria == 'casa') return abrirCasaPeloAviso(context, id);
  final aberto = await abrirServicoDoCliente(context, categoria, id);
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
    if (await abrirServicoDoCliente(context, c, id)) return true;
  }
  return false;
}

/// Abre o acompanhamento do CLIENTE. false = não existe ou não é dele.
Future<bool> abrirServicoDoCliente(
    BuildContext context, String categoria, String id) async {
  if (id.isEmpty) return false;
  final nav = Navigator.of(context);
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
  return true;
}
