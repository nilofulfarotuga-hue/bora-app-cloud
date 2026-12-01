import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../services/limpeza_qualidade_service.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// PAINEL ADMIN (PT-BR) — Qualidade e extras da limpeza. Missão limpeza-extras-2026-11-30.
///
/// Paridade admin das peças novas: interruptores (fotos obrigatórias, garantia, extras, tempo
/// extra), minutos de cada extra, garantias pedidas, pedidos de tempo extra e as fotos de uma
/// limpeza. Toda mudança passa por RPC com auditoria (admin_audit_log). Enquanto o servidor não
/// tiver as funções (propostas à espera da Claude.ai), cada aba diz isso em vez de dar erro.
class AdminCleaningQualidadeScreen extends StatelessWidget {
  const AdminCleaningQualidadeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: BoraScreenAppBar(
          title: 'Qualidade e extras da limpeza',
          bottom: TabBar(isScrollable: true, tabs: [
            Tab(text: 'Configurações'),
            Tab(text: 'Extras'),
            Tab(text: 'Garantias'),
            Tab(text: 'Tempo extra'),
            Tab(text: 'Fotos'),
          ]),
        ),
        body: TabBarView(children: [
          _AbaConfiguracoes(),
          _AbaExtras(),
          _AbaGarantias(),
          _AbaTempoExtra(),
          _AbaFotos(),
        ]),
      ),
    );
  }
}

SupabaseClient get _sb => Supabase.instance.client;

String _eur(Object? c) {
  final n = c is num ? c : num.tryParse('${c ?? 0}') ?? 0;
  return '€ ${(n / 100).toStringAsFixed(2).replaceAll('.', ',')}';
}

/// Erro do servidor em PT-BR; a função que ainda não existe é a proposta por aplicar.
String _erroAdmin(Object e) {
  final s = e.toString();
  if (s.contains('PGRST202') || s.contains('Could not find the function') || s.contains('does not exist')) {
    return 'O servidor ainda não tem esta função: a proposta da missão limpeza-extras-2026-11-30 '
        'está esperando ser aplicada (pasta .claude/.ai/missoes/limpeza-extras-2026-11-30).';
  }
  if (s.contains('forbidden')) return 'Sem permissão de admin.';
  return 'Erro: $s';
}

class _Carregando extends StatelessWidget {
  const _Carregando({required this.erro, required this.vazio, required this.child});
  final String? erro;
  final bool vazio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (erro != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.xl),
          child: Text(erro!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }
    if (vazio) return const Center(child: Text('Nada por aqui ainda.'));
    return child;
  }
}

// ─── Configurações ─────────────────────────────────────────────────────────────

/// Nome e explicação de cada definição (o que o admin vê).
const _rotulos = <String, (String, String)>{
  'fotos_obrigatorias': ('Fotos obrigatórias', 'A profissional só conclui com fotos antes e depois. Ligar só com a app nova nas lojas.'),
  'fotos_min_antes': ('Mínimo de fotos ANTES', 'Quantas fotos antes de começar'),
  'fotos_min_depois': ('Mínimo de fotos DEPOIS', 'Quantas fotos ao acabar'),
  'fotos_max_por_tipo': ('Máximo de fotos por tipo', 'Limite de fotos antes / depois por limpeza'),
  'garantia_ligada': ('Garantia de 48 h', 'Botão «Não ficou bem? Voltamos em 48 h sem custo» para o cliente'),
  'garantia_horas': ('Prazo da garantia (horas)', 'Horas depois da limpeza em que o cliente pode pedir'),
  'garantia_duracao_min': ('Duração da visita de garantia (min)', 'Tempo reservado para a volta'),
  'garantia_antecedencia_horas': ('Antecedência mínima (horas)', 'Antecedência para marcar a visita de garantia'),
  'garantia_max_dias': ('Até quantos dias', 'A visita de garantia tem de ser até X dias depois do pedido'),
  'extras_ligados': ('Extras por tempo', 'O cliente pode escolher janelas, forno, frigorífico, engomar, varanda'),
  'tempo_extra_ligado': ('«Precisa de mais tempo?»', 'Botão para o cliente pedir +1 h / +2 h com a limpeza em curso'),
  'tempo_extra_max_horas': ('Máximo de horas a mais', 'Por limpeza'),
  'tempo_extra_resposta_min': ('Minutos para a profissional aceitar', 'Chamada persistente (push a cada minuto)'),
  'tempo_extra_mbway_min': ('Minutos para aprovar o MB Way', 'Depois disso o pedido falha e a limpeza acaba na hora marcada'),
};

