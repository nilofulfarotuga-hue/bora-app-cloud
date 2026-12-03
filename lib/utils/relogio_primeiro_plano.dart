import 'dart:async';

import 'package:flutter/widgets.dart';

/// Relógio que só anda com a app à frente (03/12/2026, missão
/// app-leve-sem-fechar, Bloco 5).
///
/// PORQUÊ: o carrossel da home (6 s), o sino (30 s), o atalho do trabalho em
/// curso e a barra do pedido continuavam a correr com a app em segundo plano
/// — no Android o processo fica vivo e cada tique acorda o telemóvel (e alguns
/// vão à rede). Aqui o `Timer.periodic` pára quando a app sai do ecrã e volta
/// a andar quando ela volta (com um tique logo, se [tiqueAoVoltar]).
class RelogioPrimeiroPlano {
  RelogioPrimeiroPlano(
    this.periodo,
    this.tique, {
    this.tiqueAoVoltar = false,
  }) {
    _ouvinte = AppLifecycleListener(onResume: _aoVoltar, onHide: _parar);
    if (appEmPrimeiroPlano) _ligar();
  }

  final Duration periodo;
  final VoidCallback tique;
  final bool tiqueAoVoltar;

  late final AppLifecycleListener _ouvinte;
  Timer? _timer;
  bool _cancelado = false;

  /// A app está à frente (ou ainda não se sabe — arranque e testes).
  static bool get appEmPrimeiroPlano {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  /// Está a contar (só quando a app está à frente).
  bool get aAndar => _timer != null;

  void _ligar() {
    _timer?.cancel();
    _timer = Timer.periodic(periodo, (_) => tique());
  }

  void _aoVoltar() {
    if (_cancelado) return;
    _ligar();
    if (tiqueAoVoltar) tique();
  }

  void _parar() {
    _timer?.cancel();
    _timer = null;
  }

  void cancel() {
    _cancelado = true;
    _parar();
    _ouvinte.dispose();
  }
}

/// O ecrã deste [context] é o de cima (não está tapado por outro)?
/// Para não fazer trabalho num ecrã que ninguém está a ver.
bool ecraVisivel(BuildContext context) =>
    ModalRoute.of(context)?.isCurrent ?? true;
