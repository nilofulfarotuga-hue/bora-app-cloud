// PAINEL ADMIN (PT-BR) — Presentes e cartões-presente (nota-90-2026-12-05 · B14).
//
// Quatro abas:
//   • Resumo: quanto foi vendido, resgatado (usado), está por resgatar e expirou,
//     em euros e em quantidade, por mês. O que está "por resgatar" é dinheiro de
//     clientes que a Bora ainda deve em serviço (um passivo na contabilidade).
//   • Cartões: a lista, a ficha de um cartão e o pedido de devolução. O painel
//     NÃO chama a Stripe: registra o pedido (o cartão fica travado) e, depois de
//     a devolução ser feita na Stripe, o admin fecha com a referência dela.
//   • Presentes: pedidos marcados como presente e o botão de apagar os dados de
//     quem recebeu (nome, telefone e mensagem).
//   • Configurar: ligar/desligar as duas funções e mudar os valores e limites.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// As chamadas ao servidor, trocáveis nos testes.
class AdminCartoesPresenteFonte {
  const AdminCartoesPresenteFonte();

  static const Duration _limite = Duration(seconds: 15);

  SupabaseClient get _sb => Supabase.instance.client;

  Future<Map<String, dynamic>> resumo() async => Map<String, dynamic>.from(
      await _sb.rpc('admin_cartoes_presente_resumo').timeout(_limite) as Map);

  Future<List<Map<String, dynamic>>> cartoes(String? estado) async =>
      ((await _sb.rpc('admin_cartoes_presente_listar',
              params: {'p_estado': estado}).timeout(_limite)) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  Future<Map<String, dynamic>> cartao(String id) async =>
      Map<String, dynamic>.from(await _sb.rpc('admin_cartao_presente_ver',
          params: {'p_id': id}).timeout(_limite) as Map);

  Future<Map<String, dynamic>> pedirReembolso(String id, String motivo) async =>
      Map<String, dynamic>.from(await _sb.rpc(
          'admin_cartao_presente_pedir_reembolso',
          params: {'p_id': id, 'p_motivo': motivo}).timeout(_limite) as Map);

  Future<Map<String, dynamic>> cancelarReembolso(String id) async =>
      Map<String, dynamic>.from(await _sb.rpc(
          'admin_cartao_presente_cancelar_reembolso',
          params: {'p_id': id}).timeout(_limite) as Map);

  Future<Map<String, dynamic>> fecharReembolso(String id, String ref) async =>
      Map<String, dynamic>.from(await _sb.rpc(
          'admin_cartao_presente_fechar_reembolso',
          params: {'p_id': id, 'p_referencia': ref}).timeout(_limite) as Map);

  Future<List<Map<String, dynamic>>> presentes() async =>
      ((await _sb.rpc('admin_presentes_listar').timeout(_limite)) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  Future<void> apagarPresente(String orderId) async {
    await _sb.rpc('admin_presente_apagar_dados',
        params: {'p_order_id': orderId}).timeout(_limite);
  }

  Future<Map<String, dynamic>> definicoes(List<String> chaves) async {
    final linhas = await _sb
        .from('platform_settings')
        .select('key, value')
        .inFilter('key', chaves)
        .timeout(_limite);
    return {
      for (final l in (linhas as List).cast<Map<String, dynamic>>())
        l['key'] as String: l['value']
    };
  }

  Future<void> gravarDefinicao(String chave, Object valor) async {
    await _sb.rpc('admin_update_setting',
        params: {'p_key': chave, 'p_value': valor}).timeout(_limite);
  }
}

String _motivo(Object e) => e is TimeoutException
    ? 'o servidor demorou demais. Tente de novo.'
    : '$e';

String _quando(Object? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso.toString());
  if (d == null) return '—';
  final l = horaLisboa(d);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(l.day)}/${dd(l.month)}/${l.year} ${dd(l.hour)}:${dd(l.minute)}';
}

int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

