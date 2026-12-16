/// ENTREGAS PRÓPRIAS — painel do Danilo (16/12/2026, missão ovos-entrega-propria). PT-BR.
///
/// Lojas que entregam elas mesmas (Ovos Fulfaro): os pedidos de hoje e de amanhã
/// separados por horário (10h–12h, 14h–16h, 18h–20h). Cada entrega mostra o
/// cliente e o telefone (ligar), a morada (Google Maps), os itens, o valor e a
/// forma de pagamento (em dinheiro: quanto cobrar). Botões "Abrir rota" (Google
/// Maps com todas as moradas do horário, a partir da loja), "A caminho" e
/// "Entregue" (RPC `entrega_propria_marcar`). Nenhum valor é calculado aqui.
library;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../services/entrega_propria_localizacao.dart';
import '../../utils/hora_lisboa_ext.dart';
import '_admin_rpc_errors.dart';

// ─── Porta para o servidor (os testes trocam-na) ──────────────────────────────

abstract class EntregasPropriasApi {
  Future<Map<String, dynamic>> carregar({int dias = 2});
  Future<Map<String, dynamic>> marcar(String orderId, String acao);
}

class EntregasPropriasSupabase implements EntregasPropriasApi {
  @override
  Future<Map<String, dynamic>> carregar({int dias = 2}) async {
    final r = await Supabase.instance.client
        .rpc('admin_entregas_proprias', params: {'p_dias': dias});
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }

  @override
  Future<Map<String, dynamic>> marcar(String orderId, String acao) async {
    final r = await Supabase.instance.client.rpc('entrega_propria_marcar',
        params: {'p_order_id': orderId, 'p_acao': acao});
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }
}

// ─── Modelos do que o servidor devolve ────────────────────────────────────────

class EntregaPropriaLoja {
  const EntregaPropriaLoja({
    required this.id,
    required this.nome,
    this.morada = '',
    this.lat,
    this.lng,
    this.janelas = const [],
  });

  final String id;
  final String nome;
  final String morada;
  final double? lat;
  final double? lng;
  final List<JanelaDaLoja> janelas;

  factory EntregaPropriaLoja.fromJson(Map<String, dynamic> m) => EntregaPropriaLoja(
        id: '${m['id']}',
        nome: '${m['nome'] ?? ''}',
        morada: '${m['morada'] ?? ''}',
        lat: (m['lat'] as num?)?.toDouble(),
        lng: (m['lng'] as num?)?.toDouble(),
        janelas: (m['janelas'] is List)
            ? [for (final j in m['janelas'] as List) JanelaDaLoja.fromJson(Map<String, dynamic>.from(j))]
            : const [],
      );
}

class JanelaDaLoja {
  const JanelaDaLoja({required this.nome, required this.inicio, required this.fim});
  final String nome;
  final String inicio; // "14:00"
  final String fim; // "16:00"

  /// "14h–16h"
  String get horas => '${_h(inicio)}h–${_h(fim)}h';

  factory JanelaDaLoja.fromJson(Map<String, dynamic> m) => JanelaDaLoja(
        nome: '${m['nome'] ?? ''}',
        inicio: '${m['inicio'] ?? ''}',
        fim: '${m['fim'] ?? ''}',
      );

  static String _h(String hhmm) {
    final p = hhmm.split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0;
    return m == 0 ? '$h' : '$h:${m.toString().padLeft(2, '0')}';
  }
}

class EntregaPropriaPedido {
  const EntregaPropriaPedido({
    required this.id,
    required this.restaurantId,
    required this.loja,
    required this.status,
    this.scheduledFor,
    this.createdAt,
    this.janelaNome = '',
    this.janelaInicio = '',
    this.janelaFim = '',
    this.customerName = '',
    this.clientPhone = '',
    this.dropoffAddress = '',
    this.lat,
    this.lng,
    this.items = const [],
    this.total = 0,
    this.cashTotalDue,
    this.paymentMethod = 'cash',
    this.paymentStatus = '',
    this.deliveredAt,
    this.customerNotes = '',
    this.isTest = false,
  });

  final String id;
  final String restaurantId;
  final String loja;
  final String status;
  final DateTime? scheduledFor;
  final DateTime? createdAt;
  final String janelaNome;
  final String janelaInicio;
  final String janelaFim;
  final String customerName;
  final String clientPhone;
  final String dropoffAddress;
  final double? lat;
  final double? lng;
  final List<Map<String, dynamic>> items;
  final double total;
  final double? cashTotalDue;
  final String paymentMethod;
  final String paymentStatus;
  final DateTime? deliveredAt;
  final String customerNotes;
  final bool isTest;

