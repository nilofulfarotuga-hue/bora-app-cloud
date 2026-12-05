import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/saida_app.dart';
import '../utils/io_compat.dart';

/// Missão app-leve-sem-fechar (03/12/2026), Bloco 1 — saber sempre porque a
/// app fechou.
///
/// PORQUÊ: quando o Android mata a app por falta de memória não há erro do
/// Dart, e por isso `debug_crash_logs` não via nada (a Isabel, num Galaxy
/// A20e, dizia que a app fechava a toda a hora e a tabela só mostrava fotos).
///
/// - Android 11+ (API 30): o próprio sistema guarda as últimas saídas
///   (`ApplicationExitInfo`). No arranque lê-se a lista pela ponte nativa e
///   regista-se UMA linha por saída anormal (falta de memória, crash, crash
///   nativo, ANR, morta por sinal). A ponte só devolve cada saída uma vez.
/// - iPhone e Android antigos: marca "app à frente" quando a app está no
///   ecrã e limpa-a quando sai do ecrã. Se ao abrir a marca ainda lá está, a
///   app morreu à frente da pessoa → "fecho inesperado".
///
/// Missão nota-90 (05/12/2026), bloco B3 — trazer também o RASTO. Os 17 CRASH
/// do Galaxy A36 de um estafeta chegaram sem uma linha que dissesse onde:
/// - ANR e crash nativo: o Android guarda o rasto (`getTraceInputStream`); a
///   ponte manda os primeiros bytes em `trace` e aqui viram texto curto.
/// - Crash Java/Kotlin: o Android NÃO guarda rasto. A `BoraApplication`
///   apanha a exceção antes de o processo morrer e a ponte devolve-as em
///   `crashes_java`; aqui cola-se cada uma à saída da mesma hora.
/// O rasto segue no campo `rasto` do mapa (quem regista põe-no na coluna
/// `stack_trace`) e desliga-se no painel pelo interruptor
/// `saida_app_guardar_rasto`.
///
/// 05/12/2026 (achado-12): a ponte só entrega cada saída UMA vez. Antes, se o
/// servidor não respondesse nesse arranque (sem rede, por exemplo), a pista
/// perdia-se para sempre. Agora as linhas ficam guardadas no aparelho antes de
/// seguirem e só saem de lá quando o servidor confirma; o que falhar volta a
/// ser tentado no arranque seguinte (no máximo [maxTentativas] vezes).
typedef LeituraDaPonte = ({bool suportado, List<Map<String, dynamic>> saidas});

class SaidaAppService {
  SaidaAppService._();

  static const MethodChannel _ponte = MethodChannel('pt.boraapp.bora/native');
  static const String _chaveMarca = 'saida_app_a_frente_desde';

  /// Linhas à espera de o servidor as confirmar (texto JSON nas preferências).
  @visibleForTesting
  static const String chaveFila = 'saida_app_por_enviar';

  /// Teto da fila: ficam as mais recentes (cada linha pode levar 6000 letras).
  static const int maxNaFila = 12;

  /// Uma linha que falha este número de arranques seguidos é largada.
  static const int maxTentativas = 5;

  /// Teto do rasto que segue para o servidor (a coluna corta aos 8000).
  static const int limiteRasto = 6000;

  /// Um crash Java conta para uma saída CRASH se tiver chegado ao tratador
  /// até 20 s antes de o sistema dar o processo por morto (ou 2 s depois, por
  /// arredondamento do relógio).
  static const int _janelaCrashAntesMs = 20000;
  static const int _janelaCrashDepoisMs = 2000;

  static bool _iniciado = false;
  static bool _usaMarca = false;
  static SharedPreferences? _prefs;

  /// Chama no arranque. [registar] grava uma linha em `debug_crash_logs`
  /// (o `extra` vai para a coluna jsonb do mesmo nome; se trouxer `rasto`,
  /// esse texto é para a coluna `stack_trace`) e devolve `true` quando o
  /// servidor confirmou. [rastoLigado] lê o interruptor do painel; só é
  /// consultado quando há rasto para mandar.
  static Future<void> iniciar(
    Future<bool> Function(String motivo, Map<String, dynamic> extra) registar, {
    Future<bool> Function()? rastoLigado,
  }) async {
    if (_iniciado || kIsWeb) return;
    _iniciado = true;
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {/* sem preferências: só a via nativa */}

    final novas = <Map<String, dynamic>>[];
    var temSaidasDoSistema = false;
    if (Platform.isAndroid) {
      try {
        final lido = await lerDaPonte(rastoLigado: rastoLigado);
        temSaidasDoSistema = lido.suportado;
        novas.addAll(lido.saidas);
      } catch (e) {
        debugPrint('[SaidaApp] ponte indisponível: $e');
      }
    }

    // Sem a lista do sistema (iPhone, Android < 11, app antiga sem ponte):
    // a marca "à frente".
    _usaMarca = !temSaidasDoSistema && _prefs != null;
    if (_usaMarca) {
      final desde = _prefs!.getString(_chaveMarca);
      if (desde != null) {
        novas.add({
          'reason': 'FECHO_INESPERADO',
          'a_frente_desde': desde,
          'description':
              'A app estava no ecrã e voltou a abrir do zero (sem passar por segundo plano).',
        });
      }
      _marcar(true);
    }

    await despacharFila(_prefs, registar, novas: novas);
  }

