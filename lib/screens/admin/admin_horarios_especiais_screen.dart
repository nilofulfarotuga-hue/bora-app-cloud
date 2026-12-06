// Painel admin (PT-BR) — "Horários especiais e feriados".
// nota-90 B21 (06/12/2026).
//
// O parceiro marca dias FECHADOS ou com HORÁRIO DIFERENTE (Natal, passagem de
// ano, 27/11 Dia da Cidade da Guarda…) e o cliente vê o aviso na loja e no
// agendamento. Aqui o admin:
//   • liga/desliga a função (`platform_settings.feature_horarios_especiais`,
//     nasce DESLIGADO);
//   • vê os dias especiais de todas as lojas dos próximos 30/60/365 dias
//     (RPC — função do servidor — `admin_dias_especiais_lojas`);
//   • marca um dia para uma loja (`admin_set_partner_special_date`, que já
//     existe) ou apaga (`partner_dia_especial` com apagar);
//   • exporta a lista em CSV (planilha) para a área de transferência.
// Não mexe em preços, comissões nem pedidos.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../services/agendar_pedido.dart' show diaComDataPt;
import '../../services/horarios_especiais.dart' show erroHorarioEspecial;
import '../../services/interruptores_app.dart';
import '../../stores/restaurant_store.dart';
import '_admin_rpc_errors.dart';

/// Uma linha da lista do painel (pura, para testar).
class DiaEspecialLoja {
  const DiaEspecialLoja({
    required this.restaurantId,
    required this.loja,
    required this.data,
    required this.fechado,
    this.abre,
    this.fecha,
    this.nome,
  });

  final String restaurantId;
  final String loja;
  final DateTime data;
  final bool fechado;
  final String? abre;
  final String? fecha;
  final String? nome;

  static DiaEspecialLoja? deMapa(Map<String, dynamic> m) {
    final d = DateTime.tryParse('${m['data']}');
    if (d == null) return null;
    return DiaEspecialLoja(
      restaurantId: '${m['restaurant_id']}',
      loja: '${m['loja'] ?? m['restaurant_id']}',
      data: DateTime.utc(d.year, d.month, d.day),
      fechado: m['fechado'] == true,
      abre: m['abre']?.toString(),
      fecha: m['fecha']?.toString(),
      nome: m['nome']?.toString(),
    );
  }

  String get horario => fechado ? 'Fechado o dia todo' : '${abre ?? '?'}–${fecha ?? '?'}';
}

/// CSV (separado por ponto e vírgula, como o Excel português abre) da lista.
String csvDiasEspeciais(List<DiaEspecialLoja> linhas) {
  String c(String? v) => '"${(v ?? '').replaceAll('"', '""')}"';
  final b = StringBuffer('data;loja;id_loja;fechado;abre;fecha;nome\n');
  for (final l in linhas) {
    final data =
        '${l.data.year}-${l.data.month.toString().padLeft(2, '0')}-${l.data.day.toString().padLeft(2, '0')}';
    b.writeln([
      data,
      c(l.loja),
      c(l.restaurantId),
      l.fechado ? 'sim' : 'não',
      l.abre ?? '',
      l.fecha ?? '',
      c(l.nome),
    ].join(';'));
  }
  return b.toString();
}

