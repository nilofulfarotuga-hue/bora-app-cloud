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
//
// 05/12/2026 (nota-90, B3): cada fecho passa a dizer QUEM fechou (o Android a
// liberar memória com a app guardada é normal; crash e ANR são nossos) e, nas
// apps novas, traz o rastro (stack trace) na coluna `stack_trace`.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../models/saida_app.dart';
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
              Text(
                  'versão $versao · $modelo · $sistema'
                  '${_fechoComRastro(row) ? ' · com rastro' : ''}',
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
      'Rota: ${row['route'] ?? '—'} · Tela: ${row['screen'] ?? '—'}',
      'Push (GMS): ${row['gms_status'] ?? '—'}',
      'Utilizador: ${row['user_id'] ?? '—'}',
      'Quando: ${_fmtDateTime(row['created_at'])}',
      ...linhasDoDetalheDoFecho(row),
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(row['screen'] == 'saida_app'
            ? 'Detalhe do fecho'
            : 'Detalhe do erro'),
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
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(Radii.lg),
                ),
                child: Text(
                  '${rows.length} fecho(s) em ${grupos.length} grupo(s) '
                  '(celular + motivo). Toque num grupo para ver cada vez.',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              const SizedBox(height: 8),
              ResumoQuemFechou(rows: rows),
            ],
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
              '${media != null ? ' · memória média $media MB (PSS)' : ''}'
              '${g.comRastro > 0 ? ' · ${g.comRastro} com rastro' : ''}',
              style: const TextStyle(fontSize: 11.5),
            ),
            children: [
              for (final e in contarQuemFechou(g.linhas).entries)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${e.value} × ${leituraQuemFechou(e.key)}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                ),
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

  /// Quantas linhas do grupo trazem rastro (stack trace).
  int get comRastro => linhas.where(_fechoComRastro).length;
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
      'FECHO_INESPERADO' => 'Fechou com a tela aberta (iPhone/Android antigo)',
      _ => motivo,
    };

// ─────────────────────────────────────────────────────────────────────────
// 05/12/2026 (nota-90, B3) — quem fechou a app e o rastro do fecho.
// ─────────────────────────────────────────────────────────────────────────

Map<String, dynamic> _extraDe(Map<String, dynamic> row) => row['extra'] is Map
    ? Map<String, dynamic>.from(row['extra'] as Map)
    : const <String, dynamic>{};

bool _fechoComRastro(Map<String, dynamic> row) =>
    row['screen'] == 'saida_app' &&
    ((row['stack_trace'] as String?) ?? '').trim().isNotEmpty;

QuemFechou _quemFechouALinha(Map<String, dynamic> row) {
  final extra = _extraDe(row);
  return quemFechou((extra['reason'] ?? 'OUTRO').toString(),
      importanciaDe(extra['importance']));
}

/// Nome curto de quem fechou, para as contas do resumo.
String rotuloQuemFechou(QuemFechou q) => switch (q) {
      QuemFechou.androidMemoriaEmFundo => 'Android liberou memória (normal)',
      QuemFechou.androidMemoriaEmUso => 'Falta de memória com a app em uso',
      QuemFechou.erroNosso => 'Erro nosso (crash)',
      QuemFechou.travouNosso => 'Travou (ANR)',
      QuemFechou.sistemaOuFabricante => 'Sistema ou fabricante',
      QuemFechou.gastouDemais => 'Gastou recursos demais',
      QuemFechou.fechoInesperado => 'Fechou com a tela aberta',
      QuemFechou.desconhecido => 'Outro motivo',
    };

/// O que cada caso quer dizer, em português simples.
String leituraQuemFechou(QuemFechou q) => switch (q) {
      QuemFechou.androidMemoriaEmFundo =>
        'O Android liberou memória com a app guardada em segundo plano. '
            'É normal: ninguém viu a app fechar.',
      QuemFechou.androidMemoriaEmUso =>
        'O Android fechou a app por falta de memória com ela em uso (na tela '
            'ou com o serviço de pedidos ligado). É problema: a app está '
            'pesada demais para este celular.',
      QuemFechou.erroNosso =>
        'Erro nosso (crash): o código quebrou. O rastro (stack trace) mostra '
            'onde.',
      QuemFechou.travouNosso =>
        'A app parou de responder e o Android fechou (ANR). O rastro mostra '
            'onde ela ficou presa.',
      QuemFechou.sistemaOuFabricante =>
        'Fechada por um sinal do sistema ou pela economia de bateria do '
            'fabricante (Samsung, Xiaomi). Quase nunca é erro do nosso código.',
      QuemFechou.gastouDemais =>
        'O Android fechou a app porque ela gastou recursos demais (bateria, '
            'processador ou memória) em segundo plano. Pode ser problema '
            'nosso: se repetir no mesmo celular, vale investigar.',
      QuemFechou.fechoInesperado =>
        'Fechou com a tela aberta (iPhone ou Android antigo). O sistema não '
            'diz o motivo.',
      QuemFechou.desconhecido => 'Motivo que este quadro ainda não conhece.',
    };

