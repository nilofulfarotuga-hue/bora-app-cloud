/// ENTREGA SEMANAL (missão loja-semanal-terca-2026-12-13 + adendo 1, 13/12/2026).
///
/// Algumas lojas (Guarda FC, Ovos Frescos) não entregam na hora: juntam as
/// encomendas da semana e entregam à terça, numa janela (Manhã, Tarde, Noite).
/// A Guarda FC tem também a "Entrega rápida (até 1 hora)". Quem diz se a loja
/// é assim, as datas, as janelas e as taxas é o servidor
/// (`entrega_semanal_opcoes`); a escolha do cliente fica marcada no servidor
/// (`client_preparar_entrega_semanal`) antes de o pedido nascer — é com ela
/// que o servidor calcula o preço e põe a hora no pedido.
///
/// Falhar a ler (sem rede, função ainda não aplicada) = loja normal: nada muda.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../utils/euros.dart';

/// Uma janela de entrega num dia (horas de Lisboa, como o servidor as manda).
class JanelaSemanal {
  const JanelaSemanal({
    required this.id,
    required this.nome,
    required this.inicio,
    required this.fim,
  });

  final String id;
  final String nome;
  final String inicio;
  final String fim;

  /// "Manhã (09:00–13:00)".
  String get rotulo => '$nome ($inicio–$fim)';

  static JanelaSemanal? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return JanelaSemanal(
      id: id,
      nome: raw['nome']?.toString() ?? id,
      inicio: raw['inicio']?.toString() ?? '',
      fim: raw['fim']?.toString() ?? '',
    );
  }
}

/// Uma data de entrega ainda aberta (antes do corte).
class DataSemanal {
  const DataSemanal({required this.data, required this.rotulo, required this.janelas});

  /// AAAA-MM-DD, tal como o servidor a manda (é o que se devolve ao marcar).
  final String data;

  /// "terça-feira, 15 de dezembro".
  final String rotulo;
  final List<JanelaSemanal> janelas;

  static DataSemanal? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final data = raw['data']?.toString() ?? '';
    if (data.isEmpty) return null;
    final js = (raw['janelas'] as List? ?? const [])
        .map(JanelaSemanal.fromJson)
        .whereType<JanelaSemanal>()
        .toList();
    return DataSemanal(data: data, rotulo: raw['rotulo']?.toString() ?? data, janelas: js);
  }
}

/// O que o servidor diz de uma loja semanal.
class OpcoesSemanal {
  const OpcoesSemanal({
    required this.ligado,
    this.taxaEntrega = 0,
    this.taxaServico = 0,
    this.corteTexto = '',
    this.datas = const [],
    this.rapidaDisponivel = false,
    this.taxaRapida = 0,
    this.modoDiario = false,
    this.levantarDisponivel = false,
    this.levantarTexto = '',
  });

  final bool ligado;
  final double taxaEntrega;
  final double taxaServico;
  final String corteTexto;
  final List<DataSemanal> datas;
  final bool rapidaDisponivel;
  final double taxaRapida;

  /// Adendo 2: entrega todos os dias (ovos) em vez de um dia fixo.
  final bool modoDiario;

  /// Adendo 2: "Levantar na loja do clube" (Guarda FC), sem taxa de entrega.
  final bool levantarDisponivel;

  /// O texto vem do servidor (`levantar_texto`), para mudar sem publicar.
  final String levantarTexto;

  static const desligada = OpcoesSemanal(ligado: false);

  factory OpcoesSemanal.fromJson(Object? raw) {
    if (raw is! Map || raw['ligado'] != true) return desligada;
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    final rap = raw['rapida'];
    final lev = raw['levantar'];
    return OpcoesSemanal(
      ligado: true,
      taxaEntrega: n(raw['taxa_entrega']),
      taxaServico: n(raw['taxa_servico']),
      corteTexto: raw['corte_texto']?.toString() ?? '',
      datas: (raw['datas'] as List? ?? const [])
          .map(DataSemanal.fromJson)
          .whereType<DataSemanal>()
          .toList(),
      rapidaDisponivel: rap is Map && rap['disponivel'] == true,
      taxaRapida: rap is Map ? n(rap['taxa']) : 0,
      modoDiario: raw['modo_diario'] == true,
      levantarDisponivel: lev is Map && lev['disponivel'] == true,
      levantarTexto: lev is Map ? (lev['texto']?.toString() ?? '') : '',
    );
  }
}

