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
  });

  final bool ligado;
  final double taxaEntrega;
  final double taxaServico;
  final String corteTexto;
  final List<DataSemanal> datas;
  final bool rapidaDisponivel;
  final double taxaRapida;

  static const desligada = OpcoesSemanal(ligado: false);

  factory OpcoesSemanal.fromJson(Object? raw) {
    if (raw is! Map || raw['ligado'] != true) return desligada;
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    final rap = raw['rapida'];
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
    );
  }
}

/// A escolha do cliente: terça + data + janela, ou rápida.
class EscolhaSemanal {
  const EscolhaSemanal.terca({required this.data, required this.janelaId})
      : rapida = false;
  const EscolhaSemanal.rapida()
      : rapida = true,
        data = null,
        janelaId = null;

  final bool rapida;
  final String? data;
  final String? janelaId;

  String get modo => rapida ? 'rapida' : 'terca';

  @override
  bool operator ==(Object other) =>
      other is EscolhaSemanal &&
      other.rapida == rapida &&
      other.data == data &&
      other.janelaId == janelaId;

  @override
  int get hashCode => Object.hash(rapida, data, janelaId);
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

  bool eSemanal(String? lojaId) => opcoesDe(lojaId)?.ligado == true;

  EscolhaSemanal? escolhaDe(String? lojaId) => lojaId == null ? null : _escolhas[lojaId];

  /// Taxa de entrega da escolha atual (ou a de terça se ainda não escolheu).
  double taxaEntregaDe(String? lojaId) {
    final o = opcoesDe(lojaId);
    if (o == null || !o.ligado) return 0;
    return escolhaDe(lojaId)?.rapida == true ? o.taxaRapida : o.taxaEntrega;
  }

  /// "Entrega terça" / "Entrega rápida".
  String rotuloEntrega(String? lojaId) =>
      escolhaDe(lojaId)?.rapida == true ? 'Entrega rápida' : 'Entrega terça';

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
    final d = o.datas.where((x) => x.data == e.data);
    return d.isNotEmpty && d.first.janelas.any((j) => j.id == e.janelaId);
  }

  /// Marca a escolha no servidor. Devolve `null` se ficou marcada, ou o código
  /// do erro (`data_fora_do_prazo`, `janela_invalida`, `rapida_desligada`,
  /// `sem_sessao`, `rede`…).
  Future<String?> escolher(String lojaId, EscolhaSemanal escolha) async {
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
    if (erro == 'data_fora_do_prazo' || erro == 'janela_invalida' || erro == 'rapida_desligada') {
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
    chamarParaTeste = null;
  }

  /// Frase para o cliente a partir do código de erro.
  static String mensagem(String? erro) {
    switch (erro) {
      case 'entrega_semanal_sem_escolha':
        return 'Escolha o dia e a hora da entrega.';
      case 'data_fora_do_prazo':
        return 'Essa terça já fechou. Escolha a próxima.';
      case 'janela_invalida':
        return 'Essa janela já não existe. Escolha outra.';
      case 'rapida_desligada':
        return 'A entrega rápida não está disponível agora.';
      case 'sem_sessao':
        return 'Entre na sua conta para escolher a entrega.';
      default:
        return 'Não foi possível marcar a entrega. Tente outra vez.';
    }
  }
}