  /// O instante que manda na ordem e no dia: a hora marcada; sem ela, a criação.
  DateTime? get quando => scheduledFor ?? createdAt;

  bool get entregue => status == 'delivered';
  bool get aCaminho => status == 'onTheWay' || status == 'pickedUp';
  bool get pendente => !entregue && status != 'cancelled' && status != 'rejected';

  /// Chave do horário: "14:00–16:00" (vazia quando o servidor não soube).
  String get janelaChave =>
      janelaInicio.isEmpty ? '' : '$janelaInicio–$janelaFim';

  factory EntregaPropriaPedido.fromJson(Map<String, dynamic> m) {
    final j = m['janela'] is Map ? Map<String, dynamic>.from(m['janela']) : const <String, dynamic>{};
    return EntregaPropriaPedido(
      id: '${m['id']}',
      restaurantId: '${m['restaurant_id'] ?? ''}',
      loja: '${m['loja'] ?? ''}',
      status: '${m['status'] ?? ''}',
      scheduledFor: _data(m['scheduled_for']),
      createdAt: _data(m['created_at']),
      janelaNome: '${j['nome'] ?? ''}',
      janelaInicio: '${j['inicio'] ?? ''}',
      janelaFim: '${j['fim'] ?? ''}',
      customerName: '${m['customer_name'] ?? ''}',
      clientPhone: '${m['client_phone'] ?? ''}',
      dropoffAddress: '${m['dropoff_address'] ?? ''}',
      lat: (m['dropoff_lat'] as num?)?.toDouble(),
      lng: (m['dropoff_lng'] as num?)?.toDouble(),
      items: (m['items'] is List)
          ? [for (final i in m['items'] as List) if (i is Map) Map<String, dynamic>.from(i)]
          : const [],
      total: _num(m['total']),
      cashTotalDue: m['cash_total_due'] == null ? null : _num(m['cash_total_due']),
      paymentMethod: '${m['payment_method'] ?? 'cash'}',
      paymentStatus: '${m['payment_status'] ?? ''}',
      deliveredAt: _data(m['delivered_at']),
      customerNotes: '${m['customer_notes'] ?? ''}',
      isTest: m['is_test'] == true,
    );
  }

  static DateTime? _data(Object? v) =>
      v == null ? null : DateTime.tryParse(v.toString())?.toUtc();
  static double _num(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '.')) ?? 0;
}

// ─── Regras puras (testáveis sem ecrã) ────────────────────────────────────────

/// "15,89 €"
String euroPtBr(num v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';

/// Dia de Lisboa (AAAA-MM-DD) de um instante.
String diaLisboaDe(DateTime instante) {
  final l = instante.toLisboa();
  return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
}

/// Só os pedidos de um dia (Lisboa), pela ordem do horário.
List<EntregaPropriaPedido> pedidosDoDia(List<EntregaPropriaPedido> todos, String dia) {
  final l = [for (final p in todos) if (p.quando != null && diaLisboaDe(p.quando!) == dia) p];
  l.sort((a, b) => a.quando!.compareTo(b.quando!));
  return l;
}

/// Agrupa por horário ("14:00–16:00"), na ordem das horas. Pedidos fora de
/// qualquer horário ficam no grupo "" (o ecrã chama-lhe "Fora dos horários").
Map<String, List<EntregaPropriaPedido>> agruparPorJanela(List<EntregaPropriaPedido> pedidos) {
  final grupos = <String, List<EntregaPropriaPedido>>{};
  final ordenados = [...pedidos]..sort((a, b) {
      final c = a.janelaInicio.compareTo(b.janelaInicio);
      if (c != 0) return c;
      return (a.quando ?? DateTime(2000)).compareTo(b.quando ?? DateTime(2000));
    });
  for (final p in ordenados) {
    grupos.putIfAbsent(p.janelaChave, () => []).add(p);
  }
  return grupos;
}

/// Link do Google Maps para UMA morada.
Uri urlMapa(String morada) => Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': morada});

/// Rota no Google Maps a partir da loja, com todas as moradas do horário pela
/// ordem (as do meio como paragens, a última como destino). O Google aceita
/// até 9 paragens: acima disso ficam só as 9 primeiras e o destino.
Uri? urlRota(String origem, List<EntregaPropriaPedido> entregas) {
  final moradas = [for (final p in entregas) if (p.pendente && p.dropoffAddress.trim().isNotEmpty) p.dropoffAddress.trim()];
  if (moradas.isEmpty) return null;
  final destino = moradas.last;
  final paragens = moradas.sublist(0, moradas.length - 1).take(9).toList();
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'origin': origem,
    'destination': destino,
    if (paragens.isNotEmpty) 'waypoints': paragens.join('|'),
    'travelmode': 'driving',
  });
}

