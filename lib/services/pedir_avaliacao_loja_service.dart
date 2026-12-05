import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_model.dart';
import '../models/rating_model.dart';
import 'interruptores_app.dart';

// nota-90 · B4 (05/12/2026) — pedir a avaliação da loja de apps.
//
// Regra: quem deu 5 estrelas a um pedido ENTREGUE vê a caixa de avaliação da
// loja de apps (Google Play / App Store), no máximo uma vez a cada N dias por
// pessoa (`pedir_avaliacao_loja_dias`, 90 por defeito). Nunca na web, nunca em
// contas de demonstração ou de teste, nunca em pedidos de teste, e só com o
// interruptor `feature_pedir_avaliacao_loja` ligado.
//
// A caixa é a do próprio sistema (pacote `in_app_review`): a app não mostra
// nenhuma pergunta antes dela (as duas lojas pedem que assim seja) e não fica
// a saber se a pessoa avaliou. O Android e o iPhone ainda têm o limite deles,
// por isso "pedir" pode não mostrar nada; a vez conta na mesma.
//
// A data do último pedido fica no aparelho (por pessoa) e no servidor
// (`pedir_avaliacao_loja_registar`), para um aparelho novo não voltar a
// pedir. Se as funções do servidor falharem vale a do aparelho.
//
// Na dúvida não se incomoda: antes de pedir confirmam-se no servidor as notas
// que a pessoa deu a este pedido (se não se lerem em 4 s, não se pede), e se
// do fecho do ecrã de avaliação até à caixa passarem mais de 8 s já não se
// mostra (apareceria por cima de outro ecrã). O registo no servidor segue
// sozinho, sem atrasar a caixa.

/// O que se decidiu, e porquê.
enum DecisaoAvaliacaoLoja {
  /// Estão reunidas todas as condições: pede-se.
  pedir,
  interruptorDesligado,
  naWeb,

  /// Computador (Windows, macOS, Linux): não há caixa de avaliação.
  plataformaSemLoja,
  semSessao,
  contaDeDemonstracao,
  pedidoDeTeste,
  pedidoNaoEntregue,
  menosDeCincoEstrelas,

  /// Já se pediu há menos de N dias.
  dentroDoPrazo,

  /// O estafeta já foi avaliado mas falta a loja: decide-se no fim.
  faltaAvaliarALoja,

  /// Sem Play Store no aparelho, por exemplo.
  lojaIndisponivel,

  /// Já há um pedido a decorrer neste momento.
  jaAPedir,

  /// A gorjeta ou a foto desta avaliação falhou: a pessoa acabou de ver um
  /// aviso de erro, não se lhe pede nada a seguir (nem no ecrã da loja).
  avaliacaoComPercalco,

  /// Não se conseguiu ler a tempo, no servidor, as notas que a pessoa já deu
  /// a este pedido (o estafeta pode ter levado 2 estrelas noutra sessão da
  /// app): na dúvida não se pede.
  notasPorConfirmar,

  /// O interruptor não respondeu a tempo, ou já passou tempo de mais desde
  /// que o ecrã de avaliação fechou: a caixa já apareceria por cima de outro
  /// ecrã, por isso não se mostra (e não se gasta a vez).
  demorouDemais,
}

/// A decisão, sem rede nem relógio escondido: tudo entra por parâmetro.
///
/// A ordem conta: primeiro o que desliga a função para todos (interruptor,
/// web, plataforma), depois a pessoa (sessão, conta de demonstração), depois o
/// pedido (teste, entregue, estrelas) e só no fim o prazo.
DecisaoAvaliacaoLoja decidirPedirAvaliacaoLoja({
  required bool interruptorLigado,
  required bool naWeb,
  required bool plataformaComLoja,
  required bool temSessao,
  required bool contaDeDemonstracao,
  required bool pedidoDeTeste,
  required OrderStatus estadoDoPedido,
  required int estrelas,
  required DateTime agora,
  required DateTime? ultimoPedido,
  required int diasEntrePedidos,
}) {
  if (!interruptorLigado) return DecisaoAvaliacaoLoja.interruptorDesligado;
  if (naWeb) return DecisaoAvaliacaoLoja.naWeb;
  if (!plataformaComLoja) return DecisaoAvaliacaoLoja.plataformaSemLoja;
  if (!temSessao) return DecisaoAvaliacaoLoja.semSessao;
  if (contaDeDemonstracao) return DecisaoAvaliacaoLoja.contaDeDemonstracao;
  if (pedidoDeTeste) return DecisaoAvaliacaoLoja.pedidoDeTeste;
  if (estadoDoPedido != OrderStatus.delivered) {
    return DecisaoAvaliacaoLoja.pedidoNaoEntregue;
  }
  if (estrelas != 5) return DecisaoAvaliacaoLoja.menosDeCincoEstrelas;
  if (ultimoPedido != null &&
      agora.difference(ultimoPedido) <
          Duration(days: diasEntrePedidosValidos(diasEntrePedidos))) {
    return DecisaoAvaliacaoLoja.dentroDoPrazo;
  }
  return DecisaoAvaliacaoLoja.pedir;
}

