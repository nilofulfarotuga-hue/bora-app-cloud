// PAINEL ADMIN (PT-BR) — Equipa e várias lojas (missão nota-90-2026-12-05, bloco B20).
// O dono de uma loja convida funcionários pelo email com permissões (aceitar
// pedidos, mexer no menu, ver dinheiro); quem tem várias lojas troca de loja no
// topo da app do parceiro. Aqui o admin:
//   · VÊ todas as equipas (convidados, ativos, retirados) de todas as lojas;
//   · LIGA/DESLIGA a função (feature_equipa_lojas);
//   · CONFIGURA o máximo de pessoas por loja (equipa_max_membros);
//   · RETIRA alguém de uma equipa (a função equipa_retirar aceita o admin);
//   · EXPORTA a lista em CSV (planilha, copiada para a área de transferência).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/equipa_loja.dart';

/// O que o ecrã lê da base (trocável nos testes).
class DadosEquipaAdmin {
  const DadosEquipaAdmin({
    required this.ligado,
    required this.maximo,
    required this.membros,
  });
  final bool ligado;
  final int maximo;
  final List<MembroEquipa> membros;
}

Future<DadosEquipaAdmin> _lerDaBase() async {
  final sb = Supabase.instance.client;
  final cfg = await sb
      .from('platform_settings')
      .select('key, value')
      .inFilter('key', ['feature_equipa_lojas', 'equipa_max_membros']);
  bool ligado = false;
  int maximo = 10;
  for (final l in (cfg as List)) {
    final v = l['value'];
    if (l['key'] == 'feature_equipa_lojas') {
      ligado = v == true || v.toString() == 'true';
    }
    if (l['key'] == 'equipa_max_membros') {
      maximo = int.tryParse(v.toString()) ?? 10;
    }
  }
  final linhas = await sb
      .from('restaurant_members')
      .select()
      .order('criado_em', ascending: false)
      .limit(500);
  return DadosEquipaAdmin(
    ligado: ligado,
    maximo: maximo,
    membros: [
      for (final l in (linhas as List))
        MembroEquipa.fromMap((l as Map).cast<String, dynamic>()),
    ],
  );
}

Future<void> _gravarNaBase(String chave, Object valor) => Supabase.instance.client
    .rpc('admin_update_setting', params: {'p_key': chave, 'p_value': valor});

Future<bool> _retirarNaBase(String membroId) async {
  final r = await Supabase.instance.client
      .rpc('equipa_retirar', params: {'p_membro_id': membroId});
  return r is Map && r['ok'] == true;
}

class AdminEquipaLojasScreen extends StatefulWidget {
  const AdminEquipaLojasScreen({super.key, this.ler, this.gravar, this.retirar});

  final Future<DadosEquipaAdmin> Function()? ler;
  final Future<void> Function(String chave, Object valor)? gravar;
  final Future<bool> Function(String membroId)? retirar;

  @override
  State<AdminEquipaLojasScreen> createState() => _AdminEquipaLojasScreenState();
}

class _AdminEquipaLojasScreenState extends State<AdminEquipaLojasScreen> {
  bool _carregando = true;
  String? _erro;
  DadosEquipaAdmin? _dados;
  EstadoMembroEquipa? _filtro = EstadoMembroEquipa.ativo;
  final _maxCtrl = TextEditingController();

  Future<DadosEquipaAdmin> Function() get _ler => widget.ler ?? _lerDaBase;
  Future<void> Function(String, Object) get _gravar =>
      widget.gravar ?? _gravarNaBase;
  Future<bool> Function(String) get _retirar => widget.retirar ?? _retirarNaBase;

