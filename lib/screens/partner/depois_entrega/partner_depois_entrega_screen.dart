// nota-90 B22 (06/12/2026) — App do parceiro (PT-PT): "Depois da entrega".
// Duas partes, cada uma com o seu interruptor no painel:
//   · Agradecer: mensagem ao cliente de um pedido entregue (chega às
//     notificações da app dele). Uma por pedido.
//   · Cupões da loja: desconto pago pela loja para quem já comprou; o valor
//     usado sai do acerto semanal numa linha própria.
// Tudo passa pelas funções parceiro_* (a loja nunca vê quem recebeu o cupão).
// Um único laranja no ecrã: o botão "Criar cupão".
import 'package:flutter/material.dart';

import '../../../config/bora_tema.dart';
import '../../../l10n/tr.dart';
import '../../../models/depois_entrega.dart';
import '../../../services/depois_entrega_service.dart';
import '../../../utils/euros.dart' as euros;

/// "2,50" / "2.5" / "3" → cêntimos. Null se não for um número.
int? centimosDeTexto(String t) {
  final s = t.trim().replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.');
  if (s.isEmpty) return null;
  final v = double.tryParse(s);
  if (v == null || v < 0) return null;
  return (v * 100).round();
}

class PartnerDepoisEntregaScreen extends StatefulWidget {
  const PartnerDepoisEntregaScreen({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
    this.agradecer = true,
    this.cupoes = true,
    this.service,
  });

  final String restaurantId;
  final String restaurantName;

  /// feature_agradecer_cliente ligado.
  final bool agradecer;

  /// feature_cupoes_loja ligado.
  final bool cupoes;
  final DepoisEntregaService? service;

  @override
  State<PartnerDepoisEntregaScreen> createState() =>
      _PartnerDepoisEntregaScreenState();
}