class _AbaConfiguracoes extends StatefulWidget {
  const _AbaConfiguracoes();
  @override
  State<_AbaConfiguracoes> createState() => _AbaConfiguracoesState();
}

class _AbaConfiguracoesState extends State<_AbaConfiguracoes> {
  Map<String, dynamic> _defs = const {};
  String? _erro;
  bool _carregou = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      final r = await _sb.rpc('cleaning_qualidade_definicoes_ler');
      setState(() {
        _defs = Map<String, dynamic>.from(r as Map);
        _erro = null;
        _carregou = true;
      });
    } catch (e) {
      setState(() {
        _erro = _erroAdmin(e);
        _carregou = true;
      });
    }
  }

  Future<String?> _motivo() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Motivo da mudança'),
        content: TextField(controller: c, decoration: const InputDecoration(hintText: 'Fica na auditoria')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
        ],
      ),
    );
    return ok == true ? c.text.trim() : null;
  }

  Future<void> _gravar(String chave, Object valor) async {
    final motivo = await _motivo();
    if (motivo == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await _sb.rpc('admin_cleaning_qualidade_set',
          params: {'p_chave': chave, 'p_valor': valor, 'p_motivo': motivo.isEmpty ? null : motivo});
      setState(() => _defs = Map<String, dynamic>.from(r as Map));
      messenger.showSnackBar(const SnackBar(content: Text('Salvo e registrado na auditoria.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_erroAdmin(e))));
    }
  }

  Future<void> _editarNumero(String chave, num atual) async {
    final c = TextEditingController(text: '$atual');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_rotulos[chave]?.$1 ?? chave),
        content: TextField(controller: c, keyboardType: TextInputType.number),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(c.text.trim())), child: const Text('OK')),
        ],
      ),
    );
    if (v != null) await _gravar(chave, v);
  }

  @override
  Widget build(BuildContext context) {
    if (!_carregou) return const Center(child: CircularProgressIndicator());
    final chaves = [..._rotulos.keys.where(_defs.containsKey), ..._defs.keys.where((k) => !_rotulos.containsKey(k))];
    return _Carregando(
      erro: _erro,
      vazio: _defs.isEmpty,
      child: RefreshIndicator(
        onRefresh: _ler,
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            const Text(
              'Tudo nasce DESLIGADO. Ligue as fotos obrigatórias só quando a app nova estiver nas 3 lojas '
              '(Play Store, App Store e web), senão as profissionais com a app antiga não conseguem concluir.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: Spacing.md),
            for (final k in chaves)
              if (_defs[k] is bool)
                SwitchListTile(
                  key: Key('admin_qualidade_$k'),
                  title: Text(_rotulos[k]?.$1 ?? k),
                  subtitle: Text(_rotulos[k]?.$2 ?? ''),
                  value: _defs[k] as bool,
                  activeTrackColor: AppColors.primary,
                  onChanged: (v) => _gravar(k, v),
                )
              else
                ListTile(
                  key: Key('admin_qualidade_$k'),
                  title: Text(_rotulos[k]?.$1 ?? k),
                  subtitle: Text(_rotulos[k]?.$2 ?? ''),
                  trailing: Text('${_defs[k]}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  onTap: _defs[k] is num ? () => _editarNumero(k, _defs[k] as num) : null,
                ),
          ],
        ),
      ),
    );
  }
}

// ─── Extras ────────────────────────────────────────────────────────────────────

class _AbaExtras extends StatefulWidget {
  const _AbaExtras();
  @override
  State<_AbaExtras> createState() => _AbaExtrasState();
}

