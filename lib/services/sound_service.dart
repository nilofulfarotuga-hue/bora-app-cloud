import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

import 'incoming_job_alert.dart' show SomBora;

// Quem importa o serviço de som recebe também a lista dos sons.
export 'incoming_job_alert.dart' show SomBora;

/// Plays a looping alert tone until explicitly stopped.
/// Safe to call [playLoop] multiple times — idempotent while already playing.
///
/// Android/iOS: each instance uses a unique AudioPlayer so that multiple
/// SoundService instances (e.g. NotificationService + DriverHomeScreen) cannot
/// share state and override each other's release mode or interrupt each
/// other's playback.
///
/// [Web 07/10/2026] No navegador é ao contrário: todas as instâncias partilham
/// UM leitor. O Safari (iPhone e Mac) só deixa um elemento `<audio>` tocar
/// depois de esse MESMO elemento ter sido tocado dentro de um gesto do
/// utilizador — o desbloqueio é por leitor, não por página. Com um leitor por
/// instância, o painel do parceiro (`partner_dashboard_screen.dart`) e a oferta
/// TVDE (`tvde_offer_screen.dart`) criavam o seu leitor já depois do toque e
/// ficavam mudos; só o ecrã do estafeta tocava, porque chamava
/// [desbloquearAudioAposToque] no botão "Ficar online". Agora o leitor
/// partilhado é desbloqueado no PRIMEIRO toque em qualquer sítio da página
/// ([instalarDesbloqueioWeb], chamado no arranque) e serve toda a gente.
class SoundService {
  /// Leitor único da web (ver nota da classe). Nunca se chama `dispose` nele.
  static AudioPlayer? _leitorPartilhadoWeb;

  static AudioPlayer get _leitorWeb => _leitorPartilhadoWeb ??= AudioPlayer();

  /// [Sons do Bora 05/12/2026] Na web há também um leitor por SOM. Trocar o
  /// ficheiro de um leitor deita o elemento `<audio>` fora e cria outro
  /// (audioplayers_web, `setUrl` → `recreateNode`), que no Safari nasce por
  /// desbloquear. Por isso cada som tem o seu elemento, tocado em silêncio no
  /// primeiro toque na página, e nunca mais muda de ficheiro. Se um som ainda
  /// não estiver desbloqueado, toca-se o alerta antigo no leitor de sempre.
  static final Map<SomBora, AudioPlayer> _leitoresWebPorSom =
      <SomBora, AudioPlayer>{};
  static final Set<SomBora> _sonsWebDesbloqueados = <SomBora>{};

  static const String _ficheiroAntigo = 'sounds/bora_alert.wav';

  /// Na web o leitor é partilhado; nos telemóveis cada instância tem o seu.
  final bool _partilhado;
  final AudioPlayer _player;
  final List<StreamSubscription<dynamic>> _subs = [];
  final Set<AudioPlayer> _ouvidos = <AudioPlayer>{};
  AudioPlayer? _ativo;
  bool _isPlaying = false;

  bool get isPlaying => _isPlaying;

  /// Testes: `true` quando esta instância usa o leitor partilhado da web.
  @visibleForTesting
  bool get usaLeitorPartilhado => _partilhado;

  SoundService({bool? partilharLeitor})
      : _partilhado = partilharLeitor ?? kIsWeb,
        _player = (partilharLeitor ?? kIsWeb) ? _leitorWeb : AudioPlayer() {
    _ouvir(_player);
  }

  /// Liga esta instância aos eventos de [leitor] (uma vez por leitor).
  void _ouvir(AudioPlayer leitor) {
    if (!_ouvidos.add(leitor)) return;
    // Reset flag when the player stops naturally (e.g. end of single-shot).
    _subs.add(leitor.onPlayerComplete.listen((_) {
      if (!identical(_ativo ?? _player, leitor)) return;
      _isPlaying = false;
      debugPrint('SoundService: player completed naturally');
    }, onError: _onPlayerError));
    // Reset flag on any external stop (audio focus lost, phone call, background).
    // Without this, _isPlaying stays true after interruption and the next
    // playLoop() call returns early, silently missing the alert.
    _subs.add(leitor.onPlayerStateChanged.listen((state) {
      if (!identical(_ativo ?? _player, leitor)) return;
      if (state == PlayerState.stopped || state == PlayerState.completed) {
        if (_isPlaying) {
          _isPlaying = false;
          debugPrint('SoundService: player stopped externally — flag reset');
        }
      }
    }, onError: _onPlayerError));
  }

  /// O leitor e o ficheiro para tocar [som]. Telemóvel: o leitor da instância
  /// toca qualquer ficheiro. Web: o leitor desse som, se já foi desbloqueado;
  /// senão o leitor de sempre com o alerta antigo (nunca fica mudo).
  ({AudioPlayer leitor, String ficheiro}) _oQueTocar(SomBora? som) {
    if (som == null) return (leitor: _player, ficheiro: _ficheiroAntigo);
    if (!_partilhado) return (leitor: _player, ficheiro: som.mp3);
    final doSom = _leitoresWebPorSom[som];
    if (doSom == null || !_sonsWebDesbloqueados.contains(som)) {
      return (leitor: _player, ficheiro: _ficheiroAntigo);
    }
    _ouvir(doSom);
    return (leitor: doSom, ficheiro: som.mp3);
  }