  static const _nomesEstado = {
    EstadoMembroEquipa.convidado: 'Convidados',
    EstadoMembroEquipa.ativo: 'Ativos',
    EstadoMembroEquipa.retirado: 'Retirados',
  };

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _maxCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final d = await _ler();
      if (!mounted) return;
      setState(() {
        _dados = d;
        _maxCtrl.text = '${d.maximo}';
      });
    } catch (e) {
      if (mounted) {
        setState(() => _erro =
            'Não deu para ler. Se a migração do B20 ainda não foi aplicada, a tabela restaurant_members não existe. ($e)');
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _aviso(String t, {bool erro = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t),
      backgroundColor: erro ? AppColors.error : AppColors.primary,
    ));
  }

  Future<void> _ligar(bool v) async {
    try {
      await _gravar('feature_equipa_lojas', v);
      _aviso(v ? 'Equipa e várias lojas ligada.' : 'Equipa e várias lojas desligada.');
      await _carregar();
    } catch (e) {
      _aviso('Erro ao gravar: $e', erro: true);
    }
  }

  Future<void> _gravarMaximo() async {
    final n = int.tryParse(_maxCtrl.text.trim());
    if (n == null || n < 1 || n > 100) {
      _aviso('Use um número inteiro entre 1 e 100.', erro: true);
      return;
    }
    try {
      await _gravar('equipa_max_membros', n);
      _aviso('Máximo gravado: $n pessoas por loja.');
      await _carregar();
    } catch (e) {
      _aviso('Erro ao gravar: $e', erro: true);
    }
  }

  Future<void> _retirarMembro(MembroEquipa m) async {
    try {
      final ok = await _retirar(m.id);
      _aviso(ok ? '${m.email} retirado da equipa.' : 'A base recusou retirar.',
          erro: !ok);
      if (ok) await _carregar();
    } catch (e) {
      _aviso('Erro ao retirar: $e', erro: true);
    }
  }

  List<MembroEquipa> get _visiveis {
    final todos = _dados?.membros ?? const <MembroEquipa>[];
    if (_filtro == null) return todos;
    return todos.where((m) => m.estado == _filtro).toList();
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvEquipa(_visiveis)));
    if (mounted) {
      _aviso('CSV copiado (${_visiveis.length} linhas). Cole numa planilha.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Equipa e várias lojas'),
        actions: [
          IconButton(
            key: const Key('admin_equipa_exportar'),
            tooltip: 'Exportar CSV (planilha)',
            icon: const Icon(Icons.download_outlined),
            onPressed: _dados == null ? null : _exportar,
          ),
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _carregar,
          ),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Padding(padding: const EdgeInsets.all(16), child: Text(_erro!))
              : _corpo(),
    );
  }

  Widget _corpo() {
    final d = _dados!;
    final contagem = <EstadoMembroEquipa, int>{
      for (final e in EstadoMembroEquipa.values)
        e: d.membros.where((m) => m.estado == e).length,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'O dono de uma loja convida funcionários pelo email, com permissões: aceitar pedidos, '
          'mexer no menu e ver dinheiro. Quem tem várias lojas (ou é da equipa de outra) troca de '
          'loja no topo da app do parceiro. A RLS (regra de segurança da base, Row Level Security) '
          'faz cada funcionário ver só a própria linha; o dinheiro só aparece a quem tem a permissão.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        SwitchListTile.adaptive(
          key: const Key('admin_equipa_interruptor'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Equipa e várias lojas ligada'),
          subtitle: const Text(
              'feature_equipa_lojas (interruptor em platform_settings). Desligado, a equipa perde o acesso; o dono continua.'),
          value: d.ligado,
          onChanged: _ligar,
        ),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('admin_equipa_maximo'),
              controller: _maxCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Máximo de pessoas por loja (convidadas + ativas)',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: _gravarMaximo, child: const Text('Gravar')),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoiceChip(
            label: Text('Todos (${d.membros.length})'),
            selected: _filtro == null,
            onSelected: (_) => setState(() => _filtro = null),
          ),
          for (final e in EstadoMembroEquipa.values)
            ChoiceChip(
              key: Key('admin_equipa_filtro_${e.name}'),
              label: Text('${_nomesEstado[e]} (${contagem[e]})'),
              selected: _filtro == e,
              onSelected: (_) => setState(() => _filtro = e),
            ),
        ]),
        const SizedBox(height: 8),
        if (_visiveis.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('Ninguém neste filtro.')),
          ),
        for (final m in _visiveis) _linha(m),
      ],
    );
  }

  Widget _linha(MembroEquipa m) {
    final p = m.permissoes;
    final perms = [
      if (p.pedidos) 'pedidos',
      if (p.menu) 'menu',
      if (p.dinheiro) 'dinheiro',
    ];
    return Card(
      child: ListTile(
        title: Text(m.email),
        subtitle: Text(
            'Loja ${m.restaurantId} · ${_nomesEstado[m.estado]}\nPermissões: ${perms.isEmpty ? 'nenhuma' : perms.join(', ')}'),
        isThreeLine: true,
        trailing: m.estado == EstadoMembroEquipa.retirado
            ? null
            : IconButton(
                key: Key('admin_equipa_retirar_${m.id}'),
                tooltip: 'Retirar da equipa',
                icon: const Icon(Icons.person_remove_outlined),
                onPressed: () => _retirarMembro(m),
              ),
      ),
    );
  }
}
