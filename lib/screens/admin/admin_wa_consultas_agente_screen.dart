// PERGUNTAS AO AGENTE (WhatsApp) — 08/12/2026, missão robos-sabem-tudo, adendo 1 do Danilo (escada c):
// "o que ele não souber, pergunta ao Claude Code, que pode tomar a frente da conversa".
// Painel PT-BR. O robô do WhatsApp põe aqui o que nem as ferramentas nem o livro responderam; o agente do PC
// (Claude Code, só leitura) responde sozinho em até 3 minutos. Aqui a equipe vê tudo, responde ela própria,
// devolve a conversa ao robô e liga/desliga a escada.
//
// Contratos do servidor (migração 20261208184121_wa_consultas_agente_admin_2026_12_08.sql):
//   admin_wa_consultas_agente(p_estado)            — lista (só admin)
//   admin_wa_consulta_responder(p_id, p_resposta)  — a equipe responde (sai no WhatsApp; auditado)
//   admin_wa_consulta_devolver(p_id)               — devolve a conversa ao robô (auditado)
//   admin_wa_consultar_agente_ligar(p_ligado)      — interruptor (auditado)

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/hora_lisboa.dart';

String rotuloEstadoConsulta(String? e) => switch (e) {
      'pendente' => 'Na fila',
      'a_tratar' => 'O agente está vendo',
      'respondida' => 'Respondida (teste ou sem número)',
      'enviada' => 'Respondida no WhatsApp',
      'expirada' => 'Passou dos 3 min (equipe avisada)',
      'erro' => 'Erro',
      _ => e ?? '—',
    };

Color _corConsulta(String? e) => switch (e) {
      'pendente' || 'a_tratar' => AppColors.accent,
      'enviada' || 'respondida' => AppColors.primary,
      'expirada' || 'erro' => Colors.redAccent,
      _ => Colors.grey,
    };

class AdminWaConsultasAgenteScreen extends StatefulWidget {
  const AdminWaConsultasAgenteScreen({super.key});

  @override
  State<AdminWaConsultasAgenteScreen> createState() => _AdminWaConsultasAgenteScreenState();
}