  /// Testes: o ficheiro que [som] tocaria agora nesta instância.
  @visibleForTesting
  String ficheiroPara(SomBora? som) => _oQueTocar(som).ficheiro;

  /// Testes: marca [som] como desbloqueado na web (sem navegador).
  @visibleForTesting
  static void marcarSomWebDesbloqueado(SomBora som, {AudioPlayer? leitor}) {
    if (leitor != null) _leitoresWebPorSom[som] = leitor;
    _sonsWebDesbloqueados.add(som);
  }

  /// Testes: esquece os desbloqueios da web.
  @visibleForTesting
  static void esquecerSonsWeb() {
    _leitoresWebPorSom.clear();
    _sonsWebDesbloqueados.clear();
  }

  /// Modo de fim de um toque único. Na web NUNCA `release`: libertar deita o
  /// elemento `<audio>` fora e o seguinte nasce por desbloquear (Safari).
  ReleaseMode get _modoToqueUnico =>
      _partilhado ? ReleaseMode.stop : ReleaseMode.release;

  // ── Desbloqueio global na web ─────────────────────────────────────────────

  static DesbloqueioAudioWeb? _desbloqueio;

  /// Liga o desbloqueio do leitor partilhado ao primeiro toque na página.
  /// Chama-se uma vez no arranque (`main.dart`); fora da web não faz nada.
  /// Idempotente.
  static void instalarDesbloqueioWeb() {
    if (!kIsWeb || _desbloqueio != null) return;
    final d = _desbloqueio = DesbloqueioAudioWeb(() {
      final antigo = _tocarSilencioNoLeitorWeb();
      _desbloquearSonsDoBoraNaWeb();
      return antigo;
    });
    GestureBinding.instance.pointerRouter.addGlobalRoute(d.tratar);
  }

  /// Testes: `true` depois de o primeiro toque ter desbloqueado o leitor.
  @visibleForTesting
  static bool get audioWebDesbloqueado => _desbloqueio?.feito ?? false;

  static Future<void> _tocarSilencioNoLeitorWeb() async {
    final p = _leitorWeb;
    try {
      await p.stop();
      await p.setReleaseMode(ReleaseMode.stop);
      await p.play(AssetSource(_ficheiroAntigo), volume: 0.0);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await p.stop();
      await p.setVolume(1.0);
      debugPrint('SoundService: leitor partilhado da web desbloqueado');
    } catch (e) {
      debugPrint('SoundService: desbloqueio web => $e');
    }
  }

  /// [05/12/2026] No mesmo toque, desbloqueia um leitor por som do Bora, cada
  /// um com o SEU ficheiro (o desbloqueio do Safari é por elemento). Corre em
  /// paralelo com o do alerta antigo e nunca o atrasa; um som que falhe fica
  /// só por desbloquear (toca o alerta antigo no lugar dele).
  static void _desbloquearSonsDoBoraNaWeb() {
    for (final som in SomBora.values) {
      if (_sonsWebDesbloqueados.contains(som)) continue;
      unawaited(() async {
        try {
          final p = _leitoresWebPorSom[som] ??= AudioPlayer();
          await p.setReleaseMode(ReleaseMode.stop);
          await p.play(AssetSource(som.mp3), volume: 0.0);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await p.stop();
          await p.setVolume(1.0);
          _sonsWebDesbloqueados.add(som);
        } catch (e) {
          debugPrint('SoundService: desbloqueio web de ${som.chave} => $e');
        }
      }());
    }
  }

  /// [Paridade 2026-09-21] Erro vindo do MediaPlayer nativo pelo stream de
  /// eventos (ex.: `AndroidAudioError MEDIA_ERROR_UNKNOWN {what:-38}` = play
  /// chamado antes de o player estar preparado, Samsung A23, 3× a 19/09).
  /// Sem `onError` nas subscrições acima o erro subia como "não tratado" e
  /// ia parar a debug_crash_logs, e o alerta ficava mudo com _isPlaying a
  /// true. Agora: regista, liberta a bandeira e, se era o toque contínuo,
  /// tenta UMA vez mais passado meio segundo.
  bool _retrying = false;
  void _onPlayerError(Object e, [StackTrace? st]) {
    debugPrint('SoundService: erro do player => $e');
    final eraLoop = _isPlaying;
    _isPlaying = false;
    if (eraLoop && !_retrying && e.toString().contains('-38')) {
      _retrying = true;
      unawaited(Future<void>.delayed(const Duration(milliseconds: 500), () {
        _retrying = false;
        return playLoop(som: _somDoCiclo);
      }));
    }
  }

