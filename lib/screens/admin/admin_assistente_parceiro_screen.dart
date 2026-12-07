// PAINEL ADMIN (PT-BR) — Assistente do parceiro (nota-90 B23, 06/12/2026).
// O dono da loja pergunta na app do parceiro ("como correu a semana?", "que prato devo pôr em
// promoção?") e o Claude Haiku responde com os números da própria loja (só leitura; os números vêm
// da mesma função do relatório semanal de segunda). Aqui o admin:
//   · VÊ quantas perguntas houve, o custo (USD, gravado em ia_gastos) e as últimas perguntas/respostas;
//   · LIGA/DESLIGA o assistente (platform_settings.feature_assistente_parceiro_ia);
//   · CONFIGURA a ração diária (máximo de perguntas por loja por dia);
//   · EXPORTA as perguntas em CSV (planilha) para a área de transferência.
// RPCs: admin_assistente_parceiro_resumo / admin_assistente_parceiro_configurar
// (supabase/migrations/PROPOSTA_20261206_nota90_b23_assistente_parceiro.sql).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

/// CSV (planilha) das perguntas, separador ';' (o Excel em português abre direto).
String csvAssistenteParceiro(List<Map<String, dynamic>> ultimas) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  final b = StringBuffer('quando;loja;pergunta;resposta;ok;motivo;modelo;custo_usd\n');
  for (final u in ultimas) {
    b.writeln([
      c(u['quando']), c(u['loja']), c(u['pergunta']), c(u['resposta']),
      c(u['ok']), c(u['motivo']), c(u['modelo']), c(u['custo_usd']),
    ].join(';'));
  }
  return b.toString();
}

class AdminAssistenteParceiroScreen extends StatefulWidget {
  const AdminAssistenteParceiroScreen({super.key});

  @override
  State<AdminAssistenteParceiroScreen> createState() =>
      _AdminAssistenteParceiroScreenState();
}

class _AdminAssistenteParceiroScreenState
    extends State<AdminAssistenteParceiroScreen> {
  final _sb = Supabase.instance.client;
  bool _carregando = true;
  String? _erro;
  int _dias = 7;
  Map<String, dynamic> _r = const {};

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
      final r = await _sb.rpc('admin_assistente_parceiro_resumo', params: {'p_dias': _dias});
      if (!mounted) return;
      setState(() {
        _r = r is Map ? Map<String, dynamic>.from(r) : const {};
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração do assistente já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  Future<void> _configurar({bool? ligado, int? racao}) async {
    try {
      await _sb.rpc('admin_assistente_parceiro_configurar',
          params: {'p_ligado': ligado, 'p_racao': racao});
      await _carregar();
    } catch (e) {
      _aviso('Erro ao salvar: $e');
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));
  }

  List<Map<String, dynamic>> _lista(String chave) => [
        for (final x in (_r[chave] is List ? _r[chave] as List : const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];

  Future<void> _editarRacao() async {
    final ctrl = TextEditingController(text: '${_r['racao'] ?? 20}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ração diária'),
        content: TextField(
          key: const Key('admin_assistente_racao_campo'),
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            helperText: 'Máximo de perguntas por loja por dia (0 a 500).',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(int.tryParse(ctrl.text.trim())),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null || !mounted) return;
    if (v < 0 || v > 500) {
      _aviso('Use um número inteiro entre 0 e 500.');
      return;
    }
    await _configurar(racao: v);
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvAssistenteParceiro(_lista('ultimas'))));
    _aviso('CSV (planilha) copiado para a área de transferência.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assistente do parceiro (IA)'),
        actions: [
          IconButton(
              tooltip: 'Exportar CSV',
              onPressed: _carregando ? null : _exportar,
              icon: const Icon(Icons.download_outlined)),
          IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_erro!)))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'O parceiro pergunta na app ("como correu a semana?", "que prato devo pôr em '
                            'promoção?") e o Claude Haiku (modelo de IA pequeno e barato) responde com os '
                            'números da própria loja: os mesmos do relatório semanal de segunda. Só leitura: '
                            'não muda nada na loja. Cada resposta fica em ia_gastos (livro de custos da IA).',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('admin_assistente_interruptor'),
                        title: const Text('Assistente ligado'),
                        subtitle: const Text(
                            'Interruptor feature_assistente_parceiro_ia. Desligado = o cartão some da app do parceiro.'),
                        value: ligado,
                        onChanged: (v) => _configurar(ligado: v),
                      ),
                      ListTile(
                        key: const Key('admin_assistente_racao'),
                        title: Text('Ração diária: ${_r['racao'] ?? 20} perguntas por loja'),
                        subtitle: const Text('Limite por loja por dia (hora de Lisboa). Toque para mudar.'),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _editarRacao,
                      ),
                      const Divider(),
                      Row(
                        children: [
                          const Text('Período: '),
                          for (final d in const [1, 7, 30])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(d == 1 ? 'hoje' : '$d dias'),
                                selected: _dias == d,
                                onSelected: (_) {
                                  setState(() => _dias = d);
                                  _carregar();
                                },
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Perguntas: ${_r['total'] ?? 0} · sem resposta da IA: ${_r['sem_ia'] ?? 0} · '
                        'custo: ${_r['custo_usd'] ?? 0} USD',
                        key: const Key('admin_assistente_totais'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      for (final l in _lista('lojas'))
                        Text('${l['nome'] ?? l['partner_id']}: ${l['perguntas']} perguntas · ${l['custo_usd']} USD'),
                      const Divider(),
                      const Text('Últimas perguntas', style: TextStyle(fontWeight: FontWeight.w800)),
                      for (final u in _lista('ultimas'))
                        ListTile(
                          dense: true,
                          title: Text('${u['loja'] ?? '—'}: ${u['pergunta'] ?? ''}'),
                          subtitle: Text(u['resposta']?.toString() ??
                              'Sem resposta da IA (${u['motivo'] ?? '—'}): o parceiro viu só os números.'),
                        ),
                      if (_lista('ultimas').isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Ainda sem perguntas neste período.'),
                        ),
                    ],
                  ),
                ),
    );
  }
}
