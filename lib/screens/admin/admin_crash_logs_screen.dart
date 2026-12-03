// Paridade 3 plataformas (2026-09-21) — quadro "Erros da app (crashes)".
//
// Lê `debug_crash_logs` (a tabela onde o `_logCrashToSupabase` do main.dart
// grava cada erro não tratado da app). Até hoje não havia ecrã nenhum: 511
// linhas (288 Android + 223 "iOS") só se viam por SQL, e nas de iPhone
// nenhuma trazia versão nem modelo — impossível dizer a que build pertencia
// um crash. A migration 20260921190000 deu à tabela a policy de leitura
// só-admin (`is_admin()`), igual à de `notification_failures`.
//
// O que se vê: filtro por plataforma (Android / iPhone / Web / todas) e por
// janela, contagem por plataforma no topo, e por linha: erro, data, versão da
// app, modelo, sistema, rota. Toque abre o erro inteiro com o stack trace,
// seleccionável para copiar.
//
// 03/12/2026 (app-leve-sem-fechar, Bloco 1): separador "Fechos da app (saída
// inesperada)". Quando o Android mata a app por falta de memória não há erro
// do Dart; a app passou a ler no arranque o motivo que o sistema guardou
// (ApplicationExitInfo, Android 11+) ou, no iPhone/Android antigo, a perceber
// que morreu com o ecrã aberto. Essas linhas têm screen = 'saida_app' e o
// motivo/memória em `extra`. Aqui agrupam-se por telemóvel e motivo.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../utils/hora_lisboa_ext.dart';

class AdminCrashLogsScreen extends StatefulWidget {
  const AdminCrashLogsScreen({super.key});

  @override
  State<AdminCrashLogsScreen> createState() => _AdminCrashLogsScreenState();
}

class _AdminCrashLogsScreenState extends State<AdminCrashLogsScreen> {
  /// Janela por defeito: 7 dias. Crashes são raros o suficiente para 24h
  /// aparecer quase sempre vazio e esconder um problema de ontem.
  int _hours = 24 * 7;

  /// null = todas as plataformas.
  String? _platform;

  /// false = erros (crashes); true = fechos da app (saída inesperada).
  bool _verFechos = false;

  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    var query = Supabase.instance.client.from('debug_crash_logs').select(
        'id, created_at, screen, route, error_message, stack_trace, platform, '
        'app_version, device_model, android_version, gms_status, user_id, extra');
    if (_hours > 0) {
      final since = DateTime.now()
          .toUtc()
          .subtract(Duration(hours: _hours))
          .toIso8601String();
      query = query.gte('created_at', since);
    }
    if (_platform != null) {
      query = query.eq('platform', _platform!);
    }
    query = _verFechos
        ? query.eq('screen', 'saida_app')
        : query.or('screen.is.null,screen.neq.saida_app');
    final rows = await query
        .order('created_at', ascending: false)
        .limit(_verFechos ? 1000 : 300);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  void _setPlatform(String? p) {
    setState(() => _platform = p);
    _refresh();
  }

  void _setVerFechos(bool v) {
    if (v == _verFechos) return;
    setState(() => _verFechos = v);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Erros da app (crashes)',
        actions: [
          PopupMenuButton<int>(
            tooltip: 'Janela',
            icon: const Icon(Icons.timer_outlined),
            initialValue: _hours,
            onSelected: (v) {
              setState(() => _hours = v);
              _refresh();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 24, child: Text('Últimas 24h')),
              PopupMenuItem(value: 24 * 7, child: Text('Últimos 7 dias')),
              PopupMenuItem(value: 24 * 30, child: Text('Últimos 30 dias')),
              PopupMenuItem(value: 0, child: Text('Tudo')),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar',
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                    value: false,
                    icon: Icon(Icons.bug_report_outlined),
                    label: Text('Erros')),
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.power_settings_new),
                    label: Text('Fechos da app (saída inesperada)')),
              ],
              selected: {_verFechos},
              onSelectionChanged: (s) => _setVerFechos(s.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chip('Todas', null),
                  _chip('Android', 'android'),
                  _chip('iPhone', 'ios'),
                  _chip('Web', 'web'),
                ],
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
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
                        const Icon(Icons.error_outline,
                            size: 44, color: AppColors.error),
                        const SizedBox(height: 12),
                        Text('Erro ao carregar: ${snap.error}',
                            textAlign: TextAlign.center),
                      ],
                    );
                  }
                  final rows = snap.data ?? const [];
                  if (_verFechos) return _FechosAgrupados(rows: rows);
                  if (rows.isEmpty) {
                    return ListView(
                      children: [
                        const SizedBox(height: 100),
                        Icon(Icons.check_circle_outline,
                            size: 44,
                            color: AppColors.primary.withValues(alpha: 0.5)),
                        const SizedBox(height: 12),
                        const Center(
                          child: Text(
                            'Nenhum erro registrado neste período. 👍',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ),
                      ],
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: rows.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      if (i == 0) return _Resumo(rows: rows, hours: _hours);
                      return _CrashCard(row: rows[i - 1]);
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, String? value) {
    final selected = _platform == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => _setPlatform(value),
        selectedColor: AppColors.primary.withValues(alpha: 0.18),
      ),
    );
  }
}

