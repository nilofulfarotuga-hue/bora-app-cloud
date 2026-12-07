// PAINEL ADMIN (PT-BR) — Metas da semana do estafeta (nota-90 B31, 06/12/2026). DINHEIRO.
// Regra: 15 entregas na semana = 5,00 € de bônus; 30 entregas = mais 7,00 € (12,00 € no
// total). Teto de 50,00 € por semana para TODOS os entregadores juntos: quem chega primeiro a cada
// degrau leva; quando o teto acaba, o degrau que passa recebe só o que sobra. O bônus entra no
// acerto semanal (linha "Bónus meta") e é pago com o acerto de segunda-feira.
// Aqui o admin:
//   · VÊ a semana (entregas de cada entregador, degraus atingidos, bônus, quanto do teto já foi);
//   · LIGA/DESLIGA (platform_settings.feature_metas_semana, nasce desligado);
//   · EDITA os degraus e o teto (vale a partir da semana seguinte se a atual já começou com metas);
//   · EXPORTA a semana em CSV (planilha) para a área de transferência.
// RPCs: admin_metas_semana_painel / admin_metas_semana_configurar
// (supabase/migrations/PROPOSTA_20261206_nota90_b31_parte1_metas_semana.sql). Horas de Lisboa.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

String _eur(Object? cents) {
  final c = cents is num ? cents.toInt() : int.tryParse('${cents ?? ''}') ?? 0;
  return '${c ~/ 100},${(c.abs() % 100).toString().padLeft(2, '0')} €';
}

/// "15=5; 30=7" -> degraus. Null se o texto não for válido (entregas a subir, bônus 0 a 100).
List<Map<String, num>>? lerDegrausMetas(String texto) {
  final out = <Map<String, num>>[];
  var anterior = 0;
  for (final parte in texto.split(RegExp(r'[;\n]'))) {
    final p = parte.trim();
    if (p.isEmpty) continue;
    final m = RegExp(r'^(\d+)\s*=\s*(\d+(?:[.,]\d{1,2})?)$').firstMatch(p);
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    final b = num.parse(m.group(2)!.replaceAll(',', '.'));
    if (n < 1 || n > 500 || n <= anterior || b < 0 || b > 100) return null;
    out.add({'entregas': n, 'bonus_eur': b});
    anterior = n;
  }
  if (out.isEmpty || out.length > 5) return null;
  return out;
}

/// Degraus -> "15=5; 30=7" (para o campo de edição).
String textoDegrausMetas(Object? config) {
  final deg = config is Map && config['degraus'] is List ? config['degraus'] as List : const [];
  return deg
      .whereType<Map>()
      .map((d) => '${d['entregas']}=${'${d['bonus_eur']}'.replaceAll('.', ',')}')
      .join('; ');
}

/// CSV (planilha) da semana, separador ';' (o Excel em português abre direto).
String csvMetasSemana(String semana, List<Map<String, dynamic>> estafetas) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  final b = StringBuffer('semana;entregador;user_id;entregas;degraus_atingidos;bonus_eur;cortado_pelo_teto;atingiu_em_lisboa\n');
  for (final e in estafetas) {
    final cents = (e['bonus_cents'] as num?)?.toInt() ?? 0;
    b.writeln([
      c(semana), c(e['nome']), c(e['user_id']), c(e['entregas']), c(e['degraus_atingidos']),
      c('${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}'),
      c(e['cortado'] == true ? 'sim' : 'não'), c(e['atingiu_em']),
    ].join(';'));
  }
  return b.toString();
}

class AdminMetasSemanaScreen extends StatefulWidget {
  const AdminMetasSemanaScreen({super.key, this.ler, this.configurar});

  /// Para testes: lê o painel sem servidor (semana = qualquer instante dentro dela).
  final Future<Object?> Function(DateTime semana)? ler;

  /// Para testes: grava sem servidor.
  final Future<Object?> Function({bool? ligado, Map<String, dynamic>? config, String? motivo})? configurar;

  @override
  State<AdminMetasSemanaScreen> createState() => _AdminMetasSemanaScreenState();
}

