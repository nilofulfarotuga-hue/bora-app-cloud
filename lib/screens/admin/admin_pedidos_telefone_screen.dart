// nota-90 B38 (06/12/2026): painel (PT-BR) dos pedidos feitos por TELEFONE e
// pagos por link (quem ligou ou um familiar). Ver, ligar/desligar, copiar o
// link, marcar a mensagem como enviada à mão (enquanto não há SMS), cancelar
// com motivo e exportar CSV. Nada aqui calcula dinheiro: o total é o da base.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_export_service.dart';
import '../../services/pedido_telefone_service.dart';
import '../../utils/hora_lisboa.dart';

class AdminPedidosTelefoneScreen extends StatefulWidget {
  const AdminPedidosTelefoneScreen({super.key, this.service});

  /// Para os testes; por omissão usa o Supabase da app.
  final PedidoTelefoneService? service;

  @override
  State<AdminPedidosTelefoneScreen> createState() => _AdminPedidosTelefoneScreenState();
}

class _AdminPedidosTelefoneScreenState extends State<AdminPedidosTelefoneScreen> {
  late final PedidoTelefoneService _svc = widget.service ?? PedidoTelefoneService();
  List<PedidoTelefone> _lista = const [];
  Map<String, dynamic> _resumo = const {};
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
      final lista = await _svc.listar(dias: 60);
      final resumo = await _svc.resumo();
      if (!mounted) return;
      setState(() {
        _lista = lista;
        _resumo = resumo;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não foi possível carregar os pedidos por telefone: $e';
        _carregando = false;
      });
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  List<PedidoTelefone> get _visiveis =>
      _comTestes ? _lista : _lista.where((p) => !p.teste).toList();

  Future<void> _ligar(bool v) async {
    try {
      await _svc.ligar(v);
      _aviso(v ? 'Pedido por telefone LIGADO.' : 'Pedido por telefone desligado.');
    } catch (e) {
      _aviso('Erro: $e');
    }
    await _carregar();
  }

  Future<void> _exportar() async {
    await AdminExportService.instance.exportCsvText(
      filename: 'pedidos_telefone_${DateTime.now().millisecondsSinceEpoch}.csv',
      csv: csvPedidosTelefone(_visiveis),
    );
    _aviso('CSV com ${_visiveis.length} pedidos baixado.');
  }

  Future<void> _cancelar(PedidoTelefone p) async {
    final motivo = await showDialog<String>(
      context: context,
      builder: (_) => const _MotivoCancelar(),
    );
    if (motivo == null) return;
    final erro = await _svc.cancelar(p.id, motivo);
    _aviso(erro ?? 'Pedido cancelado. O link deixou de funcionar.');
    await _carregar();
  }