/// Contagem por plataforma dentro do que foi carregado (até 300 linhas).
class _Resumo extends StatelessWidget {
  const _Resumo({required this.rows, required this.hours});
  final List<Map<String, dynamic>> rows;
  final int hours;

  @override
  Widget build(BuildContext context) {
    final porPlataforma = <String, int>{};
    var semVersao = 0;
    for (final r in rows) {
      final p = (r['platform'] as String?) ?? '?';
      porPlataforma[p] = (porPlataforma[p] ?? 0) + 1;
      if ((r['app_version'] as String?)?.isNotEmpty != true) semVersao++;
    }
    final partes = porPlataforma.entries
        .map((e) => '${_nomePlataforma(e.key)} ${e.value}')
        .join(' · ');
    final janela = hours == 0
        ? 'tudo'
        : hours <= 24
            ? 'últimas 24h'
            : 'últimos ${hours ~/ 24} dias';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${rows.length} erro(s) · $janela'
              '${rows.length >= 300 ? ' (mostrando os 300 mais recentes)' : ''}',
              style: const TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 13.5)),
          const SizedBox(height: 4),
          Text(partes,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
          if (semVersao > 0) ...[
            const SizedBox(height: 4),
            Text(
              '$semVersao sem versão da app (builds anteriores a 21/09/2026 '
              'não a enviavam no iPhone nem na web).',
              style: const TextStyle(fontSize: 11, color: AppColors.textSubtle),
            ),
          ],
        ],
      ),
    );
  }
}

class _CrashCard extends StatelessWidget {
  const _CrashCard({required this.row});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final platform = (row['platform'] as String?) ?? '?';
    final erro = ((row['error_message'] as String?) ?? 'sem mensagem').trim();
    final resumo = erro.split('\n').first;
    final versao = (row['app_version'] as String?) ?? '—';
    final modelo = (row['device_model'] as String?) ?? '—';
    final sistema = (row['android_version'] as String?) ?? '—';
    final rota = (row['route'] as String?) ?? (row['screen'] as String?) ?? '—';
    final created = _fmtDateTime(row['created_at']);

    return Card(
      elevation: 1,
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.lg),
        onTap: () => _abrirDetalhe(context),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _BadgePlataforma(platform),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(rota,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                  Text(created,
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textSubtle)),
                ],
              ),
              const SizedBox(height: 6),
              Text(resumo,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12.5, color: AppColors.textPrimary)),
              const SizedBox(height: 6),
              Text('versão $versao · $modelo · $sistema',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }

  void _abrirDetalhe(BuildContext context) {
    final erro = (row['error_message'] as String?) ?? '';
    final stack = (row['stack_trace'] as String?) ?? '';
    final linhas = <String>[
      'Plataforma: ${_nomePlataforma((row['platform'] as String?) ?? '?')}',
      'Versão: ${row['app_version'] ?? '—'}',
      'Aparelho: ${row['device_model'] ?? '—'}',
      'Sistema: ${row['android_version'] ?? '—'}',
      'Rota: ${row['route'] ?? '—'} · Ecrã: ${row['screen'] ?? '—'}',
      'Push (GMS): ${row['gms_status'] ?? '—'}',
      'Utilizador: ${row['user_id'] ?? '—'}',
      'Quando: ${_fmtDateTime(row['created_at'])}',
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Detalhe do erro'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: SelectableText(
              '${linhas.join('\n')}\n\n$erro\n\n$stack',
              style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }
}

class _BadgePlataforma extends StatelessWidget {
  const _BadgePlataforma(this.platform);
  final String platform;

  @override
  Widget build(BuildContext context) {
    final (cor, icone) = switch (platform) {
      'android' => (Colors.green.shade700, Icons.android),
      'ios' => (Colors.grey.shade800, Icons.phone_iphone),
      'web' => (Colors.blue.shade700, Icons.language),
      _ => (AppColors.textSubtle, Icons.help_outline),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 13, color: cor),
          const SizedBox(width: 3),
          Text(_nomePlataforma(platform),
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: cor)),
        ],
      ),
    );
  }
}

