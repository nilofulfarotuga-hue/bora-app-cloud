// PAINEL ADMIN (PT-BR) — Agenda dos estafetas / cobertura de amanhã (nota-90 B27, 06/12/2026).
// Na app do estafeta ele marca "vou estar online amanhã das 12 às 15" (é só intenção: não liga
// ninguém nem mexe no despacho) e vê as melhores horas e zonas a partir do histórico. Aqui o admin:
//   · VÊ a cobertura de um dia (por padrão AMANHÃ, hora de Lisboa): quantos entregadores
//     marcaram cada hora, ao lado da procura média dessa hora no mesmo dia da semana (últimas
//     4 semanas), e as horas com procura e ninguém marcado;
//   · LIGA/DESLIGA (platform_settings.feature_agenda_estafeta, nasce desligado);
//   · CONFIGURA quantos dias à frente se pode marcar (agenda_estafeta_max_dias, 1 a 14);
//   · EXPORTA a cobertura e as marcações em CSV (planilha) para a área de transferência.
// RPCs: admin_agenda_cobertura / admin_agenda_configurar
// (supabase/migrations/PROPOSTA_20261206_nota90_b27_agenda_estafeta.sql).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

const List<String> kDiasSemanaAdmin = [
  'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo',
];

String _dataIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _h(Object? h) => '${(h is num ? h.toInt() : int.tryParse('$h') ?? 0).toString().padLeft(2, '0')}h';

/// CSV (planilha) da cobertura de um dia, separador ';' (o Excel em português abre direto).
String csvAgendaCobertura(Map<String, dynamic> r) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  final b = StringBuffer('dia;hora;entregadores_marcados;procura_media\n');
  for (final x in (r['por_hora'] is List ? r['por_hora'] as List : const [])) {
    if (x is! Map) continue;
    b.writeln([c(r['dia']), c(_h(x['hora'])), c(x['estafetas']), c(x['procura_media'])].join(';'));
  }
  b.writeln();
  b.writeln('dia;entregador;das;as;marcado_em_lisboa');
  for (final m in (r['marcacoes'] is List ? r['marcacoes'] as List : const [])) {
    if (m is! Map) continue;
    b.writeln([c(r['dia']), c(m['estafeta']), c(_h(m['hora_inicio'])), c(_h(m['hora_fim'])), c(m['marcado_em'])]
        .join(';'));
  }
  return b.toString();
}

class AdminAgendaEstafetasScreen extends StatefulWidget {
  const AdminAgendaEstafetasScreen({super.key, this.ler, this.configurar, this.hoje});

  /// Para testes: lê a cobertura sem servidor (null = amanhã).
  final Future<Object?> Function(DateTime? dia)? ler;

  /// Para testes: grava sem servidor.
  final Future<Object?> Function({bool? ligado, int? maxDias})? configurar;

  /// Para testes: o dia de hoje.
  final DateTime? hoje;

  @override
  State<AdminAgendaEstafetasScreen> createState() => _AdminAgendaEstafetasScreenState();
}

class _AdminAgendaEstafetasScreenState extends State<AdminAgendaEstafetasScreen> {
  bool _carregando = true;
  String? _erro;
  DateTime? _dia; // null = amanhã (decide o servidor, em hora de Lisboa)
  DateTime? _amanhaLisboa; // o "amanhã" que o servidor devolveu (hora de Lisboa)
  Map<String, dynamic> _r = const {};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Object?> _lerServidor(DateTime? dia) => Supabase.instance.client
      .rpc('admin_agenda_cobertura', params: {'p_dia': dia == null ? null : _dataIso(dia)});

