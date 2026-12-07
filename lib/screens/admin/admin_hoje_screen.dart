import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// nota-90 B41 (06/12/2026) — ecrã "Hoje" do painel admin (PT-BR): os 5
/// números do dia, só de leitura.
///
/// Lê o RPC que já existe, `admin_dashboard_metrics_v2` (o mesmo do início do
/// painel), que conta em hora de Lisboa e deixa a demonstração de fora (skill
/// `painel-admin-limpo`, regras 1 e 2). Nada se calcula aqui com
/// `DateTime.now()`: o rótulo do dia ("06/12") também vem do servidor.
class AdminHojeScreen extends StatefulWidget {
  const AdminHojeScreen({super.key});

  @override
  State<AdminHojeScreen> createState() => _AdminHojeScreenState();
}

class _AdminHojeScreenState extends State<AdminHojeScreen> {
  late Future<Map<String, dynamic>> _futuro = _carregar();

  Future<Map<String, dynamic>> _carregar() async {
    final r = await Supabase.instance.client.rpc('admin_dashboard_metrics_v2');
    if (r is Map) return Map<String, dynamic>.from(r);
    throw StateError('Resposta inesperada: ${r.runtimeType}');
  }

  Future<void> _atualizar() async {
    setState(() => _futuro = _carregar());
    try {
      await _futuro;
    } catch (_) {/* o FutureBuilder mostra o erro */}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: 'Hoje', actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Atualizar',
          onPressed: _atualizar,
        ),
      ]),
      body: RefreshIndicator(
        onRefresh: _atualizar,
        child: FutureBuilder<Map<String, dynamic>>(
          future: _futuro,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(padding: const EdgeInsets.all(24), children: [
                const Icon(Icons.error_outline, size: 40, color: AppColors.error),
                const SizedBox(height: 8),
                Text('Não deu para carregar os números de hoje:\n${snap.error}',
                    textAlign: TextAlign.center),
              ]);
            }
            return ListView(padding: const EdgeInsets.all(16), children: [
              AdminHojeNumeros(metrics: snap.data ?? const {}),
            ]);
          },
        ),
      ),
    );
  }
}

/// Um dos 5 números do dia.
class AdminHojeNumero {
  const AdminHojeNumero(this.chave, this.rotulo, this.valor, this.icone);

  final String chave;
  final String rotulo;
  final String valor;
  final IconData icone;
}

/// Os 5 números a partir do JSON de `admin_dashboard_metrics_v2` (puro, para
/// testar sem servidor). Valor em falta conta como zero e aparece.
List<AdminHojeNumero> adminHojeNumeros(Map<String, dynamic> m) {
  final e = _mapa(m['entregas']);
  final receita = _mapa(_mapa(m['dinheiro'])['receita_hoje']);
  return [
    AdminHojeNumero('pedidos_hoje', 'Pedidos hoje', '${_inteiro(e['hoje'])}',
        Icons.receipt_long),
    AdminHojeNumero('em_curso', 'Em curso agora', '${_inteiro(e['em_curso'])}',
        Icons.delivery_dining),
    AdminHojeNumero('atrasados', 'Atrasados', '${_inteiro(e['atrasados'])}',
        Icons.timer_outlined),
    AdminHojeNumero('entregues', 'Entregues hoje',
        '${_inteiro(e['entregues_hoje'])}', Icons.check_circle_outline),
    AdminHojeNumero('receita_hoje', 'Receita do Bora hoje',
        _euros(_inteiro(receita['total_cents'])), Icons.euro),
  ];
}

/// Desenho dos 5 números (widget puro).
class AdminHojeNumeros extends StatelessWidget {
  const AdminHojeNumeros({super.key, required this.metrics});

  final Map<String, dynamic> metrics;

  @override
  Widget build(BuildContext context) {
    final rotuloDia = _mapa(metrics['hoje'])['label']?.toString() ?? '';
    final numeros = adminHojeNumeros(metrics);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        rotuloDia.isEmpty ? 'Hoje' : 'Hoje · $rotuloDia',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      const Text(
        'Hora de Lisboa · sem pedidos nem contas de demonstração · só leitura',
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 12),
      for (final n in numeros)
        Card(
          key: ValueKey('hoje_${n.chave}'),
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg)),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.primary.withValues(alpha: 0.12),
              child: Icon(n.icone, color: AppColors.primary),
            ),
            title: Text(n.rotulo,
                style: const TextStyle(color: AppColors.textSecondary)),
            trailing: Text(n.valor,
                style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w800)),
          ),
        ),
    ]);
  }
}

Map<String, dynamic> _mapa(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

int _inteiro(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

String _euros(int cents) =>
    '${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} €';
