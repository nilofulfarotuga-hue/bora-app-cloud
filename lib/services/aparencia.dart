import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/bora_tema.dart';
import 'interruptores_app.dart';

/// O que a pessoa escolhe em Perfil → Aparência.
enum EscolhaAparencia { automatico, claro, escuro }

/// Perfil → Tamanho da letra (nota-90 · B0.1). O fator multiplica o tamanho
/// que o telemóvel já pede (não o substitui): quem tem a letra do sistema
/// grande continua a tê-la, e ainda maior se escolher aqui.
enum TamanhoLetra {
  normal(1.0),
  grande(1.15),
  muitoGrande(1.3);

  const TamanhoLetra(this.fator);
  final double fator;
}

/// Quem decide o conjunto visual da app (nota-90 · B0.1, 05/12/2026).
///
/// Junta três coisas:
///  · o interruptor `feature_visual_v2` (painel admin): desenho novo;
///  · o interruptor `feature_modo_escuro` (painel admin): deixa a pessoa
///    escolher Automático / Claro / Escuro no Perfil;
///  · a escolha da pessoa, guardada NO APARELHO (SharedPreferences).
///
/// Regra de ouro: com os dois interruptores desligados (é assim que nascem)
/// vale o conjunto v1, sempre claro — a app fica exatamente como era.
/// O modo escuro só existe no desenho v2: com `feature_visual_v2` desligado
/// não há escuro, mesmo que o outro interruptor esteja ligado.
///
/// É um `ChangeNotifier` global (como `BoraLang`): o `MaterialApp` ouve-o e
/// troca `theme` / `darkTheme` / `themeMode`.
class Aparencia extends ChangeNotifier {
  Aparencia._();
  static final Aparencia instance = Aparencia._();

  /// A escolha da pessoa.
  static const chaveEscolha = 'bora_app.aparencia';

  /// Último valor conhecido dos dois interruptores: a app abre já com o
  /// desenho certo, sem piscar do antigo para o novo enquanto o servidor
  /// não responde.
  static const chaveV2 = 'bora_app.aparencia.visual_v2';
  static const chaveEscuro = 'bora_app.aparencia.modo_escuro';
  static const chaveLetraGrande = 'bora_app.aparencia.letra_grande';

  /// O tamanho da letra escolhido pela pessoa.
  static const chaveTamanhoLetra = 'bora_app.aparencia.tamanho_letra';

  bool _visualV2 = false;
  bool _modoEscuro = false;
  /// Por omissão CLARO, não Automático (nota-90 B0.1, 06/12/2026): enquanto
  /// os outros ecrãs da app não leem o tema, ligar `feature_modo_escuro` não
  /// pode pôr ninguém no escuro sem o ter escolhido (quem tem o telemóvel em
  /// escuro ficava com metade da app escura e metade clara).
  static const escolhaPorOmissao = EscolhaAparencia.claro;

  EscolhaAparencia _escolha = escolhaPorOmissao;
  bool _letraGrande = false;
  TamanhoLetra _tamanho = TamanhoLetra.normal;

  /// `feature_visual_v2` (último valor conhecido).
  bool get visualV2 => _visualV2;

  /// A pessoa pode escolher claro/escuro? Só com os DOIS interruptores.
  bool get podeEscolher => _visualV2 && _modoEscuro;

  EscolhaAparencia get escolha => _escolha;

  /// `feature_letra_grande` (último valor conhecido): mostra Perfil →
  /// Tamanho da letra. Independente do visual v2.
  bool get podeEscolherLetra => _letraGrande;

  TamanhoLetra get tamanhoLetra => _tamanho;

  /// Fator que a app aplica por cima do tamanho do sistema. Com o
  /// interruptor desligado é sempre 1 (a app de sempre), mesmo que a pessoa
  /// tenha escolhido antes "grande".
  double get fatorLetra => _letraGrande ? _tamanho.fator : 1.0;

