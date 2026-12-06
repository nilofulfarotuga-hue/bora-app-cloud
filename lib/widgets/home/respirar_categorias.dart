// AS CATEGORIAS A RESPIRAR (nota-90 · B0.1, 05/12/2026) — só no visual v2.
//
// Pedido do Danilo (27/11/2026): as categorias da página inicial "a convidar
// o toque". No visual de sempre isso é a onda rara de `convite_categorias`
// (um pulinho, duas vezes, e acabou). No visual v2 passa a ser um RESPIRAR:
// muito mais discreto, mas que volta de tempos a tempos enquanto a pessoa
// está parada a olhar para a grelha.
//
//   · Cada mosaico cresce 1 → 1,025 → 1 e inclina-se meio grau, em 1,5 s,
//     com entrada e saída suaves. Não salta: enche e esvazia.
//   · Escalonado na diagonal: atraso = coluna × 90 ms + linha × 140 ms. Vê-se
//     uma aragem a atravessar a grelha, não quinze coisas a mexer à vez.
//   · Entre duas aragens, 6 s de descanso com o relógio PARADO (nenhum
//     fotograma é desenhado). No máximo 6 aragens por visita à página.
//
// Quando NÃO corre (bateria e respeito):
//   · "reduzir movimento" ou navegação acessível ligados no telemóvel;
//   · `home_convite_categorias = false` no painel (o mesmo interruptor da onda);
//   · a app em segundo plano, ou a página inicial tapada por outro ecrã
//     (o `TickerMode` do Flutter cala o relógio);
//   · a grelha fora de vista (a pessoa desceu a página): a aragem é saltada;
//   · o dedo no ecrã: a aragem em curso recolhe e só volta depois do descanso.
//     O mosaico fica sempre dentro do MESMO `Transform` (identidade quando
//     parado), para o toque que recolhe a aragem não se perder.
//
// Desempenho: UM `AnimationController` para a grelha; cada mosaico lê o seu
// intervalo dentro de um `Transform` com `RepaintBoundary` — a grelha não se
// reconstrói, só se repinta cada mosaico.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../services/assistant_service.dart';

/// Envolve a grelha de categorias e dá o relógio do respirar aos mosaicos.
class RespirarCategorias extends StatefulWidget {
  const RespirarCategorias({
    super.key,
    required this.colunas,
    required this.total,
    required this.child,
    this.ligado,
  });

  /// Colunas da grelha (4 na página inicial).
  final int colunas;

  /// Número de células da grelha.
  final int total;

  final Widget child;

  /// Interruptor do painel. Por omissão `AssistantFlags.conviteCategorias`
  /// (`platform_settings.home_convite_categorias`); trocável nos testes.
  final ValueListenable<bool>? ligado;

  static const Duration esperaInicial = Duration(milliseconds: 1800);
  static const Duration descanso = Duration(seconds: 6);
  static const Duration duracaoMosaico = Duration(milliseconds: 1500);
  static const int atrasoColunaMs = 90;
  static const int atrasoLinhaMs = 140;
  static const double escalaMaxima = 1.025;

  /// Inclinação máxima, em voltas (0,0015 volta ≈ 0,54°).
  static const double inclinacaoMaxima = 0.0015;
  static const int maximoDeAragens = 6;

  @override
  State<RespirarCategorias> createState() => _RespirarCategoriasState();
}