/// Dias de recurso entre dois pedidos de avaliação.
const int kDiasEntrePedidosAvaliacaoLoja = 90;

/// O painel deixa escrever qualquer número: fora de 1 a 3650 valem os 90.
int diasEntrePedidosValidos(int dias) =>
    (dias < 1 || dias > 3650) ? kDiasEntrePedidosAvaliacaoLoja : dias;

/// E-mail de conta de demonstração ou de teste? Os mesmos padrões da função
/// `is_demo_email` do servidor (`admin_demo_email_patterns`), mais o convidado.
/// O servidor é a autoridade; isto é a rede para quando ele não responde.
/// `@bora.app` sozinho NÃO conta: há parceiros reais com esse domínio.
bool emailDeDemonstracao(String? email) {
  final e = (email ?? '').trim().toLowerCase();
  if (e.isEmpty) return false;
  if (e == 'guest@bora.com') return true;
  if (e.startsWith('e2e_') || e.startsWith('test_')) return true;
  if (e.endsWith('@boraapp.test') || e.endsWith('@test.com')) return true;
  if (e.endsWith('@bora.app')) {
    return e.startsWith('demo') || e.startsWith('teste') || e.startsWith('prova.');
  }
  return false;
}

/// Depois de avaliar o estafeta, o ecrã seguinte é o da loja parceira? Se for,
/// só se decide no fim (a mesma regra dos dois sítios que abrem a avaliação).
bool faltaAvaliarALoja(OrderModel pedido, RatingSubjectType avaliado) =>
    avaliado == RatingSubjectType.driver &&
    pedido.isPartnerStore &&
    (pedido.restaurantId ?? '').isNotEmpty;

/// Onde fica, no aparelho, a data do último pedido de avaliação desta pessoa.
String chaveUltimoPedidoAvaliacaoLoja(String userId) =>
    'pedir_avaliacao_loja_ultimo_$userId';

/// O que o servidor sabe desta pessoa (`pedir_avaliacao_loja_estado`).
class EstadoServidorAvaliacaoLoja {
  const EstadoServidorAvaliacaoLoja({
    required this.contaDemo,
    required this.ultimoPedidoEm,
  });

  final bool contaDemo;
  final DateTime? ultimoPedidoEm;

  static EstadoServidorAvaliacaoLoja? deJson(Object? json) {
    if (json is! Map) return null;
    final quando = json['ultimo_pedido_em'];
    return EstadoServidorAvaliacaoLoja(
      contaDemo: json['conta_demo'] == true,
      ultimoPedidoEm:
          quando is String ? DateTime.tryParse(quando)?.toUtc() : null,
    );
  }
}

