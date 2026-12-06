// nota-90 B16 (06/12/2026) · Painel admin (PT-BR): "Saúde das lojas".
// As lojas com pedidos, PIOR primeiro, pela nota de saúde (0 a 100) da RPC
// `admin_lojas_saude`. Aqui o admin liga/desliga a página "Saúde da loja" na
// app do parceiro (platform_settings.feature_saude_loja, nasce DESLIGADO),
// escolhe o período (7 ou 30 dias), vê o detalhe de cada loja e exporta CSV.
// Só leitura: nada aqui mexe em pedidos ou dinheiro.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/saude_loja.dart';
import '../../services/admin_export_service.dart';
import '../../services/interruptores_app.dart';
import '../../services/saude_loja_service.dart';
import '_admin_rpc_errors.dart';

typedef CarregarLojasSaude = Future<List<LojaSaudeAdmin>> Function(int dias);

String _eur(num v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';
String _min(double? v) => v == null ? '—' : '${v.toStringAsFixed(1).replaceAll('.', ',')} min';

/// Cor da nota: verde a partir de 80, amarelo de 60 a 79, vermelho abaixo.
Color corDaNotaSaude(int? nota) {
  if (nota == null) return AppColors.textSecondary;
  if (nota >= 80) return AppColors.success;
  if (nota >= 60) return AppColors.warning;
  return AppColors.error;
}

/// O CSV da lista do admin (separador ';', vírgula decimal).
String lojasSaudeParaCsv(List<LojaSaudeAdmin> lojas, int dias) {
  String d(num? v, [int c = 2]) => v == null ? '' : v.toStringAsFixed(c).replaceAll('.', ',');
  final linhas = <String>[
    AdminExportService.linhaCsv(['Saúde das lojas — últimos $dias dias (pior primeiro)']),
    AdminExportService.linhaCsv([
      'Loja', 'ID', 'Nota (0-100)', 'Pedidos', 'Pedidos período anterior',
      'Entregues', 'Cancelados', 'Taxa de cancelamento (%)', 'Faturação (€)',
      'Ticket médio (€)', 'Aceitação (min)', 'Preparação (min)', 'Avaliação média',
    ]),
    for (final l in lojas)
      AdminExportService.linhaCsv([
        l.nome, l.id, l.nota ?? '', l.pedidos, l.pedidosAnterior, l.entregues,
        l.cancelados, d(l.taxaCancelamento * 100, 1), d(l.faturacao), d(l.ticketMedio),
        d(l.aceitacaoMin, 1), d(l.preparacaoMin, 1), d(l.avaliacaoMedia),
      ]),
  ];
  return '${linhas.join('\r\n')}\r\n';
}

class AdminSaudeLojasScreen extends StatefulWidget {
  const AdminSaudeLojasScreen({super.key, this.carregar, this.lerInterruptor});

  static const String settingKey = InterruptoresApp.saudeLoja;

  /// Só para testes: trocam a leitura do servidor.
  final CarregarLojasSaude? carregar;
  final Future<bool?> Function()? lerInterruptor;

  @override
  State<AdminSaudeLojasScreen> createState() => _AdminSaudeLojasScreenState();
}

class _AdminSaudeLojasScreenState extends State<AdminSaudeLojasScreen> {
  int _dias = 7;
  bool _loading = true;
  String? _erro;
  List<LojaSaudeAdmin> _lojas = const [];
  bool? _ligado; // null = a chave ainda não existe (migração por aplicar)
  bool _aGuardar = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<bool?> _lerInterruptor() async {
    if (widget.lerInterruptor != null) return widget.lerInterruptor!();
    final res = await Supabase.instance.client.rpc('admin_list_settings');
    if (res is List) {
      for (final s in res) {
        final m = (s as Map).cast<String, dynamic>();
        if (m['key'] == AdminSaudeLojasScreen.settingKey) {
          final v = m['value'];
          if (v is bool) return v;
          return '$v'.replaceAll('"', '').trim().toLowerCase() == 'true';
        }
      }
    }
    return null;
  }

  // Só a resposta do último pedido conta (trocar 7 → 30 → 7 depressa).
  int _pedido = 0;

  Future<void> _carregar() async {
    final pedido = ++_pedido;
    setState(() {
      _loading = true;
      _erro = null;
    });
    bool? ligado;
    try {
      ligado = await _lerInterruptor();
    } catch (e) {
      ligado = null;
    }
    List<LojaSaudeAdmin> lojas;
    String? erro;
    try {
      lojas = await (widget.carregar?.call(_dias) ?? SaudeLojaService.lojasAdmin(dias: _dias));
    } catch (e) {
      lojas = const [];
      erro = 'Não deu para ler as lojas: ${humanizeAdminRpcError(e)}';
    }
    if (!mounted || pedido != _pedido) return;
    setState(() {
      _ligado = ligado;
      _lojas = lojas;
      _erro = erro;
      _loading = false;
    });
  }

  Future<void> _mudar(bool ligar) async {
    setState(() => _aGuardar = true);
    try {
      await Supabase.instance.client.rpc('admin_update_setting', params: {
        'p_key': AdminSaudeLojasScreen.settingKey,
        'p_value': ligar,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ligar
              ? 'Página "Saúde da loja" LIGADA na app do parceiro (vale em até 2 minutos).'
              : 'Página "Saúde da loja" DESLIGADA na app do parceiro.')));
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não guardou: ${humanizeAdminRpcError(e)}')));
    } finally {
      if (mounted) setState(() => _aGuardar = false);
    }
  }

  Future<void> _exportar() => AdminExportService.instance.exportCsvText(
        filename: 'saude-lojas-${_dias}d.csv',
        csv: lojasSaudeParaCsv(_lojas, _dias),
        subject: 'Saúde das lojas',
      );

  void _detalhe(LojaSaudeAdmin l) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        shrinkWrap: true,
        children: [
          Text(l.nome, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          Text('Últimos $_dias dias · nota ${l.nota ?? '—'} de 100'),
          const Divider(),
          _linha('Pedidos (período anterior; sem checkouts de pagamento falhado nunca aceitos)',
              '${l.pedidos} (${l.pedidosAnterior})'),
          _linha('Entregues', '${l.entregues}'),
          _linha('Cancelados', '${l.cancelados} (${(l.taxaCancelamento * 100).toStringAsFixed(0)}%)'),
          _linha('Faturação (soma do subtotal dos entregues)', _eur(l.faturacao)),
          _linha('Ticket médio (valor médio por pedido)', _eur(l.ticketMedio)),
          _linha('Aceitação (do pedido até a loja aceitar)', _min(l.aceitacaoMin)),
          _linha('Preparação (da aceitação até a loja chamar o entregador; sem a espera dele)', _min(l.preparacaoMin)),
          _linha('Avaliação média', l.avaliacaoMedia == null ? '—' : l.avaliacaoMedia!.toStringAsFixed(2)),
        ],
      ),
    );
  }

  Widget _linha(String a, String b) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(a)),
          Text(b, style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saúde das lojas'),
        actions: [
          TextButton.icon(
            key: const Key('admin_saude_exportar'),
            onPressed: _lojas.isEmpty ? null : _exportar,
            icon: const Icon(Icons.download_outlined),
            label: const Text('Exportar CSV'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _carregar,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: SwitchListTile(
                key: const Key('admin_saude_interruptor'),
                title: const Text('Página "Saúde da loja" no app do parceiro'),
                subtitle: Text(_ligado == null
                    ? 'A chave feature_saude_loja ainda não existe em platform_settings (migração por aplicar). O app trata como DESLIGADO.'
                    : 'Interruptor feature_saude_loja (platform_settings). Desligado: o parceiro não vê a página; você continua vendo esta lista.'),
                value: _ligado ?? false,
                onChanged: (_ligado == null || _aGuardar) ? null : _mudar,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final d in const [7, 30])
                ChoiceChip(
                  key: Key('admin_saude_dias_$d'),
                  label: Text('Últimos $d dias'),
                  selected: _dias == d,
                  onSelected: (_) {
                    if (_dias == d) return;
                    _dias = d;
                    _carregar();
                  },
                ),
            ]),
            const SizedBox(height: 8),
            const Text(
              'Nota de saúde (0 a 100): começa em 100 e perde pontos por cancelamentos '
              '(50 × a taxa), pela aceitação acima de 5 min (até 20), pela avaliação abaixo '
              'de 4,5 (até 20) e pela queda de pedidos face ao período anterior (até 10). '
              'Pedidos de teste não contam.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
            else if (_erro != null)
              Text(_erro!, key: const Key('admin_saude_erro'))
            else if (_lojas.isEmpty)
              const Text('Nenhuma loja com pedidos neste período.', key: Key('admin_saude_vazio'))
            else
              for (final l in _lojas)
                Card(
                  child: ListTile(
                    key: Key('admin_saude_loja_${l.id}'),
                    leading: CircleAvatar(
                      backgroundColor: corDaNotaSaude(l.nota).withValues(alpha: 0.15),
                      child: Text('${l.nota ?? '—'}',
                          style: TextStyle(color: corDaNotaSaude(l.nota), fontWeight: FontWeight.w800)),
                    ),
                    title: Text(l.nome),
                    subtitle: Text(
                        '${l.pedidos} pedidos · ${l.cancelados} cancelados · ${_eur(l.faturacao)} · aceitação ${_min(l.aceitacaoMin)}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _detalhe(l),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
