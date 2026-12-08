/// CÓDIGOS DE ATIVIDADE (CAE) — painel admin, PT-BR (missão cae-cadastro-2026-12-08, bloco H).
///
/// Três abas:
///   1. Códigos: a tabela `activity_codes_allowed` por categoria (estafeta, limpeza, lavagem,
///      Casa & Manutenção por ofício, serviços, parceiros por tipo de loja). Ver, criar, editar,
///      desligar — tudo pela RPC `admin_activity_code_set`, que grava em `admin_audit_log`.
///   2. Prestadores: "aprovados fora da regra" (código errado, sem seguro, sem direito a trabalhar,
///      sem carta…) com o prazo de cada um, e os candidatos; ficha com o que o robô leu; exportar CSV.
///   3. Auditoria: quem mudou que código e quando.
/// Mais os interruptores da regra (exigir seguro de acidentes de trabalho, prazo em dias).
///
/// O robô só lê e avisa. Quem aprova é sempre o Danilo.
library;

import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '_admin_rpc_errors.dart';

SupabaseClient get _sb => Supabase.instance.client;

const Map<String, String> kPapelPtBr = {
  'estafeta': 'Estafeta (e Favores)',
  'limpeza': 'Limpeza',
  'lavagem': 'Lavagem auto',
  'casa': 'Casa & Manutenção',
  'servicos': 'Serviços (barbearia, beleza)',
  'parceiro': 'Parceiros (lojas)',
};

const Map<String, String> kNivelPtBr = {
  'certo': 'Certo (o que se pede)',
  'aceite': 'Aceito',
  'antigo': 'Antigo (Rev.3, só antes de 2025)',
  'nao_serve': 'Não serve sozinho',
};

const Map<String, String> kItemRegraPtBr = {
  'codigo_atividade': 'Código de atividade',
  'seguro_acidentes_trabalho': 'Seguro de acidentes de trabalho',
  'direito_trabalhar': 'Direito a trabalhar',
  'carta_conducao': 'Carta de condução',
  'mochila_termica': 'Mochila térmica',
};

/// CSV dos prestadores (função pura, testada).
const List<String> kCabecalhoCsvRegra = [
  'nome', 'email', 'papeis', 'aprovado', 'faltas', 'prazo_ate', 'dias_restantes', 'bloqueado',
  'codigos_lidos', 'veredito_codigo', 'motivo_codigo',
];

String construirCsvRegra(List<Map<String, dynamic>> linhas) {
  String faltas(Object? f) => [
        for (final i in (f as List? ?? const []))
          if (i is Map) kItemRegraPtBr[i['chave']] ?? i['chave'].toString()
      ].join(' | ');
  final rows = <List<dynamic>>[
    kCabecalhoCsvRegra,
    for (final l in linhas)
      [
        l['nome'] ?? '',
        l['email'] ?? '',
        ((l['papeis'] as List?) ?? const []).join(' | '),
        l['aprovado'] == true ? 'sim' : 'não',
        faltas(l['faltas']),
        l['prazo_ate'] ?? '',
        l['dias_restantes'] ?? '',
        l['bloqueado'] == true ? 'sim' : 'não',
        ((l['codigos'] as List?) ?? const []).join(' | '),
        l['codigo_veredito'] ?? '',
        l['codigo_motivo_admin'] ?? '',
      ],
  ];
  return const ListToCsvConverter(fieldDelimiter: ';', eol: '\n').convert(rows);
}

class AdminCodigosAtividadeScreen extends StatelessWidget {
  const AdminCodigosAtividadeScreen({super.key, this.abaInicial = 0});

  final int abaInicial;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: abaInicial,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Códigos de atividade (CAE)'),
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: 'Códigos'),
            Tab(text: 'Prestadores'),
            Tab(text: 'Auditoria'),
          ]),
        ),
        body: const TabBarView(children: [_AbaCodigos(), _AbaPrestadores(), _AbaAuditoria()]),
      ),
    );
  }
}

// ── 1. Códigos ──────────────────────────────────────────────────────────────────────────────────

class _AbaCodigos extends StatefulWidget {
  const _AbaCodigos();
  @override
  State<_AbaCodigos> createState() => _AbaCodigosState();
}