  Future<void> _marcarEnviada(int id) async {
    final ok = await _svc.marcarMensagemEnviada(id);
    _aviso(ok ? 'Mensagem marcada como enviada.' : 'Essa mensagem já não estava pendente.');
    await _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _resumo['ligado'] == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pedidos por telefone'),
        actions: [
          IconButton(
              tooltip: 'Exportar CSV',
              icon: const Icon(Icons.download),
              onPressed: _visiveis.isEmpty ? null : _exportar),
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _carregar),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _carregar,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: SwitchListTile(
                key: const Key('pedido_telefone_ligar'),
                title: const Text('Pedido por telefone (pago por link)'),
                subtitle: const Text(
                    'Quem liga para a Bora pode pedir de um restaurante pela atendente de voz; o link de pagamento vai para quem liga ou para um familiar. O total é sempre a cotação oficial. Desligado: a atendente diz que o pedido se faz no app.'),
                value: ligado,
                onChanged: _carregando ? null : _ligar,
              ),
            ),
            if (_resumo.isNotEmpty) _cartaoResumo(),
            SwitchListTile(
              title: const Text('Mostrar pedidos de teste'),
              value: _comTestes,
              onChanged: (v) => setState(() => _comTestes = v),
            ),
            if (_carregando) const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            if (_erro != null) Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_erro!, style: const TextStyle(color: Colors.red)),
            ),
            if (!_carregando && _erro == null && _visiveis.isEmpty) const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Nenhum pedido por telefone nos últimos 60 dias.')),
            ),
            for (final p in _visiveis) _cartaoPedido(p),
          ],
        ),
      ),
    );
  }

  Widget _cartaoResumo() {
    final r = _resumo;
    final semCanal = (r['mensagens_sem_canal'] as num?)?.toInt() ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Este mês (sem testes)', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Montados: ${r['mes_montados'] ?? 0} · Links: ${r['mes_links'] ?? 0} · '
                'Pagos: ${r['mes_pagos'] ?? 0} (${euros((r['mes_pagos_cents'] as num?)?.toInt() ?? 0)}) · '
                'Pagos por familiar: ${r['mes_pagos_familiar'] ?? 0}'),
            Text('Pagamento em andamento agora: ${r['a_pagar_agora'] ?? 0}'),
            Text('SMS automático: ${r['sms_ativo'] == true ? 'ligado' : 'desligado'} · '
                'Criar conta pelo telefone: ${r['criar_conta'] == true ? 'ligado' : 'desligado'}'),
            if (semCanal > 0)
              Text('$semCanal mensagens esperando envio à mão',
                  style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _cartaoPedido(PedidoTelefone p) {
    final link = p.link;
    return Card(
      child: ExpansionTile(
        title: Text('${p.loja} · ${euros(p.cobrarCents)}${p.teste ? ' · TESTE' : ''}'),
        subtitle: Text('${rotuloEstadoPedidoTelefone(p.estado)} · ${dataHoraLisboa(p.dados['criado_em'])}'
            '\n${p.nome} ${p.telefone}${p.pagador == 'familiar' ? ' · paga: ${p.dados['pagador_nome'] ?? 'familiar'}' : ''}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final i in p.itens) Text('${i['quantidade']}× ${i['nome']}'),
          if (p.dados['morada'] != null) Text('Entrega: ${p.dados['morada']}'),
          if (p.orderId != null) Text('Pedido: ${p.orderId}'),
          if (p.dados['motivo'] != null) Text('Motivo: ${p.dados['motivo']}'),
          const SizedBox(height: 8),
          for (final m in p.mensagens)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${m['tipo']} → ${m['telefone'] ?? '—'} · ${rotuloEstadoMensagem('${m['estado']}')}'),
              subtitle: Text('${m['texto'] ?? ''}'),
              trailing: (m['estado'] == 'sem_canal' || m['estado'] == 'falhou')
                  ? Wrap(spacing: 4, children: [
                      IconButton(
                          tooltip: 'Copiar o texto da mensagem',
                          icon: const Icon(Icons.copy),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: '${m['texto'] ?? ''}'));
                            _aviso('Texto copiado.');
                          }),
                      IconButton(
                          tooltip: 'Marcar como enviada à mão',
                          icon: const Icon(Icons.mark_chat_read),
                          onPressed: () => _marcarEnviada((m['id'] as num).toInt())),
                    ])
                  : null,
            ),
          Wrap(spacing: 8, children: [
            if (link != null)
              OutlinedButton.icon(
                icon: const Icon(Icons.link),
                label: const Text('Copiar link'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: link));
                  _aviso('Link copiado.');
                },
              ),
            if (p.podeCancelar)
              OutlinedButton.icon(
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Cancelar'),
                onPressed: () => _cancelar(p),
              ),
          ]),
        ],
      ),
    );
  }
}

/// Pede o motivo do cancelamento (o controlador vive e morre com o diálogo).
class _MotivoCancelar extends StatefulWidget {
  const _MotivoCancelar();

  @override
  State<_MotivoCancelar> createState() => _MotivoCancelarState();
}

class _MotivoCancelarState extends State<_MotivoCancelar> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Cancelar pedido por telefone'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Motivo (obrigatório)'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
            child: const Text('Cancelar pedido')),
      ],
    );
  }
}
