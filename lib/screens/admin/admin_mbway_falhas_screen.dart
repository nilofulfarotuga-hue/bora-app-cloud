// MB WAY: falhas por dia (05/12/2026, missão nota-90, achado-9) — painel admin, PT-BR.
//
// O alerta `mbway_falhas_dia` (caixa do painel e Telegram) apontava para
// '/admin/mbway-falhas', que não existia: tocar no aviso não levava a lado
// nenhum. Este ecrã mostra, dia a dia, quantos pagamentos MB WAY houve,
// quantos entraram, quantos falharam e quantos clientes ficaram sem conseguir
// pagar. Fonte: RPC `mbway_falhas_por_dia(p_dias)` (só admin).
//
// Só leitura: nada aqui cobra, devolve ou muda valores. O limite do alerta
// muda-se em "Configurações da plataforma" (as 3 chaves `mbway_alerta_falha_*`).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import 'admin_platform_settings_screen.dart';

/// '2026-12-03' → '03/12'. Texto que não seja uma data volta como veio.
String mbwayDiaPtBr(Object? dia) {
  final s = (dia ?? '').toString();
  final d = DateTime.tryParse(s);
  if (d == null) return s.isEmpty ? '—' : s;
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(d.day)}/${dois(d.month)}';
}

int _inteiro(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// A frase do topo: o total do período, em português simples.
String mbwayResumoFalhas(List<Map<String, dynamic>> dias) {
  if (dias.isEmpty) return 'Nenhum pagamento MB WAY neste período.';
  var tentativas = 0, pagas = 0, falhadas = 0, semPagar = 0;
  for (final d in dias) {
    tentativas += _inteiro(d['tentativas']);
    pagas += _inteiro(d['pagas']);
    falhadas += _inteiro(d['falhadas']);
    semPagar += _inteiro(d['clientes_sem_pagar']);
  }
  final pct = tentativas == 0 ? 0.0 : 100.0 * falhadas / tentativas;
  final pctTxt = pct.toStringAsFixed(1).replaceAll('.', ',');
  final fim = semPagar == 0
      ? 'Todos os clientes acabaram conseguindo pagar.'
      : semPagar == 1
          ? '1 cliente ficou sem conseguir pagar.'
          : '$semPagar clientes ficaram sem conseguir pagar.';
  return '$tentativas pagamentos MB WAY em ${dias.length} dia(s): $pagas entraram, '
      '$falhadas falharam ($pctTxt%). $fim';
}

/// O que cada definição do alerta quer dizer, com o valor atual.
String mbwayTextoDefinicao(String chave, Object? valor) {
  switch (chave) {
    case 'mbway_alerta_falha_ativo':
      return valor == false || '$valor' == 'false' ? 'Alerta desligado' : 'Alerta ligado';
    case 'mbway_alerta_falha_pct':
      return 'Avisa acima de ${valor ?? 15}% de falhas no dia';
    case 'mbway_alerta_falha_min_tentativas':
      return 'Só conta a partir de ${valor ?? 3} pagamentos no dia (ou 2 falhas)';
    default:
      return '$chave: $valor';
  }
}

class AdminMbwayFalhasScreen extends StatefulWidget {
  const AdminMbwayFalhasScreen({super.key, this.carregar, this.carregarDefinicoes});

  /// Para testes: troca a chamada ao servidor.
  final Future<List<Map<String, dynamic>>> Function(int dias)? carregar;
  final Future<Map<String, dynamic>> Function()? carregarDefinicoes;

  @override
  State<AdminMbwayFalhasScreen> createState() => _AdminMbwayFalhasScreenState();
}

class _AdminMbwayFalhasScreenState extends State<AdminMbwayFalhasScreen> {
  int _dias = 14;
  late Future<List<Map<String, dynamic>>> _future;
  Map<String, dynamic> _definicoes = const {};

  @override
  void initState() {
    super.initState();
    _future = _load();
    _loadDefinicoes();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final carregar = widget.carregar;
    if (carregar != null) return carregar(_dias);
    final rows = await Supabase.instance.client.rpc('mbway_falhas_por_dia', params: {'p_dias': _dias});
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<void> _loadDefinicoes() async {
    try {
      final Map<String, dynamic> mapa;
      final carregar = widget.carregarDefinicoes;
      if (carregar != null) {
        mapa = await carregar();
      } else {
        final rows = await Supabase.instance.client
            .from('platform_settings')
            .select('key, value')
            .inFilter('key', kChavesAlertaMbway);
        mapa = {for (final r in (rows as List)) (r as Map)['key'] as String: r['value']};
      }
      if (mounted) setState(() => _definicoes = mapa);
    } catch (_) {
      // Sem as definições o ecrã mostra os padrões; a lista dos dias é o que importa.
    }
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    _loadDefinicoes();
    try {
      await _future;
    } catch (_) {
      // O erro aparece no próprio ecrã (FutureBuilder).
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'MB WAY: falhas por dia',
        actions: [
          PopupMenuButton<int>(
            tooltip: 'Período',
            icon: const Icon(Icons.timer_outlined),
            initialValue: _dias,
            onSelected: (v) {
              setState(() => _dias = v);
              _refresh();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 7, child: Text('Últimos 7 dias')),
              PopupMenuItem(value: 14, child: Text('Últimos 14 dias')),
              PopupMenuItem(value: 30, child: Text('Últimos 30 dias')),
              PopupMenuItem(value: 60, child: Text('Últimos 60 dias')),
            ],
          ),
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: _refresh),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 60),
                  const Icon(Icons.error_outline, size: 44, color: AppColors.error),
                  const SizedBox(height: 12),
                  Text('Erro ao carregar: ${snap.error}', textAlign: TextAlign.center),
                ],
              );
            }
            final dias = snap.data ?? const <Map<String, dynamic>>[];
            return ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Container(
                  key: const Key('mbway_falhas_resumo'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(Radii.lg),
                  ),
                  child: Text(
                    '${mbwayResumoFalhas(dias)}\n'
                    'Pedidos de teste ficam de fora. Nada aqui cobra nem devolve dinheiro.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Quando o alerta toca',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                        const SizedBox(height: 4),
                        for (final chave in kChavesAlertaMbway)
                          Text('• ${mbwayTextoDefinicao(chave, _definicoes[chave])}',
                              style: const TextStyle(fontSize: 12.5)),
                        const Text('• Dia fechado com cliente sem conseguir pagar: avisa sempre',
                            style: TextStyle(fontSize: 12.5)),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: const Key('mbway_falhas_ajustar'),
                            icon: const Icon(Icons.tune, size: 18),
                            label: const Text('Ajustar nas Configurações da plataforma'),
                            onPressed: () => Navigator.of(context)
                                .push(MaterialPageRoute<void>(builder: (_) => const AdminPlatformSettingsScreen()))
                                .then((_) => _loadDefinicoes()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (dias.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 60),
                    child: Center(
                      child: Text('Sem pagamentos MB WAY neste período.',
                          style: TextStyle(color: AppColors.textSecondary)),
                    ),
                  ),
                for (final d in dias) ...[_Dia(row: d), const SizedBox(height: 8)],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Dia extends StatelessWidget {
  const _Dia({required this.row});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final tentativas = _inteiro(row['tentativas']);
    final pagas = _inteiro(row['pagas']);
    final falhadas = _inteiro(row['falhadas']);
    final semPagar = _inteiro(row['clientes_sem_pagar']);
    final taxa = row['taxa_pct'] is num ? (row['taxa_pct'] as num).toDouble() : 0.0;
    final taxaTxt = taxa.toStringAsFixed(1).replaceAll('.', ',');
    final cor = semPagar > 0
        ? AppColors.error
        : falhadas > 0
            ? Colors.amber.shade800
            : AppColors.primary;
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(mbwayDiaPtBr(row['dia']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                const Spacer(),
                Text('$taxaTxt% de falhas', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: cor)),
              ],
            ),
            const SizedBox(height: 4),
            Text('$tentativas pagamento(s): $pagas entraram, $falhadas falharam',
                style: const TextStyle(fontSize: 12.5)),
            if (falhadas > 0) ...[
              const SizedBox(height: 4),
              Text(
                semPagar == 0
                    ? 'Quem falhou acabou conseguindo pagar no mesmo dia.'
                    : semPagar == 1
                        ? '1 cliente ficou sem conseguir pagar.'
                        : '$semPagar clientes ficaram sem conseguir pagar.',
                style: TextStyle(fontSize: 12, color: semPagar > 0 ? AppColors.error : AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
