import 'package:flutter/foundation.dart';

import '../models/inicio_vivo.dart';
import '../services/inicio_vivo_service.dart';
import '../services/interruptores_app.dart';
import '../utils/hora_lisboa.dart';
import '../utils/inicio_vivo.dart';

typedef LerInterruptorInicio = Future<bool> Function(String chave);
typedef LerEstadoInicioVivo = Future<EstadoInicioVivo> Function();
typedef LerParaTi = Future<ParaTi> Function();

/// Estado da página inicial viva (nota-90-2026-12-05 · B10).
///
/// Junta os quatro interruptores do painel, o tempo e os eventos de hoje e o
/// "Para ti", e pergunta à função pura [oQueMostrarAgora] o que a página
/// mostra. Com `feature_inicio_vivo` desligado (ou enquanto o servidor não
/// responde) devolve [ordemDeSempre]: a página fica exatamente como era.
///
/// Cada leitura falha sozinha: sem tempo, sem eventos ou sem "Para ti" a
/// página funciona na mesma, só sem essa parte.
class InicioVivoStore extends ChangeNotifier {
  InicioVivoStore({
    DateTime Function()? relogio,
    LerInterruptorInicio? interruptor,
    bool Function(String chave)? interruptorAgora,
    LerEstadoInicioVivo? lerEstado,
    LerParaTi? lerParaTi,
  })  : _relogio = relogio ?? _relogioDeLisboa,
        _interruptor = interruptor ?? InterruptoresApp.instance.ligado,
        _lerEstado = lerEstado ?? const InicioVivoService().estado,
        _lerParaTi = lerParaTi ?? const InicioVivoService().paraTi {
    // Primeiro desenho sem piscar: o último valor conhecido do interruptor.
    _ligado = (interruptorAgora ?? InterruptoresApp.instance.ligadoAgora)(
        InterruptoresApp.inicioVivo);
  }

  static DateTime _relogioDeLisboa() => horaLisboa(DateTime.now());

  final DateTime Function() _relogio;
  final LerInterruptorInicio _interruptor;
  final LerEstadoInicioVivo _lerEstado;
  final LerParaTi _lerParaTi;

  bool _ligado = false;
  bool _tempoLigado = true;
  bool _eventosLigado = true;
  bool _paraTiLigado = true;
  EstadoInicioVivo _estado = EstadoInicioVivo.vazio;
  ParaTi _paraTi = ParaTi.vazio;
  String? _sessaoDoParaTi;
  bool _fechado = false;

  /// `feature_inicio_vivo` ligado no painel.
  bool get ligado => _ligado;

  /// O relógio de Lisboa (injetável nos testes).
  DateTime get agora => _relogio();

  FaixaHoraria get faixa => faixaDaHora(agora);

  /// O tempo na Guarda; `null` sem valor ou com o tempo desligado no painel.
  TempoGuarda? get tempo => _tempoLigado ? _estado.tempo : null;

  LimitesDoTempo get limites => _estado.limites;

  /// O evento de hoje; `null` sem evento ou com os eventos desligados.
  EventoInicio? get evento => _eventosLigado && _estado.eventos.isNotEmpty
      ? _estado.eventos.first
      : null;

  ParaTi get paraTi => _paraTiLigado ? _paraTi : ParaTi.vazio;

  /// A sugestão do tempo para agora (`null` quando o tempo não puxa nada).
  CartaoInicio? get cartaoDoTempo => sugestaoDoTempo(tempo, limites: limites);

  String saudacao({String? nome}) => saudacaoDaHora(agora, nome: nome);

  /// As secções a mostrar agora, por ordem. [temHabituais]: a pessoa tem
  /// pedidos entregues para "Os meus habituais".
  List<SeccaoInicio> seccoes({required bool temHabituais}) {
    if (!_ligado) return ordemDeSempre;
    return oQueMostrarAgora(
      faixa: faixa,
      temPedidos: temHabituais || !paraTi.semNada,
      tempo: puxaoDoTempo(estadoDoTempo(tempo, limites: limites)),
      temEvento: evento != null,
      paraTiLigado: _paraTiLigado,
    );
  }

  /// Lê os interruptores e, com a página viva ligada, o tempo, os eventos e o
  /// "Para ti" ([sessao] = id de quem tem sessão; `null` para o visitante).
  Future<void> carregar({String? sessao}) async {
    _ligado = await _interruptor(InterruptoresApp.inicioVivo);
    if (!_ligado) {
      _avisar();
      return;
    }
    final lidos = await Future.wait([
      _interruptor(InterruptoresApp.inicioVivoTempo),
      _interruptor(InterruptoresApp.inicioVivoEventos),
      _interruptor(InterruptoresApp.inicioVivoParaTi),
    ]);
    _tempoLigado = lidos[0];
    _eventosLigado = lidos[1];
    _paraTiLigado = lidos[2];
    _avisar();
    await Future.wait([_carregarEstado(), _carregarParaTi(sessao)]);
  }

  Future<void> _carregarEstado() async {
    try {
      _estado = await _lerEstado();
    } catch (e) {
      debugPrint('[InicioVivo] estado falhou, a página segue sem tempo nem eventos: $e');
    }
    _avisar();
  }

  Future<void> _carregarParaTi(String? sessao) async {
    if (sessao == null || sessao.isEmpty || !_paraTiLigado) {
      _paraTi = ParaTi.vazio;
      _sessaoDoParaTi = null;
      _avisar();
      return;
    }
    // Outra conta entrou: o "Para ti" da anterior não pode ficar à vista.
    if (_sessaoDoParaTi != sessao) _paraTi = ParaTi.vazio;
    _sessaoDoParaTi = sessao;
    try {
      final lido = await _lerParaTi();
      // A conta mudou enquanto se lia: a resposta é da anterior, deita-se fora.
      if (_sessaoDoParaTi != sessao) return;
      _paraTi = lido;
    } catch (e) {
      debugPrint('[InicioVivo] para ti falhou, a página segue sem essa parte: $e');
    }
    _avisar();
  }

  void _avisar() {
    if (!_fechado) notifyListeners();
  }

  @override
  void dispose() {
    _fechado = true;
    super.dispose();
  }
}
