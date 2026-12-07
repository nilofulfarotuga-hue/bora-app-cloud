// nota-90 B30 (06/12/2026) — "Levantar já" no painel (PT-BR).
//
// O entregador pede o saldo já ganho quando quiser (mínimo 10 €, sem taxa,
// uma vez por dia). Sem Stripe Connect o pedido cai numa FILA com prazo de
// 24 h: aqui o Danilo paga (MB Way ou transferência) e fecha com o
// comprovativo, ou recusa com motivo (o valor volta para o acerto de segunda).
// Abas: Fila · Todos (com planilha) · Configurar (ligar/desligar e valores).
//
// ISTO MEXE EM DINHEIRO: tudo passa pelas funções admin_levantar_ja_* do
// servidor (auditadas); a tela não escreve em tabela nenhuma.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/admin_export_service.dart';
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// As chamadas ao servidor, trocáveis nos testes.
class AdminLevantarJaFonte {
  const AdminLevantarJaFonte();

  static const Duration _limite = Duration(seconds: 15);

  SupabaseClient get _sb => Supabase.instance.client;

  Future<Map<String, dynamic>> resumo() async => Map<String, dynamic>.from(
      await _sb.rpc('admin_levantar_ja_resumo').timeout(_limite) as Map);

  Future<List<Map<String, dynamic>>> listar(String? estado, int dias) async =>
      ((await _sb.rpc('admin_levantar_ja_listar',
              params: {'p_estado': estado, 'p_dias': dias}).timeout(_limite)) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  Future<Map<String, dynamic>> marcarPago(
          String id, String metodo, String comprovativo) async =>
      Map<String, dynamic>.from(await _sb.rpc('admin_levantar_ja_marcar_pago',
          params: {
            'p_id': id,
            'p_metodo': metodo,
            'p_comprovativo': comprovativo,
          }).timeout(_limite) as Map);

  Future<Map<String, dynamic>> recusar(String id, String motivo) async =>
      Map<String, dynamic>.from(await _sb.rpc('admin_levantar_ja_recusar',
          params: {'p_id': id, 'p_motivo': motivo}).timeout(_limite) as Map);

  Future<Map<String, dynamic>> voltarFila(String id, String motivo) async =>
      Map<String, dynamic>.from(await _sb.rpc('admin_levantar_ja_voltar_fila',
          params: {'p_id': id, 'p_motivo': motivo}).timeout(_limite) as Map);

  Future<void> gravarDefinicao(String chave, Object valor) async {
    await _sb.rpc('admin_update_setting',
        params: {'p_key': chave, 'p_value': valor}).timeout(_limite);
  }

  Future<void> exportar(List<List<dynamic>> linhas) =>
      AdminExportService.instance.exportCsv(
        filename: 'levantar-ja.csv',
        headers: kCabecalhoCsvLevantarJa,
        rows: linhas,
      );
}

const List<String> kCabecalhoCsvLevantarJa = [
  'Pedido em',
  'Entregador',
  'Telefone',
  'MB Way',
  'IBAN',
  'Valor (EUR)',
  'Via',
  'Estado',
  'Prazo',
  'Pago em',
  'Método',
  'Comprovativo',
  'Motivo',
];

/// Uma linha da planilha (mesma ordem de [kCabecalhoCsvLevantarJa]).
List<dynamic> linhaCsvLevantarJa(Map<String, dynamic> l) => [
      _quando(l['criado_em']),
      l['nome'] ?? '',
      l['telefone'] ?? '',
      l['mbway'] ?? '',
      l['iban'] ?? '',
      (_n(l['valor_cents']) / 100).toStringAsFixed(2).replaceAll('.', ','),
      l['via'] == 'stripe' ? 'Stripe' : 'Fila',
      estadoLevantarJaPtBr('${l['estado']}'),
      _quando(l['prazo_ate']),
      _quando(l['pago_em']),
      l['metodo'] ?? '',
      l['comprovativo'] ?? '',
      l['motivo'] ?? '',
    ];

String estadoLevantarJaPtBr(String estado) => switch (estado) {
      'na_fila' => 'Na fila (pagar)',
      'a_transferir' => 'Transferindo pela Stripe',
      'pago' => 'Pago',
      'recusado' => 'Recusado (voltou para o acerto)',
      _ => estado,
    };

/// Mensagem do servidor em PT-BR.
String erroLevantarJaPtBr(String? codigo) => switch (codigo) {
      'comprovativo_em_falta' => 'Escreva o comprovante (código do MB Way ou da transferência).',
      'motivo_em_falta' => 'Escreva o motivo (pelo menos 5 letras).',
      'metodo_invalido' => 'Escolha como pagou.',
      'acerto_da_semana_ja_pago' =>
        'O acerto dessa semana já foi pago com este valor descontado: não dá para recusar, pague o levantamento.',
      'espera_uma_hora' => 'Espere 1 hora desde o pedido antes de voltar para a fila.',
      'estado_pago' => 'Esse levantamento já está pago.',
      'estado_recusado' => 'Esse levantamento já foi recusado.',
      'estado_na_fila' => 'Esse levantamento já está na fila.',
      'estado_a_transferir' => 'Esse levantamento está sendo transferido pela Stripe.',
      'nao_existe' => 'Esse levantamento não existe mais.',
      _ => 'Não deu certo ($codigo).',
    };

String _motivo(Object e) => e is TimeoutException
    ? 'o servidor demorou demais. Tente de novo.'
    : '$e';

String _quando(Object? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso.toString());
  if (d == null) return '';
  final l = horaLisboa(d);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(l.day)}/${dd(l.month)}/${l.year} ${dd(l.hour)}:${dd(l.minute)}';
}