String _nomePlataforma(String p) => switch (p) {
      'android' => 'Android',
      'ios' => 'iPhone',
      'web' => 'Web',
      _ => p,
    };

String _fmtDateTime(dynamic iso) {
  if (iso == null) return '—';
  final d = DateTime.tryParse(iso.toString());
  if (d == null) return iso.toString();
  final l = d.toLisboa();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
}

/// Fechos da app agrupados por telemóvel e motivo (mais frequentes primeiro).
class _FechosAgrupados extends StatelessWidget {
  const _FechosAgrupados({required this.rows});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 100),
          Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Nenhum fecho inesperado registrado neste período.\n'
                'Só aparecem fechos de apps com a versão de 03/12/2026 ou mais nova.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ),
        ],
      );
    }
    final grupos = agruparFechos(rows);
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: grupos.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            child: Text(
              '${rows.length} fecho(s) em ${grupos.length} grupo(s) '
              '(telemóvel + motivo). Toque num grupo para ver cada vez.',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          );
        }
        final g = grupos[i - 1];
        final media = g.memoriaMediaMb;
        return Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.lg)),
          child: ExpansionTile(
            leading: _BadgePlataforma(g.plataforma),
            title: Text('${g.aparelho} · ${nomeMotivoFecho(g.motivo)}',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            subtitle: Text(
              '${g.linhas.length} vez(es) · ${g.utilizadores} pessoa(s) · '
              'último ${_fmtDateTime(g.linhas.first['created_at'])}'
              '${media != null ? ' · memória média $media MB (PSS)' : ''}',
              style: const TextStyle(fontSize: 11.5),
            ),
            children: [
              for (final r in g.linhas.take(30)) _CrashCard(row: r),
            ],
          ),
        );
      },
    );
  }
}

/// Um grupo do separador "Fechos da app".
class GrupoFechos {
  GrupoFechos(this.plataforma, this.aparelho, this.motivo);
  final String plataforma;
  final String aparelho;
  final String motivo;
  final List<Map<String, dynamic>> linhas = [];
  final Set<String> utilizadoresVistos = {};
  final List<num> pssKb = [];
  int get utilizadores => utilizadoresVistos.length;
  int? get memoriaMediaMb => pssKb.isEmpty
      ? null
      : (pssKb.reduce((a, b) => a + b) / pssKb.length / 1024).round();
}

/// Agrupa as linhas `saida_app` por aparelho + motivo, maior grupo primeiro.
List<GrupoFechos> agruparFechos(List<Map<String, dynamic>> rows) {
  final mapa = <String, GrupoFechos>{};
  for (final r in rows) {
    final extra = r['extra'] is Map
        ? Map<String, dynamic>.from(r['extra'] as Map)
        : const <String, dynamic>{};
    final motivo = (extra['reason'] ?? 'OUTRO').toString();
    final aparelho = (r['device_model'] as String?) ?? 'aparelho desconhecido';
    final plataforma = (r['platform'] as String?) ?? '?';
    final g = mapa.putIfAbsent('$plataforma|$aparelho|$motivo',
        () => GrupoFechos(plataforma, aparelho, motivo));
    g.linhas.add(r);
    final uid = r['user_id'] as String?;
    if (uid != null) g.utilizadoresVistos.add(uid);
    final pss = extra['pss_kb'];
    if (pss is num && pss > 0) g.pssKb.add(pss);
  }
  return mapa.values.toList()
    ..sort((a, b) => b.linhas.length.compareTo(a.linhas.length));
}

/// Nome do motivo em PT-BR, com o termo técnico entre parênteses.
String nomeMotivoFecho(String motivo) => switch (motivo) {
      'LOW_MEMORY' => 'Falta de memória (LOW_MEMORY)',
      'CRASH' => 'Erro no código Java/Kotlin (CRASH)',
      'CRASH_NATIVE' => 'Erro no código nativo (CRASH_NATIVE)',
      'ANR' => 'App travou e o sistema fechou (ANR)',
      'SIGNALED' =>
        'Morta pelo sistema (SIGNALED, quase sempre falta de memória)',
      'EXCESSIVE_RESOURCE_USAGE' =>
        'Gastou bateria/CPU demais (EXCESSIVE_RESOURCE_USAGE)',
      'INITIALIZATION_FAILURE' => 'Falhou ao abrir (INITIALIZATION_FAILURE)',
      'FECHO_INESPERADO' => 'Fechou com o ecrã aberto (iPhone/Android antigo)',
      _ => motivo,
    };
