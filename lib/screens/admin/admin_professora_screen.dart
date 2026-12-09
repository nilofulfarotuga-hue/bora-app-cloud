// Missão professora-bora-2026-12-08 — PROFESSORA BORA no painel admin (PT-BR).
// A Professora Bora é a app web (bora-professor.pages.dev) que ensina a falar outra língua com o
// Gemini Live. Este ecrã mostra o uso por dia (alunos, aulas, minutos e custo estimado do Gemini),
// os limites que seguram o custo (minutos por aparelho e por dia, teto global, ligar/desligar) e a
// lista de alunos com bloquear/desbloquear. Lê admin_professora_resumo / admin_professora_alunos;
// muda com admin_professora_definir / admin_professora_bloquear (todas exigem admin e ficam auditadas).

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';

class AdminProfessoraScreen extends StatefulWidget {
  const AdminProfessoraScreen({super.key});

  @override
  State<AdminProfessoraScreen> createState() => _AdminProfessoraScreenState();
}

class _AdminProfessoraScreenState extends State<AdminProfessoraScreen> {
  final _sb = Supabase.instance.client;
  Map<String, dynamic>? _resumo;
  List<dynamic> _alunos = const [];
  String? _erro;
  bool _carregando = true;

  static const _rotulos = <String, String>{
    'ligado': 'Professora ligada',
    'minutos_dia_aparelho': 'Minutos por dia em cada aparelho',
    'minutos_dia_total': 'Teto de minutos por dia (todos juntos)',
    'sessoes_dia_aparelho': 'Ligações por dia em cada aparelho',
    'aparelhos_novos_ip_dia': 'Aparelhos novos por dia no mesmo IP',
    'minutos_sessao_max': 'Duração máxima de uma ligação (min)',
    'custo_minuto_usd': 'Custo estimado por minuto (US\$)',
  };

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
      final r = await _sb.rpc('admin_professora_resumo', params: {'p_dias': 14});
      final a = await _sb.rpc('admin_professora_alunos', params: {'p_limite': 100});
      if (!mounted) return;
      setState(() {
        _resumo = Map<String, dynamic>.from(r as Map);
        _alunos = (a as List?) ?? const [];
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

  Future<void> _definir(String chave, Object valor) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sb.rpc('admin_professora_definir', params: {'p_chave': chave, 'p_valor': valor});
      messenger.showSnackBar(SnackBar(content: Text('Salvo: ${_rotulos[chave] ?? chave}')));
      await _carregar();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível salvar: ${humanizeAdminRpcError(e)}')));
    }
  }