/// "Cobrar 15,89 € em dinheiro" ou "Pago na app (MB Way)".
String textoPagamento(EntregaPropriaPedido p) {
  if (p.paymentMethod == 'cash') {
    return 'Cobrar ${euroPtBr(p.cashTotalDue ?? p.total)} em dinheiro';
  }
  final meio = p.paymentMethod == 'mbway' ? 'MB Way' : 'cartão';
  final pago = p.paymentStatus == 'paid' || p.paymentStatus == 'authorized';
  return pago ? 'Pago na app ($meio)' : 'Na app ($meio) — pagamento ainda não confirmado';
}

String statusPtBr(String s) => switch (s) {
      'created' => 'Recebido (por aceitar)',
      'preparing' => 'A preparar',
      'onTheWay' || 'pickedUp' => 'A caminho',
      'delivered' => 'Entregue',
      'cancelled' => 'Cancelado',
      'rejected' => 'Recusado',
      _ => s,
    };

/// "1× Ovos grandes (classe L) — 60 ovos"
String itensTexto(List<Map<String, dynamic>> items) => items
    .map((i) => '${i['quantity'] ?? 1}× ${i['name'] ?? ''}')
    .join('\n');

// ─── Ecrã ─────────────────────────────────────────────────────────────────────

class AdminEntregasPropriasScreen extends StatefulWidget {
  const AdminEntregasPropriasScreen({super.key, this.api, this.relogio});

  /// Só para testes: troca o servidor por uma porta de mentira.
  final EntregasPropriasApi? api;

  /// Só para testes: um relógio fixo.
  final DateTime Function()? relogio;

  @override
  State<AdminEntregasPropriasScreen> createState() => _AdminEntregasPropriasScreenState();
}

class _AdminEntregasPropriasScreenState extends State<AdminEntregasPropriasScreen> {
  late final EntregasPropriasApi _api = widget.api ?? EntregasPropriasSupabase();
  List<EntregaPropriaLoja> _lojas = const [];
  List<EntregaPropriaPedido> _pedidos = const [];
  List<Map<String, dynamic>> _avisos = const [];
  String? _hoje;
  bool _carregando = true;
  String? _erro;
  final Set<String> _ocupados = {};