class _RespirarCategoriasState extends State<RespirarCategorias>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _relogio;
  Timer? _proxima;
  int _aragens = 0;
  bool _semMovimento = false;
  bool _emPrimeiroPlano = true;

  @override
  void initState() {
    super.initState();
    _relogio = AnimationController(vsync: this, duration: _duracaoTotal)
      ..addStatusListener(_aoMudarEstado);
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_aoPonteiro);
    _agendar(RespirarCategorias.esperaInicial);
  }

  Duration get _duracaoTotal {
    final linhas = (widget.total / widget.colunas).ceil();
    final maxColuna =
        (widget.total < widget.colunas ? widget.total : widget.colunas) - 1;
    final ms = (maxColuna < 0 ? 0 : maxColuna) *
            RespirarCategorias.atrasoColunaMs +
        (linhas - 1 < 0 ? 0 : linhas - 1) * RespirarCategorias.atrasoLinhaMs +
        RespirarCategorias.duracaoMosaico.inMilliseconds;
    return Duration(milliseconds: ms);
  }

  @override
  void didUpdateWidget(covariant RespirarCategorias old) {
    super.didUpdateWidget(old);
    if (old.total != widget.total || old.colunas != widget.colunas) {
      _relogio.duration = _duracaoTotal;
    }
  }

  bool get _acabou => _aragens >= RespirarCategorias.maximoDeAragens;

  void _agendar(Duration daquiA) {
    _proxima?.cancel();
    if (_acabou || !_emPrimeiroPlano) return;
    _proxima = Timer(daquiA, _aragem);
  }

  /// A grelha está (pelo menos em parte) dentro do ecrã?
  bool get _aVista {
    final caixa = context.findRenderObject();
    if (caixa is! RenderBox || !caixa.attached || !caixa.hasSize) return false;
    final topo = caixa.localToGlobal(Offset.zero).dy;
    final alturaEcra = MediaQuery.maybeSizeOf(context)?.height ?? 0;
    return topo + caixa.size.height > 0 && topo < alturaEcra;
  }

  void _aragem() {
    if (!mounted || _acabou) return;
    final ligado = (widget.ligado ?? AssistantFlags.conviteCategorias).value;
    if (!ligado || _semMovimento) return; // nunca nesta visita
    // Tapada por outro ecrã ou fora de vista: salta esta, tenta mais tarde
    // (um temporizador de 6 s não desenha nada).
    if (!TickerMode.valuesOf(context).enabled || !_aVista) {
      _agendar(RespirarCategorias.descanso);
      return;
    }
    _aragens++;
    _relogio.forward(from: 0);
  }

  void _aoMudarEstado(AnimationStatus estado) {
    if (estado == AnimationStatus.completed) {
      _relogio.value = 0;
      _agendar(RespirarCategorias.descanso);
    }
  }

  /// O dedo no ecrã: recolhe a aragem em curso; volta depois do descanso.
  void _aoPonteiro(PointerEvent e) {
    if (e is! PointerDownEvent &&
        e is! PointerScrollEvent &&
        e is! PointerPanZoomStartEvent) {
      return;
    }
    if (_relogio.isAnimating) {
      _relogio
        ..stop()
        ..value = 0;
    }
    _agendar(RespirarCategorias.descanso);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _emPrimeiroPlano = state == AppLifecycleState.resumed;
    if (_emPrimeiroPlano) {
      _agendar(RespirarCategorias.esperaInicial);
    } else {
      _proxima?.cancel();
      _relogio
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _proxima?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_aoPonteiro);
    WidgetsBinding.instance.removeObserver(this);
    _relogio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _semMovimento = MediaQuery.maybeDisableAnimationsOf(context) == true ||
        MediaQuery.maybeAccessibleNavigationOf(context) == true;
    if (_semMovimento && _relogio.isAnimating) {
      _relogio
        ..stop()
        ..value = 0;
    }
    return _RespirarEscopo(
      relogio: _relogio,
      colunas: widget.colunas,
      duracaoTotalMs: _duracaoTotal.inMilliseconds,
      child: widget.child,
    );
  }
}

class _RespirarEscopo extends InheritedWidget {
  const _RespirarEscopo({
    required this.relogio,
    required this.colunas,
    required this.duracaoTotalMs,
    required super.child,
  });

  final AnimationController relogio;
  final int colunas;
  final int duracaoTotalMs;

  @override
  bool updateShouldNotify(_RespirarEscopo old) =>
      old.relogio != relogio ||
      old.colunas != colunas ||
      old.duracaoTotalMs != duracaoTotalMs;
}

/// Um mosaico da grelha que respira. `indice` é a posição na grelha (0 = a
/// primeira célula). Fora de um [RespirarCategorias] devolve o filho tal qual.
class RespirarMosaico extends StatelessWidget {
  const RespirarMosaico({super.key, required this.indice, required this.child});

  final int indice;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final escopo = context.dependOnInheritedWidgetOfExactType<_RespirarEscopo>();
    if (escopo == null) return child;
    final coluna = indice % escopo.colunas;
    final linha = indice ~/ escopo.colunas;
    final atraso = coluna * RespirarCategorias.atrasoColunaMs +
        linha * RespirarCategorias.atrasoLinhaMs;
    final total = escopo.duracaoTotalMs.toDouble();
    final inicio = (atraso / total).clamp(0.0, 1.0);
    final fim =
        ((atraso + RespirarCategorias.duracaoMosaico.inMilliseconds) / total)
            .clamp(inicio, 1.0);
    // 0 → 1 → 0 dentro do intervalo deste mosaico, com entrada e saída suaves.
    final sopro = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOutSine)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeInOutSine)),
        weight: 55,
      ),
    ]).chain(CurveTween(curve: Interval(inicio, fim)));
    // drive() e não CurvedAnimation (ver convite_categorias: não acumula
    // ouvintes no relógio a cada build).
    final animado = escopo.relogio.drive(sopro);
    // Colunas pares inclinam para um lado, ímpares para o outro: balança.
    final lado = coluna.isEven ? 1.0 : -1.0;
    return RepaintBoundary(
      child: AnimatedBuilder(
        key: ValueKey('respirar-mosaico-$indice'),
        animation: animado,
        child: child,
        builder: (context, filho) {
          final v = animado.value;
          // SEMPRE o mesmo Transform, mesmo parado (matriz identidade): se a
          // árvore trocasse entre `filho` e `Transform(child: filho)` o
          // mosaico remontava a meio do toque e o toque perdia-se (o dedo
          // recolhe a aragem no mesmo instante em que carrega).
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..rotateZ(v *
                  lado *
                  RespirarCategorias.inclinacaoMaxima *
                  2 *
                  3.141592653589793)
              ..scaleByDouble(
                1 + v * (RespirarCategorias.escalaMaxima - 1),
                1 + v * (RespirarCategorias.escalaMaxima - 1),
                1,
                1,
              ),
            child: filho,
          );
        },
      ),
    );
  }
}
