import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../services/auth_admin_service.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Robôs de preços (PT-BR) — missão robo-precos-2026-12-21, ordem do Danilo de 21/12 09:32 e 09:34.
///
/// Um quadro só para todos os robôs que leem preços nas plataformas: farmácias (Glovo), McDonald's e
/// Burger King (Glovo), Continente e Auchan (Glovo) e Intermarché (Uber, lido pelo PC). Por loja:
/// última leitura boa, quantos leu, quantos subiram, quantos estão por confirmar e o erro. Botões:
/// ligar/desligar, ensaio (só conta, não grava) e atualizar agora.
///
/// Regra única (não-parceiros): o preço base é o maior valor cujo ×1,15 não passa o preço da
/// plataforma; o robô nunca baixa, só sobe; subida acima de 50% fica por confirmar.
/// Fonte: RPCs `admin_robos_precos_estado`, `admin_robos_precos_ligar` e `admin_robos_precos_agora`.
class AdminRobosPrecosScreen extends StatefulWidget {
  const AdminRobosPrecosScreen({super.key, this.carregar});

  /// Para testes: substitui a leitura do servidor.
  final Future<List<Map<String, dynamic>>> Function()? carregar;

  @override
  State<AdminRobosPrecosScreen> createState() => _AdminRobosPrecosScreenState();
}

