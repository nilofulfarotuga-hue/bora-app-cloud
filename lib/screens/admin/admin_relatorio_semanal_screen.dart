// PAINEL ADMIN (PT-BR) — Relatório semanal ao parceiro (missão
// parceiros-fidelidade-relatorio-2026-12-05, BLOCO A).
// Toda segunda às 9h (Lisboa) cada loja parceira com pelo menos 1 pedido entregue na
// semana anterior recebe o resumo (pedidos, vendas, acerto, prato mais vendido, hora mais
// forte e uma dica). Aqui o admin vê a última mensagem de cada loja, pré-visualiza,
// reenvia, manda um teste e liga/desliga por loja (auditado em admin_audit_log).
// Canal: email (Resend). O WhatsApp fica gravado no texto até haver canal de envio.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

class AdminRelatorioSemanalScreen extends StatefulWidget {
  const AdminRelatorioSemanalScreen({super.key});

  @override
  State<AdminRelatorioSemanalScreen> createState() =>
      _AdminRelatorioSemanalScreenState();
}

class _AdminRelatorioSemanalScreenState
    extends State<AdminRelatorioSemanalScreen> {
  final _sb = Supabase.instance.client;
  bool _carregando = true;
  String? _erro;
  bool _geralLigado = true;
  List<Map<String, dynamic>> _lojas = const [];
  final Set<String> _aCorrer = {};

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
      final r = await _sb.rpc('admin_relatorio_semanal_lojas');
      final m = r is Map ? Map<String, dynamic>.from(r) : const <String, dynamic>{};
      final lista = m['lojas'];
      setState(() {
        _geralLigado = m['geral_ligado'] != false;
        _lojas = [
          for (final x in (lista is List ? lista : const []))
            if (x is Map) Map<String, dynamic>.from(x),
        ];
        _carregando = false;
      });
    } catch (e) {
      setState(() {
        _erro = 'Não deu para carregar (o servidor ainda não tem o relatório?): $e';
        _carregando = false;
      });
    }
  }

  Future<void> _ligar(String id, bool v) async {
    try {
      await _sb.rpc('admin_relatorio_semanal_ligar',
          params: {'p_partner_id': id, 'p_ligado': v});
      await _carregar();
    } catch (e) {
      _aviso('Erro ao salvar: $e');
    }
  }

  Future<void> _correr(String id, String modo,
      {bool force = false, String? weekStart}) async {
    setState(() => _aCorrer.add(id));
    try {
      final r = await _sb.functions.invoke('partner-weekly-report', body: {
        'partner_id': id,
        'modo': modo,
        if (force) 'force': true,
        if (weekStart != null) 'week_start': weekStart,
      });
      final data = r.data is Map ? Map<String, dynamic>.from(r.data as Map) : {};
      final res = (data['resultados'] is List && (data['resultados'] as List).isNotEmpty)
          ? Map<String, dynamic>.from((data['resultados'] as List).first as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      if (modo == 'previa') {
        _mostrarTexto(res['assunto']?.toString() ?? 'Pré-visualização',
            '${res['texto'] ?? ''}\n\n— ${res['motivo'] ?? ''}');
      } else {
        _aviso('Resultado: ${res['estado'] ?? data['skipped'] ?? '—'}'
            '${res['motivo'] != null ? ' (${res['motivo']})' : ''}');
      }
      await _carregar();
    } catch (e) {
      _aviso('Erro: $e');
    } finally {
      if (mounted) setState(() => _aCorrer.remove(id));
    }
  }

  void _aviso(String t) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  void _mostrarTexto(String titulo, String texto) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(titulo),
        content: SingleChildScrollView(child: SelectableText(texto)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Fechar')),
        ],
      ),
    );
  }

  String _quando(Object? iso) {
    final d = DateTime.tryParse(iso?.toString() ?? '')?.toLocal();
    if (d == null) return '—';
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dd(d.day)}/${dd(d.month)} ${dd(d.hour)}:${dd(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Relatório semanal ao parceiro'),
        actions: [
          IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(24), child: Text(_erro!)))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'Envio automático: toda segunda às 9h (Lisboa), só para lojas com pelo menos '
                            '1 pedido entregue na semana anterior. Canal: e-mail (o WhatsApp ainda não tem '
                            'canal de envio). Interruptor geral (partner_weekly_report_enabled): '
                            '${_geralLigado ? 'LIGADO' : 'DESLIGADO'}.',
                          ),
                        ),
                      ),
                      for (final l in _lojas) _cartaoLoja(l),
                      if (_lojas.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Nenhuma loja parceira aprovada.'),
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _cartaoLoja(Map<String, dynamic> l) {
    final id = (l['partner_id'] ?? '').toString();
    final u = l['ultima'] is Map ? Map<String, dynamic>.from(l['ultima'] as Map) : null;
    final ocupado = _aCorrer.contains(id);
    return Card(
      key: Key('relatorio_loja_$id'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${l['nome'] ?? id}  ·  ${l['idioma'] == 'en' ? 'inglês' : 'português'}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Switch(
                  value: l['ligado'] != false,
                  onChanged: (v) => _ligar(id, v),
                ),
              ],
            ),
            Text('E-mail: ${l['email'] ?? '—'}   WhatsApp: ${l['whatsapp'] ?? '—'}',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Text(
              u == null
                  ? 'Ainda sem mensagens.'
                  : 'Última: ${u['estado']} (${u['modo']}) em ${_quando(u['quando'])}'
                      ' · semana ${u['semana'] ?? ''}'
                      '${u['motivo'] != null ? ' · ${u['motivo']}' : ''}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            Wrap(
              spacing: 4,
              children: [
                if (u != null)
                  TextButton(
                    onPressed: () => _mostrarTexto(
                        (u['assunto'] ?? 'Mensagem').toString(),
                        (u['texto'] ?? '').toString()),
                    child: const Text('Ver mensagem'),
                  ),
                TextButton(
                  onPressed: ocupado ? null : () => _correr(id, 'previa'),
                  child: const Text('Pré-visualizar'),
                ),
                TextButton(
                  onPressed: ocupado ? null : () => _correr(id, 'teste'),
                  child: const Text('Enviar teste ao admin'),
                ),
                TextButton(
                  onPressed: ocupado
                      ? null
                      : () => _correr(id, 'envio',
                          force: true, weekStart: u?['week_start']?.toString()),
                  child: const Text('Reenviar à loja'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