int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

class AdminLevantarJaScreen extends StatelessWidget {
  const AdminLevantarJaScreen({super.key, this.fonte = const AdminLevantarJaFonte()});

  /// Só para testes: respostas sem ir ao servidor.
  final AdminLevantarJaFonte fonte;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: const BoraScreenAppBar(
          title: 'Levantar já (entregadores)',
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [Tab(text: 'Fila'), Tab(text: 'Todos'), Tab(text: 'Configurar')],
          ),
        ),
        body: TabBarView(
          children: [
            _AbaLista(fonte: fonte, soFila: true),
            _AbaLista(fonte: fonte, soFila: false),
            _AbaConfigurar(fonte: fonte),
          ],
        ),
      ),
    );
  }
}

class _AbaLista extends StatefulWidget {
  const _AbaLista({required this.fonte, required this.soFila});

  final AdminLevantarJaFonte fonte;
  final bool soFila;

  @override
  State<_AbaLista> createState() => _AbaListaState();
}

class _AbaListaState extends State<_AbaLista> with AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _resumo;
  List<Map<String, dynamic>> _linhas = const [];
  String? _erro;
  bool _aCarregar = true;
  String? _filtro;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _aCarregar = true;
      _erro = null;
    });
    try {
      final r = widget.soFila ? await widget.fonte.resumo() : null;
      final l = await widget.fonte
          .listar(widget.soFila ? 'na_fila' : _filtro, widget.soFila ? 366 : 60);
      if (!mounted) return;
      setState(() {
        _resumo = r;
        _linhas = l;
        _aCarregar = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar: ${_motivo(e)}';
        _aCarregar = false;
      });
    }
  }

  void _aviso(String texto, {bool erro = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: erro ? Colors.red.shade700 : null,
    ));
  }

  Future<void> _resultado(Future<Map<String, dynamic>> f, String feito) async {
    try {
      final r = await f;
      if (r['ok'] == true) {
        _aviso(feito);
        await _carregar();
      } else {
        _aviso(erroLevantarJaPtBr(r['erro'] as String?), erro: true);
      }
    } catch (e) {
      _aviso('Não deu certo: ${_motivo(e)}', erro: true);
    }
  }

  Future<void> _pagar(Map<String, dynamic> l) async {
    final ref = TextEditingController();
    var metodo = 'mbway';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Marcar como pago: ${eurCents(_n(l['valor_cents']))}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Para ${l['nome'] ?? 'entregador'} · MB Way ${l['mbway'] ?? '—'}'
                  '${(l['iban'] ?? '').toString().isEmpty ? '' : ' · IBAN ${l['iban']}'}'),
              const SizedBox(height: 8),
              DropdownButton<String>(
                key: const Key('levantar_ja_metodo'),
                value: metodo,
                items: const [
                  DropdownMenuItem(value: 'mbway', child: Text('MB Way')),
                  DropdownMenuItem(value: 'transferencia', child: Text('Transferência bancária')),
                  DropdownMenuItem(value: 'outro', child: Text('Outro')),
                ],
                onChanged: (v) => set(() => metodo = v ?? 'mbway'),
              ),
              TextField(
                key: const Key('levantar_ja_comprovativo'),
                controller: ref,
                decoration: const InputDecoration(
                    labelText: 'Comprovante (código do MB Way ou da transferência)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            ElevatedButton(
                key: const Key('levantar_ja_confirmar_pago'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Marcar pago')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _resultado(widget.fonte.marcarPago('${l['id']}', metodo, ref.text.trim()),
        'Levantamento marcado como pago.');
  }

  Future<String?> _pedirMotivo(String titulo, String explicacao) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(explicacao),
            TextField(
              key: const Key('levantar_ja_motivo_admin'),
              controller: c,
              decoration: const InputDecoration(labelText: 'Motivo'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar')),
        ],
      ),
    );
    return ok == true ? c.text.trim() : null;
  }

  Future<void> _recusar(Map<String, dynamic> l) async {
    final m = await _pedirMotivo('Recusar levantamento',
        'O valor volta para o acerto de segunda (o entregador recebe na semana). O motivo aparece para ele.');
    if (m == null) return;
    await _resultado(widget.fonte.recusar('${l['id']}', m), 'Levantamento recusado.');
  }

  Future<void> _voltarFila(Map<String, dynamic> l) async {
    final m = await _pedirMotivo('Voltar para a fila',
        'Confira ANTES no painel da Stripe que a transferência não foi feita; senão o entregador recebe duas vezes.');
    if (m == null) return;
    await _resultado(widget.fonte.voltarFila('${l['id']}', m), 'Voltou para a fila.');
  }

  Future<void> _exportar() async {
    try {
      await widget.fonte.exportar(_linhas.map(linhaCsvLevantarJa).toList());
    } catch (e) {
      _aviso('Não deu para baixar a planilha: ${_motivo(e)}', erro: true);
    }
  }

  Widget _cartaoResumo() {
    final r = _resumo;
    if (r == null) return const SizedBox.shrink();
    final ligado = r['ligado'] == true;
    final atrasados = _n(r['atrasados']);
    return Card(
      key: const Key('levantar_ja_resumo'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ligado ? 'Função LIGADA' : 'Função DESLIGADA (o botão não aparece no app)',
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ligado ? Colors.green.shade700 : Colors.grey.shade700)),
            const SizedBox(height: 4),
            Text('Na fila: ${_n(r['na_fila'])} (${eurCents(_n(r['na_fila_cents']))})'),
            Text('Atrasados (passaram de ${_n(r['prazo_horas'])} h): $atrasados',
                style: TextStyle(
                    color: atrasados > 0 ? Colors.red.shade700 : null,
                    fontWeight: atrasados > 0 ? FontWeight.w800 : null)),
            Text('Transferindo pela Stripe: ${_n(r['a_transferir'])}'),
            Text('Pagos hoje: ${eurCents(_n(r['pagos_hoje_cents']))} · '
                'últimos 7 dias: ${eurCents(_n(r['pagos_7d_cents']))}'),
          ],
        ),
      ),
    );
  }

  Widget _linha(Map<String, dynamic> l) {
    final estado = '${l['estado']}';
    final atrasado = l['atrasado'] == true;
    return Card(
      key: Key('levantar_ja_linha_${l['id']}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${l['nome'] ?? 'Entregador'}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(eurCents(_n(l['valor_cents'])),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              ],
            ),
            Text('${estadoLevantarJaPtBr(estado)} · pedido ${_quando(l['criado_em'])}'),
            if (estado == 'na_fila')
              Text('Pagar até ${_quando(l['prazo_ate'])}${atrasado ? ' · ATRASADO' : ''}',
                  style: TextStyle(
                      color: atrasado ? Colors.red.shade700 : null,
                      fontWeight: atrasado ? FontWeight.w800 : null)),
            Text('MB Way: ${l['mbway'] ?? '—'} · Tel.: ${l['telefone'] ?? '—'}'),
            if ((l['iban'] ?? '').toString().isNotEmpty) Text('IBAN: ${l['iban']}'),
            if (l['comprovativo'] != null) Text('Comprovante: ${l['comprovativo']}'),
            if (l['motivo'] != null) Text('Motivo: ${l['motivo']}'),
            if (l['stripe_erro'] != null) Text('Erro da Stripe: ${l['stripe_erro']}'),
            if (l['stripe_erro'] != null && estado == 'na_fila')
              Text(
                'Confira no painel da Stripe que a transferência NÃO foi feita antes de pagar; '
                'senão o entregador recebe duas vezes.',
                key: Key('levantar_ja_confirmar_stripe_${l['id']}'),
                style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w700),
              ),
            if (estado == 'na_fila' || estado == 'a_transferir')
              Wrap(
                spacing: 8,
                children: [
                  if (estado == 'na_fila')
                    ElevatedButton(
                      key: Key('levantar_ja_pagar_${l['id']}'),
                      onPressed: () => _pagar(l),
                      child: const Text('Marcar pago'),
                    ),
                  if (estado == 'na_fila')
                    OutlinedButton(
                      key: Key('levantar_ja_recusar_${l['id']}'),
                      onPressed: () => _recusar(l),
                      child: const Text('Recusar'),
                    ),
                  if (estado == 'a_transferir')
                    OutlinedButton(
                      onPressed: () => _voltarFila(l),
                      child: const Text('Voltar para a fila'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_aCarregar) return const Center(child: CircularProgressIndicator());
    if (_erro != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_erro!, textAlign: TextAlign.center),
            TextButton(onPressed: _carregar, child: const Text('Tentar de novo')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (widget.soFila) _cartaoResumo(),
          if (!widget.soFila)
            Row(
              children: [
                const Text('Mostrar: '),
                DropdownButton<String?>(
                  key: const Key('levantar_ja_filtro'),
                  value: _filtro,
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Todos (60 dias)')),
                    DropdownMenuItem(value: 'na_fila', child: Text('Na fila')),
                    DropdownMenuItem(value: 'a_transferir', child: Text('Transferindo (Stripe)')),
                    DropdownMenuItem(value: 'pago', child: Text('Pagos')),
                    DropdownMenuItem(value: 'recusado', child: Text('Recusados')),
                  ],
                  onChanged: (v) {
                    _filtro = v;
                    _carregar();
                  },
                ),
                const Spacer(),
                TextButton.icon(
                  key: const Key('levantar_ja_exportar'),
                  onPressed: _linhas.isEmpty ? null : _exportar,
                  icon: const Icon(Icons.download),
                  label: const Text('Planilha (CSV)'),
                ),
              ],
            ),
          if (_linhas.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                widget.soFila
                    ? 'Nenhum levantamento esperando pagamento.'
                    : 'Nenhum levantamento nesse filtro.',
                textAlign: TextAlign.center,
              ),
            ),
          ..._linhas.map(_linha),
        ],
      ),
    );
  }
}