String _estadoCartao(String? estado, {bool reembolsoPedido = false}) {
  if (estado == 'pago' && reembolsoPedido) {
    return 'Devolução pedida (travado)';
  }
  return switch (estado) {
    'por_pagar' => 'Aguardando pagamento',
    'pago' => 'Pago, por resgatar',
    'resgatado' => 'Resgatado (já usado)',
    'expirado' => 'Expirado (passou da validade)',
    'reembolsado' => 'Devolvido ao comprador',
    'cancelado' => 'Cancelado (nunca foi pago)',
    _ => estado ?? '—',
  };
}

class AdminCartoesPresenteScreen extends StatelessWidget {
  const AdminCartoesPresenteScreen(
      {super.key, this.fonte = const AdminCartoesPresenteFonte()});

  /// Só para testes: respostas sem ir ao servidor.
  final AdminCartoesPresenteFonte fonte;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: const BoraScreenAppBar(
          title: 'Presentes e cartões-presente',
          bottom: TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: 'Resumo'),
              Tab(text: 'Cartões'),
              Tab(text: 'Presentes'),
              Tab(text: 'Configurar'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _AbaResumo(fonte: fonte),
            _AbaCartoes(fonte: fonte),
            _AbaPresentes(fonte: fonte),
            _AbaConfigurar(fonte: fonte),
          ],
        ),
      ),
    );
  }
}

class _Erro extends StatelessWidget {
  const _Erro(this.texto, {required this.onTentar});

  final String texto;
  final VoidCallback onTentar;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(texto, style: const TextStyle(color: AppColors.error)),
            TextButton(onPressed: onTentar, child: const Text('Tentar de novo')),
          ],
        ),
      );
}

// ── Resumo ──────────────────────────────────────────────────────────────────

class _AbaResumo extends StatefulWidget {
  const _AbaResumo({required this.fonte});

  final AdminCartoesPresenteFonte fonte;

  @override
  State<_AbaResumo> createState() => _AbaResumoState();
}

