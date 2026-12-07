/// [servidor-leve · 07/12/2026] Travão da posição do estafeta — matemática
/// PURA (sem Flutter, sem rede, sem relógio escondido).
///
/// **A cicatriz:** `driver_locations` tinha ~170 mil escritas e está na
/// publicação do tempo real; cada escrita passa pelo tempo real do servidor
/// Micro (60 ligações). Um estafeta PARADO num semáforo ou à porta do
/// restaurante continuava a escrever a mesma posição de 5 em 5 s.
///
/// Regra (padrão Uber/Glovo, igual à do servidor em `driver_update_location`
/// desde a migração `20261207054501_posicao_estafeta_menos_escritas`):
///  - nunca mais do que uma escrita a cada [intervaloMinimo] (5 s);
///  - dentro de [sinalDeVida] (24 s) só escreve se andou mais do que
///    [metrosMinimos] (15 m);
///  - passado o [sinalDeVida] escreve sempre, mesmo parado — é o que mantém o
///    estafeta "fresco" para o matching e para a presença (90 s);
///  - a primeira posição escreve sempre.
library;

import 'package:latlong2/latlong.dart';

class TravaoPosicao {
  TravaoPosicao({
    this.intervaloMinimo = const Duration(seconds: 5),
    this.metrosMinimos = 15,
    this.sinalDeVida = const Duration(seconds: 24),
  });

  final Duration intervaloMinimo;
  final double metrosMinimos;
  final Duration sinalDeVida;

  DateTime? _ultimaEm;
  LatLng? _ultimoPonto;

  DateTime? get ultimaEm => _ultimaEm;

  /// Decide sem gravar nada. Pura.
  static bool deveEnviar({
    required DateTime? ultimaEm,
    required LatLng? ultimoPonto,
    required DateTime agora,
    required LatLng ponto,
    Duration intervaloMinimo = const Duration(seconds: 5),
    double metrosMinimos = 15,
    Duration sinalDeVida = const Duration(seconds: 24),
  }) {
    if (ultimaEm == null || ultimoPonto == null) return true;
    final passou = agora.difference(ultimaEm);
    if (passou < intervaloMinimo) return false;
    if (passou >= sinalDeVida) return true;
    final metros = const Distance().as(LengthUnit.Meter, ultimoPonto, ponto);
    return metros > metrosMinimos;
  }

  /// `true` quando esta posição deve ir ao servidor. Não grava: chamar
  /// [marcarEnviada] depois de o envio ter corrido bem.
  bool pode(LatLng ponto, {DateTime? agora}) => deveEnviar(
        ultimaEm: _ultimaEm,
        ultimoPonto: _ultimoPonto,
        agora: agora ?? DateTime.now(),
        ponto: ponto,
        intervaloMinimo: intervaloMinimo,
        metrosMinimos: metrosMinimos,
        sinalDeVida: sinalDeVida,
      );

  void marcarEnviada(LatLng ponto, {DateTime? agora}) {
    _ultimaEm = agora ?? DateTime.now();
    _ultimoPonto = ponto;
  }

  /// Esquece a última (ex.: ao ficar offline, a próxima escreve sempre).
  void esquecer() {
    _ultimaEm = null;
    _ultimoPonto = null;
  }
}
