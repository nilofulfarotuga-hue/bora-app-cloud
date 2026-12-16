// 16/12/2026 (missão vendas-whatsapp): painel (PT-BR) das vendas feitas pela
// conversa do WhatsApp da loja. Só LÊ (tabelas vendas_whatsapp_*, leitura só
// para admin por RLS) e liga/desliga o interruptor pelo admin_update_setting
// auditado. Nada aqui calcula dinheiro: os totais são os gravados na base.
import 'package:supabase_flutter/supabase_flutter.dart';

import 'interruptores_app.dart';

/// Uma compra feita pela conversa.
class VendaWhatsApp {
  VendaWhatsApp(this.dados);
  final Map<String, dynamic> dados;

  int get id => (dados['id'] as num?)?.toInt() ?? 0;
  String get numero => '${dados['numero'] ?? ''}';
  String get loja => '${dados['loja'] ?? '—'}';
  String get metodo => '${dados['metodo'] ?? ''}';
  String get estado => '${dados['estado'] ?? ''}';
  int? get totalCents => (dados['total_cents'] as num?)?.toInt();
  String? get orderId => dados['order_id'] as String?;
  String? get link => dados['link'] as String?;
  int? get avaliacao => (dados['avaliacao'] as num?)?.toInt();
  bool get teste => dados['teste'] == true;
  bool get contaCriada => dados['conta_criada'] == true;
  String? get criadoEm => dados['criado_em'] as String?;
}

/// Uma conversa de venda (o passo do guião em que cada número está).
class ConversaVendaWhatsApp {
  ConversaVendaWhatsApp(this.dados);
  final Map<String, dynamic> dados;

  String get numero => '${dados['numero'] ?? ''}';
  String get passo => '${dados['passo'] ?? ''}';
  bool get teste => dados['teste'] == true;
  int get itens => (dados['carrinho'] is List) ? (dados['carrinho'] as List).length : 0;
  String? get ultimaMsgEm => dados['ultima_msg_em'] as String?;
  bool get lembrado => dados['lembrete_em'] != null;
}

/// Método em PT-BR.
String rotuloMetodoVenda(String m) => switch (m) {
      'dinheiro' => 'Dinheiro na entrega',
      'cartao' => 'Cartão (link)',
      'mbway' => 'MB Way (link)',
      _ => m,
    };

/// Estado da compra em PT-BR.
String rotuloEstadoVenda(String e) => switch (e) {
      'criado' => 'Pedido feito',
      'a_pagar' => 'Aguardando pagamento',
      'pago' => 'Pago',
      'entregue' => 'Entregue',
      'cancelado' => 'Cancelado',
      'expirado' => 'Link expirou',
      _ => e,
    };

/// Passo do guião em PT-BR (para a aba Conversas).
String rotuloPassoVenda(String p) {
  if (p.startsWith('cad_')) return 'Cadastro (1ª compra)';
  return switch (p) {
    'inicio' || 'fim' => 'Sem venda em curso',
    'categoria' => 'Escolhendo o que precisa',
    'loja' => 'Escolhendo a loja',
    'produtos' || 'escolher_produto' || 'quantidade' || 'mais' => 'Montando o carrinho',
    'sugestao' => 'Sugestão do vendedor',
    'resumo' || 'mudar' || 'tirar' => 'Vendo o resumo',
    'quando' || 'marcar_hora' => 'Escolhendo a hora',
    'pagamento' => 'Escolhendo o pagamento',
    'a_pagar' => 'Com link de pagamento',
    _ => p,
  };
}

String eurosCents(int? cents) =>
    cents == null ? '—' : '${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} €';

String _csv(Object? v) {
  final s = '${v ?? ''}';
  return (s.contains(';') || s.contains('"') || s.contains('\n')) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// CSV das compras (separador ";" para o Excel PT).
String csvVendasWhatsApp(List<VendaWhatsApp> lista) {
  final b = StringBuffer('data;numero;loja;metodo;total;estado;pedido;estrelas;conta_criada;teste\n');
  for (final v in lista) {
    b.writeln([
      v.criadoEm, v.numero, v.loja, rotuloMetodoVenda(v.metodo), eurosCents(v.totalCents),
      rotuloEstadoVenda(v.estado), v.orderId, v.avaliacao, v.contaCriada ? 'sim' : 'não', v.teste ? 'sim' : 'não',
    ].map(_csv).join(';'));
  }
  return b.toString();
}

class VendasWhatsappService {
  VendasWhatsappService({SupabaseClient? client}) : _client = client;
  final SupabaseClient? _client;
  SupabaseClient get _sb => _client ?? Supabase.instance.client;

  Future<Map<String, dynamic>> resumo() async {
    final r = await _sb.rpc('admin_vendas_whatsapp_resumo', params: {'p_dias': 30});
    return r is Map ? Map<String, dynamic>.from(r) : const {};
  }

  Future<List<VendaWhatsApp>> compras() async {
    final r = await _sb.from('vendas_whatsapp_pedidos').select()
        .order('criado_em', ascending: false).limit(300);
    return (r as List).map((e) => VendaWhatsApp(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<List<ConversaVendaWhatsApp>> conversas() async {
    final r = await _sb.from('vendas_whatsapp_conversas').select()
        .order('ultima_msg_em', ascending: false).limit(200);
    return (r as List).map((e) => ConversaVendaWhatsApp(Map<String, dynamic>.from(e as Map))).toList();
  }

  /// Contas criadas na conversa (users.origem = 'whatsapp').
  Future<List<Map<String, dynamic>>> contasCriadas() async {
    final r = await _sb.from('users').select('id, name, phone, email, created_at')
        .eq('origem', 'whatsapp').order('created_at', ascending: false).limit(300);
    return (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> ligar(bool ligado) => _sb.rpc('admin_update_setting',
      params: {'p_key': InterruptoresApp.vendasWhatsapp, 'p_value': ligado});
}