  /// Aplica o [fatorLetra] ao `MediaQuery` de baixo. Com fator 1 devolve o
  /// [filho] tal e qual (nem sequer cria um `MediaQuery` novo).
  Widget aplicarLetra(BuildContext context, Widget filho) {
    final fator = fatorLetra;
    if (fator == 1.0) return filho;
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(textScaler: _MultiplicaLetra(mq.textScaler, fator)),
      child: filho,
    );
  }

  /// Tema claro do `MaterialApp`.
  BoraTema get claro => _visualV2 ? BoraTema.v2Claro : BoraTema.v1;

  /// Tema escuro do `MaterialApp` (`null` = a app não tem escuro agora).
  BoraTema? get escuro => podeEscolher ? BoraTema.v2Escuro : null;

  bool _painelAberto = false;

  /// O painel admin está aberto? (quem avisa é o [PainelSempreClaro]).
  bool get painelAberto => _painelAberto;

  /// O painel admin tem fundos claros fixos: no modo escuro a letra do tema
  /// ficava clara em cima de cartões brancos e não se lia (Danilo,
  /// 25/12/2026). Enquanto o painel está aberto, a app fica no claro; a
  /// escolha da pessoa não muda e volta quando ela sai do painel.
  void definirPainelAberto(bool aberto) {
    if (aberto == _painelAberto) return;
    _painelAberto = aberto;
    notifyListeners();
  }

  ThemeMode get modo {
    if (!podeEscolher || _painelAberto) return ThemeMode.light;
    switch (_escolha) {
      case EscolhaAparencia.automatico:
        return ThemeMode.system;
      case EscolhaAparencia.claro:
        return ThemeMode.light;
      case EscolhaAparencia.escuro:
        return ThemeMode.dark;
    }
  }

  /// Lê do aparelho a escolha e o último estado dos interruptores. Chamar
  /// antes de `runApp`. Nunca lança: sem preferências fica tudo no v1.
  Future<void> carregarDoAparelho() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _visualV2 = prefs.getBool(chaveV2) ?? false;
      _modoEscuro = prefs.getBool(chaveEscuro) ?? false;
      _escolha = _ler(prefs.getString(chaveEscolha));
      _letraGrande = prefs.getBool(chaveLetraGrande) ?? false;
      _tamanho = _lerTamanho(prefs.getString(chaveTamanhoLetra));
    } catch (e) {
      debugPrint('[Aparencia] aparelho sem preferências: $e');
      _visualV2 = false;
      _modoEscuro = false;
      _escolha = escolhaPorOmissao;
      _letraGrande = false;
      _tamanho = TamanhoLetra.normal;
    }
    notifyListeners();
  }

  /// Pergunta ao servidor pelos três interruptores e guarda a resposta no
  /// aparelho. Chamar depois de `runApp` e quando a app volta à frente.
  /// Nunca lança.
  ///
  /// Só aplica e grava o que o servidor DE FACTO respondeu: sem rede (ou com
  /// uma chave que não veio) fica o valor guardado no aparelho. Ler o recurso
  /// `false` como se fosse resposta apagava a escolha e fazia a app saltar de
  /// visual a meio, só por estar sem rede (nota-90 B0.1, 06/12/2026).
  Future<void> atualizarInterruptores() async {
    final bool? v2;
    final bool? escuro;
    final bool? letra;
    try {
      final i = InterruptoresApp.instance;
      v2 = await i
          .lidoDoServidor(InterruptoresApp.visualV2)
          .timeout(const Duration(seconds: 12));
      escuro = await i
          .lidoDoServidor(InterruptoresApp.modoEscuro)
          .timeout(const Duration(seconds: 12));
      letra = await i
          .lidoDoServidor(InterruptoresApp.letraGrande)
          .timeout(const Duration(seconds: 12));
    } catch (e) {
      debugPrint('[Aparencia] interruptores sem resposta: $e');
      return;
    }
    final novoV2 = v2 ?? _visualV2;
    final novoEscuro = escuro ?? _modoEscuro;
    final novaLetra = letra ?? _letraGrande;
    if (novoV2 == _visualV2 &&
        novoEscuro == _modoEscuro &&
        novaLetra == _letraGrande) {
      return;
    }
    _visualV2 = novoV2;
    _modoEscuro = novoEscuro;
    _letraGrande = novaLetra;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (v2 != null) await prefs.setBool(chaveV2, v2);
      if (escuro != null) await prefs.setBool(chaveEscuro, escuro);
      if (letra != null) await prefs.setBool(chaveLetraGrande, letra);
    } catch (e) {
      // Vale para esta sessão mesmo que a gravação falhe.
      debugPrint('[Aparencia] não gravou os interruptores: $e');
    }
  }

  /// Guarda a escolha da pessoa no aparelho e aplica-a já.
  Future<void> escolher(EscolhaAparencia nova) async {
    if (nova == _escolha) return;
    _escolha = nova;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(chaveEscolha, nova.name);
    } catch (e) {
      // A troca vale para esta sessão mesmo que a gravação falhe.
      debugPrint('[Aparencia] não gravou a escolha: $e');
    }
  }

  /// Guarda o tamanho da letra no aparelho e aplica-o já.
  Future<void> escolherLetra(TamanhoLetra novo) async {
    if (novo == _tamanho) return;
    _tamanho = novo;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(chaveTamanhoLetra, novo.name);
    } catch (e) {
      debugPrint('[Aparencia] não gravou o tamanho da letra: $e');
    }
  }

  static TamanhoLetra _lerTamanho(String? v) {
    for (final e in TamanhoLetra.values) {
      if (e.name == v) return e;
    }
    return TamanhoLetra.normal;
  }

  static EscolhaAparencia _ler(String? v) {
    for (final e in EscolhaAparencia.values) {
      if (e.name == v) return e;
    }
    return escolhaPorOmissao;
  }

  /// Só para testes: fixa o estado sem ir ao servidor nem ao aparelho.
  @visibleForTesting
  void definirParaTeste({
    bool visualV2 = false,
    bool modoEscuro = false,
    EscolhaAparencia escolha = escolhaPorOmissao,
    bool letraGrande = false,
    TamanhoLetra tamanhoLetra = TamanhoLetra.normal,
  }) {
    _visualV2 = visualV2;
    _modoEscuro = modoEscuro;
    _escolha = escolha;
    _letraGrande = letraGrande;
    _tamanho = tamanhoLetra;
    _painelAberto = false;
    notifyListeners();
  }
}