/// A escolha do cliente: dia + janela (terça ou, no modo diário, qualquer dia),
/// a entrega rápida, ou levantar na loja (adendo 2).
/// O que os cartões das listas precisam de saber de uma loja semanal/diária
/// (`entrega_semanal_lojas_resumo`).
class ResumoSemanal {
  const ResumoSemanal({
    required this.lojaId,
    required this.taxaEntrega,
    required this.modoDiario,
    required this.dias,
    this.de,
    this.ate,
  });

  final String lojaId;
  final double taxaEntrega;
  final bool modoDiario;
  final Set<int> dias;
  final int? de;
  final int? ate;

  static ResumoSemanal? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['restaurant_id']?.toString() ?? '';
    if (id.isEmpty) return null;
    int? h(Object? v) => int.tryParse((v?.toString() ?? '').split(':').first);
    return ResumoSemanal(
      lojaId: id,
      taxaEntrega: (raw['taxa_entrega'] as num?)?.toDouble() ?? 0,
      modoDiario: raw['modo_diario'] == true,
      dias: {for (final d in (raw['dias'] as List? ?? const [])) if (d is num) d.toInt()},
      de: h(raw['de']),
      ate: h(raw['ate']),
    );
  }

  /// "Todos os dias 10–20h" (ovos) / "À terça" (Guarda FC).
  String get textoHorario =>
      EntregaSemanalEstado.textoHorario(dias: dias, diario: modoDiario, de: de, ate: ate);

  bool get entregaGratis => taxaEntrega <= 0;

  /// O chip da taxa no cartão dos Restaurantes: nunca a taxa do estafeta.
  String get textoTaxa => entregaGratis ? 'Entrega grátis'.tr : eur(taxaEntrega);

  /// O rodapé do cartão em Supermercados/Lojas, em vez de "Estafeta entrega rápida".
  String get textoRodape => '{0} · {1}'.trArgs([
        entregaGratis ? 'Entrega grátis'.tr : 'Entrega {0}'.trArgs([eur(taxaEntrega)]),
        textoHorario,
      ]);
}

class EscolhaSemanal {
  const EscolhaSemanal.terca({required this.data, required this.janelaId})
      : rapida = false,
        levantar = false;
  const EscolhaSemanal.rapida()
      : rapida = true,
        levantar = false,
        data = null,
        janelaId = null;
  const EscolhaSemanal.levantar()
      : rapida = false,
        levantar = true,
        data = null,
        janelaId = null;

  final bool rapida;
  final bool levantar;
  final String? data;
  final String? janelaId;

  /// O modo que o servidor conhece ('terca' = dia + janela, também no diário).
  String get modo => rapida ? 'rapida' : (levantar ? 'levantar' : 'terca');

  @override
  bool operator ==(Object other) =>
      other is EscolhaSemanal &&
      other.rapida == rapida &&
      other.levantar == levantar &&
      other.data == data &&
      other.janelaId == janelaId;

  @override
  int get hashCode => Object.hash(rapida, levantar, data, janelaId);
}

typedef ChamarRpcSemanal = Future<Object?> Function(String fn, Map<String, dynamic> params);

class EntregaSemanalEstado extends ChangeNotifier {
  EntregaSemanalEstado._();
  static final EntregaSemanalEstado instance = EntregaSemanalEstado._();

  /// Só para testes: faz de servidor.
  @visibleForTesting
  ChamarRpcSemanal? chamarParaTeste;

  final Map<String, OpcoesSemanal> _opcoes = {};
  final Map<String, EscolhaSemanal> _escolhas = {};
  final Set<String> _aLer = {};

  Future<Object?> _rpc(String fn, Map<String, dynamic> params) async {
    final t = chamarParaTeste;
    if (t != null) return t(fn, params);
    return Supabase.instance.client.rpc(fn, params: params);
  }

