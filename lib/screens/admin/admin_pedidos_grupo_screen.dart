// PAINEL ADMIN (PT-BR) — Pedidos em grupo (nota-90-2026-12-05 · B13).
// Um cliente abre um grupo em uma loja, manda o link, cada pessoa junta os seus
// pratos e quem abriu paga um pedido só. Aqui o admin vê os grupos (loja, quem
// abriu, quantas pessoas, estado e o pedido que saiu dali), exporta a lista em
// CSV, cancela um grupo que ficou preso e liga ou desliga a função (chave
// feature_pedido_grupo).
// Nada aqui mexe em preço, taxa ou pagamento.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '../../utils/euros.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import 'admin_order_detail_screen.dart';

class AdminPedidosGrupoScreen extends StatefulWidget {
  const AdminPedidosGrupoScreen({
    super.key,
    this.carregar,
    this.configurar,
    this.cancelar,
    this.abrirPedido,
    this.exportar,
  });

  /// Só para testes: respostas sem ir ao servidor.
  final Future<Map<String, dynamic>> Function()? carregar;
  final Future<Map<String, dynamic>> Function(bool ligado)? configurar;
  final Future<Map<String, dynamic>> Function(String grupoId)? cancelar;
  final void Function(String pedidoId)? abrirPedido;

  /// Só para testes: recebe o CSV em vez de abrir a folha de partilha.
  final Future<void> Function(String nomeFicheiro, List<String> colunas,
      List<List<dynamic>> linhas)? exportar;

  /// Colunas do CSV exportado (as mesmas chaves que o servidor devolve).
  static const colunasCsv = [
    'id', 'codigo', 'loja', 'anfitriao', 'pessoas', 'itens', 'estado',
    'pedido_id', 'pedido_estado', 'criado_em', 'prazo',
    'limite_por_pessoa_cents',
  ];

  /// Uma linha do CSV por grupo; o estado vai também em palavras.
  static List<List<dynamic>> linhasCsv(List<Map<String, dynamic>> grupos) =>
      grupos
          .map((g) => [
                ...colunasCsv.map((c) => g[c] ?? ''),
                estadoEmTexto(g['estado'] as String?),
              ])
          .toList();

  /// O estado em palavras, com o que ele quer dizer.
  static String estadoEmTexto(String? estado) => switch (estado) {
        'aberto' => 'Aberto (as pessoas ainda estão juntando pratos)',
        'fechado' =>
          'Fechado (os pratos foram para o carrinho de quem abriu; falta pagar)',
        'pago' => 'Pedido feito',
        'cancelado' => 'Cancelado',
        'expirado' => 'Expirado (passou do tempo de validade sem ser fechado)',
        _ => estado ?? '—',
      };

  @override
  State<AdminPedidosGrupoScreen> createState() =>
      _AdminPedidosGrupoScreenState();
}

class _AdminPedidosGrupoScreenState extends State<AdminPedidosGrupoScreen> {
  static const Duration _limite = Duration(seconds: 15);