  Future<Object?> _gravarServidor({bool? ligado, int? maxDias}) => Supabase.instance.client
      .rpc('admin_agenda_configurar', params: {'p_ligado': ligado, 'p_max_dias': maxDias});

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final pedido = _dia;
      final r = await (widget.ler ?? _lerServidor)(pedido);
      if (!mounted) return;
      setState(() {
        _r = r is Map ? Map<String, dynamic>.from(r) : const {};
        // Sem dia pedido, o servidor responde com AMANHÃ em hora de Lisboa: é essa
        // a referência do rótulo "Amanhã", não o relógio do aparelho.
        if (pedido == null) _amanhaLisboa = DateTime.tryParse('${_r['dia'] ?? ''}') ?? _amanhaLisboa;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração da agenda dos estafetas já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  Future<void> _configurar({bool? ligado, int? maxDias}) async {
    try {
      final r = await (widget.configurar ?? _gravarServidor)(ligado: ligado, maxDias: maxDias);
      if (r is Map && r['ok'] == false) {
        _aviso('Não foi salvo: ${r['error']}');
        return;
      }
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

  DateTime get _diaMostrado =>
      DateTime.tryParse('${_r['dia'] ?? ''}') ??
      _dia ??
      () {
        final h = widget.hoje ?? DateTime.now();
        return DateTime(h.year, h.month, h.day + 1);
      }();

  void _mudarDia(int delta) {
    final d = _diaMostrado;
    setState(() => _dia = DateTime(d.year, d.month, d.day + delta));
    _carregar();
  }

  Future<void> _editarMaxDias() async {
    final ctrl = TextEditingController(text: '${_r['max_dias'] ?? 7}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dias à frente'),
        content: TextField(
          key: const Key('admin_agenda_max_dias_campo'),
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            helperText: 'Quantos dias à frente o entregador pode marcar (1 a 14).',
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
    if (v < 1 || v > 14) {
      _aviso('Use um número entre 1 e 14 dias.');
      return;
    }
    await _configurar(maxDias: v);
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvAgendaCobertura(_r)));
    _aviso('CSV (planilha) copiado para a área de transferência.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    final porHora = _lista('por_hora');
    final buracos = (_r['horas_com_procura_sem_estafeta'] is List)
        ? (_r['horas_com_procura_sem_estafeta'] as List)
        : const [];
    final marc = _lista('marcacoes');
    final dia = _diaMostrado;
    final hoje = widget.hoje ?? DateTime.now();
    final amanha = _amanhaLisboa ?? DateTime(hoje.year, hoje.month, hoje.day + 1);
    final eAmanha = dia.year == amanha.year && dia.month == amanha.month && dia.day == amanha.day;
    final maxEst = porHora.fold<num>(1, (a, x) => (x['estafetas'] is num && x['estafetas'] > a) ? x['estafetas'] as num : a);
    final maxProc = porHora.fold<num>(1, (a, x) => (x['procura_media'] is num && x['procura_media'] > a) ? x['procura_media'] as num : a);
    return Scaffold(
      appBar: AppBar(
        // topo-estafeta-uber (08/12/2026): no app é "Melhores horas".
        title: const Text('Agenda dos estafetas · Melhores horas'),
        actions: [
          IconButton(
              key: const Key('admin_agenda_exportar'),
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
                            'No app o atalho se chama "Melhores horas" (separadores "Melhores horas" e "O meu '
                            'horário"; antes "Agendar e melhores horas"). '
                            'Na app, o entregador marca quando vai estar online ("amanhã das 12 às 15") e vê as '
                            'melhores horas e zonas pelo histórico. É só intenção: não liga ninguém sozinho nem '
                            'muda o despacho, os preços ou os ganhos. Aqui você vê a cobertura de cada hora ao '
                            'lado da procura média dessa hora no mesmo dia da semana (últimas 4 semanas, hora de '
                            'Lisboa, sem pedidos de teste).',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('admin_agenda_interruptor'),
                        title: const Text('Melhores horas ligado'),
                        subtitle: const Text(
                            'Interruptor feature_agenda_estafeta. Desligado = o atalho some da app do entregador e o servidor recusa marcações novas (desmarcar continua possível).'),
                        value: ligado,
                        onChanged: (v) => _configurar(ligado: v),
                      ),
                      ListTile(
                        key: const Key('admin_agenda_max_dias'),
                        title: Text('Dias à frente: ${_r['max_dias'] ?? 7}'),
                        subtitle: const Text('Até quantos dias à frente o entregador pode marcar. Toque para mudar.'),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _editarMaxDias,
                      ),
                      const Divider(),
                      Row(
                        children: [
                          IconButton(
                              key: const Key('admin_agenda_dia_antes'),
                              tooltip: 'Dia anterior',
                              onPressed: () => _mudarDia(-1),
                              icon: const Icon(Icons.chevron_left)),
                          Expanded(
                            child: Text(
                              '${eAmanha ? 'Amanhã · ' : ''}${kDiasSemanaAdmin[dia.weekday - 1]}, '
                              '${dia.day.toString().padLeft(2, '0')}/${dia.month.toString().padLeft(2, '0')}',
                              key: const Key('admin_agenda_dia'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                            ),
                          ),
                          IconButton(
                              key: const Key('admin_agenda_dia_depois'),
                              tooltip: 'Dia seguinte',
                              onPressed: () => _mudarDia(1),
                              icon: const Icon(Icons.chevron_right)),
                        ],
                      ),
                      Text(
                        'Entregadores que marcaram este dia: ${_r['estafetas_distintos'] ?? 0}',
                        key: const Key('admin_agenda_total'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        buracos.isEmpty
                            ? 'Nenhuma hora com procura ficou sem entregador marcado.'
                            : 'Horas com procura e NINGUÉM marcado: ${buracos.map(_h).join(', ')}',
                        key: const Key('admin_agenda_buracos'),
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: buracos.isEmpty ? AppColors.primary : Colors.red.shade700),
                      ),
                      const SizedBox(height: 12),
                      const Row(
                        children: [
                          SizedBox(width: 44, child: Text('Hora', style: TextStyle(fontWeight: FontWeight.w700))),
                          Expanded(child: Text('Entregadores marcados', style: TextStyle(fontWeight: FontWeight.w700))),
                          Expanded(child: Text('Procura média (pedidos)', style: TextStyle(fontWeight: FontWeight.w700))),
                        ],
                      ),
                      for (final x in porHora)
                        Padding(
                          key: Key('admin_agenda_hora_${x['hora']}'),
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              SizedBox(width: 44, child: Text(_h(x['hora']))),
                              Expanded(child: _Barra(valor: x['estafetas'] as num? ?? 0, maximo: maxEst, cor: AppColors.primary)),
                              const SizedBox(width: 8),
                              Expanded(child: _Barra(valor: x['procura_media'] as num? ?? 0, maximo: maxProc, cor: Colors.blueGrey)),
                            ],
                          ),
                        ),
                      const Divider(height: 32),
                      Text('Marcações (${marc.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
                      for (final m in marc)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.event_available_outlined),
                          title: Text('${m['estafeta'] ?? 'Entregador'} · ${_h(m['hora_inicio'])}–${_h(m['hora_fim'])}'),
                          subtitle: Text('Marcado em ${m['marcado_em'] ?? '—'} (Lisboa)'),
                        ),
                      if (marc.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Ninguém marcou este dia ainda.'),
                        ),
                    ],
                  ),
                ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra({required this.valor, required this.maximo, required this.cor});
  final num valor;
  final num maximo;
  final Color cor;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: maximo <= 0 ? 0 : (valor / maximo).clamp(0, 1).toDouble(),
                minHeight: 10,
                color: cor,
                backgroundColor: cor.withValues(alpha: 0.12),
              ),
            ),
          ),
          SizedBox(width: 36, child: Text(' $valor', style: const TextStyle(fontSize: 12))),
        ],
      );
}