  /// `null` = ainda não se sabe (não lido).
  OpcoesSemanal? opcoesDe(String? lojaId) => lojaId == null ? null : _opcoes[lojaId];

  /// 13/12/2026 (Danilo): pedido de loja semanal/diária com janela marcada —
  /// a hora é a do cliente: o parceiro não escolhe "Quando chamamos o
  /// estafeta?" e o acompanhamento não mostra o "Fica pronto" da loja.
  bool horaDoCliente(String? lojaId, DateTime? agendadoPara) =>
      agendadoPara != null && (eSemanal(lojaId) || resumoDe(lojaId) != null);

  bool eSemanal(String? lojaId) => opcoesDe(lojaId)?.ligado == true;

  EscolhaSemanal? escolhaDe(String? lojaId) => lojaId == null ? null : _escolhas[lojaId];

  /// Taxa de entrega da escolha atual (ou a de terça se ainda não escolheu).
  double taxaEntregaDe(String? lojaId) {
    final o = opcoesDe(lojaId);
    if (o == null || !o.ligado) return 0;
    final e = escolhaDe(lojaId);
    if (e?.levantar == true) return 0;
    return e?.rapida == true ? o.taxaRapida : o.taxaEntrega;
  }

  /// "Entrega terça" / "Entrega" (diário) / "Entrega grátis" (taxa a 0 €) /
  /// "Entrega rápida" / "Levantar na loja".
  String rotuloEntrega(String? lojaId) {
    final e = escolhaDe(lojaId);
    if (e?.levantar == true) return 'Levantar na loja';
    if (e?.rapida == true) return 'Entrega rápida';
    final o = opcoesDe(lojaId);
    if (o != null && o.ligado && o.taxaEntrega <= 0) return 'Entrega grátis';
    return o?.modoDiario == true ? 'Entrega' : 'Entrega terça';
  }

  /// Taxa de entrega normal da loja semanal/diária (para o cartão do topo da
  /// loja); `null` se a loja não é semanal ou ainda não se sabe.
  double? taxaEntregaDaLoja(String? lojaId) {
    final o = opcoesDe(lojaId);
    return o != null && o.ligado ? o.taxaEntrega : null;
  }

  static const _dias = ['Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado', 'Domingo'];
  static const _aoDia = ['À segunda', 'À terça', 'À quarta', 'À quinta', 'À sexta', 'Ao sábado', 'Ao domingo'];

  static int? _hora(String hhmm) => int.tryParse(hhmm.split(':').first);

  /// O que o carrinho e o pagamento mostram numa loja semanal/diária em vez
  /// da promessa de minutos (Danilo, 13/12/2026): a janela escolhida
  /// ("Segunda 14/12, Manhã 10:00–12:00"), o texto do levantamento ou
  /// "Entrega rápida até 1 hora". `null` = loja normal ou ainda sem escolha.
  String? textoChegada(String? lojaId) {
    final o = opcoesDe(lojaId);
    if (o == null || !o.ligado) return null;
    final e = escolhaDe(lojaId);
    if (e == null) return null;
    if (e.levantar) return o.levantarTexto.isEmpty ? 'Levantar na loja'.tr : o.levantarTexto;
    if (e.rapida) return 'Entrega rápida até 1 hora'.tr;
    final d = DateTime.tryParse(e.data ?? '');
    if (d == null) return null;
    final dia = '${_dias[d.weekday - 1].tr} ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    final js = o.datas.where((x) => x.data == e.data).expand((x) => x.janelas).where((j) => j.id == e.janelaId);
    if (js.isEmpty) return dia;
    final j = js.first;
    return '{0}, {1} {2}–{3}'.trArgs([dia, j.nome, j.inicio, j.fim]);
  }

  /// O tempo do topo da loja semanal/diária, em vez do "40-55 min":
  /// "Todos os dias 10–20h" (ovos), "À terça" (Guarda FC).
  /// `null` = loja normal.
  String? textoJanelasDaLoja(String? lojaId) {
    final o = opcoesDe(lojaId);
    if (o == null || !o.ligado) return resumoDe(lojaId)?.textoHorario;
    final dias = <int>{};
    int? de, ate;
    for (final d in o.datas) {
      final dt = DateTime.tryParse(d.data);
      if (dt != null) dias.add(dt.weekday);
      for (final j in d.janelas) {
        final i = _hora(j.inicio), f = _hora(j.fim);
        if (i != null && (de == null || i < de)) de = i;
        if (f != null && (ate == null || f > ate)) ate = f;
      }
    }
    return textoHorario(dias: dias, diario: o.modoDiario, de: de, ate: ate);
  }