class _PartnerDepoisEntregaScreenState
    extends State<PartnerDepoisEntregaScreen> {
  late final DepoisEntregaService _svc =
      widget.service ?? DepoisEntregaService();
  bool _carregando = true;
  List<PedidoParaAgradecer> _pedidos = const [];
  CupoesDaLoja _cupoes = const CupoesDaLoja();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    final pedidos = widget.agradecer
        ? await _svc.pedidosParaAgradecer(widget.restaurantId)
        : const <PedidoParaAgradecer>[];
    final cupoes = widget.cupoes
        ? await _svc.cupoesDaLoja(widget.restaurantId)
        : const CupoesDaLoja();
    if (!mounted) return;
    setState(() {
      _pedidos = pedidos;
      _cupoes = cupoes;
      _carregando = false;
    });
  }

  void _aviso(String texto, {bool erro = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: erro ? context.tema.erro : context.tema.marca,
    ));
  }

  Future<void> _resultado(ResultadoDepoisEntrega r, String okTexto) async {
    if (r.ok) {
      _aviso(okTexto);
      await _carregar();
    } else {
      _aviso(fraseMotivoDepoisEntrega(r.motivo).tr, erro: true);
    }
  }

  Future<void> _agradecer(PedidoParaAgradecer p) async {
    final texto = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FolhaAgradecer(
        inicial: agradecimentoSugerido(
            cliente: p.cliente, loja: widget.restaurantName),
      ),
    );
    if (texto == null) return;
    await _resultado(await _svc.agradecer(p.orderId, texto),
        'Mensagem enviada ao cliente.'.tr);
  }

  Future<void> _criarCupao() async {
    final pedido = await showModalBottomSheet<_PedidoCupao>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FolhaCupao(
        previstos: (dias) =>
            _svc.clientesPrevistos(widget.restaurantId, dias),
        noPagamento: _cupoes.noPagamento,
      ),
    );
    if (pedido == null) return;
    final r = await _svc.criarCupao(
      restaurantId: widget.restaurantId,
      tipo: pedido.tipo,
      valorCents: pedido.valorCents,
      pct: pedido.pct,
      minPedidoCents: pedido.minPedidoCents,
      diasPublico: pedido.diasPublico,
      validadeDias: pedido.validadeDias,
      titulo: pedido.titulo,
    );
    await _resultado(
        r,
        'Cupão enviado a {0} clientes.'
            .trArgs(['${r.destinatarios ?? 0}']));
  }

  Future<void> _desligar(CupaoLoja c) async {
    final sim = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Desligar o cupão?'.tr),
        content: Text(
            'Quem ainda não o usou deixa de o poder usar. Os já usados ficam pagos.'
                .tr),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar'.tr)),
          TextButton(
            key: const Key('cupao_desligar_confirmar'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Desligar'.tr,
                style: TextStyle(color: context.tema.erro)),
          ),
        ],
      ),
    );
    if (sim != true) return;
    await _resultado(await _svc.desligarCupao(c.id), 'Cupão desligado.'.tr);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        title: Text('Depois da entrega'.tr),
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  if (widget.agradecer) ..._parteAgradecer(),
                  if (widget.agradecer && widget.cupoes)
                    const SizedBox(height: 24),
                  if (widget.cupoes) ..._parteCupoes(),
                ],
              ),
            ),
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t,
            style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: context.tema.texto)),
      );

  Widget _explicacao(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(t,
            style: TextStyle(
                fontFamily: 'Inter', color: context.tema.textoSecundario)),
      );

  List<Widget> _parteAgradecer() => [
        _titulo('Agradecer aos clientes'.tr),
        _explicacao(
            'Manda uma mensagem a quem recebeu um pedido nos últimos dias. Chega às notificações da app do cliente.'
                .tr),
        if (_pedidos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('Sem pedidos entregues nos últimos dias.'.tr,
                style: TextStyle(color: context.tema.textoSecundario)),
          ),
        for (final p in _pedidos)
          Card(
            key: Key('agradecer_pedido_${p.orderId}'),
            child: ListTile(
              leading: Icon(Icons.receipt_long_outlined,
                  color: context.tema.marcaTexto),
              title: Text(p.cliente ?? 'Cliente'.tr),
              subtitle: Text(
                  '#${p.orderId.length > 6 ? p.orderId.substring(0, 6) : p.orderId} · ${euros.eur(p.total)}'),
              trailing: p.agradecido
                  ? Chip(
                      avatar: Icon(Icons.check,
                          size: 16, color: context.tema.marcaTexto),
                      label: Text('Agradecido'.tr),
                    )
                  : OutlinedButton(
                      key: Key('agradecer_${p.orderId}'),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: context.tema.marcaTexto),
                      onPressed: () => _agradecer(p),
                      child: Text('Agradecer'.tr),
                    ),
            ),
          ),
      ];

  List<Widget> _parteCupoes() => [
        _titulo('Cupões da loja'.tr),
        _explicacao(
            'Um desconto para quem já comprou na loja. É pago pela loja: o valor usado sai do teu acerto semanal, numa linha própria.'
                .tr),
        if (!_cupoes.noPagamento)
          Container(
            key: const Key('cupoes_aviso_pagamento'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.tema.marcaLavada,
              borderRadius: BorderRadius.circular(context.tema.raioMd),
            ),
            child: Text(
                'Os cupões abrem quando o desconto no pagamento estiver ligado. Até lá não dá para criar, e nenhum cliente recebe promessas de desconto.'
                    .tr,
                style: TextStyle(color: context.tema.texto)),
          ),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('cupao_criar'),
            style: FilledButton.styleFrom(
              backgroundColor: context.tema.destaque,
              foregroundColor: context.tema.sobreDestaque,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            // Sem desconto no pagamento o servidor recusa (pagamento_desligado):
            // o botão fica parado para não prometer um desconto que não existe.
            onPressed: _cupoes.noPagamento ? _criarCupao : null,
            icon: const Icon(Icons.local_offer_outlined),
            label: Text('Criar cupão'.tr),
          ),
        ),
        const SizedBox(height: 12),
        if (_cupoes.cupoes.isEmpty)
          Text('Ainda não criaste nenhum cupão.'.tr,
              style: TextStyle(color: context.tema.textoSecundario)),
        for (final c in _cupoes.cupoes) _linhaCupao(c),
      ];

  Widget _linhaCupao(CupaoLoja c) {
    final vale = c.valeAgora();
    final ate = c.validoAte == null
        ? ''
        : '${c.validoAte!.day.toString().padLeft(2, '0')}/${c.validoAte!.month.toString().padLeft(2, '0')}';
    return Card(
      key: Key('cupao_${c.id}'),
      child: ListTile(
        leading: Icon(Icons.local_offer,
            color: vale ? context.tema.marcaTexto : context.tema.textoSuave),
        title: Text(c.titulo ?? '${c.valorTexto} ${'de desconto'.tr}'),
        subtitle: Text([
          '${c.valorTexto} · ${'até {0}'.trArgs([ate])}',
          if (c.minPedidoCents > 0)
            'pedido mínimo {0}'.trArgs([euros.eurCents(c.minPedidoCents)]),
          'enviado a {0} · usado {1} · pago pela loja {2}'.trArgs([
            '${c.enviados}',
            '${c.usados}',
            euros.eurCents(c.descontadoCents),
          ]),
        ].join('\n')),
        isThreeLine: true,
        trailing: vale
            ? IconButton(
                key: Key('cupao_desligar_${c.id}'),
                tooltip: 'Desligar'.tr,
                icon: const Icon(Icons.block),
                onPressed: () => _desligar(c),
              )
            : Text(c.ativo ? 'Expirado'.tr : 'Desligado'.tr,
                style: TextStyle(color: context.tema.textoSecundario)),
      ),
    );
  }
}

class _FolhaAgradecer extends StatefulWidget {
  const _FolhaAgradecer({required this.inicial});
  final String inicial;

  @override
  State<_FolhaAgradecer> createState() => _FolhaAgradecerState();
}

class _FolhaAgradecerState extends State<_FolhaAgradecer> {
  late final _ctrl = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valido = textoAgradecimentoValido(_ctrl.text);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Mensagem ao cliente'.tr,
              style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 18,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            key: const Key('agradecer_texto'),
            controller: _ctrl,
            maxLength: 300,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('agradecer_enviar'),
            style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
            onPressed:
                valido ? () => Navigator.pop(context, _ctrl.text.trim()) : null,
            child: Text('Enviar'.tr),
          ),
        ],
      ),
    );
  }
}

