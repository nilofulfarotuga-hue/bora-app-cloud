// PAINEL ADMIN (PT-BR) — IA de menu (missão nota-90-2026-12-05, bloco B17).
// A IA (Claude Haiku) sugere a descrição e as etiquetas (vegetariano, picante,
// sem glúten) de um prato; o parceiro corrige e aprova na app dele. Só o que
// ele aprova aparece ao cliente. Aqui o admin:
//   · VÊ as sugestões (por aprovar, aprovadas, deitadas fora) de todas as lojas;
//   · APROVA ou DESCARTA uma sugestão pendente (as mesmas funções do parceiro,
//     menu_ia_aprovar / menu_ia_rejeitar, que já deixam o admin);
//   · LIGA/DESLIGA a função (feature_menu_ia_descricoes);
//   · CONFIGURA a ração diária (menu_ia_racao_diaria: sugestões por loja e por dia);
//   · EXPORTA a lista em CSV (planilha, copiada para a área de transferência).
// O gasto de cada chamada fica em ia_gastos (robô edge-descricao-menu), visível
// em Motores de IA. A foto do prato nunca é mexida.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/etiquetas_dieta.dart';
import '../../models/sugestao_menu_ia.dart';
import '../../services/menu_ia_service.dart';

/// O que o ecrã lê da base (trocável nos testes).
class DadosMenuIaAdmin {
  const DadosMenuIaAdmin({required this.ligado, required this.racao, required this.sugestoes});
  final bool ligado;
  final int racao;
  final List<SugestaoMenuIa> sugestoes;
}

Future<DadosMenuIaAdmin> _lerDaBase() async {
  final sb = Supabase.instance.client;
  final cfg = await sb
      .from('platform_settings')
      .select('key, value')
      .inFilter('key', ['feature_menu_ia_descricoes', 'menu_ia_racao_diaria']);
  bool ligado = false;
  int racao = 20;
  for (final l in (cfg as List)) {
    final v = l['value'];
    if (l['key'] == 'feature_menu_ia_descricoes') ligado = v == true || v.toString() == 'true';
    if (l['key'] == 'menu_ia_racao_diaria') racao = int.tryParse(v.toString()) ?? 20;
  }
  final linhas = await sb
      .from('menu_ia_sugestoes')
      .select('*, products(name)')
      .order('criado_em', ascending: false)
      .limit(300);
  return DadosMenuIaAdmin(
    ligado: ligado,
    racao: racao,
    sugestoes: [
      for (final l in (linhas as List)) SugestaoMenuIa.fromMap((l as Map).cast<String, dynamic>()),
    ],
  );
}

Future<void> _gravarNaBase(String chave, Object valor) =>
    Supabase.instance.client.rpc('admin_update_setting', params: {'p_key': chave, 'p_value': valor});

class AdminMenuIaScreen extends StatefulWidget {
  const AdminMenuIaScreen({super.key, this.ler, this.gravar, this.servico});

  final Future<DadosMenuIaAdmin> Function()? ler;
  final Future<void> Function(String chave, Object valor)? gravar;
  final MenuIaService? servico;

  @override
  State<AdminMenuIaScreen> createState() => _AdminMenuIaScreenState();
}

class _AdminMenuIaScreenState extends State<AdminMenuIaScreen> {
  bool _carregando = true;
  String? _erro;
  DadosMenuIaAdmin? _dados;
  EstadoSugestaoMenuIa? _filtro = EstadoSugestaoMenuIa.sugerido;
  final _racaoCtrl = TextEditingController();