  /// "Todos os dias 10–20h" / "À terça" / "Terça, Sexta" / "Por marcação".
  static String textoHorario({required Set<int> dias, required bool diario, int? de, int? ate}) {
    final horas = de != null && ate != null ? ' $de–${ate}h' : '';
    if (diario || dias.length == 7) return '${'Todos os dias'.tr}$horas';
    if (dias.isEmpty) return 'Por marcação'.tr;
    final ord = dias.toList()..sort();
    if (ord.length == 1) return _aoDia[ord.first - 1].tr;
    return ord.map((x) => _dias[x - 1].tr).join(', ');
  }

  // ── Cartões das listas (13/12/2026, ~22:50): UMA chamada para todas ──────
  final Map<String, ResumoSemanal> _resumo = {};
  DateTime? _resumoLidoEm;
  bool _resumoALer = false;

  /// O resumo da loja para os cartões das listas; `null` = loja normal (ou
  /// ainda não se sabe).
  ResumoSemanal? resumoDe(String? lojaId) => lojaId == null ? null : _resumo[lojaId];

  /// Lê o resumo das lojas semanais/diárias (`entrega_semanal_lojas_resumo`).
  /// Uma vez por sessão; se falhar tenta outra vez passado um minuto.
  Future<void> carregarResumo() async {
    final lido = _resumoLidoEm;
    if (_resumoALer || _resumoOk) return;
    if (lido != null && DateTime.now().difference(lido) < const Duration(minutes: 1)) return;
    _resumoALer = true;
    try {
      final r = await _rpc('entrega_semanal_lojas_resumo', const {});
      if (r is List) {
        _resumo
          ..clear()
          ..addEntries(r.map(ResumoSemanal.fromJson).whereType<ResumoSemanal>().map((x) => MapEntry(x.lojaId, x)));
        _resumoOk = true;
      }
    } catch (e) {
      debugPrint('[EntregaSemanal] resumo das listas falhou: $e');
    } finally {
      _resumoLidoEm = DateTime.now();
      _resumoALer = false;
      notifyListeners();
    }
  }

  bool _resumoOk = false;

  /// Pergunta ao servidor se a loja é semanal (uma vez; [forcar] relê).
  Future<void> verificarLoja(String? lojaId, {bool forcar = false}) async {
    if (lojaId == null || lojaId.isEmpty) return;
    if (!forcar && (_opcoes.containsKey(lojaId) || _aLer.contains(lojaId))) return;
    _aLer.add(lojaId);
    try {
      final r = await _rpc('entrega_semanal_opcoes', {'p_restaurant_id': lojaId});
      _opcoes[lojaId] = OpcoesSemanal.fromJson(r);
      final esc = _escolhas[lojaId];
      final o = _opcoes[lojaId]!;
      // A escolha antiga deixou de valer (passou o corte, janela mudou, rápida desligada)?
      if (esc != null && !_escolhaValida(o, esc)) _escolhas.remove(lojaId);
    } catch (e) {
      debugPrint('[EntregaSemanal] opções de $lojaId falharam: $e');
      _opcoes.putIfAbsent(lojaId, () => OpcoesSemanal.desligada);
    } finally {
      _aLer.remove(lojaId);
      notifyListeners();
    }
  }

  static bool _escolhaValida(OpcoesSemanal o, EscolhaSemanal e) {
    if (!o.ligado) return false;
    if (e.rapida) return o.rapidaDisponivel;
    if (e.levantar) return o.levantarDisponivel;
    final d = o.datas.where((x) => x.data == e.data);
    return d.isNotEmpty && d.first.janelas.any((j) => j.id == e.janelaId);
  }

  /// Só para testes: diz se há sessão (sem isto lê o Supabase).
  @visibleForTesting
  bool Function()? temSessaoParaTeste;