  Future<void> _bloquear(String id, bool bloquear) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sb.rpc('admin_professora_bloquear', params: {'p_aluno': id, 'p_bloquear': bloquear});
      messenger.showSnackBar(SnackBar(content: Text(bloquear ? 'Aluno bloqueado' : 'Aluno desbloqueado')));
      await _carregar();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível salvar: ${humanizeAdminRpcError(e)}')));
    }
  }

  Future<void> _editarNumero(String chave, num atual) async {
    final ctrl = TextEditingController(text: atual.toString());
    final novo = await showDialog<num>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_rotulos[chave] ?? chave),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(c, num.tryParse(ctrl.text.replaceAll(',', '.'))),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (novo != null && novo >= 0) await _definir(chave, novo);
  }

  static num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(
        title: 'Professora Bora (línguas)',
        actions: [IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh), tooltip: 'Atualizar')],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('Não foi possível carregar: $_erro', textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _carregar, child: const Text('Tentar de novo')),
                    ]),
                  ),
                )
              : RefreshIndicator(onRefresh: _carregar, child: _corpo()),
    );
  }

  Widget _corpo() {
    final r = _resumo ?? const {};
    final dias = (r['dias'] as List?) ?? const [];
    final hoje = dias.isNotEmpty ? Map<String, dynamic>.from(dias.first as Map) : const <String, dynamic>{};
    num soma(String k) => dias.fold<num>(0, (a, d) => a + _n((d as Map)[k]));
    final defs = ((r['definicoes'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'App web que ensina a falar outra língua só com a voz (bora-professor.pages.dev). '
          'O custo é do Gemini Live: estimativa = minutos × custo por minuto.',
          style: TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _numero('Alunos (total)', '${r['alunos_total'] ?? 0}', Icons.school),
          _numero('Alunos hoje', '${hoje['alunos'] ?? 0}', Icons.person),
          _numero('Minutos hoje', '${hoje['minutos'] ?? 0}', Icons.timer),
          _numero('Custo hoje', 'US\$ ${hoje['custo_usd'] ?? 0}', Icons.attach_money),
          _numero('Minutos 14 dias', soma('minutos').toStringAsFixed(1), Icons.timelapse),
          _numero('Custo 14 dias', 'US\$ ${soma('custo_usd').toStringAsFixed(2)}', Icons.payments_outlined),
        ]),
        const SizedBox(height: 20),
        const Text('Uso por dia (hora de Lisboa)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Dia')),
              DataColumn(label: Text('Alunos'), numeric: true),
              DataColumn(label: Text('Novos'), numeric: true),
              DataColumn(label: Text('Ligações'), numeric: true),
              DataColumn(label: Text('Minutos'), numeric: true),
              DataColumn(label: Text('Custo US\$'), numeric: true),
            ],
            rows: [
              for (final d in dias.map((e) => Map<String, dynamic>.from(e as Map)))
                DataRow(cells: [
                  DataCell(Text('${d['dia']}')),
                  DataCell(Text('${d['alunos']}')),
                  DataCell(Text('${d['novos']}')),
                  DataCell(Text('${d['sessoes']}')),
                  DataCell(Text('${d['minutos']}')),
                  DataCell(Text('${d['custo_usd']}')),
                ]),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text('Limites (seguram o custo do Gemini)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        for (final d in defs)
          if (d['chave'] == 'ligado')
            SwitchListTile(
              title: Text(_rotulos['ligado']!),
              subtitle: Text('${d['descricao']}'),
              value: d['valor'] == true,
              activeThumbColor: AppColors.primary,
              onChanged: (v) => _definir('ligado', v),
            )
          else
            ListTile(
              title: Text(_rotulos[d['chave']] ?? '${d['chave']}'),
              subtitle: Text('${d['descricao']} · alterado ${dataHoraLisboa(d['atualizado_em'])}'),
              trailing: Text('${d['valor']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              onTap: () => _editarNumero('${d['chave']}', _n(d['valor'])),
            ),
        const SizedBox(height: 20),
        Text('Alunos (${_alunos.length})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const Text('Sem nomes nem telefones: cada aluno é um aparelho anônimo.', style: TextStyle(color: Colors.black54)),
        if (_alunos.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Ainda não há alunos.')),
        for (final a in _alunos.map((e) => Map<String, dynamic>.from(e as Map)))
          Card(
            child: ListTile(
              leading: Icon(a['bloqueado'] == true ? Icons.block : Icons.record_voice_over,
                  color: a['bloqueado'] == true ? Colors.red : AppColors.primary),
              title: Text('${a['lingua'] ?? 'Sem perfil ainda'} · ${a['nivel'] ?? '-'}'),
              subtitle: Text(
                'Objetivo: ${a['objetivo'] ?? '-'}\n'
                '${a['aulas']} aulas · ${a['frases']} frases · ${a['minutos_7d']} min em 7 dias · '
                '${a['aparelhos']} aparelho(s)${a['tem_telefone'] == true ? ' · com telefone' : ''}\n'
                'Visto ${dataHoraLisboa(a['visto_em'])}',
              ),
              isThreeLine: true,
              trailing: TextButton(
                onPressed: () => _bloquear('${a['id']}', a['bloqueado'] != true),
                child: Text(a['bloqueado'] == true ? 'Desbloquear' : 'Bloquear'),
              ),
            ),
          ),
      ],
    );
  }

  Widget _numero(String rotulo, String valor, IconData icone) => Container(
        width: 160,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icone, color: AppColors.primary),
          const SizedBox(height: 6),
          Text(valor, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          Text(rotulo, style: const TextStyle(color: Colors.black54)),
        ]),
      );
}