class _AdminRobosPrecosScreenState extends State<AdminRobosPrecosScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  bool _ocupado = false;

  Future<List<Map<String, dynamic>>> _load() async {
    if (widget.carregar != null) return widget.carregar!();
    final res = await Supabase.instance.client.rpc('admin_robos_precos_estado');
    if (res is List) {
      return [for (final r in res) if (r is Map) Map<String, dynamic>.from(r)];
    }
    return const [];
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  void _aviso(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _rpc(String nome, Map<String, dynamic> params, String ok) async {
    setState(() => _ocupado = true);
    try {
      final r = await Supabase.instance.client.rpc(nome, params: params);
      _aviso(r is String && r.isNotEmpty ? r : ok);
    } catch (e) {
      _aviso('Erro: $e');
    }
    if (mounted) setState(() => _ocupado = false);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.carregar == null && !AuthAdminService.isAdmin()) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        appBar: BoraScreenAppBar(title: 'Robôs de preços'),
        body: Center(child: Text('Acesso negado.')),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Robôs de preços',
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh)],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('Não foi possível ler os robôs: ${snap.error}', style: const TextStyle(color: AppColors.error)),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: _refresh, child: const Text('Tentar de novo')),
                ],
              );
            }
            final lojas = snap.data ?? const [];
            return ListView(
              padding: const EdgeInsets.all(12),
              children: [
                const Text(
                  'Os robôs leem o preço na Glovo (Continente, Auchan, McDonald\'s, Burger King, farmácias) '
                  'ou na Uber (Intermarché, lido pelo PC). Nas lojas não-parceiras o preço base passa a ser o '
                  'maior valor que, com os 15%, não fica acima da plataforma. Nunca baixa: só sobe. Subida acima '
                  'de 50% fica por confirmar. A primeira leitura de cada loja é ENSAIO: só conta, não grava. '
                  'Leitura vazia ou com todas as páginas falhando = erro e aviso no Telegram.',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                if (lojas.isEmpty) const Text('Nenhum robô configurado.'),
                for (final l in lojas)
                  RoboPrecosLojaCard(
                    loja: l,
                    ocupado: _ocupado,
                    onLigar: (v) => _rpc('admin_robos_precos_ligar', {'p_loja': l['loja'], 'p_campo': 'ligado', 'p_valor': v},
                        v ? 'Robô ligado.' : 'Robô desligado: não lê mais até ligar de novo.'),
                    onEnsaio: (v) => _rpc('admin_robos_precos_ligar', {'p_loja': l['loja'], 'p_campo': 'ensaio', 'p_valor': v},
                        v ? 'Modo ensaio: a próxima leitura só conta.' : 'Modo a sério: a próxima leitura grava as subidas.'),
                    onAgora: () => _rpc('admin_robos_precos_agora', {'p_loja': l['loja']},
                        'Leitura começou. Puxe para atualizar daqui a uns minutos.'),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Uma loja: saúde, última leitura e os botões.
class RoboPrecosLojaCard extends StatelessWidget {
  const RoboPrecosLojaCard({
    super.key,
    required this.loja,
    required this.ocupado,
    required this.onLigar,
    required this.onEnsaio,
    required this.onAgora,
  });

  final Map<String, dynamic> loja;
  final bool ocupado;
  final ValueChanged<bool> onLigar;
  final ValueChanged<bool> onEnsaio;
  final VoidCallback onAgora;

  static const _aLer = {'a_correr', 'em_curso', 'a_ler'};

  @override
  Widget build(BuildContext context) {
    final id = '${loja['loja']}';
    final ligado = loja['ligado'] == true;
    final ensaio = loja['ensaio'] == true;
    final uber = loja['fonte'] == 'uber';
    final saude = (loja['saude'] as Map?)?.cast<String, dynamic>();
    final u = (loja['ultima'] as Map?)?.cast<String, dynamic>();
    final estado = '${u?['estado'] ?? ''}';
    final lendo = _aLer.contains(estado);
    final comErro = saude?['estado'] == 'erro' || estado == 'erro' || estado == 'abortada';
    String n(Object? v) => v == null ? '—' : '$v';
    String pct(Object? v) => v == null ? '—' : '${'$v'.replaceAll('.', ',')}%';
    final fonte = uber ? 'Uber (lido pelo Chrome do PC)' : 'Glovo';

    return Card(
      key: Key('robo_precos_$id'),
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
        side: BorderSide(color: comErro ? AppColors.error : (ensaio ? Colors.orange : AppColors.primary)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${loja['nome']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                ),
                if (ensaio)
                  const Chip(label: Text('ENSAIO'), visualDensity: VisualDensity.compact),
                if (comErro)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.error_outline, color: AppColors.error),
                  ),
              ],
            ),
            Text('Fonte: $fonte', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 6),
            Text('Última leitura boa: ${loja['ultima_boa'] == null ? 'nenhuma' : dataHoraLisboa(loja['ultima_boa'])}'),
            if (u == null)
              const Text('Ainda não houve leituras.')
            else ...[
              Text('Última leitura: ${_estadoPt(estado)}${u['ensaio'] == true ? ' (ensaio, nada gravado)' : ''} — '
                  '${dataHoraLisboa(u['terminada_em'] ?? u['iniciada_em'])}'),
              Text('Lidos ${n(u['lidos'])} · ligados ${n(u['ligados'])} · '
                  '${u['ensaio'] == true ? 'subiriam' : 'subiram'} ${n(u['subiram'])} '
                  '(média ${pct(u['media_subida'])}, máximo ${pct(u['max_subida'])}) · '
                  'por confirmar ${n(u['por_confirmar'])}'),
              if ((u['erro'] ?? '').toString().isNotEmpty)
                Text('Erro: ${u['erro']}', style: const TextStyle(color: AppColors.error)),
            ],
            if (saude?['estado'] == 'erro' && (saude?['motivo'] ?? '').toString().isNotEmpty)
              Text('Alarme: ${saude!['motivo']}', style: const TextStyle(color: AppColors.error)),
            const SizedBox(height: 4),
            SwitchListTile(
              key: Key('robo_precos_ligado_$id'),
              contentPadding: EdgeInsets.zero,
              title: Text(ligado ? 'Ligado' : 'Desligado'),
              value: ligado,
              onChanged: ocupado ? null : onLigar,
            ),
            SwitchListTile(
              key: Key('robo_precos_ensaio_$id'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Ensaio (só conta, não grava)'),
              value: ensaio,
              onChanged: ocupado ? null : onEnsaio,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: Key('robo_precos_agora_$id'),
                onPressed: (ocupado || !ligado || lendo) ? null : onAgora,
                icon: const Icon(Icons.sync),
                label: Text(lendo ? 'Lendo…' : 'Atualizar agora'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _estadoPt(String e) => switch (e) {
        'ok' => 'certa',
        'parcial' => 'parcial (a plataforma mostra menos produtos)',
        'ensaio' => 'ensaio',
        'erro' => 'com erro',
        'abortada' => 'abortada',
        'a_correr' || 'em_curso' || 'a_ler' => 'a ler agora',
        _ => e,
      };
}