  /// Junta as linhas [novas] às que ficaram por confirmar, guarda tudo no
  /// aparelho e só depois manda. Cada linha sai da fila quando [registar]
  /// devolve `true`; se falhar (ou demorar mais de 20 s) fica para o arranque
  /// seguinte, até [maxTentativas]. Devolve quantas o servidor confirmou.
  @visibleForTesting
  static Future<int> despacharFila(
    SharedPreferences? prefs,
    Future<bool> Function(String motivo, Map<String, dynamic> extra) registar, {
    List<Map<String, dynamic>> novas = const [],
  }) async {
    final fila = <Map<String, dynamic>>[
      ...lerFila(prefs),
      for (final m in novas) {'linha': m, 'tentativas': 0},
    ];
    if (fila.isEmpty) return 0;
    if (fila.length > maxNaFila) fila.removeRange(0, fila.length - maxNaFila);
    await _guardarFila(prefs, fila);

    var confirmadas = 0;
    final ficam = List<Map<String, dynamic>>.of(fila);
    for (final item in fila) {
      final linha = Map<String, dynamic>.from(item['linha'] as Map);
      final tentativas = (item['tentativas'] as num?)?.toInt() ?? 0;
      var ok = false;
      try {
        // Cópia: quem regista tira o `rasto` do mapa, e a fila tem de o manter.
        final copia = Map<String, dynamic>.of(linha);
        if (tentativas > 0) copia['reenvio'] = tentativas;
        // Função async própria, pela mesma razão do [_interruptor]: o futuro
        // de quem regista pode ser um que só lança, e o `timeout` quer bool.
        Future<bool> mandar() async =>
            await registar((linha['reason'] ?? 'OUTRO').toString(), copia);
        ok = await mandar()
            .timeout(const Duration(seconds: 20), onTimeout: () => false);
      } catch (e) {
        debugPrint('[SaidaApp] registo falhou: $e');
      }
      ficam.remove(item);
      if (ok) {
        confirmadas++;
      } else if (tentativas + 1 < maxTentativas) {
        ficam.add({'linha': linha, 'tentativas': tentativas + 1});
      }
      await _guardarFila(prefs, ficam);
    }
    return confirmadas;
  }