class PedirAvaliacaoLojaService {
  /// Todas as ligações ao mundo de fora são trocáveis (testes). Sem
  /// argumentos, usa a loja de apps e o Supabase a sério.
  PedirAvaliacaoLojaService({
    Future<bool> Function()? lojaDisponivel,
    Future<void> Function()? pedirNaLoja,
    Future<EstadoServidorAvaliacaoLoja?> Function()? lerServidor,
    Future<void> Function(String pedidoId, String plataforma)? registarNoServidor,
    Future<int?> Function(String pedidoId, String userId)? piorNotaNoServidor,
    Duration esperaPelasNotas = const Duration(seconds: 4),
    Duration esperaPeloInterruptor = const Duration(seconds: 4),
    Duration tetoTotal = const Duration(seconds: 8),
    ({String id, String? email})? Function()? sessao,
    DateTime Function()? agora,
    bool Function()? naWeb,
    TargetPlatform Function()? plataforma,
    Future<bool> Function()? interruptorLigado,
    Future<int> Function()? diasEntrePedidos,
  })  : _lojaDisponivel = lojaDisponivel ?? _lojaDisponivelReal,
        _pedirNaLoja = pedirNaLoja ?? _pedirNaLojaReal,
        _lerServidor = lerServidor ?? _lerServidorReal,
        _registarNoServidor = registarNoServidor ?? _registarNoServidorReal,
        _piorNotaNoServidor = piorNotaNoServidor ?? _piorNotaNoServidorReal,
        _esperaPelasNotas = esperaPelasNotas,
        _esperaPeloInterruptor = esperaPeloInterruptor,
        _tetoTotal = tetoTotal,
        _sessao = sessao ?? _sessaoReal,
        _agora = agora ?? (() => DateTime.now().toUtc()),
        _naWeb = naWeb ?? (() => kIsWeb),
        _plataforma = plataforma ?? (() => defaultTargetPlatform),
        _interruptorLigado = interruptorLigado ??
            (() => InterruptoresApp.instance
                .ligado(InterruptoresApp.pedirAvaliacaoLoja)),
        _diasEntrePedidos = diasEntrePedidos ??
            (() => InterruptoresApp.instance
                .inteiro(InterruptoresApp.pedirAvaliacaoLojaDias));

  /// A instância da app. Os testes trocam-na e repõem-na.
  static PedirAvaliacaoLojaService instance = PedirAvaliacaoLojaService();

  static const _espera = Duration(seconds: 6);

  final Future<bool> Function() _lojaDisponivel;
  final Future<void> Function() _pedirNaLoja;
  final Future<EstadoServidorAvaliacaoLoja?> Function() _lerServidor;
  final Future<void> Function(String pedidoId, String plataforma)
      _registarNoServidor;
  final Future<int?> Function(String pedidoId, String userId)
      _piorNotaNoServidor;
  final Duration _esperaPelasNotas;

  /// Quanto se espera pela leitura do interruptor e dos dias (a leitura
  /// partilhada das definições não tem tempo-limite próprio).
  final Duration _esperaPeloInterruptor;

  /// Do fecho do ecrã de avaliação até mostrar a caixa: passado isto já não
  /// se mostra.
  final Duration _tetoTotal;
  final ({String id, String? email})? Function() _sessao;
  final DateTime Function() _agora;
  final bool Function() _naWeb;
  final TargetPlatform Function() _plataforma;
  final Future<bool> Function() _interruptorLigado;
  final Future<int> Function() _diasEntrePedidos;

  /// A pior nota dada a cada pedido nesta sessão (estafeta e loja). É só um
  /// atalho: antes de pedir confirma-se sempre com as notas do servidor
  /// ([_piorNotaNoServidor]), porque a app pode ter sido fechada entre a
  /// avaliação do estafeta e a da loja.
  final Map<String, int> _piorNota = <String, int>{};

  /// Pedidos em que a gorjeta ou a foto falhou nesta sessão.
  final Set<String> _comPercalco = <String>{};
  bool _aPedir = false;

  // ── ligações a sério ─────────────────────────────────────────────────────
  static Future<bool> _lojaDisponivelReal() =>
      InAppReview.instance.isAvailable().timeout(_espera);

  /// No Android só acaba quando a pessoa fecha a caixa: deixa-se de esperar
  /// ao fim de 2 minutos, sem erro.
  static Future<void> _pedirNaLojaReal() => InAppReview.instance
      .requestReview()
      .timeout(const Duration(minutes: 2), onTimeout: () {});

  static Future<EstadoServidorAvaliacaoLoja?> _lerServidorReal() async {
    final r = await Supabase.instance.client
        .rpc('pedir_avaliacao_loja_estado')
        .timeout(_espera);
    return EstadoServidorAvaliacaoLoja.deJson(r);
  }

  static Future<void> _registarNoServidorReal(
          String pedidoId, String plataforma) =>
      Supabase.instance.client.rpc('pedir_avaliacao_loja_registar', params: {
        'p_order_id': pedidoId,
        'p_plataforma': plataforma,
      }).timeout(_espera);

