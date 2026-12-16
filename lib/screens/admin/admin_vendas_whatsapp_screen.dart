// 16/12/2026 (missão vendas-whatsapp): painel (PT-BR) das vendas feitas pela
// conversa do WhatsApp da loja. Liga/desliga, resumo de 30 dias, compras (com
// método, total, estado e estrelas), conversas em curso (passo do guião) e as
// contas criadas pelo WhatsApp, com filtro de testes e CSV. Os pedidos também
// aparecem na lista de pedidos com a etiqueta "WhatsApp" (filtro Origem).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_export_service.dart';
import '../../services/vendas_whatsapp_service.dart';
import '../../utils/hora_lisboa.dart';

class AdminVendasWhatsappScreen extends StatefulWidget {
  const AdminVendasWhatsappScreen({super.key, this.service});

  /// Para os testes; por omissão usa o Supabase da app.
  final VendasWhatsappService? service;

  @override
  State<AdminVendasWhatsappScreen> createState() => _AdminVendasWhatsappScreenState();
}

class _AdminVendasWhatsappScreenState extends State<AdminVendasWhatsappScreen> {
  late final VendasWhatsappService _svc = widget.service ?? VendasWhatsappService();
  Map<String, dynamic> _resumo = const {};
  List<VendaWhatsApp> _compras = const [];
  List<ConversaVendaWhatsApp> _conversas = const [];
  List<Map<String, dynamic>> _contas = const [];
  bool _carregando = true;
  bool _comTestes = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (!mounted) return;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await Future.wait([_svc.resumo(), _svc.compras(), _svc.conversas(), _svc.contasCriadas()]);
      if (!mounted) return;
      setState(() {
        _resumo = r[0] as Map<String, dynamic>;
        _compras = r[1] as List<VendaWhatsApp>;
        _conversas = r[2] as List<ConversaVendaWhatsApp>;
        _contas = r[3] as List<Map<String, dynamic>>;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não foi possível carregar as vendas pelo WhatsApp: $e';
        _carregando = false;
      });
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  List<VendaWhatsApp> get _comprasVisiveis => _comTestes ? _compras : _compras.where((v) => !v.teste).toList();
  List<ConversaVendaWhatsApp> get _conversasVisiveis =>
      (_comTestes ? _conversas : _conversas.where((c) => !c.teste)).where((c) => c.passo != 'inicio').toList();
  List<Map<String, dynamic>> get _contasVisiveis => _comTestes
      ? _contas
      : _contas.where((c) => !'${c['email'] ?? ''}'.endsWith('@boraapp.test')).toList();

  Future<void> _ligar(bool v) async {
    try {
      await _svc.ligar(v);
      _aviso(v ? 'Vendas pelo WhatsApp LIGADAS para todos os clientes.' : 'Vendas pelo WhatsApp desligadas (só os números de teste compram).');
    } catch (e) {
      _aviso('Erro: $e');
    }
    await _carregar();
  }