class _AbaConfigurar extends StatefulWidget {
  const _AbaConfigurar({required this.fonte});

  final AdminLevantarJaFonte fonte;

  @override
  State<_AbaConfigurar> createState() => _AbaConfigurarState();
}

class _AbaConfigurarState extends State<_AbaConfigurar> {
  Map<String, dynamic>? _r;
  String? _erro;
  bool _aGravar = false;
  final _minimo = TextEditingController();
  final _prazo = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _minimo.dispose();
    _prazo.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final r = await widget.fonte.resumo();
      if (!mounted) return;
      setState(() {
        _r = r;
        _erro = null;
        _minimo.text = (_n(r['minimo_cents']) / 100).toStringAsFixed(2).replaceAll('.', ',');
        _prazo.text = '${_n(r['prazo_horas'])}';
      });
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para carregar: ${_motivo(e)}');
    }
  }

  Future<void> _gravar(String chave, Object valor, String feito) async {
    setState(() => _aGravar = true);
    try {
      await widget.fonte.gravarDefinicao(chave, valor);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(feito)));
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Não gravou: ${_motivo(e)}'), backgroundColor: Colors.red.shade700));
    } finally {
      if (mounted) setState(() => _aGravar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    if (_erro != null) return Center(child: Text(_erro!));
    if (r == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'ISTO MEXE EM DINHEIRO. Ligado, o entregador vê no app (Ganhos) o valor que já ganhou esta semana, '
          'descontado o dinheiro em mão e o que deve de semanas anteriores, e pode levantar uma vez por dia, '
          'sem taxa. O valor sai do acerto de segunda.',
        ),
        SwitchListTile(
          key: const Key('levantar_ja_ligar'),
          title: const Text('Levantar já ligado'),
          subtitle: const Text('feature_levantar_ja · desligado: o botão some e o servidor recusa'),
          value: r['ligado'] == true,
          onChanged: _aGravar
              ? null
              : (v) => _gravar('feature_levantar_ja', v,
                  v ? 'Levantar já LIGADO.' : 'Levantar já DESLIGADO.'),
        ),
        SwitchListTile(
          key: const Key('levantar_ja_stripe'),
          title: const Text('Pagar pela Stripe Connect quando der'),
          subtitle: const Text(
              'levantar_ja_stripe_ligado · só para quem tem conta Stripe ligada com pagamentos ativos; '
              'o resto vai para a fila. Precisa da função levantar-ja publicada.'),
          value: r['stripe_ligado'] == true,
          onChanged: _aGravar
              ? null
              : (v) => _gravar('levantar_ja_stripe_ligado', v,
                  v ? 'Stripe Connect ligada.' : 'Stripe Connect desligada.'),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('levantar_ja_minimo'),
          controller: _minimo,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
              labelText: 'Valor mínimo de cada levantamento (€)', helperText: 'Hoje: 10,00 €'),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const Key('levantar_ja_gravar_minimo'),
            onPressed: _aGravar
                ? null
                : () {
                    final v = double.tryParse(_minimo.text.replaceAll(',', '.').trim());
                    if (v == null || v < 1 || v > 1000) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('Use um valor entre 1 e 1000 euros.')));
                      return;
                    }
                    _gravar('levantar_ja_minimo_cents', (v * 100).round(),
                        'Mínimo gravado: ${eur(v)}.');
                  },
            child: const Text('Gravar mínimo'),
          ),
        ),
        TextField(
          key: const Key('levantar_ja_prazo'),
          controller: _prazo,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Prazo para pagar a fila (horas)', helperText: 'Hoje: 24 horas'),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const Key('levantar_ja_gravar_prazo'),
            onPressed: _aGravar
                ? null
                : () {
                    final v = int.tryParse(_prazo.text.trim());
                    if (v == null || v < 1 || v > 168) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('Use horas INTEIRAS entre 1 e 168.')));
                      return;
                    }
                    _gravar('levantar_ja_prazo_horas', v, 'Prazo gravado: $v h.');
                  },
            child: const Text('Gravar prazo'),
          ),
        ),
      ],
    );
  }
}