  bool get _temSessao =>
      temSessaoParaTeste?.call() ??
      (chamarParaTeste != null || Supabase.instance.client.auth.currentSession != null);

  /// Marca a escolha no servidor. Devolve `null` se ficou marcada, ou o código
  /// do erro (`data_fora_do_prazo`, `janela_invalida`, `rapida_desligada`,
  /// `sem_sessao`, `rede`…).
  ///
  /// 14/12/2026 (link do Guarda FC sem conta): o visitante não tem sessão e o
  /// servidor não marca nada (`sem_sessao`). A escolha fica guardada só no
  /// carrinho, se for uma das que a loja oferece; o "Finalizar pedido" pede a
  /// conta e marca-a no servidor ([prepararAntesDeCriar]) antes do pagamento.
  Future<String?> escolher(String lojaId, EscolhaSemanal escolha) async {
    if (!_temSessao) {
      final o = opcoesDe(lojaId);
      if (o == null || !_escolhaValida(o, escolha)) return 'janela_invalida';
      _escolhas[lojaId] = escolha;
      notifyListeners();
      return null;
    }
    final erro = await _marcar(lojaId, escolha);
    if (erro == null) {
      _escolhas[lojaId] = escolha;
      notifyListeners();
    }
    return erro;
  }

  Future<String?> _marcar(String lojaId, EscolhaSemanal e) async {
    try {
      final r = await _rpc('client_preparar_entrega_semanal', {
        'p_restaurant_id': lojaId,
        'p_modo': e.modo,
        'p_data': e.data,
        'p_janela': e.janelaId,
      });
      if (r is Map && r['ok'] == true) return null;
      return r is Map ? (r['error']?.toString() ?? 'erro') : 'erro';
    } catch (err) {
      debugPrint('[EntregaSemanal] marcar falhou: $err');
      return 'rede';
    }
  }

  /// Antes de criar o pedido (dinheiro) ou o pagamento (cartão/MB Way): volta
  /// a marcar a escolha, para não ter expirado. `null` = pode seguir.
  Future<String?> prepararAntesDeCriar(String? lojaId) async {
    if (!eSemanal(lojaId)) return null;
    final e = escolhaDe(lojaId);
    if (e == null) return 'entrega_semanal_sem_escolha';
    final erro = await _marcar(lojaId!, e);
    if (erro == 'data_fora_do_prazo' ||
        erro == 'janela_invalida' ||
        erro == 'janela_fechada' ||
        erro == 'rapida_desligada' ||
        erro == 'levantar_desligado') {
      _escolhas.remove(lojaId);
      notifyListeners();
      unawaited(verificarLoja(lojaId, forcar: true));
    }
    return erro;
  }

  /// Depois do pedido criado: a próxima compra escolhe de novo.
  void limpar(String? lojaId) {
    if (lojaId == null) return;
    if (_escolhas.remove(lojaId) != null) notifyListeners();
  }

  @visibleForTesting
  void repor() {
    _opcoes.clear();
    _escolhas.clear();
    _aLer.clear();
    _resumo.clear();
    _resumoLidoEm = null;
    _resumoALer = false;
    _resumoOk = false;
    chamarParaTeste = null;
    temSessaoParaTeste = null;
  }

  /// Frase para o cliente a partir do código de erro.
  static String mensagem(String? erro) {
    switch (erro) {
      case 'entrega_semanal_sem_escolha':
        return 'Escolha o dia e a hora da entrega.';
      case 'data_fora_do_prazo':
        return 'Esse dia já fechou. Escolha o próximo.';
      case 'janela_invalida':
        return 'Essa janela já não existe. Escolha outra.';
      case 'janela_fechada':
        return 'Essa janela já fechou. Escolha outra.';
      case 'levantar_desligado':
        return 'O levantamento não está disponível nesta loja.';
      case 'rapida_desligada':
        return 'A entrega rápida não está disponível agora.';
      case 'sem_sessao':
        return 'Entre na sua conta para escolher a entrega.';
      default:
        return 'Não foi possível marcar a entrega. Tente outra vez.';
    }
  }
}