  /// A pior nota que esta pessoa já deu a este pedido (estafeta e loja),
  /// lida da tabela `ratings` (cada pessoa lê as suas linhas). `null` = ainda
  /// não há nenhuma. Lança se a leitura falhar.
  static Future<int?> _piorNotaNoServidorReal(
      String pedidoId, String userId) async {
    final linhas = await Supabase.instance.client
        .from('ratings')
        .select('stars')
        .eq('rater_user_id', userId)
        .eq('order_id', pedidoId);
    int? pior;
    for (final linha in (linhas as List)) {
      final estrelas = ((linha as Map)['stars'] as num?)?.toInt();
      if (estrelas != null && (pior == null || estrelas < pior)) {
        pior = estrelas;
      }
    }
    return pior;
  }

  static ({String id, String? email})? _sessaoReal() {
    final u = Supabase.instance.client.auth.currentUser;
    if (u == null || u.isAnonymous) return null;
    return (id: u.id, email: u.email);
  }

  /// Chamado pelo ecrã de avaliação do pedido, depois de a avaliação ficar
  /// gravada. Decide e, se for caso disso, mostra a caixa da loja de apps.
  ///
  /// Nunca lança e nunca mostra erro: se algo falhar, a pessoa simplesmente
  /// não vê o pedido de avaliação (o erro vai para o registo de depuração).
  ///
  /// [comPercalco]: a avaliação ficou gravada mas a gorjeta ou a foto falhou.
  /// Fica lembrado para o pedido inteiro: se o percalço foi no estafeta, a
  /// loja avaliada a seguir também não pede.
  Future<DecisaoAvaliacaoLoja> depoisDeAvaliar({
    required OrderModel pedido,
    required RatingSubjectType avaliado,
    required int estrelas,
    bool comPercalco = false,
  }) async {
    try {
      final anterior = _piorNota[pedido.id];
      final pior =
          (anterior == null || estrelas < anterior) ? estrelas : anterior;
      _piorNota[pedido.id] = pior;
      if (comPercalco) _comPercalco.add(pedido.id);
      if (faltaAvaliarALoja(pedido, avaliado)) {
        return DecisaoAvaliacaoLoja.faltaAvaliarALoja;
      }
      if (_comPercalco.contains(pedido.id)) {
        return DecisaoAvaliacaoLoja.avaliacaoComPercalco;
      }
      if (_aPedir) return DecisaoAvaliacaoLoja.jaAPedir;
      _aPedir = true;
      try {
        return await _decidirEPedir(pedido, pior);
      } finally {
        _aPedir = false;
      }
    } catch (e) {
      debugPrint('[PedirAvaliacaoLoja] falhou sem estragar nada: $e');
      return DecisaoAvaliacaoLoja.lojaIndisponivel;
    }
  }

  /// A pior nota do pedido no servidor, com tempo-limite. Nunca lança (pode
  /// ficar sem ninguém à espera): `lidas: false` = não se conseguiu ler.
  Future<({bool lidas, int? pior})> _lerPiorNota(
      String pedidoId, String userId) async {
    try {
      final pior = await _piorNotaNoServidor(pedidoId, userId)
          .timeout(_esperaPelasNotas);
      return (lidas: true, pior: pior);
    } catch (e) {
      debugPrint('[PedirAvaliacaoLoja] não li as notas do pedido, não peço: $e');
      return (lidas: false, pior: null);
    }
  }