  Map<String, dynamic>? _dados;
  String? _erro;
  String? _erroAcao;
  bool _aGravar = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<Map<String, dynamic>> _rpc(String funcao,
          [Map<String, dynamic>? params]) async =>
      Map<String, dynamic>.from(await Supabase.instance.client
          .rpc(funcao, params: params)
          .timeout(_limite) as Map);

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final r = widget.carregar != null
          ? await widget.carregar!()
          : await _rpc('admin_pedido_grupo_listar');
      if (mounted) setState(() => _dados = r);
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
    }
  }

  Future<void> _fazer(
      String oQue, Future<Map<String, dynamic>> Function() acao) async {
    setState(() {
      _aGravar = true;
      _erroAcao = null;
    });
    try {
      final r = await acao();
      if (mounted) setState(() => _dados = r);
    } catch (e) {
      if (mounted) {
        setState(() => _erroAcao = 'Não deu para $oQue: ${_motivo(e)}');
      }
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Future<void> _configurar(bool ligado) => _fazer(
      ligado ? 'ligar' : 'desligar',
      () => widget.configurar != null
          ? widget.configurar!(ligado)
          : _rpc('admin_pedido_grupo_configurar', {'p_ligado': ligado}));

  Future<void> _cancelar(Map<String, dynamic> g) async {
    final sim = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar este grupo?'),
        content: Text(
            'Grupo de ${g['anfitriao'] ?? '—'} em ${g['loja'] ?? '—'}. '
            'Os pratos que as pessoas juntaram são descartados e o link para de funcionar. '
            'Nenhum pedido é cancelado e nenhum dinheiro se mexe.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Voltar')),
          TextButton(
              key: const Key('admin_grupo_confirmar_cancelar'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Cancelar o grupo')),
        ],
      ),
    );
    if (sim != true || !mounted) return;
    final id = '${g['id']}';
    await _fazer(
        'cancelar o grupo',
        () => widget.cancelar != null
            ? widget.cancelar!(id)
            : _rpc('admin_pedido_grupo_cancelar', {'p_grupo_id': id}));
  }

  List<Map<String, dynamic>> _grupos(Map<String, dynamic> d) =>
      ((d['grupos'] as List?) ?? const [])
          .whereType<Map>()
          .map((g) => Map<String, dynamic>.from(g))
          .toList();

  Future<void> _exportar() async {
    final d = _dados;
    if (d == null) return;
    final grupos = _grupos(d);
    if (grupos.isEmpty) return;
    final nome =
        'bora_pedidos_grupo_${DateTime.now().toIso8601String().substring(0, 10)}.csv';
    final colunas = [
      ...AdminPedidosGrupoScreen.colunasCsv,
      'estado_em_palavras',
    ];
    final linhas = AdminPedidosGrupoScreen.linhasCsv(grupos);
    try {
      if (widget.exportar != null) {
        await widget.exportar!(nome, colunas, linhas);
      } else {
        await AdminExportService.instance
            .exportCsv(filename: nome, headers: colunas, rows: linhas);
      }
    } catch (e) {
      if (mounted) setState(() => _erroAcao = 'Não deu para exportar: ${_motivo(e)}');
    }
  }

  void _abrirPedido(String pedidoId) {
    if (widget.abrirPedido != null) return widget.abrirPedido!(pedidoId);
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => AdminOrderDetailScreen(orderId: pedidoId)));
  }

  static String _motivo(Object e) => e is TimeoutException
      ? 'o servidor demorou demais. Tente de novo.'
      : '$e';

  static Color _corDoEstado(String? estado) => switch (estado) {
        'aberto' => AppColors.info,
        'fechado' => AppColors.warning,
        'pago' => AppColors.success,
        _ => AppColors.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final d = _dados;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Pedidos em grupo',
        actions: [
          IconButton(
            key: const Key('admin_grupo_exportar'),
            tooltip: 'Exportar CSV',
            icon: const Icon(Icons.download),
            onPressed: d == null || _grupos(d).isEmpty ? null : _exportar,
          ),
        ],
      ),
      body: _erro != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_erro!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(
                        onPressed: _ler, child: const Text('Tentar de novo')),
                  ],
                ),
              ),
            )
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _ler,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: _corpo(d),
                  ),
                ),
    );
  }

  List<Widget> _corpo(Map<String, dynamic> d) {
    final grupos = _grupos(d);
    return [
      const Text(
        'O cliente abre um grupo em uma loja e manda o link (pelo WhatsApp, por exemplo). '
        'Cada pessoa abre o link no seu celular, diz o nome e junta os seus pratos. '
        'Quem abriu fecha o grupo, confere tudo no carrinho e paga um pedido só, '
        'com o nome de cada pessoa em cada prato. Os preços e as taxas são os de sempre.',
        style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 12),
      Card(
        child: SwitchListTile(
          key: const Key('admin_grupo_interruptor'),
          title: const Text('Pedido em grupo no app do cliente'),
          subtitle: Text(
            'Ligado: aparece "Pedir em grupo" no carrinho e os links funcionam. '
            'Desligado: some do app e os links avisam que não está disponível. '
            'Até ${d['max_pessoas'] ?? '—'} pessoas por grupo; um grupo aberto '
            'vale ${d['validade_horas'] ?? '—'} horas.',
          ),
          activeThumbColor: AppColors.primary,
          value: d['ligado'] == true,
          onChanged: _aGravar ? null : _configurar,
        ),
      ),
      if (_erroAcao != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_erroAcao!,
              key: const Key('admin_grupo_erro'),
              style: const TextStyle(color: AppColors.error)),
        ),
      const SizedBox(height: 20),
      Text('Grupos mais recentes (${grupos.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      if (grupos.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Ainda não há nenhum grupo.',
              key: Key('admin_grupo_vazio'),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary)),
        ),
      for (final g in grupos) _cartao(g),
    ];
  }

  Widget _cartao(Map<String, dynamic> g) {
    final estado = g['estado'] as String?;
    final pedidoId = '${g['pedido_id'] ?? ''}'.trim();
    final limite = g['limite_por_pessoa_cents'];
    final prazo = '${g['prazo'] ?? ''}'.trim();
    const leve = TextStyle(fontSize: 13, color: AppColors.textSecondary);
    return Card(
      key: Key('admin_grupo_${g['id']}'),
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${g['loja'] ?? '—'}',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('Aberto por ${g['anfitriao'] ?? '—'} em ${g['criado_em'] ?? '—'}',
                style: leve),
            const SizedBox(height: 6),
            Text(AdminPedidosGrupoScreen.estadoEmTexto(estado),
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: _corDoEstado(estado))),
            const SizedBox(height: 6),
            Text(
                '${g['pessoas'] ?? 0} pessoas · ${g['itens'] ?? 0} itens · código ${g['codigo'] ?? '—'}',
                style: leve),
            if (prazo.isNotEmpty)
              Text('Prazo para juntar pratos: $prazo', style: leve),
            if (limite is num)
              Text('Limite por pessoa: ${eurCents(limite)}', style: leve),
            const SizedBox(height: 6),
            if (pedidoId.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: Key('admin_grupo_pedido_${g['id']}'),
                  onPressed: () => _abrirPedido(pedidoId),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: Text(
                      'Pedido que gerou: $pedidoId${g['pedido_estado'] == null ? '' : ' (${g['pedido_estado']})'}'),
                ),
              )
            else
              const Text('Ainda não gerou pedido.', style: leve),
            if (estado == 'aberto' || estado == 'fechado')
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: Key('admin_grupo_cancelar_${g['id']}'),
                  onPressed: _aGravar ? null : () => _cancelar(g),
                  child: const Text('Cancelar o grupo',
                      style: TextStyle(color: AppColors.error)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