class _AdminWaConsultasAgenteScreenState extends State<AdminWaConsultasAgenteScreen> {
  final _sb = Supabase.instance.client;
  List<Map<String, dynamic>> _lista = const [];
  bool _carregando = true;
  bool? _ligado;
  String? _erro;
  String _filtro = ''; // '' = todas · 'pendente' · 'expirada' · 'enviada'

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (!mounted) return;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final res = await _sb.rpc('admin_wa_consultas_agente', params: {'p_estado': _filtro.isEmpty ? null : _filtro});
      final def = await _sb
          .from('whatsapp_settings')
          .select('value')
          .eq('key', 'wa_consultar_agente_ligado')
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _lista = (res is List ? res : const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _ligado = def == null ? null : def['value'] == true;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não foi possível carregar as perguntas: $e';
        _carregando = false;
      });
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _ligar(bool v) async {
    try {
      await _sb.rpc('admin_wa_consultar_agente_ligar', params: {'p_ligado': v});
      _aviso(v
          ? 'Ligado: o robô passa a perguntar ao agente o que não souber.'
          : 'Desligado: o robô passa direto para a equipe, como antes.');
      await _carregar();
    } catch (e) {
      _aviso('Não foi possível mudar: $e');
    }
  }

  Future<void> _responder(Map<String, dynamic> c) async {
    final ctl = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Responder como Equipe Bora'),
        content: TextField(
          controller: ctl,
          maxLines: 5,
          maxLength: 1500,
          decoration: const InputDecoration(
            hintText: 'A mensagem sai assim mesmo no WhatsApp da pessoa (português de Portugal).',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('Enviar')),
        ],
      ),
    );
    if (t == null || t.length < 2) return;
    try {
      final r = await _sb.rpc('admin_wa_consulta_responder', params: {'p_id': c['id'], 'p_resposta': t});
      final naFila = r is Map && r['mensagem_na_fila'] == true;
      _aviso(naFila ? 'Resposta na fila do WhatsApp: sai em segundos.' : 'Resposta salva (pergunta de teste: nada sai).');
      await _carregar();
    } catch (e) {
      _aviso('Não foi possível responder: $e');
    }
  }

  Future<void> _devolver(Map<String, dynamic> c) async {
    try {
      await _sb.rpc('admin_wa_consulta_devolver', params: {'p_id': c['id']});
      _aviso('Conversa devolvida ao robô.');
      await _carregar();
    } catch (e) {
      _aviso('Não foi possível devolver: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final abertas = _lista.where((c) => c['estado'] == 'pendente' || c['estado'] == 'a_tratar').length;
    final expiradas = _lista.where((c) => c['estado'] == 'expirada').length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Perguntas ao agente (WhatsApp)'),
        actions: [IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _carregar)],
      ),
      body: RefreshIndicator(
        onRefresh: _carregar,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            const Card(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Quando o robô do WhatsApp não sabe responder (nem pelas ferramentas nem pelo livro), diz à '
                  'pessoa que vai confirmar e manda a pergunta para cá. O agente no PC (Claude Code, só leitura) '
                  'responde sozinho na mesma conversa em até 3 minutos. Se não responder a tempo, a equipe é '
                  'avisada no Telegram e a pessoa recebe uma frase honesta. Dinheiro e reclamações nunca vêm '
                  'para cá: vão direto para a equipe.',
                ),
              ),
            ),
            SwitchListTile(
              title: const Text('Robô pergunta ao agente'),
              subtitle: Text(_ligado == null
                  ? 'Carregando…'
                  : _ligado!
                      ? 'Ligado: o que o robô não souber vem para esta fila.'
                      : 'Desligado: o robô passa direto para a equipe (ligue depois de instalar o agente no PC).'),
              value: _ligado ?? false,
              onChanged: _ligado == null ? null : _ligar,
            ),
            if (!_carregando && _erro == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('$abertas abertas · $expiradas passaram do prazo · ${_lista.length} no total'),
              ),
            Wrap(
              spacing: 8,
              children: [
                for (final f in const [
                  ('', 'Todas'),
                  ('pendente', 'Na fila'),
                  ('expirada', 'Passaram do prazo'),
                  ('enviada', 'Respondidas'),
                ])
                  ChoiceChip(
                    label: Text(f.$2),
                    selected: _filtro == f.$1,
                    onSelected: (_) {
                      setState(() => _filtro = f.$1);
                      _carregar();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_carregando) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            if (!_carregando && _erro != null) Padding(padding: const EdgeInsets.all(16), child: Text(_erro!)),
            if (!_carregando && _erro == null && _lista.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Nenhuma pergunta ainda.'),
              ),
            for (final c in _lista) _cartao(c),
          ],
        ),
      ),
    );
  }

  Widget _cartao(Map<String, dynamic> c) {
    final estado = c['estado'] as String?;
    final fechada = estado == 'respondida' || estado == 'enviada';
    final assumir = DateTime.tryParse('${c['assumir_ate'] ?? ''}');
    final comAgente = assumir != null && assumir.isAfter(DateTime.now());
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Chip(
                label: Text(rotuloEstadoConsulta(estado), style: const TextStyle(color: Colors.white, fontSize: 12)),
                backgroundColor: _corConsulta(estado),
                visualDensity: VisualDensity.compact,
              ),
              if (c['teste'] == true) ...[
                const SizedBox(width: 6),
                const Chip(label: Text('Teste', style: TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
              ],
              if (comAgente) ...[
                const SizedBox(width: 6),
                const Chip(
                    label: Text('Agente com a conversa', style: TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact),
              ],
              const Spacer(),
              Text('${c['numero'] ?? ''}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
            const SizedBox(height: 4),
            Text('${c['pergunta'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
            if ((c['resposta'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Resposta: ${c['resposta']}'),
            ],
            if ((c['nota'] ?? '').toString().isNotEmpty)
              Text('Nota: ${c['nota']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            Text(
              '${dataHoraLisboa(c['criado_em'])}'
              '${c['pego_por'] != null ? ' · tratada por ${c['pego_por']}' : ''}'
              '${c['passar_equipa'] == true ? ' · equipe avisada' : ''}',
              style: const TextStyle(fontSize: 11, color: Colors.black45),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (!fechada)
                FilledButton.icon(
                  onPressed: () => _responder(c),
                  icon: const Icon(Icons.reply),
                  label: const Text('Responder'),
                ),
              if (comAgente)
                OutlinedButton.icon(
                  onPressed: () => _devolver(c),
                  icon: const Icon(Icons.smart_toy_outlined),
                  label: const Text('Devolver ao robô'),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