class _AbaCodigosState extends State<_AbaCodigos> {
  List<Map<String, dynamic>> _linhas = const [];
  Map<String, dynamic> _defs = const {};
  bool _carregando = true;
  String? _erro;
  String _papel = 'estafeta';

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
      final r = await _sb.from('activity_codes_allowed').select().order('papel').order('oficio').order('ordem');
      final d = await _sb.from('prestador_regras_definicoes').select('chave,valor,descricao');
      if (!mounted) return;
      setState(() {
        _linhas = [for (final x in r as List) Map<String, dynamic>.from(x as Map)];
        _defs = {for (final x in d as List) (x as Map)['chave'].toString(): x['valor']};
        _carregando = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = humanizeAdminRpcError(e);
          _carregando = false;
        });
      }
    }
  }

  Future<void> _gravar(Map<String, dynamic> l, {bool? accepted}) async {
    try {
      await _sb.rpc('admin_activity_code_set', params: {
        'p_papel': l['papel'],
        'p_oficio': l['oficio'],
        'p_code': l['code'],
        'p_kind': l['kind'] ?? 'cae',
        'p_label': l['label_pt'],
        'p_nivel': l['nivel'],
        'p_accepted': accepted ?? l['accepted'] ?? true,
        'p_match': l['match'] ?? 'exato',
        'p_revisao': l['revisao'],
        'p_curto': l['curto_pt'],
        'p_note': l['note_pt'],
        'p_ordem': l['ordem'] ?? 100,
      });
      _msg('Código ${l['code']} salvo (fica registrado na auditoria).');
      await _carregar();
    } catch (e) {
      _msg(humanizeAdminRpcError(e));
    }
  }

  Future<void> _definir(String chave, Object valor) async {
    try {
      await _sb.rpc('admin_prestador_regras_definir', params: {'p_chave': chave, 'p_valor': valor});
      _msg('Regra "$chave" atualizada.');
      await _carregar();
    } catch (e) {
      _msg(humanizeAdminRpcError(e));
    }
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _editar([Map<String, dynamic>? atual]) async {
    final l = Map<String, dynamic>.from(atual ?? {'papel': _papel, 'kind': 'cae', 'nivel': 'certo', 'match': 'exato', 'accepted': true, 'ordem': 100});
    final code = TextEditingController(text: l['code']?.toString() ?? '');
    final label = TextEditingController(text: l['label_pt']?.toString() ?? '');
    final curto = TextEditingController(text: l['curto_pt']?.toString() ?? '');
    final oficio = TextEditingController(text: l['oficio']?.toString() ?? '');
    final nota = TextEditingController(text: l['note_pt']?.toString() ?? '');
    var nivel = l['nivel']?.toString() ?? 'certo';
    var kind = l['kind']?.toString() ?? 'cae';
    var match = l['match']?.toString() ?? 'exato';
    final novo = atual == null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(novo ? 'Novo código — ${kPapelPtBr[l['papel']]}' : 'Editar código ${l['code']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: code, enabled: novo, decoration: const InputDecoration(labelText: 'Código (só algarismos)')),
              if (l['papel'] == 'casa' || l['papel'] == 'parceiro' || l['papel'] == 'servicos')
                TextField(
                    controller: oficio,
                    enabled: novo,
                    decoration: const InputDecoration(
                        labelText: 'Ofício / tipo de loja (ex.: canalizacao, pharmacy). Vazio = todos')),
              TextField(controller: label, decoration: const InputDecoration(labelText: 'Descrição oficial')),
              TextField(controller: curto, decoration: const InputDecoration(labelText: 'Nome curto (aparece na mensagem ao prestador)')),
              DropdownButtonFormField<String>(
                initialValue: nivel,
                decoration: const InputDecoration(labelText: 'Nível'),
                items: [for (final e in kNivelPtBr.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => set(() => nivel = v ?? nivel),
              ),
              DropdownButtonFormField<String>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: const [
                  DropdownMenuItem(value: 'cae', child: Text('CAE (5 algarismos)')),
                  DropdownMenuItem(value: 'cirs', child: Text('CIRS (4 algarismos)')),
                ],
                onChanged: novo ? (v) => set(() => kind = v ?? kind) : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: match,
                decoration: const InputDecoration(labelText: 'Comparação'),
                items: const [
                  DropdownMenuItem(value: 'exato', child: Text('Código exato')),
                  DropdownMenuItem(value: 'prefixo', child: Text('Começa por (parceiros)')),
                ],
                onChanged: novo ? (v) => set(() => match = v ?? match) : null,
              ),
              TextField(controller: nota, maxLines: 2, decoration: const InputDecoration(labelText: 'Nota (fonte, observação)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    l
      ..['code'] = code.text.trim()
      ..['label_pt'] = label.text.trim()
      ..['curto_pt'] = curto.text.trim().isEmpty ? null : curto.text.trim()
      ..['oficio'] = oficio.text.trim().isEmpty ? null : oficio.text.trim()
      ..['note_pt'] = nota.text.trim().isEmpty ? null : nota.text.trim()
      ..['nivel'] = nivel
      ..['kind'] = kind
      ..['match'] = match;
    await _gravar(l);
  }

  @override
  Widget build(BuildContext context) {
    if (_carregando) return const Center(child: CircularProgressIndicator());
    if (_erro != null) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_erro!),
        TextButton(onPressed: _carregar, child: const Text('Tentar de novo')),
      ]));
    }
    final doPapel = [for (final l in _linhas) if (l['papel'] == _papel) l];
    final seguro = _defs['exigir_seguro_at'] == true;
    final prazo = _defs['atividade_codigo_prazo_dias'];
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('cae-novo'),
        onPressed: () => _editar(),
        icon: const Icon(Icons.add),
        label: const Text('Novo código'),
      ),
      body: RefreshIndicator(
        onRefresh: _carregar,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
          Card(
            elevation: 0,
            color: AppColors.surface2,
            child: Column(children: [
              SwitchListTile(
                key: const Key('cae-exigir-seguro'),
                title: const Text('Exigir seguro de acidentes de trabalho'),
                subtitle: const Text('Obrigatório por lei (DL 159/99 e Lei 98/2009) para estafeta, limpeza, lavagem e Casa.'),
                value: seguro,
                onChanged: (v) => _definir('exigir_seguro_at', v),
              ),
              ListTile(
                title: const Text('Prazo para os aprovados fora da regra'),
                subtitle: Text('$prazo dias. Lembretes nos dias 1, 7, 21 e 27; o Danilo é avisado 3 dias antes.'),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () async {
                  final c = TextEditingController(text: '$prazo');
                  final v = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Prazo (dias)'),
                      content: TextField(controller: c, keyboardType: TextInputType.number),
                      actions: [FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Salvar'))],
                    ),
                  );
                  final n = int.tryParse(v ?? '');
                  if (n != null && n > 0) await _definir('atividade_codigo_prazo_dias', n);
                },
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in kPapelPtBr.entries)
              ChoiceChip(
                key: Key('cae-papel-${p.key}'),
                label: Text(p.value),
                selected: _papel == p.key,
                onSelected: (_) => setState(() => _papel = p.key),
              ),
          ]),
          const SizedBox(height: 8),
          for (final l in doPapel)
            Card(
              key: Key('cae-linha-${l['papel']}-${l['oficio'] ?? ''}-${l['code']}'),
              elevation: 0,
              child: ListTile(
                onTap: () => _editar(l),
                title: Text('${l['code']}${l['match'] == 'prefixo' ? 'x' : ''} — ${l['label_pt']}',
                    style: TextStyle(
                        decoration: l['accepted'] == true ? null : TextDecoration.lineThrough,
                        fontWeight: l['nivel'] == 'certo' ? FontWeight.w700 : FontWeight.w400)),
                subtitle: Text([
                  if (l['oficio'] != null) 'Ofício/tipo: ${l['oficio']}',
                  kNivelPtBr[l['nivel']] ?? l['nivel'].toString(),
                  (l['kind'] ?? 'cae').toString().toUpperCase(),
                  if (l['revisao'] != null) l['revisao'].toString(),
                  if (l['note_pt'] != null) l['note_pt'].toString(),
                ].join(' · ')),
                trailing: Switch(
                  value: l['accepted'] == true,
                  onChanged: (v) => _gravar(l, accepted: v),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

// ── 2. Prestadores (aprovados fora da regra / candidatos) ───────────────────────────────────────

class _AbaPrestadores extends StatefulWidget {
  const _AbaPrestadores();
  @override
  State<_AbaPrestadores> createState() => _AbaPrestadoresState();
}

class _AbaPrestadoresState extends State<_AbaPrestadores> {
  String _filtro = 'fora';
  List<Map<String, dynamic>> _linhas = const [];
  bool _carregando = true;
  String? _erro;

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
      final r = await _sb.rpc('admin_prestadores_regra', params: {'p_filtro': _filtro});
      if (!mounted) return;
      setState(() {
        _linhas = [for (final x in r as List) Map<String, dynamic>.from(x as Map)];
        _carregando = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = humanizeAdminRpcError(e);
          _carregando = false;
        });
      }
    }
  }

  Future<void> _exportar() async {
    final hoje = DateTime.now();
    final nome = 'prestadores_regra_${_filtro}_${hoje.year}${hoje.month.toString().padLeft(2, '0')}${hoje.day.toString().padLeft(2, '0')}.csv';
    try {
      await AdminExportService.instance
          .exportCsvText(filename: nome, csv: construirCsvRegra(_linhas), subject: 'Bora — prestadores e regra de atividade');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(humanizeAdminRpcError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          Expanded(
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'fora', label: Text('Aprovados fora da regra')),
                ButtonSegment(value: 'candidatos', label: Text('Candidatos')),
                ButtonSegment(value: 'todos', label: Text('Todos')),
              ],
              selected: {_filtro},
              onSelectionChanged: (s) {
                _filtro = s.first;
                _carregar();
              },
            ),
          ),
          IconButton(
              key: const Key('cae-exportar-csv'),
              tooltip: 'Exportar CSV',
              onPressed: _linhas.isEmpty ? null : _exportar,
              icon: const Icon(Icons.download)),
        ]),
      ),
      Expanded(
        child: _carregando
            ? const Center(child: CircularProgressIndicator())
            : _erro != null
                ? Center(child: Text(_erro!))
                : _linhas.isEmpty
                    ? const Center(child: Text('Ninguém nesta lista.'))
                    : RefreshIndicator(
                        onRefresh: _carregar,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                          itemCount: _linhas.length,
                          itemBuilder: (_, i) => _cartao(_linhas[i]),
                        ),
                      ),
      ),
    ]);
  }

  Widget _cartao(Map<String, dynamic> l) {
    final faltas = [for (final f in (l['faltas'] as List? ?? const [])) if (f is Map) f];
    final dias = l['dias_restantes'];
    final bloqueado = l['bloqueado'] == true;
    return Card(
      elevation: 0,
      child: ListTile(
        onTap: () => mostrarFichaRegra(context, l['user_id'].toString(), l['nome']?.toString() ?? '—'),
        title: Text(l['nome']?.toString() ?? '—', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text([
          ((l['papeis'] as List?) ?? const []).join(', '),
          if (faltas.isNotEmpty) 'Falta: ${faltas.map((f) => kItemRegraPtBr[f['chave']] ?? f['chave']).join(', ')}',
          if (l['prazo_ate'] != null) 'Prazo: ${l['prazo_ate']}${dias != null ? ' ($dias dias)' : ''}',
          if (l['codigo_motivo_admin'] != null) l['codigo_motivo_admin'].toString(),
        ].join('\n')),
        isThreeLine: true,
        trailing: bloqueado
            ? const Chip(label: Text('Bloqueado'), backgroundColor: Color(0x33DC2626))
            : (faltas.isEmpty ? const Icon(Icons.check_circle, color: AppColors.success) : null),
      ),
    );
  }
}

