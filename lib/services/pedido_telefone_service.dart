// nota-90 B38 (06/12/2026): pedido por TELEFONE pago por link. O painel admin
// (PT-BR) lê e mexe só pelas RPCs admin_* da base. Nada aqui calcula dinheiro:
// os valores vêm da cotação oficial gravada na base (cobrar_cents).
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/hora_lisboa.dart';
import 'interruptores_app.dart';

/// Um pedido por telefone, como o painel o vê.
class PedidoTelefone {
  PedidoTelefone(this.dados);
  final Map<String, dynamic> dados;

  String get id => '${dados['id'] ?? ''}';
  String get estado => '${dados['estado'] ?? ''}';
  bool get teste => dados['is_teste'] == true;
  String get loja => '${dados['loja'] ?? '—'}';
  String get nome => '${dados['nome_quem_liga'] ?? ''}';
  String get telefone => '${dados['telefone_quem_liga'] ?? ''}';
  String get pagador => '${dados['pagador'] ?? ''}';
  String? get link => dados['link'] as String?;
  int? get cobrarCents => (dados['cobrar_cents'] as num?)?.toInt();
  String? get orderId => dados['order_id'] as String?;
  List<Map<String, dynamic>> get itens => _lista(dados['itens']);
  List<Map<String, dynamic>> get mensagens => _lista(dados['mensagens']);

  /// Só se cancela no painel antes de haver pagamento em curso (a base volta a confirmar).
  bool get podeCancelar =>
      const {'rascunho', 'cotado', 'por_pagar'}.contains(estado);

  static List<Map<String, dynamic>> _lista(Object? v) => (v is List ? v : const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
}

/// Estado em PT-BR para o painel.
String rotuloEstadoPedidoTelefone(String estado) => switch (estado) {
      'rascunho' => 'Montando',
      'cotado' => 'Cotado (sem link)',
      'por_pagar' => 'Link enviado, esperando pagamento',
      'a_pagar' => 'Pagamento em andamento',
      'pago' => 'Pago (pedido criado)',
      'entregue' => 'Entregue',
      'cancelado' => 'Cancelado',
      'expirado' => 'Link expirado',
      _ => estado,
    };

/// Estado de uma mensagem (link, pago, entregue) em PT-BR.
String rotuloEstadoMensagem(String estado) => switch (estado) {
      'por_enviar' => 'Na fila',
      'enviada' => 'Enviada',
      'falhou' => 'Falhou',
      'sem_canal' => 'Sem SMS: enviar à mão',
      'apagada' => 'Apagada (RGPD)',
      _ => estado,
    };

/// Cêntimos → "17,69 €" (só para mostrar; os valores vêm da base).
String euros(int? cents) {
  if (cents == null) return '—';
  final neg = cents < 0;
  final c = cents.abs();
  final s = '${c ~/ 100},${(c % 100).toString().padLeft(2, '0')} €';
  return neg ? '-$s' : s;
}

/// CSV (separador ;) dos pedidos, para o botão Exportar.
String csvPedidosTelefone(List<PedidoTelefone> lista) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
  return <String>[
    'id;criado_lisboa;estado;teste;loja;nome;telefone;itens;total_eur;pagador;pagador_nome;pedido;motivo',
    for (final p in lista)
      [
        p.id,
        dataHoraLisboa(p.dados['criado_em']),
        rotuloEstadoPedidoTelefone(p.estado),
        p.teste ? 'sim' : 'não',
        p.loja,
        p.nome,
        p.telefone,
        p.itens.map((i) => '${i['quantidade']}x ${i['nome']}').join(', '),
        p.cobrarCents == null ? '' : euros(p.cobrarCents).replaceAll(' €', ''),
        p.pagador == 'familiar' ? 'familiar' : (p.pagador.isEmpty ? '' : 'quem ligou'),
        p.dados['pagador_nome'],
        p.orderId,
        p.dados['motivo'],
      ].map(c).join(';'),
  ].join('\n');
}

class PedidoTelefoneService {
  PedidoTelefoneService([this._cliente]);
  final SupabaseClient? _cliente;
  // Só se pede o Supabase quando é preciso (os testes trocam os métodos e nunca o tocam).
  SupabaseClient get _sb => _cliente ?? Supabase.instance.client;

  Future<List<PedidoTelefone>> listar({int dias = 30}) async {
    final r = await _sb.rpc('admin_pedidos_telefone_listar', params: {'p_dias': dias});
    return (r is List ? r : const [])
        .whereType<Map>()
        .map((e) => PedidoTelefone(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Map<String, dynamic>> resumo() async {
    final r = await _sb.rpc('admin_pedidos_telefone_resumo');
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }

  /// Devolve null quando correu bem, ou o motivo (PT-BR) quando não.
  Future<String?> cancelar(String id, String motivo) async {
    final r = await _sb.rpc('admin_pedido_telefone_cancelar',
        params: {'p_id': id, 'p_motivo': motivo});
    if (r is Map && r['ok'] == true) return null;
    final erro = r is Map ? '${r['erro']}' : 'erro';
    return switch (erro) {
      'motivo_obrigatorio' => 'Escreva o motivo (pelo menos 3 letras).',
      'nao_da_para_cancelar' =>
        'Já tem pagamento em andamento ou feito: cancele pelo pedido normal (que trata a devolução).',
      _ => 'Não deu para cancelar ($erro).',
    };
  }

  Future<bool> marcarMensagemEnviada(int mensagemId) async {
    final r = await _sb.rpc('admin_pedido_telefone_mensagem_enviada',
        params: {'p_mensagem_id': mensagemId});
    return r is Map && r['ok'] == true;
  }

  /// Liga/desliga o pedido por telefone (o mesmo caminho dos outros interruptores).
  Future<void> ligar(bool ligado) => _sb.rpc('admin_update_setting',
      params: {'p_key': InterruptoresApp.pedidoTelefone, 'p_value': ligado});
}
