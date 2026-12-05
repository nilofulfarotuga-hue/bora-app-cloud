import 'dart:convert';

/// Missão nota-90-2026-12-05, bloco B3 — ler um fecho da app.
///
/// O Android guarda, por cada processo que morreu, o motivo (`reason`) e a
/// importância que o processo tinha nesse momento (`importance`). Os dois
/// juntos dizem QUEM fechou: uma "falta de memória" com a app guardada em
/// segundo plano é o sistema a arrumar (ninguém viu nada), a mesma falta de
/// memória com a app no ecrã é um problema nosso de peso.
enum QuemFechou {
  /// LOW_MEMORY com a app guardada em segundo plano (importância 400 ou mais).
  /// É o funcionamento normal do Android.
  androidMemoriaEmFundo,

  /// LOW_MEMORY com a app no ecrã, visível ou com um serviço a correr.
  androidMemoriaEmUso,

  /// CRASH, CRASH_NATIVE ou INITIALIZATION_FAILURE: o código rebentou.
  erroNosso,

  /// ANR: a app deixou de responder e o sistema fechou-a.
  travouNosso,

  /// SIGNALED: morta por um sinal do sistema ou pela poupança de bateria do
  /// fabricante.
  sistemaOuFabricante,

  /// EXCESSIVE_RESOURCE_USAGE: o Android fechou-a por gastar de mais (bateria,
  /// processador ou memória). Pode ser culpa nossa (achado-16, 05/12/2026).
  gastouDemais,

  /// iPhone e Android antigo: fechou com o ecrã aberto, sem motivo conhecido.
  fechoInesperado,

  desconhecido,
}

/// Importância a partir da qual o processo já só está guardado em segundo
/// plano (`RunningAppProcessInfo.IMPORTANCE_CACHED`).
const int kImportanciaGuardadaEmFundo = 400;

/// A importância vem do telemóvel como número e da base (jsonb) pode vir
/// como número ou texto.
int? importanciaDe(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

/// Quem fechou a app, pelo motivo e pela importância do processo.
QuemFechou quemFechou(String motivo, int? importancia) {
  switch (motivo) {
    case 'LOW_MEMORY':
      return importancia != null && importancia >= kImportanciaGuardadaEmFundo
          ? QuemFechou.androidMemoriaEmFundo
          : QuemFechou.androidMemoriaEmUso;
    case 'CRASH':
    case 'CRASH_NATIVE':
    case 'INITIALIZATION_FAILURE':
      return QuemFechou.erroNosso;
    case 'ANR':
      return QuemFechou.travouNosso;
    case 'SIGNALED':
      return QuemFechou.sistemaOuFabricante;
    case 'EXCESSIVE_RESOURCE_USAGE':
      return QuemFechou.gastouDemais;
    case 'FECHO_INESPERADO':
      return QuemFechou.fechoInesperado;
    default:
      return QuemFechou.desconhecido;
  }
}

/// Uma exceção Java/Kotlin que matou o processo, guardada no telemóvel pela
/// `BoraApplication` (o Android não guarda o rasto destes fechos).
class CrashJava {
  const CrashJava({
    required this.carimboMs,
    required this.thread,
    required this.excecao,
    required this.mensagem,
    required this.stack,
    this.idadeProcessoMs,
  });

  /// Hora do telemóvel (ms desde 1970) em que a exceção chegou ao tratador.
  final int carimboMs;
  final String thread;

  /// Nome completo da classe, ex.: `android.app.RemoteServiceException`.
  final String excecao;
  final String mensagem;
  final String stack;

  /// Há quanto tempo o processo tinha nascido quando rebentou.
  final int? idadeProcessoMs;

  /// Só o nome da classe, sem o pacote.
  String get excecaoCurta => nomeCurtoDaExcecao(excecao);

  /// A exceção de dentro: a última linha "Caused by:" do rasto (achado-17,
  /// 05/12/2026). O que rebenta dentro de um serviço chega embrulhado num
  /// `java.lang.RuntimeException` ("Unable to start service …"); quem diz a
  /// causa é a de dentro. Vazio quando não há causa encadeada, quando é a
  /// mesma classe, ou quando o rasto foi cortado antes dela.
  String get causaRaiz {
    final causas =
        RegExp(r'^Caused by: ([\w.$]+)', multiLine: true).allMatches(stack);
    if (causas.isEmpty) return '';
    final nome = causas.last.group(1) ?? '';
    return nome == excecao ? '' : nome;
  }

  /// O que segue para o servidor: o rasto, ou a exceção e a mensagem quando o
  /// rasto veio vazio.
  String get texto {
    if (stack.trim().isNotEmpty) return stack;
    return mensagem.isEmpty ? excecao : '$excecao: $mensagem';
  }

  /// Lê o que a ponte nativa devolve em `crashes_java` (texto JSON com uma
  /// lista). Qualquer coisa estranha dá lista vazia: nunca lança.
  static List<CrashJava> lerLista(Object? bruto) {
    Object? dados = bruto;
    if (dados is String) {
      if (dados.trim().isEmpty) return const <CrashJava>[];
      try {
        dados = jsonDecode(dados);
      } catch (_) {
        return const <CrashJava>[];
      }
    }
    if (dados is! List) return const <CrashJava>[];
    final lista = <CrashJava>[];
    for (final item in dados) {
      if (item is! Map) continue;
      final ts = item['ts'];
      if (ts is! num) continue;
      final idade = item['idade_processo_ms'];
      lista.add(CrashJava(
        carimboMs: ts.toInt(),
        thread: (item['thread'] ?? '').toString(),
        excecao: (item['exception'] ?? '').toString(),
        mensagem: (item['message'] ?? '').toString(),
        stack: (item['stack'] ?? '').toString(),
        idadeProcessoMs: idade is num && idade >= 0 ? idade.toInt() : null,
      ));
    }
    return lista;
  }
}

/// `android.app.RemoteServiceException` → `RemoteServiceException`.
String nomeCurtoDaExcecao(String excecao) {
  final i = excecao.lastIndexOf('.');
  return i < 0 || i == excecao.length - 1 ? excecao : excecao.substring(i + 1);
}
