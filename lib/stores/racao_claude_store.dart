// 29/11/2026 (missão economia-api-2026-11-29, B5): lê e muda a ração diária do crédito do Claude.
// RPCs: admin_credito_claude_hoje() (ler) e admin_ia_racao_gravar(p_racao_dia_usd, p_reserva_clientes_pct)
// (só administrador; vazio = ração automática; fica no registo de auditoria do admin).

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/racao_claude_model.dart';

abstract class RacaoClaudeFonte {
  Future<Object?> ler();
  Future<Object?> gravar({required double? racaoDiaUsd, double? reservaClientesPct});
}

class RacaoClaudeFonteSupabase implements RacaoClaudeFonte {
  SupabaseClient get _sb => Supabase.instance.client;

  @override
  Future<Object?> ler() async => await _sb.rpc('admin_credito_claude_hoje');

  @override
  Future<Object?> gravar({required double? racaoDiaUsd, double? reservaClientesPct}) async =>
      await _sb.rpc('admin_ia_racao_gravar', params: {
        'p_racao_dia_usd': racaoDiaUsd,
        'p_reserva_clientes_pct': reservaClientesPct,
      });
}

class RacaoClaudeStore extends ChangeNotifier {
  RacaoClaudeStore({RacaoClaudeFonte? fonte}) : fonte = fonte ?? RacaoClaudeFonteSupabase();

  final RacaoClaudeFonte fonte;

  RacaoClaude? racao;
  Object? erro;
  bool carregando = false;
  bool gravando = false;

  Future<void> carregar() async {
    carregando = true;
    notifyListeners();
    try {
      racao = RacaoClaude.fromJson(await fonte.ler());
      erro = null;
    } catch (e) {
      erro = e;
    }
    carregando = false;
    notifyListeners();
  }

  /// [racaoDiaUsd] null = volta à ração automática. Lança se a escrita falhar.
  Future<void> gravar({required double? racaoDiaUsd, double? reservaClientesPct}) async {
    gravando = true;
    notifyListeners();
    try {
      racao = RacaoClaude.fromJson(await fonte.gravar(racaoDiaUsd: racaoDiaUsd, reservaClientesPct: reservaClientesPct));
      erro = null;
    } finally {
      gravando = false;
      notifyListeners();
    }
  }
}
