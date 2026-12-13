/// ENTREGAS SEMANAIS — painel do Danilo (missão loja-semanal-terca-2026-12-13). PT-BR.
///
/// Lojas com entrega num dia fixo da semana (terça), por janela (Manhã/Tarde/Noite),
/// e entrega rápida opcional. Aqui o Danilo:
///  - liga e desliga cada loja, a entrega rápida, o aviso ao parceiro e a "loja da Bora";
///  - muda as janelas, o corte, as taxas (entrega, serviço, rápida), o ganho da rápida
///    e a tabela do estafeta da rota (1 pedido = 3 €, 2 = 4 €, 3 = 6 €, 4 = 8 €, +2 € cada);
///  - vê os pedidos por terça e janela, atribui a rota (a ele ou a um estafeta),
///    marca entregue, corre a rota agora e exporta CSV.
/// Tudo passa por RPCs `admin_entrega_semanal_*` (confere admin e grava auditoria).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '_admin_rpc_errors.dart';
import 'admin_order_detail_screen.dart';

/// Agrupa os pedidos por "data · janela" (a rápida fica num grupo só dela).
Map<String, List<Map<String, dynamic>>> agruparEntregasSemanais(List<Map<String, dynamic>> pedidos) {
  final out = <String, List<Map<String, dynamic>>>{};
  for (final p in pedidos) {
    final chave = p['modo'] == 'rapida'
        ? 'Entrega rápida'
        : '${p['rotulo'] ?? p['data'] ?? '?'} · ${p['janela'] ?? p['janela_id'] ?? '?'}';
    out.putIfAbsent(chave, () => []).add(p);
  }
  return out;
}

String _eur(dynamic v) {
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  return '${n.toStringAsFixed(2).replaceAll('.', ',')} €';
}

String _centsEur(dynamic c) => _eur(((c is num ? c : num.tryParse('${c ?? 0}') ?? 0)) / 100);

class AdminEntregasSemanaisScreen extends StatefulWidget {
  const AdminEntregasSemanaisScreen({super.key});

  @override
  State<AdminEntregasSemanaisScreen> createState() => _AdminEntregasSemanaisScreenState();
}

class _AdminEntregasSemanaisScreenState extends State<AdminEntregasSemanaisScreen> {
  SupabaseClient get _db => Supabase.instance.client;
  List<Map<String, dynamic>> _configs = const [];
  List<Map<String, dynamic>> _pedidos = const [];
  String? _loja; // null = todas
  bool _verTestes = false;
  bool _carregando = true;
  bool _ocupado = false;
  String? _erro;