  Future<DadosMenuIaAdmin> Function() get _ler => widget.ler ?? _lerDaBase;
  Future<void> Function(String, Object) get _gravar => widget.gravar ?? _gravarNaBase;
  late final MenuIaService _servico = widget.servico ?? MenuIaService();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _racaoCtrl.dispose();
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
        _racaoCtrl.text = '${d.racao}';
      });
    } catch (e) {
      if (mounted) {
        setState(() => _erro =
            'Não deu para ler. Se a migração do B17 ainda não foi aplicada, a tabela menu_ia_sugestoes não existe. ($e)');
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
      await _gravar('feature_menu_ia_descricoes', v);
      _aviso(v ? 'IA de menu ligada.' : 'IA de menu desligada.');
      await _carregar();
    } catch (e) {
      _aviso('Erro ao gravar: $e', erro: true);
    }
  }

  Future<void> _gravarRacao() async {
    final n = int.tryParse(_racaoCtrl.text.trim());
    if (n == null || n < 0 || n > 500) {
      _aviso('Use um número inteiro entre 0 e 500.', erro: true);
      return;
    }
    try {
      await _gravar('menu_ia_racao_diaria', n);
      _aviso('Ração diária gravada: $n por loja.');
      await _carregar();
    } catch (e) {
      _aviso('Erro ao gravar: $e', erro: true);
    }
  }

  Future<void> _decidir(SugestaoMenuIa s, {required bool aprovar}) async {
    final erro = aprovar
        ? await _servico.aprovar(s.id, s.descricaoSugerida, s.etiquetasSugeridas)
        : await _servico.rejeitar(s.id);
    if (!mounted) return;
    if (erro != null) {
      _aviso('Não deu para gravar: $erro', erro: true);
      return;
    }
    _aviso(aprovar
        ? 'Sugestão aprovada: o cliente já vê a descrição nova.'
        : 'Sugestão descartada: o prato ficou como estava.');
    await _carregar();
  }

  List<SugestaoMenuIa> get _visiveis {
    final todas = _dados?.sugestoes ?? const <SugestaoMenuIa>[];
    if (_filtro == null) return todas;
    return todas.where((s) => s.estado == _filtro).toList();
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvSugestoesMenuIa(_visiveis)));
    if (mounted) _aviso('CSV copiado (${_visiveis.length} linhas). Cole numa planilha.');
  }

  static const _nomesEstado = {
    EstadoSugestaoMenuIa.sugerido: 'Por aprovar',
    EstadoSugestaoMenuIa.aprovado: 'Aprovadas',
    EstadoSugestaoMenuIa.rejeitado: 'Descartadas',
    EstadoSugestaoMenuIa.substituido: 'Substituídas',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('IA de menu'),
        actions: [
          IconButton(
            key: const Key('admin_menu_ia_exportar'),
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
    final contagem = <EstadoSugestaoMenuIa, int>{
      for (final e in EstadoSugestaoMenuIa.values)
        e: d.sugestoes.where((s) => s.estado == e).length,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'A IA (Claude Haiku, modelo de linguagem da Anthropic) sugere a descrição e as etiquetas '
          '(vegetariano, picante, sem glúten) de um prato. O parceiro corrige e aprova na app dele; só o '
          'aprovado aparece ao cliente. A foto real do prato nunca é alterada. Cada chamada fica em '
          'ia_gastos (livro de gastos da IA), robô edge-descricao-menu.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        SwitchListTile.adaptive(
          key: const Key('admin_menu_ia_interruptor'),
          contentPadding: EdgeInsets.zero,
          title: const Text('IA de menu ligada'),
          subtitle: const Text('feature_menu_ia_descricoes (interruptor em platform_settings)'),
          value: d.ligado,
          onChanged: _ligar,
        ),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('admin_menu_ia_racao'),
              controller: _racaoCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Ração diária (sugestões por loja e por dia, hora de Lisboa)',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: _gravarRacao, child: const Text('Gravar')),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoiceChip(
            label: Text('Todas (${d.sugestoes.length})'),
            selected: _filtro == null,
            onSelected: (_) => setState(() => _filtro = null),
          ),
          for (final e in EstadoSugestaoMenuIa.values)
            ChoiceChip(
              key: Key('admin_menu_ia_filtro_${e.name}'),
              label: Text('${_nomesEstado[e]} (${contagem[e]})'),
              selected: _filtro == e,
              onSelected: (_) => setState(() => _filtro = e),
            ),
        ]),
        const SizedBox(height: 8),
        if (_visiveis.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('Nenhuma sugestão neste filtro.')),
          ),
        for (final s in _visiveis) _linha(s),
      ],
    );
  }

  Widget _linha(SugestaoMenuIa s) {
    final etiq = (s.etiquetasFinais ?? s.etiquetasSugeridas)
        .map((t) => kEtiquetasDietaTexto[t] ?? t)
        .join(', ');
    return Card(
      child: ListTile(
        title: Text(s.nomeProduto ?? s.productId),
        subtitle: Text([
          'Loja ${s.restaurantId} · ${_nomesEstado[s.estado]}',
          'Sugerida: ${s.descricaoSugerida}',
          if (s.descricaoFinal != null && s.descricaoFinal != s.descricaoSugerida)
            'Final (corrigida pelo parceiro): ${s.descricaoFinal}',
          if (etiq.isNotEmpty) 'Etiquetas: $etiq',
        ].join('\n')),
        isThreeLine: true,
        trailing: !s.pendente
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  key: Key('admin_menu_ia_aprovar_${s.id}'),
                  tooltip: 'Aprovar como está',
                  icon: const Icon(Icons.check_circle_outline, color: AppColors.primary),
                  onPressed: () => _decidir(s, aprovar: true),
                ),
                IconButton(
                  key: Key('admin_menu_ia_descartar_${s.id}'),
                  tooltip: 'Descartar',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _decidir(s, aprovar: false),
                ),
              ]),
      ),
    );
  }
}