class _AdminMetasSemanaScreenState extends State<AdminMetasSemanaScreen> {
  bool _carregando = true;
  String? _erro;
  DateTime _semana = DateTime.now();
  Map<String, dynamic> _r = const {};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Object?> _lerServidor(DateTime semana) => Supabase.instance.client
      .rpc('admin_metas_semana_painel', params: {'p_semana': semana.toUtc().toIso8601String()});

  Future<Object?> _gravarServidor({bool? ligado, Map<String, dynamic>? config, String? motivo}) =>
      Supabase.instance.client.rpc('admin_metas_semana_configurar',
          params: {'p_ligado': ligado, 'p_config': config, 'p_motivo': motivo});

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await (widget.ler ?? _lerServidor)(_semana);
      if (!mounted) return;
      setState(() {
        _r = r is Map ? Map<String, dynamic>.from(r) : const {};
        _carregando = false;
        if (_r['ok'] == false) _erro = 'Sem acesso: ${_r['error']}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração das metas da semana já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  Future<void> _configurar({bool? ligado, Map<String, dynamic>? config, String? motivo}) async {
    try {
      final r = await (widget.configurar ?? _gravarServidor)(ligado: ligado, config: config, motivo: motivo);
      if (r is Map && r['ok'] == false) {
        _aviso(switch (r['error']) {
          'config_invalida' =>
            'Não foi salvo: valores inválidos (entregas a subir, bônus de 0 a 100 €, teto de 0 a 10 000 €).',
          'motivo_obrigatorio' => 'Não foi salvo: escreva o motivo da mudança (mínimo 5 letras).',
          _ => 'Não foi salvo: ${r['error']}',
        });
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

  List<Map<String, dynamic>> get _estafetas => [
        for (final x in (_r['estafetas'] is List ? _r['estafetas'] as List : const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];

  Future<void> _editar() async {
    final cfg = _r['config_atual'];
    final r = await showDialog<(String, String, String)>(
      context: context,
      builder: (_) => _DialogoValores(
        degraus: textoDegrausMetas(cfg),
        teto: '${cfg is Map ? cfg['teto_semana_eur'] ?? 50 : 50}'.replaceAll('.', ','),
      ),
    );
    if (r == null || !mounted) return;
    final lista = lerDegrausMetas(r.$1);
    final t = num.tryParse(r.$2.trim().replaceAll(',', '.'));
    if (lista == null || t == null || t < 0 || t > 10000) {
      _aviso('Valores inválidos. Use por exemplo "15=5; 30=7" e um teto entre 0 e 10 000 €.');
      return;
    }
    final motivo = r.$3.trim();
    if (motivo.length < 5) {
      _aviso('Escreva o motivo da mudança (mínimo 5 letras). Fica registrado na auditoria.');
      return;
    }
    await _configurar(config: {'degraus': lista, 'teto_semana_eur': t}, motivo: motivo);
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvMetasSemana('${_r['semana_txt'] ?? ''}', _estafetas)));
    _aviso('CSV (planilha) copiado para a área de transferência.');
  }

  void _mudarSemana(int dias) {
    setState(() => _semana = _semana.add(Duration(days: dias)));
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    final cfgSemana = _r['config_da_semana'];
    final teto = (_r['teto_cents'] as num?)?.toInt();
    final usado = (_r['usado_cents'] as num?)?.toInt() ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Metas da semana (entregador)'),
        actions: [
          IconButton(
              key: const Key('admin_metas_exportar'),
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
                            'MEXE EM DINHEIRO. O entregador vê no início do app uma barra com as entregas da semana. '
                            'Ao chegar a cada degrau ganha o bônus, que entra no acerto semanal (linha "Bónus meta") '
                            'e é pago na segunda-feira com o resto. Só contam entregas feitas (sem pedidos de teste '
                            'nem entregadores de demonstração). O teto é da semana inteira para todos: quem chega '
                            'primeiro leva. A semana fica "congelada" com os valores do momento em que começou: '
                            'desligar no meio da semana não tira o bônus já prometido nessa semana.',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('admin_metas_interruptor'),
                        title: const Text('Metas da semana ligadas'),
                        subtitle: const Text(
                            'Interruptor feature_metas_semana. Desligado = a barra some e as semanas novas não têm bônus.'),
                        value: ligado,
                        onChanged: (v) => _configurar(ligado: v),
                      ),
                      ListTile(
                        key: const Key('admin_metas_valores'),
                        title: Text('Valores: ${textoDegrausMetas(_r['config_atual'])} · teto '
                            '${_r['config_atual'] is Map ? (_r['config_atual'] as Map)['teto_semana_eur'] : '—'} €'),
                        subtitle: const Text('Degraus "entregas=bônus em €". Toque para mudar.'),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _editar,
                      ),
                      const Divider(),
                      Row(
                        children: [
                          IconButton(
                              key: const Key('admin_metas_semana_anterior'),
                              tooltip: 'Semana anterior',
                              onPressed: () => _mudarSemana(-7),
                              icon: const Icon(Icons.chevron_left)),
                          Expanded(
                            child: Text('Semana ${_r['semana_txt'] ?? ''}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          IconButton(
                              tooltip: 'Semana seguinte',
                              onPressed: () => _mudarSemana(7),
                              icon: const Icon(Icons.chevron_right)),
                        ],
                      ),
                      Text(
                        cfgSemana == null
                            ? 'Esta semana não tem metas (interruptor desligado e semana não congelada): bônus 0 €.'
                            : 'Valores desta semana: ${textoDegrausMetas(cfgSemana)}'
                                '${_r['semana_congelada'] == true ? ' (congelados)' : ' (ainda não congelados)'}',
                        key: const Key('admin_metas_semana_valores'),
                      ),
                      if (teto != null) ...[
                        const SizedBox(height: 8),
                        Text('Teto usado: ${_eur(usado)} de ${_eur(teto)}',
                            key: const Key('admin_metas_teto_usado'),
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: teto <= 0 ? 1 : (usado / teto).clamp(0.0, 1.0),
                          minHeight: 8,
                          color: AppColors.primary,
                        ),
                      ],
                      const Divider(),
                      for (final e in _estafetas)
                        ListTile(
                          dense: true,
                          title: Text('${e['nome'] ?? 'Entregador'} · ${e['entregas'] ?? 0} entregas'),
                          subtitle: Text('Degraus: ${e['degraus_atingidos'] ?? 0}'
                              '${e['atingiu_em'] != null ? ' · último em ${e['atingiu_em']}' : ''}'
                              '${e['cortado'] == true ? ' · cortado pelo teto' : ''}'),
                          trailing: Text(_eur(e['bonus_cents']),
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      if (_estafetas.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Nenhuma entrega nesta semana.'),
                        ),
                    ],
                  ),
                ),
    );
  }
}

/// Diálogo dos valores (dono dos seus campos de texto: libertam-se quando o diálogo sai).
class _DialogoValores extends StatefulWidget {
  const _DialogoValores({required this.degraus, required this.teto});

  final String degraus;
  final String teto;

  @override
  State<_DialogoValores> createState() => _DialogoValoresState();
}

class _DialogoValoresState extends State<_DialogoValores> {
  late final _degraus = TextEditingController(text: widget.degraus);
  late final _teto = TextEditingController(text: widget.teto);
  final _motivo = TextEditingController();

  @override
  void dispose() {
    _degraus.dispose();
    _teto.dispose();
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Valores das metas da semana'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('admin_metas_degraus_campo'),
            controller: _degraus,
            decoration: const InputDecoration(
              labelText: 'Degraus (entregas=bônus em €)',
              helperText: 'Ex.: 15=5; 30=7 → 15 entregas ganham 5 €, 30 ganham mais 7 €.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('admin_metas_teto_campo'),
            controller: _teto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Teto por semana (€), todos os entregadores juntos',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('admin_metas_motivo_campo'),
            controller: _motivo,
            decoration: const InputDecoration(
              labelText: 'Motivo da mudança (obrigatório)',
              helperText: 'Fica registrado na auditoria do painel.',
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Com as metas ligadas, os valores novos valem a partir da próxima segunda-feira (a semana atual fica com os de agora).',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        TextButton(
          onPressed: () => Navigator.of(context).pop((_degraus.text, _teto.text, _motivo.text)),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