class _AbaResumoState extends State<_AbaResumo>
    with AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _r;
  String? _erro;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final r = await widget.fonte.resumo();
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) {
        setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
      }
    }
  }

  Widget _caixa(String titulo, Object? n, Object? cents, {String? nota}) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo,
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              Text(eurCents(_n(cents)),
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              Text('${_n(n)} cartões',
                  style: const TextStyle(color: AppColors.textSecondary)),
              if (nota != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(nota, style: const TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_erro != null) return _Erro(_erro!, onTentar: _ler);
    final r = _r;
    if (r == null) return const Center(child: CircularProgressIndicator());
    final t = Map<String, dynamic>.from(r['total'] as Map? ?? const {});
    final meses = (r['meses'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final porAprovar = _n(t['reembolsos_por_aprovar_n']);
    return RefreshIndicator(
      onRefresh: _ler,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _caixa('Por resgatar (dinheiro de clientes)', t['por_resgatar_n'],
              t['por_resgatar_cents'],
              nota:
                  'Cartões pagos e ainda não usados. Na contabilidade é um passivo (dinheiro recebido por um serviço que ainda não foi prestado).'),
          _caixa('Vendidos (desde o início)', t['vendidos_n'],
              t['vendidos_cents']),
          _caixa('Resgatados (viraram saldo na Carteira)', t['resgatados_n'],
              t['resgatados_cents']),
          _caixa('Expirados (passaram da validade sem uso)', t['expirados_n'],
              t['expirados_cents']),
          _caixa('Devolvidos ao comprador', t['reembolsados_n'],
              t['reembolsados_cents']),
          if (porAprovar > 0)
            Card(
              color: AppColors.warning.withValues(alpha: 0.15),
              child: ListTile(
                leading: const Icon(Icons.pending_actions),
                title: Text('$porAprovar devolução(ões) pedida(s) por fechar'),
                subtitle: const Text(
                    'Veja na aba Cartões, filtro "Devolução pedida".'),
              ),
            ),
          const SizedBox(height: 12),
          const Text('Por mês (horário de Lisboa)',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              key: const Key('admin_cartoes_meses'),
              columnSpacing: 18,
              columns: const [
                DataColumn(label: Text('Mês')),
                DataColumn(label: Text('Vendidos')),
                DataColumn(label: Text('Resgatados')),
                DataColumn(label: Text('Por resgatar')),
                DataColumn(label: Text('Expirados')),
                DataColumn(label: Text('Devolvidos')),
              ],
              rows: [
                for (final m in meses)
                  DataRow(cells: [
                    DataCell(Text('${m['mes']}')),
                    for (final k in const [
                      'vendidos',
                      'resgatados',
                      'por_resgatar',
                      'expirados',
                      'reembolsados'
                    ])
                      DataCell(Text(
                          '${eurCents(_n(m['${k}_cents']))} (${_n(m['${k}_n'])})')),
                  ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Cartões ─────────────────────────────────────────────────────────────────

class _AbaCartoes extends StatefulWidget {
  const _AbaCartoes({required this.fonte});

  final AdminCartoesPresenteFonte fonte;

  @override
  State<_AbaCartoes> createState() => _AbaCartoesState();
}

class _AbaCartoesState extends State<_AbaCartoes>
    with AutomaticKeepAliveClientMixin {
  static const Map<String?, String> _filtros = <String?, String>{
    null: 'Todos',
    'pago': 'Por resgatar',
    'resgatado': 'Resgatados',
    'expirado': 'Expirados',
    'reembolso_por_aprovar': 'Devolução pedida',
    'devolvido_stripe': 'Devolvido na Stripe',
    'reembolsado': 'Devolvidos',
    'por_pagar': 'Aguardando pagamento',
    'cancelado': 'Cancelados',
  };

  String? _filtro;
  List<Map<String, dynamic>>? _lista;
  String? _erro;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final l = await widget.fonte.cartoes(_filtro);
      if (mounted) setState(() => _lista = l);
    } catch (e) {
      if (mounted) {
        setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
      }
    }
  }

  Future<void> _abrir(String id) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _FichaCartao(fonte: widget.fonte, id: id),
    );
    if (mounted) unawaited(_ler());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final lista = _lista;
    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            children: [
              for (final f in _filtros.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(f.value),
                    selected: _filtro == f.key,
                    onSelected: (_) {
                      setState(() {
                        _filtro = f.key;
                        _lista = null;
                      });
                      _ler();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _erro != null
              ? _Erro(_erro!, onTentar: _ler)
              : lista == null
                  ? const Center(child: CircularProgressIndicator())
                  : lista.isEmpty
                      ? const Center(
                          child: Text('Nenhum cartão-presente neste filtro.'))
                      : RefreshIndicator(
                          onRefresh: _ler,
                          child: ListView.builder(
                            itemCount: lista.length,
                            itemBuilder: (_, i) {
                              final c = lista[i];
                              return ListTile(
                                key: Key('admin_cartao_${c['id']}'),
                                leading: const Icon(Icons.card_giftcard),
                                title: Text(
                                    '${eurCents(_n(c['valor_cents']))} · final ${c['codigo_fim']}'),
                                subtitle: Text(
                                    '${_estadoCartao(c['estado']?.toString(), reembolsoPedido: c['reembolso_pedido_em'] != null)}\n'
                                    'Comprou: ${c['comprador'] ?? '—'} · ${_quando(c['criado_em'])}'),
                                isThreeLine: true,
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _abrir('${c['id']}'),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }
}

class _FichaCartao extends StatefulWidget {
  const _FichaCartao({required this.fonte, required this.id});

  final AdminCartoesPresenteFonte fonte;
  final String id;

  @override
  State<_FichaCartao> createState() => _FichaCartaoState();
}

class _FichaCartaoState extends State<_FichaCartao> {
  final TextEditingController _texto = TextEditingController();

  Map<String, dynamic>? _c;
  String? _erro;
  bool _aGravar = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _ler() async {
    try {
      final c = await widget.fonte.cartao(widget.id);
      if (mounted) setState(() => _c = c);
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para abrir: ${_motivo(e)}');
    }
  }

  Future<void> _fazer(Future<Map<String, dynamic>> Function() acao) async {
    setState(() {
      _aGravar = true;
      _erro = null;
    });
    try {
      final r = await acao();
      if (r['erro'] == 'devolvido_na_stripe') {
        throw 'a Stripe já devolveu este dinheiro (ou o banco contestou). Não dá para destravar: feche como devolvido.';
      }
      if (r['ok'] != true) {
        throw 'o cartão está em "${_estadoCartao(r['estado']?.toString())}" e não permite isso.';
      }
      _texto.clear();
      await _ler();
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu: ${_motivo(e)}');
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  Widget _linha(String rotulo, Object? valor) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text('$rotulo: ${valor ?? '—'}'),
      );

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final estado = c?['estado']?.toString();
    final pedido = c?['reembolso_pedido_em'] != null;
    // Devolução ou contestação vista na Stripe pela ronda de hora a hora (feita fora do painel).
    final naStripe = c?['stripe_devolvido_em'] != null;
    final contestacao = c?['stripe_devolvido_motivo'] == 'contestacao';
    return AlertDialog(
      title: const Text('Cartão-presente'),
      content: SizedBox(
        width: 420,
        child: c == null
            ? (_erro != null
                ? Text(_erro!, style: const TextStyle(color: AppColors.error))
                : const SizedBox(
                    height: 80,
                    child: Center(child: CircularProgressIndicator())))
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(eurCents(_n(c['valor_cents'])),
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800)),
                    _linha('Estado',
                        _estadoCartao(estado, reembolsoPedido: pedido)),
                    _linha('Final do código', c['codigo_fim']),
                    _linha('Comprou', c['comprador']),
                    _linha('Para', c['para_nome']),
                    _linha('Forma de pagamento',
                        c['metodo'] == 'mbway' ? 'MB WAY' : 'Cartão'),
                    _linha('Pagamento na Stripe (PaymentIntent)',
                        c['payment_intent_id']),
                    _linha('Conta Stripe', c['stripe_account']),
                    _linha('Criado em', _quando(c['criado_em'])),
                    _linha('Pago em', _quando(c['pago_em'])),
                    _linha('Vale até', _quando(c['expira_em'])),
                    _linha('Resgatado por', c['resgatado_por']),
                    _linha('Resgatado em', _quando(c['resgatado_em'])),
                    if (c['cancelado_em'] != null)
                      _linha('Cancelado',
                          '${_quando(c['cancelado_em'])} (${c['cancelado_motivo']})'),
                    if (pedido)
                      _linha('Devolução pedida',
                          '${_quando(c['reembolso_pedido_em'])} — ${c['reembolso_motivo']}'),
                    if (c['reembolsado_em'] != null)
                      _linha('Devolvido',
                          '${_quando(c['reembolsado_em'])} (${c['reembolso_referencia']})'),
                    if (naStripe)
                      Padding(
                        key: const Key('admin_cartao_visto_na_stripe'),
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${contestacao ? 'O banco CONTESTOU o pagamento' : 'Dinheiro devolvido na Stripe'}: '
                          '${eurCents(_n(c['stripe_devolvido_cents']))}, visto em ${_quando(c['stripe_devolvido_em'])}. '
                          '${estado == 'resgatado' ? 'O cartão já tinha sido resgatado: o saldo está na Carteira de quem resgatou (tirar saldo é decisão do dono).' : 'O cartão foi travado: ninguém consegue resgatar.'}',
                          style: const TextStyle(
                              color: AppColors.error,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    const Divider(),
                    if (estado == 'pago' && !pedido) ...[
                      const Text(
                          'Anular e devolver: o cartão fica travado (ninguém consegue resgatar) e o pedido de devolução fica registrado. O painel NÃO devolve o dinheiro sozinho: a devolução é feita na Stripe e depois fechada aqui.',
                          style: TextStyle(fontSize: 12)),
                      TextField(
                        key: const Key('admin_cartao_motivo'),
                        controller: _texto,
                        decoration: const InputDecoration(
                            labelText: 'Motivo da devolução'),
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        key: const Key('admin_cartao_pedir_reembolso'),
                        onPressed: _aGravar
                            ? null
                            : () => _fazer(() => widget.fonte.pedirReembolso(
                                widget.id, _texto.text.trim())),
                        child: const Text('Anular e pedir devolução'),
                      ),
                    ],
                    if (estado == 'pago' && pedido) ...[
                      Text(
                          naStripe
                              ? (contestacao
                                  ? 'Cole aqui a referência da contestação (começa por "dp_") ou da devolução ("re_") para fechar. Não dá para destravar.'
                                  : 'Cole aqui a referência da devolução (começa por "re_") para fechar. Não dá para destravar: o dinheiro já voltou ao comprador.')
                              : 'Depois de devolver o dinheiro na Stripe, cole aqui a referência da devolução (começa por "re_") para fechar. Se desistiu de devolver, destrave o cartão.',
                          style: const TextStyle(fontSize: 12)),
                      TextField(
                        key: const Key('admin_cartao_referencia'),
                        controller: _texto,
                        decoration: const InputDecoration(
                            labelText: 'Referência da devolução na Stripe'),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            key: const Key('admin_cartao_fechar_reembolso'),
                            onPressed: _aGravar
                                ? null
                                : () => _fazer(() => widget.fonte
                                    .fecharReembolso(
                                        widget.id, _texto.text.trim())),
                            child: const Text('Fechar como devolvido'),
                          ),
                          if (!naStripe)
                            OutlinedButton(
                              key: const Key('admin_cartao_destravar'),
                              onPressed: _aGravar
                                  ? null
                                  : () => _fazer(() => widget.fonte
                                      .cancelarReembolso(widget.id)),
                              child: const Text('Destravar (não devolver)'),
                            ),
                        ],
                      ),
                    ],
                    if (estado == 'resgatado')
                      const Text(
                          'Este cartão já virou saldo na Carteira de quem resgatou. Não dá para devolver por aqui.',
                          style: TextStyle(fontSize: 12)),
                    if (_erro != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_erro!,
                            key: const Key('admin_cartao_erro'),
                            style: const TextStyle(color: AppColors.error)),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Fechar')),
      ],
    );
  }
}

// ── Presentes ───────────────────────────────────────────────────────────────

class _AbaPresentes extends StatefulWidget {
  const _AbaPresentes({required this.fonte});

  final AdminCartoesPresenteFonte fonte;

  @override
  State<_AbaPresentes> createState() => _AbaPresentesState();
}

class _AbaPresentesState extends State<_AbaPresentes>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? _lista;
  String? _erro;
  String? _erroApagar;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final l = await widget.fonte.presentes();
      if (mounted) setState(() => _lista = l);
    } catch (e) {
      if (mounted) {
        setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
      }
    }
  }

  Future<void> _apagar(String orderId) async {
    final sim = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar os dados de quem recebeu?'),
        content: const Text(
            'O nome, o telefone e a mensagem deste presente são apagados e o link deixa de funcionar. O pedido continua igual. Não dá para desfazer.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
              key: const Key('admin_presente_apagar_sim'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apagar')),
        ],
      ),
    );
    if (sim != true || !mounted) return;
    setState(() => _erroApagar = null);
    try {
      await widget.fonte.apagarPresente(orderId);
      await _ler();
    } catch (e) {
      if (mounted) {
        setState(() => _erroApagar = 'Não deu para apagar: ${_motivo(e)}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_erro != null) return _Erro(_erro!, onTentar: _ler);
    final lista = _lista;
    if (lista == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _ler,
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
                'Pedidos enviados como presente. Os dados de quem recebe são apagados sozinhos alguns dias depois da entrega (o número de dias está na aba Configurar).',
                style: TextStyle(fontSize: 12)),
          ),
          if (_erroApagar != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_erroApagar!,
                  style: const TextStyle(color: AppColors.error)),
            ),
          if (lista.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Nenhum pedido enviado como presente.')),
            ),
          for (final p in lista)
            Card(
              key: Key('admin_presente_${p['order_id']}'),
              child: ListTile(
                title: Text('${p['loja'] ?? 'Pedido'} · ${p['estado_pedido']}'),
                subtitle: Text(p['dados_apagados_em'] != null
                    ? 'Comprou: ${p['comprador'] ?? '—'}\nDados de quem recebeu apagados em ${_quando(p['dados_apagados_em'])} (${p['apagado_por'] == 'admin' ? 'pelo painel' : 'automático'})'
                    : 'Comprou: ${p['comprador'] ?? '—'}\nRecebe: ${p['destinatario'] ?? '—'} · ${p['telefone'] ?? '—'}${p['tem_mensagem'] == true ? ' · com mensagem' : ''}'),
                isThreeLine: true,
                trailing: p['dados_apagados_em'] != null
                    ? null
                    : IconButton(
                        key: Key('admin_presente_apagar_${p['order_id']}'),
                        tooltip: 'Apagar os dados de quem recebeu',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _apagar('${p['order_id']}'),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Configurar ──────────────────────────────────────────────────────────────

class _Campo {
  const _Campo(this.chave, this.rotulo, this.ajuda, {this.emEuros = false});

  final String chave;
  final String rotulo;
  final String ajuda;

  /// Guardado em centavos (cêntimos), mostrado em euros.
  final bool emEuros;
}

class _AbaConfigurar extends StatefulWidget {
  const _AbaConfigurar({required this.fonte});

  final AdminCartoesPresenteFonte fonte;

  @override
  State<_AbaConfigurar> createState() => _AbaConfigurarState();
}

class _AbaConfigurarState extends State<_AbaConfigurar>
    with AutomaticKeepAliveClientMixin {
  static const String _kPresente = 'feature_enviar_presente';
  static const String _kCartao = 'feature_cartao_presente';
  static const String _kProprio = 'cartao_presente_resgate_proprio';
  static const String _kValores = 'cartao_presente_valores_cents';

  static const List<_Campo> _campos = <_Campo>[
    _Campo('presente_apagar_dias', 'Dias até apagar os dados de quem recebe',
        'Contados a partir da entrega do presente. Padrão: 7.'),
    _Campo('cartao_presente_min_cents', 'Valor mínimo de um cartão (€)',
        'O menor "outro valor" que o cliente pode escolher. Padrão: 5 €.',
        emEuros: true),
    _Campo('cartao_presente_max_cents', 'Valor máximo de um cartão (€)',
        'O maior valor de um cartão. Padrão: 150 €.',
        emEuros: true),
    _Campo('cartao_presente_validade_meses', 'Validade (meses)',
        'Vale para os cartões pagos a partir de agora. Padrão: 24.'),
    _Campo('cartao_presente_compras_dia', 'Compras por conta a cada 24 horas',
        'Trava contra fraude: quantos cartões a mesma conta pode comprar. Padrão: 3.'),
    _Campo('cartao_presente_teto_dia_cents',
        'Teto de vendas de todos os clientes a cada 24 horas (€)',
        'Acima disto ninguém consegue comprar até o dia seguinte. É o pior caso em dinheiro por dia. Padrão: 500 €.',
        emEuros: true),
    _Campo('cartao_presente_tentativas_hora',
        'Códigos errados por conta, por hora',
        'Depois disto a conta fica bloqueada de tentar por uma hora. Padrão: 5.'),
  ];

  final Map<String, TextEditingController> _texto =
      <String, TextEditingController>{};
  final TextEditingController _valores = TextEditingController();

  Map<String, dynamic>? _d;
  String? _erro;
  String? _aviso;
  bool _aGravar = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    for (final c in _campos) {
      _texto[c.chave] = TextEditingController();
    }
    _ler();
  }

  @override
  void dispose() {
    for (final c in _texto.values) {
      c.dispose();
    }
    _valores.dispose();
    super.dispose();
  }

  static bool _ligado(Object? v) =>
      v == true || '$v'.replaceAll('"', '').trim() == 'true';

  static String _euros(int cents) => cents % 100 == 0
      ? '${cents ~/ 100}'
      : (cents / 100).toStringAsFixed(2).replaceAll('.', ',');

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final d = await widget.fonte.definicoes(<String>[
        _kPresente,
        _kCartao,
        _kProprio,
        _kValores,
        for (final c in _campos) c.chave,
      ]);
      if (!mounted) return;
      for (final c in _campos) {
        final v = d[c.chave];
        _texto[c.chave]!.text =
            v == null ? '' : (c.emEuros ? _euros(_n(v)) : '${_n(v)}');
      }
      final lista = d[_kValores];
      _valores.text =
          lista is List ? lista.map((e) => _euros(_n(e))).join('; ') : '';
      setState(() => _d = d);
    } catch (e) {
      if (mounted) {
        setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
      }
    }
  }

  Future<void> _gravar(String chave, Object valor, String feito) async {
    setState(() {
      _aGravar = true;
      _aviso = null;
    });
    try {
      await widget.fonte.gravarDefinicao(chave, valor);
      if (!mounted) return;
      setState(() {
        _d = <String, dynamic>{...?_d, chave: valor};
        _aviso = feito;
      });
    } catch (e) {
      if (mounted) setState(() => _aviso = 'Não deu para gravar: ${_motivo(e)}');
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  int? _ler1(_Campo c) {
    final t = _texto[c.chave]!.text.trim().replaceAll(',', '.');
    final v = double.tryParse(t);
    if (v == null || v < 0) return null;
    return c.emEuros ? (v * 100).round() : v.round();
  }

  Future<void> _gravarCampo(_Campo c) async {
    final v = _ler1(c);
    if (v == null) {
      setState(() => _aviso = 'Escreva um número válido em "${c.rotulo}".');
      return;
    }
    await _gravar(c.chave, v, 'Gravado: ${c.rotulo}.');
  }

  Future<void> _gravarValores() async {
    final partes = _valores.text
        .split(';')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    final cents = <int>[];
    for (final p in partes) {
      final v = double.tryParse(p.replaceAll(',', '.'));
      if (v == null || v <= 0) {
        setState(() => _aviso =
            'Escreva os valores em euros separados por ponto e vírgula. Exemplo: 10; 20; 50');
        return;
      }
      cents.add((v * 100).round());
    }
    if (cents.isEmpty) {
      setState(() => _aviso = 'Escreva pelo menos um valor.');
      return;
    }
    await _gravar(_kValores, cents, 'Gravado: valores prontos.');
  }

  Widget _interruptor(String chave, String titulo, String texto) =>
      SwitchListTile(
        key: Key('admin_cfg_$chave'),
        title: Text(titulo),
        subtitle: Text(texto),
        value: _ligado(_d?[chave]),
        onChanged: _aGravar
            ? null
            : (v) => _gravar(
                chave, v, v ? 'Ligado: $titulo.' : 'Desligado: $titulo.'),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_erro != null) return _Erro(_erro!, onTentar: _ler);
    if (_d == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        _interruptor(_kPresente, 'Enviar pedido como presente',
            'No pagamento, o cliente marca "É um presente" e escreve quem recebe. Não muda o preço.'),
        _interruptor(_kCartao, 'Cartão-presente Bora',
            'O cliente compra um cartão com saldo e envia o link. Mexe com dinheiro: ligue só depois do teste real de 5 €.'),
        _interruptor(_kProprio, 'Quem comprou pode resgatar o próprio cartão',
            'Ligado, o comprador pode usar o cartão na própria Carteira (como nas outras apps). Desligado, só outra conta.'),
        if (_aviso != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_aviso!,
                key: const Key('admin_cfg_aviso'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        const Divider(),
        ListTile(
          title: TextField(
            key: const Key('admin_cfg_valores'),
            controller: _valores,
            decoration: const InputDecoration(
              labelText: 'Valores prontos (€)',
              helperText:
                  'Os botões de valor na tela de compra, separados por ponto e vírgula. Padrão: 10; 20; 50.',
              helperMaxLines: 3,
            ),
          ),
          trailing: TextButton(
            key: const Key('admin_cfg_valores_gravar'),
            onPressed: _aGravar ? null : _gravarValores,
            child: const Text('Gravar'),
          ),
        ),
        for (final c in _campos)
          ListTile(
            title: TextField(
              key: Key('admin_cfg_${c.chave}'),
              controller: _texto[c.chave],
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: c.rotulo,
                helperText: c.ajuda,
                helperMaxLines: 3,
              ),
            ),
            trailing: TextButton(
              key: Key('admin_cfg_gravar_${c.chave}'),
              onPressed: _aGravar ? null : () => _gravarCampo(c),
              child: const Text('Gravar'),
            ),
          ),
      ],
    );
  }
}