/// Onde o processo estava quando morreu (importância do Android), com o
/// termo técnico entre parênteses.
String nomeImportancia(int? importancia) => switch (importancia) {
      null => '—',
      100 => 'na tela (FOREGROUND)',
      125 =>
        'serviço de pedidos ligado, sem tela aberta (FOREGROUND_SERVICE)',
      200 => 'visível (VISIBLE)',
      230 => 'perceptível, por exemplo tocando som (PERCEPTIBLE)',
      300 => 'serviço em segundo plano, sem tela aberta (SERVICE)',
      325 => 'na frente com a tela apagada (TOP_SLEEPING)',
      350 => 'não pode guardar o estado (CANT_SAVE_STATE)',
      400 => 'guardada em segundo plano (CACHED)',
      1000 => 'já não existia (GONE)',
      _ => '$importancia',
    };

/// Quantos fechos de cada tipo, o mais frequente primeiro.
Map<QuemFechou, int> contarQuemFechou(List<Map<String, dynamic>> rows) {
  final contas = <QuemFechou, int>{};
  for (final r in rows) {
    final q = _quemFechouALinha(r);
    contas[q] = (contas[q] ?? 0) + 1;
  }
  final ordenado = contas.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return {for (final e in ordenado) e.key: e.value};
}

String _idadeDoProcesso(int ms) {
  if (ms < 60000) {
    return '${(ms / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';
  }
  if (ms < 3600000) return '${ms ~/ 60000} min';
  return '${ms ~/ 3600000} h';
}

/// Linhas a mais no detalhe de um fecho (vazio se a linha não for um fecho).
List<String> linhasDoDetalheDoFecho(Map<String, dynamic> row) {
  if (row['screen'] != 'saida_app') return const <String>[];
  final extra = _extraDe(row);
  final motivo = (extra['reason'] ?? 'OUTRO').toString();
  final importancia = importanciaDe(extra['importance']);
  final carimbo = extra['timestamp'];
  final excecao = (extra['excecao'] ?? '').toString();
  // achado-17: o Android embrulha num RuntimeException o que rebenta dentro
  // de um serviço; a causa de dentro é a que diz o que aconteceu.
  final causa = (extra['causa'] ?? '').toString();
  final idade = extra['idade_processo_ms'];
  return <String>[
    '',
    'Motivo: ${nomeMotivoFecho(motivo)}',
    'Processo na hora: ${nomeImportancia(importancia)}',
    'Leitura: ${leituraQuemFechou(quemFechou(motivo, importancia))}',
    if (carimbo is num)
      'Fechou em: ${_fmtDateTime(DateTime.fromMillisecondsSinceEpoch(carimbo.toInt(), isUtc: true).toIso8601String())} (relógio do celular)',
    if (excecao.isNotEmpty) 'Exceção: $excecao',
    if (causa.isNotEmpty) 'Causa (exceção de dentro): $causa',
    if (idade is num)
      'O processo tinha nascido há ${_idadeDoProcesso(idade.toInt())}',
    if (extra['so_rasto'] == true)
      'Só o rastro: o Android já não guardava esta saída.',
    if (!_fechoComRastro(row))
      'Sem rastro: versão antiga da app, ou o Android não guarda rastro '
          'para este motivo.',
  ];
}

/// Quadro no topo dos fechos: quem fechou, com as contas.
class ResumoQuemFechou extends StatelessWidget {
  const ResumoQuemFechou({super.key, required this.rows});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    final contas = contarQuemFechou(rows);
    final comRastro = rows.where(_fechoComRastro).length;
    return Container(
      key: const Key('fechos_quem_fechou'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Quem fechou a app',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          for (final e in contas.entries) ...[
            const SizedBox(height: 8),
            Text('${e.value} × ${rotuloQuemFechou(e.key)}',
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 12.5)),
            Text(leituraQuemFechou(e.key),
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary)),
          ],
          const SizedBox(height: 8),
          Text(
            '$comRastro com rastro (stack trace). Toque na linha para ler.',
            style:
                const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 4),
          const Text(
            'Quando é a própria pessoa que fecha a app (arrastar para fora '
            'dos recentes), não fica linha aqui.',
            style: TextStyle(fontSize: 11, color: AppColors.textSubtle),
          ),
        ],
      ),
    );
  }
}
