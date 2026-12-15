import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../stores/casa_store.dart';
import '../stores/handyman_store.dart';
import 'client/casa/casa_pedido_screen.dart';
import 'handyman/handyman_home_screen.dart';
import 'handyman/handyman_orcamento_screen.dart';
import 'handyman/handyman_trabalho_screen.dart';

/// Toque num aviso `casa_status` / `casa_offer` (bookingId = id do pedido):
/// abre o ecrã do pedido do LADO de quem tocou. O servidor decide quem é quem:
/// `casa_pedido` devolve a vista do cliente (sem `cliente`) ou a do
/// profissional (com `cliente`); o convidado a orçar, que ainda não é o
/// profissional do pedido, abre o convite. Sem id ou sem resposta, cai no
/// ecrã de antes (a casa do profissional) — o toque nunca fica sem efeito.
Future<void> abrirCasaPeloAviso(BuildContext context, String pedidoId) async {
  final nav = Navigator.of(context);
  if (pedidoId.isEmpty) {
    unawaited(nav.push(MaterialPageRoute<void>(
        builder: (_) => const HandymanHomeScreen())));
    return;
  }
  final cs = context.read<CasaStore>();
  final hs = context.read<HandymanStore>();
  final pedido = await cs.pedido(pedidoId);
  Widget destino;
  if (pedido != null && pedido.cliente == null) {
    // Vista do cliente: o acompanhamento, que tem o chat.
    destino = CasaPedidoScreen(pedido: pedido);
  } else if (pedido != null) {
    destino = HandymanTrabalhoScreen(pedidoId: pedidoId, inicial: pedido);
  } else {
    await hs.loadOffers();
    final oferta = hs.ofertaPorId(pedidoId);
    destino = (oferta != null && oferta.convite)
        ? HandymanOrcamentoScreen(oferta: oferta)
        : const HandymanHomeScreen();
  }
  if (!nav.mounted) return;
  unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => destino)));
}