  DateTime _agora() => (widget.relogio ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await _api.carregar(dias: 2);
      final lojas = (r['lojas'] is List)
          ? [for (final l in r['lojas'] as List) EntregaPropriaLoja.fromJson(Map<String, dynamic>.from(l))]
          : <EntregaPropriaLoja>[];
      final pedidos = (r['pedidos'] is List)
          ? [for (final p in r['pedidos'] as List) EntregaPropriaPedido.fromJson(Map<String, dynamic>.from(p))]
          : <EntregaPropriaPedido>[];
      final avisos = (r['avisos'] is List)
          ? [for (final a in r['avisos'] as List) Map<String, dynamic>.from(a)]
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _lojas = lojas;
        _pedidos = pedidos;
        _avisos = avisos;
        _hoje = r['hoje']?.toString();
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _carregando = false;
        _erro = humanizeAdminRpcError(e);
      });
    }
  }

  Future<void> _marcar(EntregaPropriaPedido p, String acao) async {
    if (_ocupados.contains(p.id)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(acao == 'entregue' ? 'Marcar como entregue?' : 'Marcar como a caminho?'),
        content: Text(acao == 'entregue'
            ? 'Pedido de ${p.customerName.isEmpty ? 'cliente' : p.customerName} (${p.dropoffAddress}). '
                '${p.paymentMethod == 'cash' ? 'O pagamento em dinheiro fica como recebido.' : ''}'
            : 'Só este cliente recebe o aviso "A tua encomenda de ovos está a caminho" e passa a ver '
                'a posição deste aparelho no mapa até marcar "Entregue" (máximo 90 min). '
                'Na primeira vez o navegador/telemóvel pede permissão de localização.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
              key: const ValueKey('ep-confirmar'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(acao == 'entregue' ? 'Entregue' : 'A caminho')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _ocupados.add(p.id));
    try {
      final r = await _api.marcar(p.id, acao);
      if (!mounted) return;
      final sucesso = r['ok'] == true;
      // Posição ao vivo (adendo 16/12): começa só para este pedido; pára no "Entregue".
      var semGps = false;
      if (sucesso && acao == 'a_caminho') {
        semGps = !await EntregaPropriaLocalizacao.instance.iniciar(p.id);
      } else if (sucesso) {
        EntregaPropriaLocalizacao.instance.parar(p.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(sucesso
            ? (acao == 'entregue'
                ? 'Entregue ✓'
                : semGps
                    ? 'A caminho — o cliente foi avisado. Sem localização, ele não vê o mapa a mexer.'
                    : 'A caminho — o cliente foi avisado e vê a posição deste aparelho no mapa.')
            : 'Não deu: ${_erroPtBr('${r['error'] ?? ''}')}'),
      ));
      if (sucesso) await _carregar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Erro: ${humanizeAdminRpcError(e)}')));
    } finally {
      if (mounted) setState(() => _ocupados.remove(p.id));
    }
  }

  String _erroPtBr(String e) => switch (e) {
        'pagamento_por_confirmar' => 'o pagamento na app ainda não está confirmado',
        'nao_e_entrega_propria' => 'esta loja não é de entrega própria',
        'estado_invalido' => 'o pedido já não está neste estado',
        'ja_entregue' => 'já estava entregue',
        'forbidden' => 'sem permissão',
        _ => e.isEmpty ? 'tente outra vez' : e,
      };

  Future<void> _abrir(Uri? u) async {
    if (u == null) return;
    try {
      await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Não consegui abrir o link.')));
      }
    }
  }

  String get _diaHoje => _hoje ?? diaLisboaDe(_agora());
  String get _diaAmanha {
    final p = _diaHoje.split('-').map(int.parse).toList();
    final d = DateTime.utc(p[0], p[1], p[2]).add(const Duration(days: 1));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Entregas próprias'),
          actions: [
            IconButton(
              tooltip: 'Atualizar',
              onPressed: _carregando ? null : _carregar,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Hoje'), Tab(text: 'Amanhã')]),
        ),
        body: _carregando
            ? const Center(child: CircularProgressIndicator())
            : _erro != null
                ? _Erro(texto: _erro!, onTentar: _carregar)
                : TabBarView(children: [
                    _dia(_diaHoje, hoje: true),
                    _dia(_diaAmanha, hoje: false),
                  ]),
      ),
    );
  }

  Widget _dia(String dia, {required bool hoje}) {
    final lista = pedidosDoDia(_pedidos, dia);
    final grupos = agruparPorJanela(lista);
    final loja = _lojas.isNotEmpty ? _lojas.first : null;
    final origem = loja == null || loja.morada.isEmpty ? 'Rua do Torreão 14, Guarda' : loja.morada;
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        key: Key('entregas-proprias-lista-${hoje ? 'hoje' : 'amanha'}'),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 48),
        children: [
          if (_lojas.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Nenhuma loja com entrega própria. Ligue o interruptor '
                    '"Entrega própria (sem estafeta)" na ficha da loja.'),
              ),
            ),
          for (final l in _lojas)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${l.nome} · horários: ${l.janelas.map((j) => j.horas).join(' · ')}',
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ),
          if (lista.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                hoje ? 'Nenhuma entrega para hoje.' : 'Nenhuma entrega para amanhã.',
                key: Key('ep-vazio-${hoje ? 'hoje' : 'amanha'}'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final e in grupos.entries) ...[
            _cabecalhoJanela(e.key, e.value, origem),
            for (final p in e.value) _cartao(p),
            const SizedBox(height: 12),
          ],
          if (hoje && _avisos.isNotEmpty) _avisosEnviados(),
        ],
      ),
    );
  }

  Widget _cabecalhoJanela(String chave, List<EntregaPropriaPedido> ps, String origem) {
    final primeiro = ps.first;
    final titulo = chave.isEmpty
        ? 'Fora dos horários'
        : '${primeiro.janelaNome.isEmpty ? '' : '${primeiro.janelaNome} '}${JanelaDaLoja(nome: '', inicio: primeiro.janelaInicio, fim: primeiro.janelaFim).horas}';
    final pendentes = ps.where((p) => p.pendente).length;
    final rota = urlRota(origem, ps);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$titulo · ${ps.length} ${ps.length == 1 ? 'entrega' : 'entregas'}'
              '${pendentes != ps.length ? ' ($pendentes por fazer)' : ''}',
              key: Key('ep-janela-${primeiro.janelaInicio.isEmpty ? 'fora' : primeiro.janelaInicio}'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          if (rota != null)
            TextButton.icon(
              key: Key('ep-rota-${primeiro.janelaInicio.isEmpty ? 'fora' : primeiro.janelaInicio}'),
              onPressed: () => _abrir(rota),
              icon: const Icon(Icons.alt_route),
              label: const Text('Abrir rota'),
            ),
        ],
      ),
    );
  }

  Widget _cartao(EntregaPropriaPedido p) {
    final ocupado = _ocupados.contains(p.id);
    final cor = p.entregue
        ? AppColors.success
        : p.aCaminho
            ? AppColors.info
            : AppColors.warning;
    return Card(
      key: Key('ep-pedido-${p.id}'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  p.customerName.isEmpty ? 'Cliente' : p.customerName,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: cor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(statusPtBr(p.status),
                    style: TextStyle(color: cor, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
              if (p.isTest)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Text('TESTE', style: TextStyle(color: AppColors.info, fontSize: 11)),
                ),
              if (EntregaPropriaLocalizacao.instance.partilha(p.id))
                Padding(
                  key: Key('ep-posicao-${p.id}'),
                  padding: const EdgeInsets.only(left: 6),
                  child: const Tooltip(
                    message: 'Este aparelho está a enviar a posição ao cliente (pára no "Entregue" ou aos 90 min).',
                    child: Icon(Icons.my_location, size: 16, color: AppColors.primaryDark),
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            if (p.clientPhone.isNotEmpty)
              InkWell(
                key: Key('ep-ligar-${p.id}'),
                onTap: () => _abrir(Uri(scheme: 'tel', path: p.clientPhone)),
                child: Row(children: [
                  const Icon(Icons.phone, size: 18, color: AppColors.primaryDark),
                  const SizedBox(width: 6),
                  Text(p.clientPhone,
                      style: const TextStyle(
                          color: AppColors.primaryDark, fontWeight: FontWeight.w600)),
                ]),
              ),
            const SizedBox(height: 4),
            InkWell(
              key: Key('ep-morada-${p.id}'),
              onTap: p.dropoffAddress.isEmpty ? null : () => _abrir(urlMapa(p.dropoffAddress)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.place_outlined, size: 18, color: AppColors.primaryDark),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(p.dropoffAddress.isEmpty ? 'Sem morada' : p.dropoffAddress,
                      style: const TextStyle(decoration: TextDecoration.underline)),
                ),
              ]),
            ),
            if (p.items.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(itensTexto(p.items), style: const TextStyle(fontSize: 13)),
            ],
            if (p.customerNotes.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Nota: ${p.customerNotes.trim()}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            ],
            const SizedBox(height: 6),
            Text(
              '${euroPtBr(p.total)} · ${textoPagamento(p)}',
              key: Key('ep-pagamento-${p.id}'),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: p.paymentMethod == 'cash' ? AppColors.primaryDark : AppColors.textSecondary,
              ),
            ),
            if (p.pendente) ...[
              const SizedBox(height: 8),
              Row(children: [
                if (!p.aCaminho)
                  Expanded(
                    child: OutlinedButton.icon(
                      key: Key('ep-a-caminho-${p.id}'),
                      onPressed: ocupado ? null : () => _marcar(p, 'a_caminho'),
                      icon: const Icon(Icons.local_shipping_outlined),
                      label: const Text('A caminho'),
                    ),
                  ),
                if (!p.aCaminho) const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: Key('ep-entregue-${p.id}'),
                    onPressed: ocupado ? null : () => _marcar(p, 'entregue'),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Entregue'),
                  ),
                ),
              ]),
            ] else if (p.entregue && p.deliveredAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Entregue às ${_hhmm(p.deliveredAt!)}',
                  style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _avisosEnviados() {
    return ExpansionTile(
      key: const Key('ep-avisos'),
      title: Text('Avisos enviados (${_avisos.length})'),
      subtitle: const Text('30 minutos antes de cada horário: push à loja e Telegram ao Danilo'),
      children: [
        for (final a in _avisos)
          ListTile(
            dense: true,
            leading: Icon(a['telegram'] == true ? Icons.send : Icons.notifications_outlined, size: 20),
            title: Text('${a['titulo'] ?? ''}'),
            subtitle: Text('${a['texto'] ?? ''}'),
            trailing: Text(_hhmm(DateTime.tryParse('${a['enviado_em']}') ?? _agora()),
                style: const TextStyle(fontSize: 12)),
          ),
      ],
    );
  }

  static String _hhmm(DateTime utc) {
    final l = utc.toLisboa();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

class _Erro extends StatelessWidget {
  const _Erro({required this.texto, required this.onTentar});
  final String texto;
  final VoidCallback onTentar;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(texto, key: const Key('ep-erro'), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onTentar, child: const Text('Tentar de novo')),
        ]),
      ),
    );
  }
}