  Future<void> _exportar() async {
    await AdminExportService.instance.exportCsvText(
      filename: 'vendas_whatsapp_${DateTime.now().millisecondsSinceEpoch}.csv',
      csv: csvVendasWhatsApp(_comprasVisiveis),
    );
    _aviso('CSV com ${_comprasVisiveis.length} compras baixado.');
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Vendas pelo WhatsApp'),
          actions: [
            IconButton(tooltip: 'Exportar CSV', icon: const Icon(Icons.download), onPressed: _exportar),
            IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _carregar),
          ],
          bottom: TabBar(tabs: [
            Tab(text: 'Compras (${_comprasVisiveis.length})'),
            Tab(text: 'Conversas (${_conversasVisiveis.length})'),
            Tab(text: 'Contas criadas (${_contasVisiveis.length})'),
          ]),
        ),
        body: _carregando
            ? const Center(child: CircularProgressIndicator())
            : _erro != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_erro!)))
                : Column(children: [
                    _cabecalho(),
                    Expanded(
                      child: TabBarView(children: [_abaCompras(), _abaConversas(), _abaContas()]),
                    ),
                  ]),
      ),
    );
  }

  Widget _cabecalho() {
    final ligado = _resumo['ligado'] == true;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: ligado,
            onChanged: _ligar,
            title: const Text('Robô vende pelo WhatsApp'),
            subtitle: const Text(
                'Ligado: o robô mostra lojas e produtos com o preço da app, monta o carrinho, cria a conta '
                '(nome e endereço) e fecha o pedido em dinheiro ou com link de cartão/MB Way. '
                'Desligado: só os números de teste compram pela conversa.'),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _numero('Conversas ativas (24 h)', '${_resumo['conversas_ativas'] ?? 0}'),
            _numero('Pedidos (30 dias)', '${_resumo['pedidos'] ?? 0}'),
            _numero('Entregues', '${_resumo['pedidos_entregues'] ?? 0}'),
            _numero('Contas criadas', '${_resumo['contas_criadas'] ?? 0}'),
            _numero('Média de estrelas', '${_resumo['media_estrelas'] ?? '—'}'),
          ]),
          Row(children: [
            Checkbox(value: _comTestes, onChanged: (v) => setState(() => _comTestes = v ?? false)),
            const Text('Mostrar testes'),
          ]),
        ]),
      ),
    );
  }

  Widget _numero(String rotulo, String valor) => Chip(
        label: Text('$rotulo: $valor', style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  Widget _vazio(String t) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(t)));

  Widget _abaCompras() {
    final lista = _comprasVisiveis;
    if (lista.isEmpty) return _vazio('Nenhuma compra pelo WhatsApp ainda.');
    return ListView.separated(
      itemCount: lista.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final v = lista[i];
        final estrelas = v.avaliacao == null ? '' : ' · ${'★' * v.avaliacao!}';
        return ListTile(
          leading: Icon(Icons.chat, color: v.teste ? Colors.grey : Colors.green),
          title: Text('${v.loja} · ${eurosCents(v.totalCents)}${v.teste ? '  [TESTE]' : ''}'),
          subtitle: Text('${dataHoraLisboa(v.criadoEm)} · +${v.numero} · ${rotuloMetodoVenda(v.metodo)}'
              ' · ${rotuloEstadoVenda(v.estado)}$estrelas${v.contaCriada ? ' · conta nova' : ''}'
              '${v.orderId != null ? '\nPedido #${v.orderId!.substring(0, 8)}' : ''}'),
          isThreeLine: v.orderId != null,
          trailing: v.link == null
              ? null
              : IconButton(
                  tooltip: 'Copiar o link de pagamento',
                  icon: const Icon(Icons.link),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: v.link!));
                    _aviso('Link copiado.');
                  },
                ),
        );
      },
    );
  }

  Widget _abaConversas() {
    final lista = _conversasVisiveis;
    if (lista.isEmpty) return _vazio('Nenhuma conversa de venda em curso.');
    return ListView.separated(
      itemCount: lista.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final c = lista[i];
        return ListTile(
          leading: const Icon(Icons.forum_outlined),
          title: Text('+${c.numero}${c.teste ? '  [TESTE]' : ''}'),
          subtitle: Text('${rotuloPassoVenda(c.passo)} · ${c.itens} no carrinho · última mensagem '
              '${dataHoraLisboa(c.ultimaMsgEm)}${c.lembrado ? ' · lembrete enviado' : ''}'),
        );
      },
    );
  }

  Widget _abaContas() {
    final lista = _contasVisiveis;
    if (lista.isEmpty) return _vazio('Nenhuma conta criada pelo WhatsApp ainda.');
    return ListView.separated(
      itemCount: lista.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final c = lista[i];
        return ListTile(
          leading: const Icon(Icons.person_add_alt),
          title: Text('${c['name'] ?? '—'}'),
          subtitle: Text('${c['phone'] ?? ''} · criada ${dataHoraLisboa(c['created_at'])}'),
        );
      },
    );
  }
}