/// Lê a hora que o admin escreveu no painel e devolve 'HH:MM', ou null se
/// não é uma hora válida. Aceita '10', '9:30', '10h', '16h00', '10.30'.
/// O servidor de produção (`_parse_hhmm_to_minutes`) só entende 'HH:MM': uma
/// hora ilegível deixava a loja ABERTA o dia inteiro (`unparseable_hours`).
String? normalizarHoraPainel(String texto) {
  final m = RegExp(r'^\s*(\d{1,2})\s*(?:[:hH.]\s*(\d{2})?)?\s*$').firstMatch(texto);
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = m.group(2) == null ? 0 : int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

/// O erro do diálogo "Marcar dia especial" (PT-BR), ou null se pode salvar.
/// Usa a mesma regra da app do parceiro (`erroHorarioEspecial`).
String? erroHorarioPainel({
  required bool fechado,
  required String abre,
  required String fecha,
}) {
  if (fechado) return null;
  final a = normalizarHoraPainel(abre);
  final f = normalizarHoraPainel(fecha);
  if (a == null || f == null) {
    return 'Hora inválida. Use HH:MM (ex.: 10:00 e 16:00).';
  }
  if (erroHorarioEspecial(fechado: false, abre: a, fecha: f) != null) {
    return 'A hora de fechar tem de ser diferente da de abrir.';
  }
  return null;
}

class AdminHorariosEspeciaisScreen extends StatefulWidget {
  const AdminHorariosEspeciaisScreen({super.key});

  static const String settingKey = InterruptoresApp.horariosEspeciais;

  @override
  State<AdminHorariosEspeciaisScreen> createState() =>
      _AdminHorariosEspeciaisScreenState();
}

class _AdminHorariosEspeciaisScreenState
    extends State<AdminHorariosEspeciaisScreen> {
  bool _loading = true;
  bool _aGuardar = false;
  bool _ligado = false;
  int _dias = 60;
  String? _erroInterruptor;
  String? _erroLista;
  List<DiaEspecialLoja> _linhas = const [];

  SupabaseClient get _sb => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _loading = true;
      _erroInterruptor = null;
      _erroLista = null;
    });
    try {
      final res = await _sb.rpc('admin_list_settings');
      if (res is List) {
        for (final s in res) {
          final m = (s as Map).cast<String, dynamic>();
          if (m['key'] == AdminHorariosEspeciaisScreen.settingKey) {
            final v = m['value'];
            _ligado = v == true || '$v'.replaceAll('"', '').trim() == 'true';
          }
        }
      }
    } catch (e) {
      _erroInterruptor = 'Não deu para ler o interruptor: ${humanizeAdminRpcError(e)}';
    }
    try {
      final res = await _sb.rpc('admin_dias_especiais_lojas', params: {'p_dias': _dias});
      _linhas = [
        if (res is List)
          for (final r in res)
            if (DiaEspecialLoja.deMapa((r as Map).cast<String, dynamic>()) case final l?) l,
      ];
    } catch (e) {
      _linhas = const [];
      _erroLista =
          'Não deu para ler a lista (a PROPOSTA do bloco B21 — migração no banco de dados — pode ainda não estar aplicada): ${humanizeAdminRpcError(e)}';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _mudar(bool ligar) async {
    setState(() => _aGuardar = true);
    try {
      await _sb.rpc('admin_update_setting', params: {
        'p_key': AdminHorariosEspeciaisScreen.settingKey,
        'p_value': ligar,
      });
      _ligado = ligar;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ligar
              ? 'Horários especiais LIGADOS. Os parceiros já podem marcar os dias.'
              : 'Horários especiais DESLIGADOS. Os dias fechados de sempre continuam valendo.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não salvou: ${humanizeAdminRpcError(e)}')));
    } finally {
      if (mounted) setState(() => _aGuardar = false);
    }
  }

  Future<void> _apagar(DiaEspecialLoja l) async {
    final erro = await context.read<RestaurantStore>().guardarDiaEspecial(
        l.restaurantId,
        data: l.data,
        apagar: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(erro == null ? 'Dia apagado.' : 'Não apagou ($erro).')));
    await _carregar();
  }

  Future<void> _novo() async {
    final lojas = context.read<RestaurantStore>().restaurants.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (lojas.isEmpty) return;
    String lojaId = lojas.first.id;
    DateTime data = DateTime.now().add(const Duration(days: 1));
    bool fechado = true;
    final abre = TextEditingController(text: '10:00');
    final fecha = TextEditingController(text: '16:00');
    final nome = TextEditingController();
    String? erroHoras;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Marcar dia especial'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: lojaId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Loja'),
                  items: [
                    for (final l in lojas)
                      DropdownMenuItem(value: l.id, child: Text(l.name, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => set(() => lojaId = v ?? lojaId),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: data,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (d != null) set(() => data = d);
                  },
                  child: Text('Dia: ${diaComDataPt(data)}/${data.year}'),
                ),
                TextField(
                  controller: nome,
                  maxLength: 40,
                  decoration: const InputDecoration(labelText: 'Nome (opcional, ex.: Natal)'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Fechado o dia todo'),
                  value: fechado,
                  onChanged: (v) => set(() => fechado = v),
                ),
                if (!fechado)
                  Row(children: [
                    Expanded(
                        child: TextField(
                            controller: abre,
                            decoration: const InputDecoration(labelText: 'Abre (HH:MM)'))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextField(
                            controller: fecha,
                            decoration: const InputDecoration(labelText: 'Fecha (HH:MM)'))),
                  ]),
                if (!fechado && erroHoras != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(erroHoras!,
                        style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
                onPressed: () {
                  final e = erroHorarioPainel(
                      fechado: fechado, abre: abre.text, fecha: fecha.text);
                  if (e != null) {
                    set(() => erroHoras = e);
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    // Nunca grava uma hora que o servidor não lê (deixaria a loja aberta).
    if (erroHorarioPainel(fechado: fechado, abre: abre.text, fecha: fecha.text) != null) {
      return;
    }
    try {
      await context.read<RestaurantStore>().adminSetPartnerSpecialDate(
        restaurantId: lojaId,
        date: data,
        dayHours: {
          'closed': fechado,
          if (!fechado) 'open': normalizarHoraPainel(abre.text),
          if (!fechado) 'close': normalizarHoraPainel(fecha.text),
          if (!fechado) 'break_start': null,
          if (!fechado) 'break_end': null,
          if (nome.text.trim().isNotEmpty) 'nome': nome.text.trim(),
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Dia especial salvo.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não salvou: ${humanizeAdminRpcError(e)}')));
    }
    await _carregar();
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvDiasEspeciais(_linhas)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('CSV (planilha) copiado: ${_linhas.length} linha(s). Cole no Excel ou no Google Sheets.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Horários especiais e feriados'),
        actions: [
          IconButton(
              onPressed: _loading || _linhas.isEmpty ? null : _exportar,
              icon: const Icon(Icons.download),
              tooltip: 'Exportar CSV'),
          IconButton(
              onPressed: _loading ? null : _carregar,
              icon: const Icon(Icons.refresh),
              tooltip: 'Recarregar'),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : _novo,
        backgroundColor: AppColors.primary,
        icon: const Icon(Icons.add),
        label: const Text('Marcar dia'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(Spacing.md),
              children: [
                Card(
                  child: SwitchListTile(
                    key: const Key('interruptor_horarios_especiais'),
                    title: const Text('Função ligada'),
                    subtitle: const Text(
                      '${AdminHorariosEspeciaisScreen.settingKey} (chave em platform_settings). '
                      'Ligada: o parceiro marca dias fechados ou com outro horário, com nome, e o cliente vê o aviso na loja e no agendamento. '
                      'Desligada: fica a lista simples de dias fechados de sempre.',
                    ),
                    value: _ligado,
                    activeThumbColor: AppColors.primary,
                    onChanged: _aGuardar ? null : _mudar,
                  ),
                ),
                if (_erroInterruptor != null)
                  Text(_erroInterruptor!, style: TextStyle(color: Colors.red.shade700)),
                const SizedBox(height: Spacing.md),
                Row(
                  children: [
                    const Expanded(
                      child: Text('Dias especiais das lojas',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ),
                    DropdownButton<int>(
                      value: _dias,
                      items: const [
                        DropdownMenuItem(value: 30, child: Text('30 dias')),
                        DropdownMenuItem(value: 60, child: Text('60 dias')),
                        DropdownMenuItem(value: 365, child: Text('1 ano')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        _dias = v;
                        _carregar();
                      },
                    ),
                  ],
                ),
                if (_erroLista != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(_erroLista!, style: TextStyle(color: Colors.red.shade700)),
                  )
                else if (_linhas.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('Nenhuma loja tem dias especiais neste período.'),
                  ),
                for (final l in _linhas)
                  Card(
                    child: ListTile(
                      leading: Icon(l.fechado ? Icons.event_busy : Icons.event_note,
                          color: AppColors.primary),
                      title: Text('${diaComDataPt(l.data)} · ${l.loja}'),
                      subtitle: Text(
                          [l.horario, if (l.nome != null && l.nome!.isNotEmpty) l.nome!].join(' · ')),
                      trailing: IconButton(
                        tooltip: 'Apagar este dia',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _apagar(l),
                      ),
                    ),
                  ),
                const SizedBox(height: 80),
              ],
            ),
    );
  }
}