  static const _dias = ['', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  void _msg(String t, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t),
      backgroundColor: erro ? AppColors.error : null,
    ));
  }

  List<Map<String, dynamic>> _lista(dynamic v) =>
      v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : const [];

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final desde = DateTime.now().subtract(const Duration(days: 14));
      final res = await Future.wait([
        _db.rpc('admin_entrega_semanal_configs'),
        _db.rpc('admin_entrega_semanal_pedidos', params: {
          'p_restaurant_id': _loja,
          'p_desde': '${desde.year}-${desde.month.toString().padLeft(2, '0')}-${desde.day.toString().padLeft(2, '0')}',
        }),
      ]);
      if (!mounted) return;
      setState(() {
        _configs = _lista(res[0]);
        _pedidos = _lista(res[1]);
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = humanizeAdminRpcError(e);
        _carregando = false;
      });
    }
  }

  String _erroRpc(Map res) => switch ('${res['error'] ?? ''}') {
        'estafeta_nao_aprovado' => 'Esse entregador não está aprovado.',
        'estafeta_do_danilo_nao_aprovado' => 'A conta de entregador do Danilo não está aprovada.',
        'janela_invalida' || 'janelas_invalidas' => 'Janela inválida: use HH:MM e o fim depois do início.',
        'tabela_invalida' => 'Tabela do entregador inválida.',
        'atribua_a_rota_primeiro' => 'Atribua a rota primeiro (o pedido ainda não tem entregador).',
        'loja_sem_entrega_semanal' => 'Esta loja não tem entrega semanal configurada.',
        'campo_desconhecido' => 'Campo desconhecido: ${res['campo']}',
        final e => e.isEmpty ? 'Não deu certo.' : 'Não deu certo ($e).',
      };

  Future<bool> _rpc(String nome, Map<String, dynamic> params, {String? ok}) async {
    if (_ocupado) return false;
    setState(() => _ocupado = true);
    try {
      final res = await _db.rpc(nome, params: params);
      final m = res is Map ? res : const {};
      if (m['ok'] == false) {
        _msg(_erroRpc(m), erro: true);
        return false;
      }
      if (ok != null) _msg(ok);
      await _carregar();
      return true;
    } catch (e) {
      _msg(humanizeAdminRpcError(e), erro: true);
      return false;
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _guardar(String rid, Map<String, dynamic> cfg) =>
      _rpc('admin_entrega_semanal_config_guardar', {'p_restaurant_id': rid, 'p_cfg': cfg}, ok: 'Salvo.');

  /// Adendo 2 (13/12/2026): dias da semana (loja diária), levantar na loja e o texto do levantar.
  Future<void> _guardarExtra(String rid, Map<String, dynamic> cfg) =>
      _rpc('admin_entrega_semanal_extra_guardar', {'p_restaurant_id': rid, 'p_cfg': cfg}, ok: 'Salvo.');

  Future<void> _editarDias(String rid, Map<String, dynamic> c) async {
    final atuais = <int>{
      for (final d in _lista(c['dias_semana'])) if (int.tryParse('$d') case final n?) n,
    };
    final escolhidos = await showDialog<Set<int>>(
      context: context,
      builder: (ctx) {
        final sel = {...atuais};
        return StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: const Text('Dias de entrega'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Com dias marcados a loja entrega nesses dias (ex.: ovos todos os dias). '
                  'Sem nenhum, vale o "Dia da entrega" acima (loja semanal).',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              for (var d = 1; d <= 7; d++)
                CheckboxListTile(
                  key: Key('admin_es_dia_$d'),
                  dense: true,
                  value: sel.contains(d),
                  title: Text(_dias[d]),
                  onChanged: (v) => set(() => v == true ? sel.add(d) : sel.remove(d)),
                ),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(ctx, sel), child: const Text('Salvar')),
            ],
          ),
        );
      },
    );
    if (escolhidos == null) return;
    await _guardarExtra(rid, {'dias_semana': (escolhidos.toList()..sort())});
  }

  Future<void> _editarTextoLevantar(String rid, dynamic atual) async {
    final ctl = TextEditingController(text: '${atual ?? ''}');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Texto do levantar'),
        content: TextField(
          key: const Key('admin_es_levantar_texto'),
          controller: ctl,
          maxLength: 120,
          decoration: const InputDecoration(hintText: 'Ex.: Levantar na loja do clube — Estádio Municipal da Guarda'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (v == null) return;
    await _guardarExtra(rid, {'levantar_texto': v.trim()});
  }

  // ---------- edição de valores ----------

  Future<void> _editarCents(String rid, String campo, String titulo, dynamic atual) async {
    final ctl = TextEditingController(
        text: (((atual is num ? atual : num.tryParse('$atual') ?? 0)) / 100).toStringAsFixed(2).replaceAll('.', ','));
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          key: const Key('admin_es_valor'),
          controller: ctl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: '€'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (v == null) return;
    final n = double.tryParse(v.replaceAll(',', '.').trim());
    if (n == null || n < 0) return _msg('Valor inválido.', erro: true);
    await _guardar(rid, {campo: (n * 100).round()});
  }

  Future<void> _editarInteiro(String rid, String campo, String titulo, dynamic atual, {String? sufixo}) async {
    final ctl = TextEditingController(text: '${atual ?? ''}');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: ctl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(suffixText: sufixo),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (v == null) return;
    final n = int.tryParse(v.trim());
    if (n == null || n < 0) return _msg('Valor inválido.', erro: true);
    await _guardar(rid, {campo: n});
  }

  /// Edita um campo JSON (janelas ou tabela) em texto, com validação no servidor.
  Future<void> _editarJson(String rid, String campo, String titulo, String ajuda, dynamic atual) async {
    final ctl = TextEditingController(text: const JsonEncoder.withIndent('  ').convert(atual));
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ajuda, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 8),
            TextField(
              controller: ctl,
              maxLines: 12,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (v == null) return;
    try {
      await _guardar(rid, {campo: jsonDecode(v)});
    } on FormatException {
      _msg('Texto inválido (JSON — formato de dados).', erro: true);
    }
  }

  Future<void> _editarCorte(String rid, Map<String, dynamic> c) async {
    int dia = (c['corte_dia'] as num?)?.toInt() ?? 7;
    final hora = TextEditingController(text: '${c['corte_hora'] ?? '23:59'}'.substring(0, 5));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Corte das encomendas'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<int>(
              value: dia,
              isExpanded: true,
              items: [for (var d = 1; d <= 7; d++) DropdownMenuItem(value: d, child: Text(_dias[d]))],
              onChanged: (v) => set(() => dia = v ?? dia),
            ),
            TextField(controller: hora, decoration: const InputDecoration(labelText: 'Hora (HH:MM)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(hora.text.trim())) {
      return _msg('Hora inválida (use HH:MM).', erro: true);
    }
    await _guardar(rid, {'corte_dia': dia, 'corte_hora': hora.text.trim()});
  }

  // ---------- rota ----------

  Future<void> _atribuir(Map<String, dynamic> p, {required bool aoDanilo}) async {
    String? driver;
    if (!aoDanilo) {
      final lista = await _db
          .from('drivers')
          .select('user_id, name')
          .eq('approval_status', 'approved')
          .order('name');
      if (!mounted) return;
      driver = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Escolha o entregador'),
          children: [
            for (final d in lista)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, '${d['user_id']}'),
                child: Text('${d['name'] ?? d['user_id']}'),
              ),
          ],
        ),
      );
      if (driver == null) return;
    }
    await _rpc('admin_entrega_semanal_atribuir', {
      'p_restaurant_id': p['restaurant_id'],
      'p_data': p['data'],
      'p_janela': p['janela_id'],
      'p_driver_user_id': driver,
      'p_teste': p['teste'] == true,
    }, ok: aoDanilo ? 'Rota atribuída ao Danilo.' : 'Rota atribuída.');
  }

  Future<void> _exportar() async {
    final lista = _filtrados();
    await AdminExportService.instance.exportCsv(
      filename: 'entregas_semanais_${DateTime.now().toIso8601String().substring(0, 10)}.csv',
      headers: const [
        'Pedido', 'Loja', 'Modo', 'Data', 'Janela', 'Cliente', 'Telefone', 'Endereço', 'Subtotal',
        'Entrega', 'Serviço', 'Total', 'Pagamento', 'Pago', 'Estado', 'Entregador', 'Ganho entregador',
        'Rota', 'Teste', 'Criado em',
      ],
      rows: [
        for (final p in lista)
          [
            p['order_id'], p['loja'], p['modo'], p['data'], p['janela'], p['cliente'], p['telefone'],
            p['morada'], p['subtotal'], p['entrega'], p['servico'], p['total'], p['pagamento'], p['pago'],
            p['estado'], p['estafeta_nome'] ?? p['estafeta'], p['ganho_estafeta'], p['rota_estado'],
            p['teste'] == true ? 'sim' : 'não', p['criado_em'],
          ],
      ],
    );
  }

  List<Map<String, dynamic>> _filtrados() =>
      [for (final p in _pedidos) if (_verTestes || p['teste'] != true) p];

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Entregas semanais'),
        actions: [
          IconButton(
            key: const Key('admin_es_processar'),
            tooltip: 'Montar as rotas agora (o robô corre de 5 em 5 minutos)',
            icon: const Icon(Icons.play_circle_outline),
            onPressed: _ocupado ? null : () => _rpc('admin_entrega_semanal_processar_agora', const {}, ok: 'Rotas processadas.'),
          ),
          IconButton(
            key: const Key('admin_es_exportar'),
            tooltip: 'Exportar CSV',
            icon: const Icon(Icons.download_outlined),
            onPressed: _pedidos.isEmpty ? null : _exportar,
          ),
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _carregar),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_erro!)))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(padding: const EdgeInsets.all(12), children: [
                    const Text(
                      'Lojas com entrega num dia fixo (terça) por janela. Preço de balcão ao cliente, '
                      'taxa de entrega e taxa de serviço fixas. Com menos pedidos que o mínimo, quem entrega é o Danilo.',
                      style: TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 12),
                    for (final c in _configs) _cartaoLoja(c),
                    const SizedBox(height: 16),
                    _filtros(),
                    const SizedBox(height: 8),
                    ..._listaPedidos(),
                  ]),
                ),
    );
  }

  Widget _linha(String titulo, String valor, VoidCallback onTap, {Key? key}) => ListTile(
        key: key,
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(titulo),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(valor, style: const TextStyle(fontWeight: FontWeight.w600)),
          const Icon(Icons.edit_outlined, size: 16),
        ]),
        onTap: _ocupado ? null : onTap,
      );

  Widget _interruptor(String rid, String campo, String titulo, String sub, bool valor) => SwitchListTile(
        key: Key('admin_es_${campo}_$rid'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(titulo),
        subtitle: Text(sub),
        value: valor,
        onChanged: _ocupado ? null : (v) => _guardar(rid, {campo: v}),
      );

  Widget _cartaoLoja(Map<String, dynamic> c) {
    final rid = '${c['restaurant_id']}';
    final janelas = _lista(c['janelas']);
    final tabela = c['rota_tabela'] is Map ? Map<String, dynamic>.from(c['rota_tabela']) : <String, dynamic>{};
    return Card(
      key: Key('admin_es_loja_$rid'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${c['loja'] ?? rid}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            if (c['escondida'] == true || c['coming_soon'] == true)
              const Chip(label: Text('escondida'), visualDensity: VisualDensity.compact),
            if (c['is_partner'] == true && c['loja_da_bora'] != true && c['iban_preenchido'] != true)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Chip(label: Text('sem IBAN · acerto por pagar'), visualDensity: VisualDensity.compact),
              ),
          ]),
          _interruptor(rid, 'ligado', 'Entrega semanal ligada', 'O cliente escolhe a terça e a janela no carrinho',
              c['ligado'] == true),
          _interruptor(rid, 'entrega_rapida_ligada', 'Entrega rápida (até 1 hora)',
              'Pedido imediato que toca a qualquer entregador aprovado', c['entrega_rapida_ligada'] == true),
          _interruptor(rid, 'avisar_parceiro', 'Avisar o parceiro',
              'A lista da semana aparece também no painel do parceiro', c['avisar_parceiro'] == true),
          _interruptor(rid, 'loja_da_bora', 'Loja da Bora (sem acerto ao parceiro)',
              'Tudo fica para a Bora; ligado só nas lojas que são da própria Bora', c['loja_da_bora'] == true),
          const Divider(),
          _linha('Dia da entrega', _dias[(c['dia_semana'] as num?)?.toInt().clamp(1, 7) ?? 2],
              () => _editarInteiro(rid, 'dia_semana', 'Dia da entrega (1 = segunda … 7 = domingo)', c['dia_semana'])),
          _linha(
            'Dias de entrega (loja diária)',
            _lista(c['dias_semana']).isEmpty
                ? 'só o dia acima'
                : _lista(c['dias_semana'])
                    .map((d) => _dias[(int.tryParse('$d') ?? 1).clamp(1, 7)].substring(0, 3))
                    .join(' · '),
            () => _editarDias(rid, c),
            key: Key('admin_es_dias_$rid'),
          ),
          SwitchListTile(
            key: Key('admin_es_levantar_ligado_$rid'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Levantar na loja (sem taxa de entrega)'),
            subtitle: const Text('O cliente vai buscar; paga só a taxa de serviço'),
            value: c['levantar_ligado'] == true,
            onChanged: _ocupado ? null : (v) => _guardarExtra(rid, {'levantar_ligado': v}),
          ),
          _linha(
              'Texto do levantar',
              switch ('${c['levantar_texto'] ?? '—'}') {
                final t when t.length > 28 => '${t.substring(0, 27)}…',
                final t => t,
              },
              () => _editarTextoLevantar(rid, c['levantar_texto']),
              key: Key('admin_es_levantar_texto_$rid')),
          _linha('Corte', '${_dias[(c['corte_dia'] as num?)?.toInt().clamp(1, 7) ?? 7]} ${'${c['corte_hora'] ?? ''}'.padRight(5).substring(0, 5)}',
              () => _editarCorte(rid, c)),
          _linha(
            'Janelas',
            janelas.map((j) => '${j['nome']} ${j['inicio']}–${j['fim']}').join(' · '),
            () => _editarJson(rid, 'janelas', 'Janelas',
                'Lista com id, nome, inicio e fim (HH:MM). Ex.: [{"id":"manha","nome":"Manhã","inicio":"09:00","fim":"13:00"}]',
                c['janelas']),
            key: Key('admin_es_janelas_$rid'),
          ),
          _linha('Taxa de entrega (terça)', _centsEur(c['taxa_entrega_cents']),
              () => _editarCents(rid, 'taxa_entrega_cents', 'Taxa de entrega (terça)', c['taxa_entrega_cents'])),
          _linha('Taxa de serviço', _centsEur(c['taxa_servico_cents']),
              () => _editarCents(rid, 'taxa_servico_cents', 'Taxa de serviço', c['taxa_servico_cents'])),
          _linha('Taxa da entrega rápida', _centsEur(c['taxa_rapida_cents']),
              () => _editarCents(rid, 'taxa_rapida_cents', 'Taxa da entrega rápida', c['taxa_rapida_cents'])),
          _linha('Ganho do entregador na rápida', _centsEur(c['ganho_rapida_cents']),
              () => _editarCents(rid, 'ganho_rapida_cents', 'Ganho do entregador na rápida', c['ganho_rapida_cents'])),
          _linha(
            'Tabela do entregador da rota',
            [
              for (final k in (tabela.keys.toList()..sort()))
                '$k=${_centsEur(tabela[k])}',
            ].join(' · '),
            () => _editarJson(rid, 'rota_tabela', 'Tabela do entregador da rota (em cêntimos)',
                'Pedidos → cêntimos. "extra" = cêntimos por cada pedido acima do maior número. Ex.: {"1":300,"2":400,"3":600,"4":800,"extra":200}',
                c['rota_tabela']),
            key: Key('admin_es_tabela_$rid'),
          ),
          _linha('Mínimo de pedidos para chamar entregador', '${c['rota_minimo_estafeta'] ?? 3}',
              () => _editarInteiro(rid, 'rota_minimo_estafeta', 'Mínimo de pedidos (abaixo disto entrega o Danilo)',
                  c['rota_minimo_estafeta'])),
          _linha('Antecedência da oferta', '${c['rota_antecedencia_min'] ?? 0} min',
              () => _editarInteiro(rid, 'rota_antecedencia_min', 'Minutos antes da janela para montar a rota',
                  c['rota_antecedencia_min'], sufixo: 'min')),
          if (c['atualizado_por'] != null)
            Text('Última mudança: ${c['atualizado_por']} · ${c['atualizado_em'] ?? ''}',
                style: const TextStyle(fontSize: 11, color: Colors.black45)),
        ]),
      ),
    );
  }

  Widget _filtros() => Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        const Text('Pedidos (últimos 14 dias e próximos)', style: TextStyle(fontWeight: FontWeight.w700)),
        DropdownButton<String?>(
          value: _loja,
          hint: const Text('Todas as lojas'),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Todas as lojas')),
            for (final c in _configs)
              DropdownMenuItem<String?>(value: '${c['restaurant_id']}', child: Text('${c['loja']}')),
          ],
          onChanged: (v) {
            setState(() => _loja = v);
            _carregar();
          },
        ),
        FilterChip(
          label: const Text('Mostrar testes'),
          selected: _verTestes,
          onSelected: (v) => setState(() => _verTestes = v),
        ),
      ]);

  List<Widget> _listaPedidos() {
    final grupos = agruparEntregasSemanais(_filtrados());
    if (grupos.isEmpty) {
      return const [Padding(padding: EdgeInsets.all(16), child: Text('Nenhum pedido semanal neste período.'))];
    }
    return [
      for (final g in grupos.entries)
        Card(
          child: ExpansionTile(
            initiallyExpanded: true,
            title: Text(g.key, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${g.value.length} pedido(s) · '
                '${g.value.first['rota_estado'] == null ? 'rota por montar' : 'rota ${g.value.first['rota_estado']}'}'
                '${g.value.first['rota_responsavel'] != null ? ' · ${g.value.first['rota_responsavel']}' : ''}'),
            children: [
              if (g.value.first['modo'] != 'rapida')
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(spacing: 8, children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.person_outline, size: 18),
                      label: const Text('Atribuir ao Danilo'),
                      onPressed: _ocupado ? null : () => _atribuir(g.value.first, aoDanilo: true),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.delivery_dining, size: 18),
                      label: const Text('Atribuir a um entregador'),
                      onPressed: _ocupado ? null : () => _atribuir(g.value.first, aoDanilo: false),
                    ),
                  ]),
                ),
              for (final p in g.value) _linhaPedido(p),
            ],
          ),
        ),
    ];
  }

  Widget _linhaPedido(Map<String, dynamic> p) {
    final itens = _lista(p['items']).map((i) => '${i['quantity'] ?? 1}× ${i['name'] ?? ''}').join(', ');
    return ListTile(
      key: Key('admin_es_pedido_${p['order_id']}'),
      title: Text('${p['cliente'] ?? '—'} · ${_eur(p['total'])}${p['teste'] == true ? ' · TESTE' : ''}'),
      subtitle: Text([
        if ('${p['morada'] ?? ''}'.isNotEmpty) '${p['morada']}',
        if (itens.isNotEmpty) itens,
        'Estado: ${p['estado']} · ${p['pagamento']}${p['pago'] == 'paid' ? ' (pago)' : ''}',
        if (p['estafeta_nome'] != null) 'Entregador: ${p['estafeta_nome']} · ganho ${_eur(p['ganho_estafeta'])}',
        if (p['movido_do_dia'] != null) 'Passou para a terça seguinte (pedido depois do corte)',
      ].join('\n')),
      isThreeLine: true,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AdminOrderDetailScreen(orderId: '${p['order_id']}'),
      )),
      trailing: ['delivered', 'cancelled', 'rejected'].contains(p['estado'])
          ? null
          : IconButton(
              tooltip: 'Marcar entregue',
              icon: const Icon(Icons.check_circle_outline, color: AppColors.primary),
              onPressed: _ocupado
                  ? null
                  : () => _rpc('admin_entrega_semanal_marcar_entregue', {'p_order_id': p['order_id']},
                      ok: 'Marcado como entregue.'),
            ),
    );
  }
}
