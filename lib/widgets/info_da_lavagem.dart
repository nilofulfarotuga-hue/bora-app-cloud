import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/bora_tema.dart';
import '../models/carwash_models.dart';
import 'botao_rota.dart';

String _duas(int n) => n.toString().padLeft(2, '0');
String _hora(DateTime d) => '${_duas(d.hour)}:${_duas(d.minute)}';
String _euros(int cents) =>
    '${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} €';

/// Quando é a lavagem, em palavras: agora (com a hora a que tem de chegar)
/// ou dia e hora marcados.
String quandoDaLavagem(CarwashBooking b) {
  if (b.whenMode == 'now') {
    final eta = b.etaAt;
    return eta == null
        ? 'É para agora · pedida às ${_hora(b.createdAt)}'
        : 'É para agora · chegar até às ${_hora(eta)}';
  }
  final d = b.scheduledAt;
  return 'Marcada para ${_duas(d.day)}/${_duas(d.month)} às ${_hora(d)}';
}

/// O que o lavador faz com o dinheiro: cobrar em mão ou não cobrar nada.
String pagamentoDaLavagem(CarwashBooking b) {
  if (b.paymentMethod == 'cash') {
    return 'Receber ${_euros(b.totalCents)} em dinheiro';
  }
  if (b.paymentStatus == 'held' || b.paymentStatus == 'released') {
    return 'Já pago na app (${_euros(b.totalCents)}) · não cobrar';
  }
  return 'Pagamento na app por confirmar (${_euros(b.totalCents)})';
}

/// Tudo o que quem vai lavar precisa de saber, à vista no cartão.
class InfoDaLavagem extends StatefulWidget {
  const InfoDaLavagem({super.key, required this.booking});

  final CarwashBooking booking;

  @override
  State<InfoDaLavagem> createState() => _InfoDaLavagemState();
}

class _InfoDaLavagemState extends State<InfoDaLavagem> {
  String _cliente = '';

  @override
  void initState() {
    super.initState();
    _lerCliente();
  }

  @override
  void didUpdateWidget(InfoDaLavagem old) {
    super.didUpdateWidget(old);
    if (old.booking.id != widget.booking.id ||
        old.booking.status != widget.booking.status) {
      _lerCliente();
    }
  }

  /// O servidor só dá o nome ao lavador atribuído; na oferta fica vazio.
  Future<void> _lerCliente() async {
    final id = widget.booking.id;
    try {
      final r = await Supabase.instance.client
          .rpc('carwash_contacto_cliente', params: {'p_booking_id': id});
      if (!mounted || widget.booking.id != id || r is! Map) return;
      setState(() => _cliente = (r['name'] ?? '').toString());
    } catch (e) {
      debugPrint('InfoDaLavagem.cliente => $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final carro = [b.carMakeModel, b.carColor, b.plate]
        .where((t) => t.trim().isNotEmpty)
        .join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _linha(context, Icons.schedule, quandoDaLavagem(b), forte: true),
        if (_cliente.isNotEmpty)
          _linha(context, Icons.person_outline, _cliente),
        if (b.clientPhone.isNotEmpty)
          _linha(context, Icons.phone_outlined, b.clientPhone),
        _linha(context, Icons.directions_car_outlined, carro),
        Row(
          children: [
            Expanded(
                child: _linha(context, Icons.place_outlined, b.addressLine)),
            BotaoRota(
                morada: b.addressLine, lat: b.lat, lng: b.lng, compacto: true),
          ],
        ),
        if (b.pickupNotes.isNotEmpty)
          _linha(context, Icons.vpn_key_outlined, b.pickupNotes),
        if (b.notes.isNotEmpty)
          _linha(context, Icons.notes_outlined, b.notes),
        _linha(context, Icons.euro, pagamentoDaLavagem(b), forte: true),
      ],
    );
  }

  Widget _linha(BuildContext context, IconData icone, String texto,
          {bool forte = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icone, size: 16, color: context.tema.textoSuave),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                texto,
                style: TextStyle(
                  color: forte
                      ? context.tema.texto
                      : context.tema.textoSecundario,
                  fontWeight: forte ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      );
}