class _PedidoCupao {
  const _PedidoCupao({
    required this.tipo,
    this.valorCents,
    this.pct,
    required this.minPedidoCents,
    required this.diasPublico,
    required this.validadeDias,
    this.titulo,
  });
  final TipoCupaoLoja tipo;
  final int? valorCents;
  final int? pct;
  final int minPedidoCents;
  final int diasPublico;
  final int validadeDias;
  final String? titulo;
}

class _FolhaCupao extends StatefulWidget {
  const _FolhaCupao({required this.previstos, required this.noPagamento});
  final Future<int?> Function(int dias) previstos;
  final bool noPagamento;

  @override
  State<_FolhaCupao> createState() => _FolhaCupaoState();
}

class _FolhaCupaoState extends State<_FolhaCupao> {
  TipoCupaoLoja _tipo = TipoCupaoLoja.valor;
  final _valor = TextEditingController(text: '2,50');
  final _minimo = TextEditingController();
  final _titulo = TextEditingController();
  int _dias = 90;
  int _validade = 14;
  int? _previstos;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _lerPrevistos();
  }

  @override
  void dispose() {
    _valor.dispose();
    _minimo.dispose();
    _titulo.dispose();
    super.dispose();
  }

  Future<void> _lerPrevistos() async {
    final n = await widget.previstos(_dias);
    if (mounted) setState(() => _previstos = n);
  }

  void _confirmar() {
    final valorCents =
        _tipo == TipoCupaoLoja.valor ? centimosDeTexto(_valor.text) : null;
    final pct =
        _tipo == TipoCupaoLoja.pct ? int.tryParse(_valor.text.trim()) : null;
    final minimo =
        _minimo.text.trim().isEmpty ? 0 : centimosDeTexto(_minimo.text);
    final motivo = minimo == null
        ? 'dados_invalidos'
        : validarCupaoLoja(
            tipo: _tipo,
            valorCents: valorCents,
            pct: pct,
            minPedidoCents: minimo,
            validadeDias: _validade,
            maxValorCents: 10000,
            maxPct: 100,
          );
    if (motivo != null) {
      setState(() => _erro = fraseMotivoDepoisEntrega(motivo).tr);
      return;
    }
    Navigator.pop(
      context,
      _PedidoCupao(
        tipo: _tipo,
        valorCents: valorCents,
        pct: pct,
        minPedidoCents: minimo!,
        diasPublico: _dias,
        validadeDias: _validade,
        titulo: _titulo.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Novo cupão'.tr,
                style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            SegmentedButton<TipoCupaoLoja>(
              segments: [
                ButtonSegment(
                    value: TipoCupaoLoja.valor, label: Text('Valor (€)'.tr)),
                ButtonSegment(
                    value: TipoCupaoLoja.pct,
                    label: Text('Percentagem (%)'.tr)),
              ],
              selected: {_tipo},
              onSelectionChanged: (s) => setState(() {
                _tipo = s.first;
                _valor.text = _tipo == TipoCupaoLoja.valor ? '2,50' : '10';
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('cupao_valor'),
              controller: _valor,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: _tipo == TipoCupaoLoja.valor
                    ? 'Desconto em euros'.tr
                    : 'Desconto em %'.tr,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('cupao_minimo'),
              controller: _minimo,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Pedido mínimo em euros (opcional)'.tr,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('cupao_titulo'),
              controller: _titulo,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: 'Título (opcional)'.tr,
                border: const OutlineInputBorder(),
              ),
            ),
            Text('Para quem comprou nos últimos'.tr),
            Wrap(spacing: 6, children: [
              for (final d in const [30, 90, 365])
                ChoiceChip(
                  key: Key('cupao_publico_$d'),
                  label: Text('{0} dias'.trArgs(['$d'])),
                  selected: _dias == d,
                  onSelected: (_) {
                    setState(() {
                      _dias = d;
                      _previstos = null;
                    });
                    _lerPrevistos();
                  },
                ),
            ]),
            const SizedBox(height: 8),
            Text('Válido durante'.tr),
            Wrap(spacing: 6, children: [
              for (final d in const [7, 14, 30])
                ChoiceChip(
                  key: Key('cupao_validade_$d'),
                  label: Text('{0} dias'.trArgs(['$d'])),
                  selected: _validade == d,
                  onSelected: (_) => setState(() => _validade = d),
                ),
            ]),
            const SizedBox(height: 8),
            Text(
              _previstos == null
                  ? 'A contar os clientes…'.tr
                  : 'Vai para {0} clientes.'.trArgs(['$_previstos']),
              key: const Key('cupao_previstos'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'O cupão é pago pela loja: o que os clientes usarem sai do teu acerto semanal.'
                  .tr,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!,
                    key: const Key('cupao_erro'),
                    style: TextStyle(color: context.tema.erro)),
              ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('cupao_enviar'),
              style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
              onPressed: _confirmar,
              child: Text('Enviar cupão'.tr),
            ),
          ],
        ),
      ),
    );
  }
}