  Future<DecisaoAvaliacaoLoja> _decidirEPedir(
      OrderModel pedido, int estrelas) async {
    final plataforma = _plataforma();
    final sessao = _sessao();
    final agora = _agora();
    final bool interruptor;
    final int dias;
    try {
      (interruptor, dias) = await (_interruptorLigado(), _diasEntrePedidos())
          .wait
          .timeout(_esperaPeloInterruptor);
    } catch (e) {
      debugPrint('[PedirAvaliacaoLoja] o interruptor não respondeu, não peço: $e');
      return DecisaoAvaliacaoLoja.demorouDemais;
    }

    final prefs = await SharedPreferences.getInstance();
    final chave =
        sessao == null ? null : chaveUltimoPedidoAvaliacaoLoja(sessao.id);
    final guardado = chave == null ? null : prefs.getString(chave);
    final doAparelho =
        guardado == null ? null : DateTime.tryParse(guardado)?.toUtc();

    DecisaoAvaliacaoLoja decide(bool contaDemo, DateTime? ultimo) =>
        decidirPedirAvaliacaoLoja(
          interruptorLigado: interruptor,
          naWeb: _naWeb(),
          plataformaComLoja: plataforma == TargetPlatform.android ||
              plataforma == TargetPlatform.iOS,
          temSessao: sessao != null,
          contaDeDemonstracao: contaDemo,
          pedidoDeTeste: pedido.isTestOrder,
          estadoDoPedido: pedido.status,
          estrelas: estrelas,
          agora: agora,
          ultimoPedido: ultimo,
          diasEntrePedidos: dias,
        );

    // 1) Com o que se sabe no aparelho. Se já chega para não pedir, nem se
    //    incomoda o servidor.
    final demoPeloEmail = emailDeDemonstracao(sessao?.email);
    final previa = decide(demoPeloEmail, doAparelho);
    if (previa != DecisaoAvaliacaoLoja.pedir) return previa;

    // 2) Com o que o servidor sabe (outro aparelho, conta de demonstração).
    //    As notas do pedido (2b) pedem-se já, ao mesmo tempo: uma espera em
    //    vez de duas em fila.
    final notasDoPedido = _lerPiorNota(pedido.id, sessao!.id);
    EstadoServidorAvaliacaoLoja? servidor;
    try {
      servidor = await _lerServidor();
    } catch (e) {
      debugPrint('[PedirAvaliacaoLoja] servidor não respondeu, vale o aparelho: $e');
    }
    final doServidor = servidor?.ultimoPedidoEm;
    final ultimo = (doServidor != null &&
            (doAparelho == null || doServidor.isAfter(doAparelho)))
        ? doServidor
        : doAparelho;
    final decisao = decide(demoPeloEmail || (servidor?.contaDemo ?? false), ultimo);
    if (decisao != DecisaoAvaliacaoLoja.pedir) {
      // O servidor lembrava-se de um pedido que o aparelho não tinha: copia-se
      // para a próxima vez já não ser preciso perguntar.
      if (decisao == DecisaoAvaliacaoLoja.dentroDoPrazo &&
          ultimo != null &&
          ultimo != doAparelho) {
        await prefs.setString(chave!, ultimo.toIso8601String());
      }
      return decisao;
    }

    // 2b) As notas que esta pessoa já deu a este pedido e que estão no
    //     servidor (o estafeta avaliado noutra sessão da app, por exemplo):
    //     vale a pior entre a memória e o servidor. Se não se conseguir ler a
    //     tempo, na dúvida NÃO se pede (e não se gasta a vez).
    final notas = await notasDoPedido;
    if (!notas.lidas) return DecisaoAvaliacaoLoja.notasPorConfirmar;
    final piorNoServidor = notas.pior;
    if (piorNoServidor != null && piorNoServidor < 5) {
      _piorNota[pedido.id] = piorNoServidor;
      return DecisaoAvaliacaoLoja.menosDeCincoEstrelas;
    }

    // 3) A loja de apps existe neste aparelho?
    if (!await _lojaDisponivel()) return DecisaoAvaliacaoLoja.lojaIndisponivel;

    // 3b) Teto total: se as leituras demoraram, a pessoa já está noutro
    //     ecrã. Não se mostra e não se gasta a vez.
    if (_agora().difference(agora) > _tetoTotal) {
      return DecisaoAvaliacaoLoja.demorouDemais;
    }

    // 4) Gasta-se a vez ANTES de pedir: se a app fechar a meio, não se pede
    //    duas vezes. A data fica no aparelho; o registo no servidor segue
    //    sozinho, sem atrasar a caixa (se falhar, vale a data do aparelho).
    await prefs.setString(chave!, agora.toIso8601String());
    unawaited(Future<void>.sync(() => _registarNoServidor(
            pedido.id, plataforma == TargetPlatform.iOS ? 'ios' : 'android'))
        .catchError((Object e) {
      debugPrint('[PedirAvaliacaoLoja] não ficou registado no servidor: $e');
    }));
    try {
      await _pedirNaLoja();
    } catch (e) {
      debugPrint('[PedirAvaliacaoLoja] a loja de apps não abriu a caixa: $e');
    }
    return DecisaoAvaliacaoLoja.pedir;
  }
}