/// A ficha do que o robô leu (também usada na ficha do candidato).
Future<void> mostrarFichaRegra(BuildContext context, String userId, String nome) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (ctx, sc) => ListView(controller: sc, padding: const EdgeInsets.all(20), children: [
        Text(nome, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        AdminRegraFichaCartao(userId: userId),
      ]),
    ),
  );
}

class AdminRegraFichaCartao extends StatefulWidget {
  const AdminRegraFichaCartao({super.key, required this.userId});
  final String userId;
  @override
  State<AdminRegraFichaCartao> createState() => _AdminRegraFichaCartaoState();
}

class _AdminRegraFichaCartaoState extends State<AdminRegraFichaCartao> {
  Map<String, dynamic>? _f;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final r = await _sb.rpc('admin_prestador_regra_ficha', params: {'p_user_id': widget.userId});
      if (mounted) setState(() => _f = r is Map ? Map<String, dynamic>.from(r) : null);
    } catch (e) {
      if (mounted) setState(() => _erro = humanizeAdminRpcError(e));
    }
  }

  Future<void> _abrir(String caminho) async {
    try {
      final url = await _sb.storage.from('prestador-documentos').createSignedUrl(caminho, 600);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(humanizeAdminRpcError(e))));
    }
  }

  Future<void> _decidir(String id, String acao) async {
    String? motivo;
    if (acao == 'recusado') {
      final c = TextEditingController();
      motivo = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Motivo (vai para o prestador, em PT-PT)'),
          content: TextField(controller: c, maxLines: 3),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Recusar'))],
        ),
      );
      if (motivo == null || motivo.isEmpty) return;
    }
    try {
      await _sb.rpc('admin_prestador_documento_decidir', params: {'p_id': id, 'p_acao': acao, 'p_motivo': motivo});
      await _carregar();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(humanizeAdminRpcError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_erro != null) return Text(_erro!, style: const TextStyle(color: AppColors.error));
    final f = _f;
    if (f == null) return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
    final c = f['comprovativo'] is Map ? Map<String, dynamic>.from(f['comprovativo'] as Map) : null;
    final itens = [for (final i in (f['itens'] as List? ?? const [])) if (i is Map) Map<String, dynamic>.from(i)];
    final docs = [for (final d in (f['documentos'] as List? ?? const [])) if (d is Map) Map<String, dynamic>.from(d)];
    return Container(
      key: const Key('admin-regra-ficha'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          border: Border.all(color: AppColors.divider), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Regra de atividade (CAE, seguro, documentos)', style: TextStyle(fontWeight: FontWeight.w800)),
        if (f['prazo_ate'] != null)
          Text('Prazo: ${f['prazo_ate']}${f['bloqueado'] == true ? ' — BLOQUEADO (não pode ficar online)' : ''}',
              style: TextStyle(color: f['bloqueado'] == true ? AppColors.error : null, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        if (c == null)
          const Text('Comprovativo ainda não lido pelo robô.')
        else ...[
          Text('Códigos lidos: ${((c['codigos_atividade'] as List?) ?? const []).join(', ')}'),
          Text('Veredito do código: ${c['codigo_veredito'] ?? '—'} · decisão: ${c['decisao']} (${c['modo']})'),
          if (c['codigo_motivo_admin'] != null) Text('Motivo: ${c['codigo_motivo_admin']}'),
          Text('Data do documento: ${c['atividade_data_documento'] ?? '—'} · início: ${c['atividade_data_inicio'] ?? '—'}'
              ' · cessada: ${c['atividade_cessada'] ?? '—'} · morada em PT: ${c['atividade_morada_pt'] ?? '—'}'),
        ],
        const Divider(),
        for (final i in itens)
          Text('• ${i['rotulo']}: ${switch (i['estado']) { 'ok' => 'em dia', 'analise' => 'em análise', _ => 'FALTA' }}'
              '${i['validade'] != null ? ' (validade ${i['validade']})' : ''}'),
        if (docs.isNotEmpty) const Divider(),
        for (final d in docs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${kItemRegraPtBr[d['tipo']] ?? d['tipo']} — ${d['estado']}'),
            subtitle: Text([
              if (d['validade'] != null) 'Validade: ${d['validade']}',
              if (d['robo'] is Map) 'Robô: ${(d['robo'] as Map)['decisao']} ${(d['robo'] as Map)['motivo'] ?? ''}',
              if (d['robo'] is Map && (d['robo'] as Map)['categorias'] != null)
                'Categorias: ${((d['robo'] as Map)['categorias'] as List).join(', ')}',
            ].join('\n')),
            trailing: Wrap(children: [
              IconButton(tooltip: 'Ver documento', icon: const Icon(Icons.open_in_new), onPressed: () => _abrir(d['storage_path'].toString())),
              if (d['estado'] != 'ok')
                IconButton(tooltip: 'Marcar em dia', icon: const Icon(Icons.check), onPressed: () => _decidir(d['id'].toString(), 'ok')),
              if (d['estado'] != 'recusado')
                IconButton(tooltip: 'Recusar', icon: const Icon(Icons.close), onPressed: () => _decidir(d['id'].toString(), 'recusado')),
            ]),
          ),
      ]),
    );
  }
}

