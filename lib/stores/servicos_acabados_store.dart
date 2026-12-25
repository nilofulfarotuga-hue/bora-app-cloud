import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/servico_acabado.dart';

/// Serviços acabados do cliente: histórico no separador Pedidos, o cartão "Por
/// avaliar" e o envio da nota, iguais para Lavagem, Limpeza e Casa.
class ServicosAcabadosStore extends ChangeNotifier {
  ServicosAcabadosStore({
    Future<dynamic> Function(String fn, Map<String, dynamic> params)? rpc,
    String? Function()? uid,
  })  : _rpc = rpc ??
            ((fn, params) => Supabase.instance.client.rpc(fn, params: params)),
        _uid = uid ?? (() => Supabase.instance.client.auth.currentUser?.id);

  static const _kDispensados = 'servicos_avaliacao_agora_nao';
  static const _limite = Duration(seconds: 15);

  final Future<dynamic> Function(String, Map<String, dynamic>) _rpc;
  final String? Function() _uid;

  List<ServicoAcabado> _lista = const [];
  Set<String> _dispensados = {};
  String? _dono;

  /// Vazia se a sessão mudou: nunca se mostram os serviços de outra conta.
  List<ServicoAcabado> get lista =>
      _dono != null && _dono == _uid() ? _lista : const [];

  /// Os que ainda pedem estrelas e que o cliente não mandou calar.
  List<ServicoAcabado> get porAvaliar => [
        for (final s in lista)
          if (s.podeAvaliar && !_dispensados.contains(s.chave)) s,
      ];

  ServicoAcabado? procurar(String categoria, String id) {
    for (final s in lista) {
      if (s.categoria == categoria && s.id == id) return s;
    }
    return null;
  }

  Future<void> carregar() async {
    final uid = _uid();
    if (uid == null) {
      _lista = const [];
      _dono = null;
      notifyListeners();
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      _dispensados = (prefs.getStringList(_kDispensados) ?? const []).toSet();
      final res = await _rpc('cliente_servicos_acabados', const {})
          .timeout(_limite);
      if (_uid() != uid) return;
      _lista = [
        for (final m in (res as List? ?? const []))
          if (ServicoAcabado.fromMap(Map<String, dynamic>.from(m as Map))
              case final s?)
            s,
      ];
      _dono = uid;
      notifyListeners();
    } catch (e) {
      // Fica o que já estava: uma falha de rede não apaga o histórico.
      debugPrint('ServicosAcabadosStore.carregar => $e');
    }
  }

  /// "Agora não": o cartão desaparece, mas o serviço continua no histórico com
  /// o botão Avaliar.
  Future<void> agoraNao(String categoria, String id) async {
    _dispensados = {..._dispensados, '$categoria:$id'};
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kDispensados, _dispensados.toList());
  }

  /// Grava a nota (e fecha o pedido, se faltava confirmar). Lança em erro: o
  /// ecrã é que o diz por palavras, com [textoErroAvaliar].
  Future<void> avaliar(String categoria, String id, int nota,
      {String comentario = ''}) async {
    await _rpc('servico_avaliar', {
      'p_categoria': categoria,
      'p_id': id,
      'p_nota': nota,
      'p_comentario': comentario,
    }).timeout(_limite);
    _lista = [
      for (final s in _lista)
        s.categoria == categoria && s.id == id
            ? s.comNota(nota, comentario)
            : s,
    ];
    notifyListeners();
  }
}

/// O que correu mal, por palavras (PT-PT; passa pelo `.tr` no ecrã).
String textoErroAvaliar(Object erro) {
  final t = '$erro';
  if (t.contains('ja_avaliado') || t.contains('already_rated')) {
    return 'Já avaliaste este serviço.';
  }
  if (t.contains('estado_invalido') || t.contains('booking_not_finished')) {
    return 'Só dá para avaliar depois de o serviço acabar.';
  }
  if (t.contains('sem_permissao') || t.contains('booking_not_yours')) {
    return 'Este serviço não é da conta com que entraste.';
  }
  return 'Não conseguimos guardar a tua avaliação. Vê a ligação e tenta outra vez.';
}

bool erroJaAvaliado(Object erro) =>
    '$erro'.contains('ja_avaliado') || '$erro'.contains('already_rated');
