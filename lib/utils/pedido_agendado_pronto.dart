/// Pedido agendado: a hora marcada é a CHEGADA AO CLIENTE e a loja tem de o ter
/// PRONTO antes (regra do Danilo, 03/12/2026 15:59, missão
/// pedido-agendado-pronto-2026-12-03; caso Boom! Burger #57D2CFDB).
///
///   PRONTO = hora marcada − viagem loja→cliente − 10 min de margem,
///            arredondado aos 5 min mais próximos.
///   viagem = distância/30 km/h (mínimo 3, máximo 60 min; 10 min sem distância).
///   O estafeta é chamado 5 min antes da hora de pronto (27/12/2026; eram 15).
///   A loja só é chamada a aceitar 60 min antes da hora marcada (27/12/2026):
///   até lá o pedido fica guardado, sem tocar.
///   Se a loja prometeu uma hora (`ready_at_promised`), essa manda.
///
/// A conta que manda está no servidor (`pedido_agendado_pronto_em`); esta é a
/// mesma, para a app mostrar a hora logo e quando o servidor não responde.
library;

import 'hora_lisboa.dart';

/// Margem entre ter pronto e a viagem até ao cliente
/// (`pedido_agendado_pronto_margem_min`, 10 de origem).
const int kMargemProntoAgendadoMin = 10;

/// Minutos antes da hora de pronto em que o estafeta é chamado
/// (`dispatch_antecedencia_pronto_agendado_minutos`, 5 desde 27/12/2026).
const int kChamarAntesDoProntoMin = 5;

/// Minutos antes da hora marcada em que o pedido guardado toca na loja
/// (`pedido_agendado_tocar_loja_minutos`, 60 de origem).
const int kTocarLojaAntesMin = 60;

/// Hora em que a loja é chamada a aceitar um pedido agendado. A mesma conta do
/// servidor (`_pedido_agendado_toca_em`).
DateTime tocaNaLojaEm(DateTime scheduledFor,
        {int antesMin = kTocarLojaAntesMin}) =>
    scheduledFor.subtract(Duration(minutes: antesMin));

/// Minutos de viagem loja→cliente: km/30*60, mínimo 3, máximo 60; 10 sem
/// distância. Conta em metros inteiros para não errar o arredondamento
/// (2,0 km dá 4 min certos).
int viagemLojaClienteMinutos(double? km) {
  if (km == null || km.isNaN || km <= 0) return 10;
  final metros = (km * 1000).round();
  // ceil(metros * 2 / 1000) sem vírgulas: 30 km/h = 1 km a cada 2 min.
  final minutos = (metros * 2 + 999) ~/ 1000;
  return minutos.clamp(3, 60);
}

/// Hora em que a loja tem de ter o pedido PRONTO; null sem hora marcada.
DateTime? horaProntoAgendado({
  required DateTime? scheduledFor,
  double? distanciaKm,
  DateTime? readyAtPromised,
  int margemMin = kMargemProntoAgendadoMin,
}) {
  if (scheduledFor == null) return null;
  if (readyAtPromised != null) return readyAtPromised;
  final bruto = scheduledFor.toUtc().subtract(Duration(
      minutes: viagemLojaClienteMinutos(distanciaKm) +
          (margemMin < 0 ? 0 : margemMin)));
  // Aos 5 min mais próximos (metade sobe, como o round do servidor).
  const passo = 300; // segundos
  final seg = bruto.millisecondsSinceEpoch ~/ 1000;
  final resto = seg % passo;
  final arredondado = resto * 2 >= passo ? seg - resto + passo : seg - resto;
  return DateTime.fromMillisecondsSinceEpoch(arredondado * 1000, isUtc: true);
}

/// Hora em que o estafeta é chamado: 5 min antes da hora de pronto.
DateTime chamarEstafetaAgendado(DateTime pronto,
        {int antesMin = kChamarAntesDoProntoMin}) =>
    pronto.subtract(Duration(minutes: antesMin));

/// true enquanto ainda é cedo para a loja chamar o estafeta num pedido
/// agendado (26/12/2026, caso Mileu 9dfa9684). A mesma regra do servidor
/// (`partner_mark_ready` responde `pedido_agendado`). Sem hora marcada: false.
bool cedoParaChamarEstafeta({
  required DateTime? scheduledFor,
  double? distanciaKm,
  DateTime? readyAtPromised,
  required DateTime agora,
}) {
  final pronto = horaProntoAgendado(
    scheduledFor: scheduledFor,
    distanciaKm: distanciaKm,
    readyAtPromised: readyAtPromised,
  );
  if (pronto == null) return false;
  return agora.isBefore(chamarEstafetaAgendado(pronto));
}

String _hhmm(DateTime instante) {
  final l = horaLisboa(instante);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(l.hour)}:${dd(l.minute)}';
}

/// "20:00" e "19:45" (hora de Lisboa) para os textos com `.trArgs`.
({String entrega, String pronto}) horasAgendadoLisboa(
        DateTime entrega, DateTime pronto) =>
    (entrega: _hhmm(entrega), pronto: _hhmm(pronto));