class _AbaExtrasState extends State<_AbaExtras> {
  List<Map<String, dynamic>> _lista = const [];
  String? _erro;
  bool _carregou = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      final r = await _sb.rpc('cleaning_extras_catalogo');
      setState(() {
        _lista = [for (final e in (r as List)) Map<String, dynamic>.from(e as Map)];
        _erro = null;
        _carregou = true;
      });
    } catch (e) {
      setState(() {
        _erro = _erroAdmin(e);
        _carregou = true;
      });
    }
  }

  Future<void> _editar(Map<String, dynamic>? e) async {
    final codigo = TextEditingController(text: e?['codigo'] as String? ?? '');
    final nome = TextEditingController(text: e?['nome'] as String? ?? '');
    final desc = TextEditingController(text: e?['descricao'] as String? ?? '');
    final min = TextEditingController(text: '${e?['minutos'] ?? 30}');
    final ordem = TextEditingController(text: '${e?['ordem'] ?? 60}');
    final motivo = TextEditingController();
    var ativo = e?['ativo'] as bool? ?? true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(e == null ? 'Novo extra' : 'Editar extra'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: codigo, enabled: e == null,
                  decoration: const InputDecoration(labelText: 'Código (só letras minúsculas e _)')),
              TextField(controller: nome, decoration: const InputDecoration(labelText: 'Nome (o que o cliente vê)')),
              TextField(controller: desc, decoration: const InputDecoration(labelText: 'Descrição')),
              TextField(controller: min, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Minutos (5 a 240)')),
              TextField(controller: ordem, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Ordem na lista')),
              SwitchListTile(title: const Text('Ativo'), value: ativo, onChanged: (v) => set(() => ativo = v)),
              TextField(controller: motivo, decoration: const InputDecoration(labelText: 'Motivo (auditoria)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await _sb.rpc('admin_cleaning_extra_set', params: {
        'p_codigo': codigo.text.trim(),
        'p_nome': nome.text.trim(),
        'p_descricao': desc.text.trim(),
        'p_minutos': int.tryParse(min.text.trim()),
        'p_ativo': ativo,
        'p_ordem': int.tryParse(ordem.text.trim()) ?? 0,
        'p_motivo': motivo.text.trim().isEmpty ? null : motivo.text.trim(),
      });
      setState(() => _lista = [for (final x in (r as List)) Map<String, dynamic>.from(x as Map)]);
      messenger.showSnackBar(const SnackBar(content: Text('Extra salvo e registrado na auditoria.')));
    } catch (err) {
      messenger.showSnackBar(SnackBar(content: Text(_erroAdmin(err))));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_carregou) return const Center(child: CircularProgressIndicator());
    return Scaffold(
      floatingActionButton: _erro == null
          ? FloatingActionButton.extended(
              onPressed: () => _editar(null), icon: const Icon(Icons.add), label: const Text('Novo extra'))
          : null,
      body: _Carregando(
        erro: _erro,
        vazio: _lista.isEmpty,
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            const Text(
              'Cada extra soma tempo à limpeza e é cobrado ao preço por hora da limpeza (ou do plano). '
              'Mudar os minutos muda o preço do extra nas reservas NOVAS.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: Spacing.md),
            for (final e in _lista)
              Card(
                child: ListTile(
                  title: Text('${e['nome']}'),
                  subtitle: Text('${e['codigo']} · ${e['descricao'] ?? ''}'),
                  leading: Icon(e['ativo'] == true ? Icons.check_circle : Icons.pause_circle,
                      color: e['ativo'] == true ? AppColors.primary : AppColors.textSubtle),
                  trailing: Text('${e['minutos']} min', style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => _editar(e),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Garantias ─────────────────────────────────────────────────────────────────

const _estadosGarantia = {
  'pedida': 'Pedida (procurando profissional)',
  'marcada': 'Marcada (mesma profissional, sem custo)',
  'outra_profissional': 'Outra profissional (paga pela Bora) ⚠️',
  'feita': 'Feita',
  'cancelada': 'Cancelada',
};

class _AbaGarantias extends StatefulWidget {
  const _AbaGarantias();
  @override
  State<_AbaGarantias> createState() => _AbaGarantiasState();
}

class _AbaGarantiasState extends State<_AbaGarantias> {
  List<Map<String, dynamic>> _lista = const [];
  String? _erro;
  bool _carregou = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      final r = await _sb.rpc('admin_cleaning_garantias', params: {'p_estado': null});
      setState(() {
        _lista = [for (final e in (r as List)) Map<String, dynamic>.from(e as Map)];
        _erro = null;
        _carregou = true;
      });
    } catch (e) {
      setState(() {
        _erro = _erroAdmin(e);
        _carregou = true;
      });
    }
  }

  Future<void> _nota(Map<String, dynamic> g) async {
    final c = TextEditingController(text: g['nota_admin'] as String? ?? '');
    final acao = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Garantia'),
        content: TextField(controller: c, maxLines: 3, decoration: const InputDecoration(labelText: 'Nota do admin')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancelar'),
              child: const Text('Cancelar garantia', style: TextStyle(color: AppColors.error))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'nota'), child: const Text('Salvar nota')),
        ],
      ),
    );
    if (acao == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sb.rpc('admin_cleaning_garantia_nota',
          params: {'p_id': g['id'], 'p_nota': c.text.trim(), 'p_cancelar': acao == 'cancelar'});
      await _ler();
      messenger.showSnackBar(const SnackBar(content: Text('Registrado na auditoria.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_erroAdmin(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_carregou) return const Center(child: CircularProgressIndicator());
    return _Carregando(
      erro: _erro,
      vazio: _lista.isEmpty,
      child: RefreshIndicator(
        onRefresh: _ler,
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            for (final g in _lista)
              Card(
                color: g['estado'] == 'outra_profissional' ? AppColors.accent.withValues(alpha: 0.08) : null,
                child: ListTile(
                  title: Text(_estadosGarantia[g['estado']] ?? '${g['estado']}'),
                  subtitle: Text(
                    'Cliente: ${g['cliente_email'] ?? '—'}\n'
                    'Pedida: ${dataHoraLisboa(g['created_at'])} · Visita: ${dataHoraLisboa(g['quando'])} (hora de Lisboa)\n'
                    'Motivo: ${g['motivo']}'
                    '${(g['paga_pela_bora_cents'] ?? 0) != 0 ? '\nPago pela Bora: ${_eur(g['paga_pela_bora_cents'])}' : ''}'
                    '${(g['nota_admin'] ?? '').toString().isNotEmpty ? '\nNota: ${g['nota_admin']}' : ''}',
                  ),
                  isThreeLine: true,
                  onTap: () => _nota(g),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Tempo extra ───────────────────────────────────────────────────────────────

const _estadosTempo = {
  'pedido': 'Esperando a profissional',
  'recusado': 'Recusado',
  'expirado': 'Profissional não respondeu',
  'a_cobrar': 'Aceito, cobrando',
  'pago': 'Pago',
  'falhou': 'Pagamento falhou',
  'cancelado': 'Cancelado',
  'a_devolver': 'Devolvendo (estorno em andamento)',
  'devolvido': 'Devolvido ao cliente',
};
const _metodos = {'card': 'Cartão', 'mbway': 'MB Way', 'cash': 'Dinheiro'};

class _AbaTempoExtra extends StatefulWidget {
  const _AbaTempoExtra();
  @override
  State<_AbaTempoExtra> createState() => _AbaTempoExtraState();
}

class _AbaTempoExtraState extends State<_AbaTempoExtra> {
  List<Map<String, dynamic>> _lista = const [];
  String? _erro;
  bool _carregou = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      final r = await _sb.rpc('admin_cleaning_tempo_extra', params: {'p_dias': 30});
      setState(() {
        _lista = [for (final e in (r as List)) Map<String, dynamic>.from(e as Map)];
        _erro = null;
        _carregou = true;
      });
    } catch (e) {
      setState(() {
        _erro = _erroAdmin(e);
        _carregou = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_carregou) return const Center(child: CircularProgressIndicator());
    final pagos = _lista.where((t) => t['estado'] == 'pago');
    final total = pagos.fold<num>(0, (s, t) => s + ((t['cents'] as num?) ?? 0));
    return _Carregando(
      erro: _erro,
      vazio: _lista.isEmpty,
      child: RefreshIndicator(
        onRefresh: _ler,
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            Text('Últimos 30 dias: ${pagos.length} pagos · ${_eur(total)}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: Spacing.sm),
            for (final t in _lista)
              Card(
                child: ListTile(
                  title: Text('+${t['horas']} h · ${_eur(t['cents'])} · ${_metodos[t['metodo']] ?? t['metodo']}'
                      '${((t['profissionais'] as num?) ?? 1) > 1 ? ' · equipe de ${t['profissionais']}' : ''}'),
                  subtitle: Text('${_estadosTempo[t['estado']] ?? t['estado']} · ${t['cleaner_nome'] ?? '—'}\n'
                      '${dataHoraLisboa(t['created_at'])} (hora de Lisboa) · cada profissional recebe ${_eur(t['pro_cents'])}'
                      '${t['devolucao_motivo'] != null ? '\nDevolução: ${t['devolucao_motivo']}' : ''}'
                      '${t['erro'] != null ? '\nErro: ${t['erro']}' : ''}'),
                  isThreeLine: true,
                  trailing: t['estado'] == 'pago'
                      ? TextButton(
                          key: Key('admin_tempo_extra_devolver_${t['id']}'),
                          onPressed: () => _devolver(t),
                          child: const Text('Devolver'),
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Devolução manual (estorno) com motivo obrigatório e auditoria no servidor.
  Future<void> _devolver(Map<String, dynamic> t) async {
    final motivo = TextEditingController();
    var pagarPro = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Devolver ${_eur(t['cents'])} ao cliente?'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(t['metodo'] == 'cash'
                ? 'Foi pago em dinheiro: fica registrado como devolvido e a devolução ao cliente é feita à mão.'
                : 'O estorno (devolução) vai para o mesmo cartão ou MB Way que o cliente usou.'),
            TextField(
              controller: motivo,
              decoration: const InputDecoration(labelText: 'Motivo (obrigatório)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: pagarPro,
              onChanged: (v) => set(() => pagarPro = v),
              title: const Text('A profissional fica com a parte dela'),
              subtitle: const Text('Ligado = a Bora assume o custo (ela trabalhou a hora).'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, motivo.text.trim().length >= 5),
              child: const Text('Devolver'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final estado = await LimpezaQualidadeService()
          .adminDevolverTempoExtra('${t['id']}', motivo.text.trim(), pagarProfissional: pagarPro);
      messenger.showSnackBar(SnackBar(content: Text('Estado: ${_estadosTempo[estado] ?? estado}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_erroAdmin(e))));
    }
    await _ler();
  }
}

// ─── Fotos ─────────────────────────────────────────────────────────────────────

class _AbaFotos extends StatefulWidget {
  const _AbaFotos();
  @override
  State<_AbaFotos> createState() => _AbaFotosState();
}

class _AbaFotosState extends State<_AbaFotos> {
  final _id = TextEditingController();
  List<(String kind, String? url)> _fotos = const [];
  String? _erro;
  bool _aBuscar = false;

  Future<void> _buscar() async {
    final id = _id.text.trim();
    if (id.isEmpty) return;
    setState(() => _aBuscar = true);
    try {
      final r = await _sb.rpc('cleaning_photos_list', params: {'p_booking_id': id});
      final lista = <(String, String?)>[];
      for (final f in (r as List)) {
        final m = Map<String, dynamic>.from(f as Map);
        String? url;
        try {
          url = await _sb.storage.from('cleaning-photos').createSignedUrl('${m['path']}', 3600);
        } catch (_) {}
        lista.add(('${m['kind']}', url));
      }
      setState(() {
        _fotos = lista;
        _erro = lista.isEmpty ? 'Essa limpeza não tem fotos.' : null;
      });
    } catch (e) {
      setState(() => _erro = _erroAdmin(e));
    } finally {
      if (mounted) setState(() => _aBuscar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _id,
              decoration: const InputDecoration(labelText: 'ID da limpeza (copie na tela Limpezas)'),
              onSubmitted: (_) => _buscar(),
            ),
          ),
          const SizedBox(width: Spacing.sm),
          FilledButton(onPressed: _aBuscar ? null : _buscar, child: const Text('Ver fotos')),
        ]),
        const SizedBox(height: Spacing.md),
        if (_erro != null) Text(_erro!, style: const TextStyle(color: AppColors.textSecondary)),
        Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
          for (final (kind, url) in _fotos)
            Column(children: [
              Container(
                width: 140,
                height: 140,
                color: AppColors.surface2,
                child: url == null ? const Icon(Icons.broken_image) : Image.network(url, fit: BoxFit.cover),
              ),
              Text(kind == 'antes' ? 'Antes' : kind == 'depois' ? 'Depois' : 'Garantia (cliente)'),
            ]),
        ]),
      ],
    );
  }
}