// ── 3. Auditoria ────────────────────────────────────────────────────────────────────────────────

class _AbaAuditoria extends StatelessWidget {
  const _AbaAuditoria();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<dynamic>(
      future: _sb.rpc('admin_activity_codes_auditoria', params: {'p_limite': 200}),
      builder: (ctx, s) {
        if (s.hasError) return Center(child: Text(humanizeAdminRpcError(s.error!)));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final linhas = [for (final x in s.data as List) Map<String, dynamic>.from(x as Map)];
        if (linhas.isEmpty) return const Center(child: Text('Nenhuma alteração ainda.'));
        return ListView(padding: const EdgeInsets.all(16), children: [
          for (final l in linhas)
            ListTile(
              title: Text(l['entidade']?.toString() ?? '—'),
              subtitle: Text('${l['criado_em']} · ${l['admin_email'] ?? l['admin_id'] ?? '—'}\n'
                  'antes: ${l['antes'] == null ? 'novo' : (l['antes'] as Map)['nivel']}/${l['antes'] == null ? '' : (l['antes'] as Map)['accepted']}'
                  ' → depois: ${(l['depois'] as Map?)?['nivel']}/${(l['depois'] as Map?)?['accepted']}'),
              isThreeLine: true,
            ),
        ]);
      },
    );
  }
}