/// Vigia as rotas `/admin…` e avisa a [Aparencia]. Vale para tudo o que se
/// abre por cima do painel (ecrãs sem nome, janelas, folhas), porque conta
/// enquanto houver uma rota do painel empilhada.
class PainelSempreClaro extends NavigatorObserver {
  final Set<Route<dynamic>> _doPainel = {};

  static bool ehDoPainel(Route<dynamic>? r) {
    final n = r?.settings.name ?? '';
    return n == '/admin' || n.startsWith('/admin/') || n.startsWith('/admin?');
  }

  void _avisar() {
    // O Navigator chama os observadores a meio de um build (rota inicial do
    // link): só se mexe no tema quando esse build acaba.
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => Aparencia.instance.definirPainelAberto(_doPainel.isNotEmpty));
    WidgetsBinding.instance.scheduleFrame();
  }

  void _entra(Route<dynamic>? r) {
    if (r != null && ehDoPainel(r) && _doPainel.add(r)) _avisar();
  }

  void _sai(Route<dynamic>? r) {
    if (r != null && _doPainel.remove(r)) _avisar();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _entra(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sai(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sai(route);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _entra(newRoute);
    _sai(oldRoute);
  }
}

/// Multiplica o tamanho que o sistema já pede por um fator fixo.
class _MultiplicaLetra extends TextScaler {
  const _MultiplicaLetra(this.base, this.fator);
  final TextScaler base;
  final double fator;

  @override
  double scale(double fontSize) => base.scale(fontSize) * fator;

  // ignore: deprecated_member_use
  @override
  double get textScaleFactor => base.textScaleFactor * fator;

  @override
  bool operator ==(Object other) =>
      other is _MultiplicaLetra && other.base == base && other.fator == fator;

  @override
  int get hashCode => Object.hash(base, fator);
}