  /// [10/10/2026] No Android o alerta toca pelo volume do ALARME (como o canal
  /// das ofertas `bora_offers_alarm_v4`): com o telemóvel em Vibrar o fluxo de
  /// multimédia pode estar a zero e o alerta ficava mudo. iOS e web ficam como
  /// estavam.
  static const AudioContext _contextoAlarmeAndroid = AudioContext(
    android: AudioContextAndroid(
      isSpeakerphoneOn: false,
      stayAwake: true,
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.alarm,
      audioFocus: AndroidAudioFocus.gainTransient,
    ),
  );

  Future<void> _usarFluxoDoAlarme(AudioPlayer leitor) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await leitor.setAudioContext(_contextoAlarmeAndroid);
    } catch (e) {
      debugPrint('SoundService: contexto de alarme => $e');
    }
  }

  SomBora? _somDoCiclo;

  /// Toca em ciclo até [stop]. [som] é uma das chamadas do Bora
  /// ([SomBora.chamada] para estafeta/prestador, [SomBora.chamadaParceiro]
  /// para a loja); sem [som] toca o alerta antigo (TVDE e admin).
  Future<void> playLoop({SomBora? som}) async {
    if (_isPlaying) return;
    _isPlaying = true;
    _somDoCiclo = som;
    debugPrint('SoundService: starting loop playback (${som?.chave ?? 'antigo'})');
    try {
      await _pararTodos();
      final t = _oQueTocar(som);
      _ativo = t.leitor;
      await _usarFluxoDoAlarme(t.leitor);
      await t.leitor.setReleaseMode(ReleaseMode.loop);
      await t.leitor.play(AssetSource(t.ficheiro), volume: 1.0);
      debugPrint('SoundService: loop started');
    } catch (e) {
      _isPlaying = false;
      debugPrint('SoundService: playLoop error => $e');
    }
  }

  /// Toca uma vez. [som] é o som do tipo de aviso; sem [som] toca o alerta
  /// antigo.
  Future<void> playOnce({SomBora? som}) async {
    debugPrint('SoundService: playing once (${som?.chave ?? 'antigo'})');
    try {
      await _pararTodos();
      final t = _oQueTocar(som);
      _ativo = t.leitor;
      // Na web o leitor do som nunca se liberta (ficava por desbloquear).
      await t.leitor.setReleaseMode(
          identical(t.leitor, _player) ? _modoToqueUnico : ReleaseMode.stop);
      await t.leitor.play(AssetSource(t.ficheiro), volume: 1.0);
    } catch (e) {
      debugPrint('SoundService: playOnce error => $e');
    }
  }

  /// Pára o leitor que esta instância tem a tocar (e o de sempre).
  Future<void> _pararTodos() async {
    final ativo = _ativo;
    if (ativo != null && !identical(ativo, _player)) {
      try {
        await ativo.stop();
      } catch (_) {}
    }
    await _player.stop();
  }

  /// [Web 16/09] O iOS (e o Chrome) só deixam tocar som depois de um gesto do
  /// utilizador. Chama-se no toque de "Ficar online": toca o alerta em
  /// silêncio (volume 0) e pára — a partir daí a oferta pode tocar sozinha.
  /// (07/10: na web o leitor é o partilhado, logo desbloqueia toda a gente.)
  Future<void> desbloquearAudioAposToque() async {
    try {
      await _player.stop();
      await _player.setReleaseMode(_modoToqueUnico);
      await _player.play(AssetSource(_ficheiroAntigo), volume: 0.0);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _player.stop();
      // [05/12/2026] E os sons do Bora que ainda faltarem (cada um no seu leitor).
      if (_partilhado) _desbloquearSonsDoBoraNaWeb();
      debugPrint('SoundService: áudio desbloqueado após toque');
    } catch (e) {
      debugPrint('SoundService: desbloquear áudio => $e');
    }
  }

  Future<void> stop() async {
    _isPlaying = false;
    debugPrint('SoundService: stopping');
    try {
      await _pararTodos();
    } catch (e) {
      debugPrint('SoundService: stop error => $e');
    }
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    // O leitor partilhado da web vive enquanto a página viver — libertá-lo
    // deixava o ecrã seguinte sem leitor desbloqueado.
    if (!_partilhado) _player.dispose();
  }
}

/// Porta do desbloqueio: só o PRIMEIRO toque (pointer down) dispara o toque
/// silencioso; movimentos, subidas e toques seguintes não fazem nada.
/// Separado do leitor para se poder provar sem navegador.
class DesbloqueioAudioWeb {
  DesbloqueioAudioWeb(this._tocarSilencio);

  final Future<void> Function() _tocarSilencio;
  bool _feito = false;

  bool get feito => _feito;

  /// Devolve `true` se este evento foi o que desbloqueou o leitor.
  bool tratar(PointerEvent evento) {
    if (_feito || evento is! PointerDownEvent) return false;
    _feito = true;
    unawaited(_tocarSilencio().catchError((Object e) {
      debugPrint('DesbloqueioAudioWeb: toque silencioso falhou => $e');
    }));
    return true;
  }
}