  /// As linhas guardadas à espera do servidor. Texto estragado = fila vazia.
  @visibleForTesting
  static List<Map<String, dynamic>> lerFila(SharedPreferences? prefs) {
    final texto = prefs?.getString(chaveFila);
    if (texto == null || texto.isEmpty) return [];
    try {
      final lista = jsonDecode(texto);
      if (lista is! List) return [];
      return [
        for (final e in lista)
          if (e is Map && e['linha'] is Map)
            {
              'linha': Map<String, dynamic>.from(e['linha'] as Map),
              'tentativas': (e['tentativas'] as num?)?.toInt() ?? 0,
            },
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _guardarFila(
      SharedPreferences? prefs, List<Map<String, dynamic>> fila) async {
    if (prefs == null) return;
    try {
      if (fila.isEmpty) {
        await prefs.remove(chaveFila);
      } else {
        await prefs.setString(chaveFila, jsonEncode(fila));
      }
    } catch (e) {
      debugPrint('[SaidaApp] fila por guardar: $e');
    }
  }

  /// Pede à ponte nativa as saídas ainda não contadas. `suportado` = o
  /// sistema tem a lista de saídas (Android 11+); sem ela vale a marca "à
  /// frente". Em Android 7 a 10 as `saidas` trazem na mesma as exceções que a
  /// BoraApplication guardou (achado-13). Lança se a ponte não existir.
  @visibleForTesting
  static Future<LeituraDaPonte> lerDaPonte({
    Future<bool> Function()? rastoLigado,
  }) async {
    final res = await _ponte
        .invokeMethod<Map<dynamic, dynamic>>('getUnreportedExitInfo')
        .timeout(const Duration(seconds: 10));
    if (res == null) return (suportado: false, saidas: const <Map<String, dynamic>>[]);
    final suportado = res['supported'] == true;
    final comRasto = _temRasto(res) && await _interruptor(rastoLigado);
    return (
      suportado: suportado,
      saidas: saidasDaPonte(
        suportado ? res : {'crashes_java': res['crashes_java']},
        comRasto: comRasto,
      ),
    );
  }

  static bool _temRasto(Map<dynamic, dynamic> res) {
    if (CrashJava.lerLista(res['crashes_java']).isNotEmpty) return true;
    final lista = (res['exits'] as List?) ?? const [];
    return lista.any((e) => e is Map && e['trace'] != null);
  }

  /// O interruptor do painel. Sem resposta em 6 s, ou com erro, conta como
  /// ligado: o rasto serve precisamente para os dias em que algo corre mal.
  static Future<bool> _interruptor(Future<bool> Function()? rastoLigado) async {
    if (rastoLigado == null) return true;
    try {
      // Função async própria: o futuro de quem chama pode ter outro tipo
      // (por exemplo um que só lança) e o `timeout` precisa de um de bool.
      Future<bool> ler() async => await rastoLigado();
      return await ler()
          .timeout(const Duration(seconds: 6), onTimeout: () => true);
    } catch (e) {
      debugPrint('[SaidaApp] interruptor do rasto: $e');
      return true;
    }
  }

  /// Transforma a resposta da ponte nas linhas a registar (pura).
  ///
  /// Com [comRasto]: os bytes de `trace` viram o texto `rasto`; cada saída
  /// CRASH recebe a exceção Java mais próxima na hora; exceções que não
  /// casam com nenhuma saída (o sistema só devolve as 10 mais recentes)
  /// seguem em linhas próprias, marcadas `so_rasto`. Sem [comRasto] as linhas
  /// ficam como sempre foram. Os bytes nunca seguem: o `extra` é jsonb.
  @visibleForTesting
  static List<Map<String, dynamic>> saidasDaPonte(
    Map<dynamic, dynamic> res, {
    required bool comRasto,
  }) {
    final crashes = comRasto
        ? CrashJava.lerLista(res['crashes_java'])
        : const <CrashJava>[];
    final usados = <int>{};
    final saidas = <Map<String, dynamic>>[];

    for (final item in (res['exits'] as List?) ?? const []) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final bytes = m.remove('trace');
      if (comRasto) {
        if (bytes is List && bytes.isNotEmpty) {
          final rasto = resumirRasto(bytes.cast<int>());
          if (rasto.isNotEmpty) m['rasto'] = rasto;
        } else if (m['reason'] == 'CRASH') {
          final i = _crashMaisProximo(crashes, usados, m['timestamp']);
          if (i != null) {
            usados.add(i);
            _colarCrash(m, crashes[i]);
          }
        }
      }
      saidas.add(m);
    }

    for (var i = 0; i < crashes.length; i++) {
      if (usados.contains(i)) continue;
      final m = <String, dynamic>{
        'reason': 'CRASH',
        'timestamp': crashes[i].carimboMs,
        'so_rasto': true,
        'description':
            'Exceção apanhada pela app; o sistema já não guardava esta saída.',
      };
      _colarCrash(m, crashes[i]);
      saidas.add(m);
    }
    return saidas;
  }

  static int? _crashMaisProximo(
      List<CrashJava> crashes, Set<int> usados, Object? carimboSaida) {
    if (carimboSaida is! num) return null;
    int? melhor;
    var melhorDistancia = 0;
    for (var i = 0; i < crashes.length; i++) {
      if (usados.contains(i)) continue;
      final diferenca = carimboSaida.toInt() - crashes[i].carimboMs;
      if (diferenca > _janelaCrashAntesMs || diferenca < -_janelaCrashDepoisMs) {
        continue;
      }
      if (melhor == null || diferenca.abs() < melhorDistancia) {
        melhor = i;
        melhorDistancia = diferenca.abs();
      }
    }
    return melhor;
  }

  static void _colarCrash(Map<String, dynamic> m, CrashJava c) {
    m['rasto'] = _cortar(_limpar(c.texto));
    if (c.excecao.isNotEmpty) m['excecao'] = c.excecao;
    final causa = c.causaRaiz;
    if (causa.isNotEmpty) m['causa'] = causa;
    if (c.thread.isNotEmpty) m['thread'] = c.thread;
    if (c.idadeProcessoMs != null) m['idade_processo_ms'] = c.idadeProcessoMs;
  }

  /// Reduz o rasto que o Android guardou a um texto curto e seguro (pura).
  ///
  /// - Texto (ANR): fica a primeira linha (diz o processo e a hora) e depois
  ///   o fio principal, que é onde a app ficou presa.
  /// - Binário (crash nativo, "tombstone"): ficam só os bocados legíveis com
  ///   4 ou mais letras (sinal, biblioteca, mensagem de aborto, funções).
  /// Nunca devolve o carácter zero (o Postgres recusa-o) nem passa o [limite].
  static String resumirRasto(List<int> bytes, {int limite = limiteRasto}) {
    if (bytes.isEmpty) return '';
    var legiveis = 0;
    for (final b in bytes) {
      if (b == 9 || b == 10 || b == 13 || (b >= 32 && b < 127) || b >= 128) {
        legiveis++;
      }
    }
    final eTexto = legiveis >= bytes.length * 0.95;
    if (!eTexto) return _cortar(_textosLegiveis(bytes), limite);

    final texto = _limpar(utf8.decode(bytes, allowMalformed: true));
    final principal = texto.indexOf('"main"');
    if (principal <= 0) return _cortar(texto, limite);
    final fimDaPrimeira = texto.indexOf('\n');
    final primeira =
        fimDaPrimeira > 0 ? texto.substring(0, fimDaPrimeira) : '';
    return _cortar('$primeira\n${texto.substring(principal)}', limite);
  }

  /// Como o comando `strings`: sequências de 4 ou mais caracteres ASCII.
  static String _textosLegiveis(List<int> bytes) {
    final saida = StringBuffer();
    final atual = StringBuffer();
    void fechar() {
      if (atual.length >= 4) saida.writeln(atual);
      atual.clear();
    }

    for (final b in bytes) {
      if (b >= 32 && b < 127) {
        atual.writeCharCode(b);
      } else {
        fechar();
      }
      if (saida.length > limiteRasto * 2) break;
    }
    fechar();
    return saida.toString();
  }

  /// Tira os caracteres de controlo (fica a mudança de linha e a tabulação).
  static String _limpar(String s) =>
      s.replaceAll(RegExp(r'[\x00-\x08\x0B-\x1F\x7F]'), '');

  static String _cortar(String s, [int limite = limiteRasto]) =>
      s.length <= limite ? s : s.substring(0, limite);

  /// Primeira linha do registo (pura): motivo, exceção quando se sabe (a de
  /// dentro, `causa`, quando o Android a embrulhou — achado-17), e a memória
  /// quando o sistema a mediu.
  static String mensagemDaLinha(String motivo, Map<String, dynamic> extra) {
    final pssMb = ((extra['pss_kb'] as num?) ?? 0) / 1024;
    final causa = (extra['causa'] ?? '').toString();
    final excecao =
        causa.isNotEmpty ? causa : (extra['excecao'] ?? '').toString();
    return 'App fechou: $motivo'
        '${excecao.isNotEmpty ? ' (${nomeCurtoDaExcecao(excecao)})' : ''}'
        '${pssMb > 0 ? ' (memoria ${pssMb.toStringAsFixed(0)} MB)' : ''}';
  }

  /// O que segue para `log_client_crash` por cada fecho (pura): a primeira
  /// linha, o `extra` SEM o rasto (a coluna jsonb tem teto de tamanho) e o
  /// rasto à parte, para a coluna `stack_trace`. Não mexe no mapa recebido.
  static ({String mensagem, Map<String, dynamic> extra, String? rasto})
      linhaParaRegisto(String motivo, Map<String, dynamic> extra) {
    final semRasto = Map<String, dynamic>.of(extra);
    final rasto = semRasto.remove('rasto');
    return (
      mensagem: mensagemDaLinha(motivo, semRasto),
      extra: semRasto,
      rasto: rasto is String && rasto.isNotEmpty ? rasto : null,
    );
  }

  /// Chama em cada mudança de ciclo de vida (o `_MyAppState` já observa).
  static void mudouCicloDeVida(AppLifecycleState estado) {
    if (!_usaMarca) return;
    _marcar(estado == AppLifecycleState.resumed);
  }

  static void _marcar(bool aFrente) {
    final p = _prefs;
    if (p == null) return;
    if (aFrente) {
      unawaited(p.setString(_chaveMarca, DateTime.now().toUtc().toIso8601String()));
    } else {
      unawaited(p.remove(_chaveMarca));
    }
  }
}
