import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../screens/admin/_admin_rpc_errors.dart';
import '../../services/sound_service.dart';
import '../../utils/hora_lisboa.dart';
import '../../utils/hora_lisboa_ext.dart';

/// Painel admin (PT-BR) — 17/11/2026: bloco fixo no TOPO do dashboard com as
/// encomendas por telefone que ainda esperam pelo entregador.
///
/// O Danilo liga para a loja não-parceira (ex. Jyosmi), encomenda, e quando a
/// loja diz que fica pronto antes dos minutos de espera tem de chamar o
/// entregador logo. O botão vivia escondido em "Encomendas por telefone"; aqui
/// fica à frente: loja, cliente, hora, contagem até ao chamado automático,
/// "Chamar estafeta já" e "Encomendei à loja". Atualiza sozinho (tempo real +
/// a cada 20 s), toca e destaca quando entra pedido novo e some quando não há
/// nada à espera. O número de pedidos vai para [aguardar] (alerta no menu).
class EncomendasTelefoneAguardarCard extends StatefulWidget {
  const EncomendasTelefoneAguardarCard({super.key, this.som, this.rpc});

  /// Quantos pedidos estão à espera agora — o menu do painel mostra-o.
  static final ValueNotifier<int> aguardar = ValueNotifier<int>(0);

  /// Testes: troca o som real.
  final VoidCallback? som;

  /// Testes: troca as chamadas ao Supabase (sem tempo real).
  @visibleForTesting
  final Future<dynamic> Function(String funcao, Map<String, dynamic>? params)? rpc;

  @override
  State<EncomendasTelefoneAguardarCard> createState() =>
      _EncomendasTelefoneAguardarCardState();
}

/// Um pedido à espera, já lido da resposta do servidor.
@immutable
class EncomendaAguardar {
  const EncomendaAguardar({
    required this.orderId,
    required this.loja,
    required this.cliente,
    required this.telefone,
    required this.criadoEm,
    required this.encomendadoEm,
    required this.chamaEstafetaAs,
    this.chamadaAdiada = false,
    this.agendadoPara,
  });

  final String orderId;
  final String loja;
  final String? cliente;
  final String? telefone;
  final DateTime? criadoEm;
  final DateTime? encomendadoEm;
  final DateTime? chamaEstafetaAs;

  /// 29/11/2026: a hora da chamada foi mudada à mão no painel (+5/+10/+15 min
  /// ou "Escolher hora") — `encomendas_telefone.chamar_estafeta_as`.
  final bool chamadaAdiada;

  /// Pedido agendado: hora de entrega marcada pelo cliente (`scheduled_for`).
  final DateTime? agendadoPara;

  static DateTime? _data(dynamic v) =>
      v == null ? null : DateTime.tryParse(v.toString());

  factory EncomendaAguardar.fromMap(Map<String, dynamic> m) => EncomendaAguardar(
        orderId: m['order_id'].toString(),
        loja: (m['loja'] ?? '—').toString(),
        cliente: m['cliente']?.toString(),
        telefone: m['telefone']?.toString(),
        criadoEm: _data(m['criado_em']),
        encomendadoEm: _data(m['encomendado_em']),
        chamaEstafetaAs: _data(m['chama_estafeta_as']),
        chamadaAdiada: m['chamada_adiada'] == true,
        agendadoPara: _data(m['agendado_para']),
      );

  /// Mesma encomenda com a hora nova que o servidor devolveu ao adiar.
  EncomendaAguardar comHoraAdiada(DateTime novaHora) => EncomendaAguardar(
        orderId: orderId,
        loja: loja,
        cliente: cliente,
        telefone: telefone,
        criadoEm: criadoEm,
        encomendadoEm: encomendadoEm,
        chamaEstafetaAs: novaHora,
        chamadaAdiada: true,
        agendadoPara: agendadoPara,
      );

  /// Lista antiga (`admin_listar_encomendas_telefone`), usada enquanto a
  /// função nova não está no servidor: fica só o que ainda espera.
  static List<EncomendaAguardar> daListaAntiga(List<dynamic> linhas) => linhas
      .map((l) => Map<String, dynamic>.from(l as Map))
      .where((m) =>
          m['estado_pedido'] == 'preparing' &&
          m['libertado_em'] == null &&
          m['cancelado_em'] == null)
      .map(EncomendaAguardar.fromMap)
      .toList();
}

/// "mm:ss" que falta até [alvo]; "a chamar…" quando já passou.
String contagemAteChamar(DateTime? alvo, DateTime agora) {
  if (alvo == null) return '—';
  final s = alvo.difference(agora).inSeconds;
  if (s <= 0) return 'a chamar…';
  final m = s ~/ 60;
  return '${m.toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Respostas `ok:false` de `admin_adiar_chamada_estafeta`, em PT-BR simples.
const motivosAdiarChamada = <String, String>{
  'falta_minutos_ou_hora': 'Escolha os minutos ou a hora.',
  'nao_e_encomenda_por_telefone': 'Este pedido não é de encomenda por telefone.',
  'encomenda_cancelada': 'Este pedido foi cancelado.',
  'estafeta_ja_chamado': 'O estafeta já foi chamado. Não dá para adiar.',
  'pedido_nao_esta_em_preparacao': 'O pedido já não está em preparação.',
  'hora_no_passado_use_chamar_ja':
      'Essa hora já passou. Para chamar agora, use "Chamar estafeta já".',
  'hora_demasiado_longe': 'Hora longe demais (máximo 24 horas).',
};

String motivoAdiarChamada(Object? motivo) =>
    motivosAdiarChamada['$motivo'] ?? 'Não deu para mudar a hora ($motivo).';

/// Instante a mandar ao servidor para a hora [hora]:[minuto] escolhida no
/// relógio de Lisboa. É a de hoje (Lisboa); se essa hora já passou há mais de
/// 12 horas, quer dizer amanhã (ex.: às 23:50 escolher 00:10). Uma hora que
/// passou há pouco fica hoje — o servidor responde "use Chamar estafeta já".
DateTime instanteDaHoraEscolhida(int hora, int minuto, DateTime agora) {
  final p = paredeLisboa(agora);
  var alvo = instanteDeLisboa(DateTime(p.year, p.month, p.day, hora, minuto));
  if (agora.toUtc().difference(alvo) > const Duration(hours: 12)) {
    final amanha = DateTime(p.year, p.month, p.day + 1, hora, minuto);
    alvo = instanteDeLisboa(amanha);
  }
  return alvo;
}

class _EncomendasTelefoneAguardarCardState
    extends State<EncomendasTelefoneAguardarCard> {
  SupabaseClient get _sb => Supabase.instance.client;
  RealtimeChannel? _canal;
  Timer? _relogio;
  Timer? _recarga;
  List<EncomendaAguardar> _pedidos = const [];
  final Set<String> _vistos = {};
  final Set<String> _novos = {};
  bool _primeiraCarga = true;
  bool _semFuncaoNova = false;
  String? _aGravar;
  // Diferença entre o relógio do servidor e o deste aparelho.
  Duration _desvio = Duration.zero;
  SoundService? _somReal;

  @override
  void initState() {
    super.initState();
    _carregar();
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _pedidos.isNotEmpty) setState(() {});
    });
    _recarga =
        Timer.periodic(const Duration(seconds: 20), (_) => _carregar());
    if (widget.rpc != null) return;
    _canal = _sb.channel('admin_encomendas_telefone_aguardar')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'encomendas_telefone',
        callback: (_) => _carregar(),
      ).subscribe();
  }

  @override
  void dispose() {
    _relogio?.cancel();
    _recarga?.cancel();
    final c = _canal;
    _canal = null;
    if (c != null) unawaited(_sb.removeChannel(c));
    super.dispose();
  }

  Future<dynamic> _rpc(String funcao, [Map<String, dynamic>? params]) {
    final f = widget.rpc;
    if (f != null) return f(funcao, params);
    return _sb.rpc(funcao, params: params);
  }

  Future<void> _carregar() async {
    List<EncomendaAguardar> lista;
    try {
      if (_semFuncaoNova) {
        lista = await _carregarListaAntiga();
      } else {
        final r = await _rpc('admin_encomendas_telefone_a_aguardar');
        final m = Map<String, dynamic>.from(r as Map);
        final agoraServidor = DateTime.tryParse('${m['agora']}');
        if (agoraServidor != null) {
          _desvio = agoraServidor.difference(DateTime.now());
        }
        lista = ((m['pedidos'] as List?) ?? const [])
            .map((p) => EncomendaAguardar.fromMap(Map<String, dynamic>.from(p as Map)))
            .toList();
      }
    } on PostgrestException catch (e) {
      // Função nova ainda não aplicada no servidor: usa a lista antiga.
      if (!_semFuncaoNova && (e.code == 'PGRST202' || e.message.contains('Could not find'))) {
        _semFuncaoNova = true;
        return _carregar();
      }
      debugPrint('[EncomendasTelefoneAguardar] ${humanizeAdminRpcError(e)}');
      return;
    } catch (e) {
      debugPrint('[EncomendasTelefoneAguardar] ${humanizeAdminRpcError(e)}');
      return;
    }
    if (!mounted) return;
    final entraram = lista.where((p) => !_vistos.contains(p.orderId)).toList();
    setState(() {
      _pedidos = lista;
      if (!_primeiraCarga) _novos.addAll(entraram.map((p) => p.orderId));
      _novos.retainAll(lista.map((p) => p.orderId));
      _vistos.addAll(lista.map((p) => p.orderId));
    });
    EncomendasTelefoneAguardarCard.aguardar.value = lista.length;
    if (!_primeiraCarga && entraram.isNotEmpty) _tocar();
    _primeiraCarga = false;
  }

  Future<List<EncomendaAguardar>> _carregarListaAntiga() async {
    final r = await _rpc('admin_listar_encomendas_telefone', {'p_dias': 1});
    return EncomendaAguardar.daListaAntiga(r as List);
  }

  void _tocar() {
    if (widget.som != null) return widget.som!();
    unawaited((_somReal ??= SoundService()).playOnce());
  }

  String _hora(DateTime? t) {
    if (t == null) return '—';
    final l = t.toLisboa();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _encomendei(EncomendaAguardar p) async {
    if (_aGravar != null) return;
    setState(() => _aGravar = p.orderId);
    try {
      final r = await _rpc('admin_encomendado_a_loja', {'p_order_id': p.orderId});
      final m = Map<String, dynamic>.from(r as Map);
      _aviso(m['ok'] == true
          ? 'Registrado. O entregador é chamado às ${m['estafeta_chamado_as']}.'
          : 'Já estava encomendado (ou o pedido saiu da fila).');
      await _carregar();
    } catch (e) {
      _aviso(humanizeAdminRpcError(e));
    } finally {
      if (mounted) setState(() => _aGravar = null);
    }
  }

  Future<void> _chamarJa(EncomendaAguardar p) async {
    if (_aGravar != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chamar o entregador já?'),
        content: Text('A loja ${p.loja} disse que fica pronto antes? O pedido entra já na fila dos '
            'entregadores, sem esperar os minutos configurados.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Chamar já')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _aGravar = p.orderId);
    try {
      final r = await _rpc('admin_chamar_estafeta_ja', {'p_order_id': p.orderId});
      final m = Map<String, dynamic>.from(r as Map);
      const motivos = {
        'estafeta_ja_chamado': 'O entregador já tinha sido chamado.',
        'encomenda_cancelada': 'Este pedido foi cancelado.',
        'pedido_nao_esta_em_preparacao': 'O pedido já não está em preparação.',
        'nao_e_encomenda_por_telefone': 'Este pedido não é de encomenda por telefone.',
        'nao_libertou': 'Não deu para chamar agora. Tente de novo.',
      };
      _aviso(m['ok'] == true
          ? 'Entregador chamado às ${m['chamado_as']}.'
          : (motivos[m['motivo']] ?? 'Não deu: ${m['motivo']}'));
      await _carregar();
    } catch (e) {
      _aviso(humanizeAdminRpcError(e));
    } finally {
      if (mounted) setState(() => _aGravar = null);
    }
  }

  /// 29/11/2026: dá mais tempo à loja. A chamada continua automática; só
  /// muda a hora (`admin_adiar_chamada_estafeta`). [minutos] OU [hora].
  Future<void> _adiar(EncomendaAguardar p, {int? minutos, DateTime? hora}) async {
    if (_aGravar != null) return;
    setState(() => _aGravar = p.orderId);
    try {
      final r = await _rpc('admin_adiar_chamada_estafeta', {
        'p_order_id': p.orderId,
        if (minutos != null) 'p_minutos': minutos,
        if (hora != null) 'p_hora': hora.toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 15));
      final m = Map<String, dynamic>.from(r as Map);
      if (m['ok'] == true) {
        final nova = DateTime.tryParse('${m['chama_estafeta_as']}');
        if (mounted && nova != null) {
          setState(() => _pedidos = [
                for (final x in _pedidos) x.orderId == p.orderId ? x.comHoraAdiada(nova) : x,
              ]);
        }
        _aviso('Estafeta vai ser chamado às ${m['chama_as_hhmm'] ?? _hora(nova)}.');
        unawaited(_carregar());
      } else {
        _aviso(motivoAdiarChamada(m['motivo']));
      }
    } on TimeoutException {
      _aviso('Sem resposta do servidor. Verifique a internet e tente de novo.');
    } catch (e) {
      _aviso(humanizeAdminRpcError(e));
    } finally {
      if (mounted) setState(() => _aGravar = null);
    }
  }

  Future<void> _escolherHora(EncomendaAguardar p) async {
    if (_aGravar != null) return;
    final atual = (p.chamaEstafetaAs ?? DateTime.now()).toLisboa();
    final escolhida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: atual.hour, minute: atual.minute),
      helpText: 'Chamar o estafeta às (hora de Lisboa)',
      cancelText: 'Cancelar',
      confirmText: 'Confirmar',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (escolhida == null || !mounted) return;
    await _adiar(p,
        hora: instanteDaHoraEscolhida(
            escolhida.hour, escolhida.minute, DateTime.now().add(_desvio)));
  }

  Widget _botaoAdiar(EncomendaAguardar p, String rotulo, int minutos, bool ocupado) =>
      Expanded(
        child: SizedBox(
          height: 48,
          child: OutlinedButton(
            key: ValueKey('adiar_${minutos}_${p.orderId}'),
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            onPressed: ocupado ? null : () => _adiar(p, minutos: minutos),
            child: Text(rotulo),
          ),
        ),
      );

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Widget _etiqueta(String texto, IconData icone, Color cor) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: cor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, size: 14, color: cor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(texto,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cor)),
          ),
        ]),
      );

  Widget _linha(EncomendaAguardar p, DateTime agora) {
    final novo = _novos.contains(p.orderId);
    final ocupado = _aGravar != null;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: novo ? const Color(0xFFFFEDD5) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: novo ? AppColors.accent : const Color(0xFFFED7AA),
            width: novo ? 2 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            if (novo)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: AppColors.accent, borderRadius: BorderRadius.circular(6)),
                child: const Text('NOVO',
                    style: TextStyle(
                        color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            Expanded(
              child: Text(p.loja,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            Text(contagemAteChamar(p.chamaEstafetaAs, agora),
                key: ValueKey('contagem_${p.orderId}'),
                style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ]),
          const SizedBox(height: 4),
          Text('Cliente: ${p.cliente ?? '—'} · pedido às ${_hora(p.criadoEm)}'),
          Text(
            p.encomendadoEm != null
                ? 'Encomendado à loja às ${_hora(p.encomendadoEm)} · entregador automático às ${_hora(p.chamaEstafetaAs)}'
                : 'Ainda não encomendado à loja · entregador automático às ${_hora(p.chamaEstafetaAs)}',
            style: TextStyle(
                fontSize: 12,
                color: p.encomendadoEm != null ? AppColors.textSubtle : AppColors.warning,
                fontWeight: FontWeight.w600),
          ),
          if (p.chamadaAdiada || p.agendadoPara != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(spacing: 6, runSpacing: 4, children: [
                if (p.chamadaAdiada)
                  _etiqueta('Hora mudada à mão', Icons.edit_calendar, AppColors.accent),
                if (p.agendadoPara != null)
                  _etiqueta('Entrega marcada para ${_hora(p.agendadoPara)}', Icons.schedule,
                      AppColors.primary),
              ]),
            ),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              onPressed: ocupado ? null : () => _chamarJa(p),
              icon: _aGravar == p.orderId
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.two_wheeler),
              label: const Text('Chamar estafeta já'),
            ),
          ),
          const SizedBox(height: 8),
          const Text('Precisa de mais tempo? Adiar a chamada automática:',
              style: TextStyle(fontSize: 12, color: AppColors.textSubtle)),
          const SizedBox(height: 4),
          Row(children: [
            _botaoAdiar(p, '+5 min', 5, ocupado),
            const SizedBox(width: 6),
            _botaoAdiar(p, '+10 min', 10, ocupado),
            const SizedBox(width: 6),
            _botaoAdiar(p, '+15 min', 15, ocupado),
          ]),
          const SizedBox(height: 6),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              key: ValueKey('escolher_hora_${p.orderId}'),
              onPressed: ocupado ? null : () => _escolherHora(p),
              icon: const Icon(Icons.access_time),
              label: const Text('Escolher hora'),
            ),
          ),
          if (p.encomendadoEm == null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: ocupado ? null : () => _encomendei(p),
              icon: const Icon(Icons.check),
              label: const Text('Encomendei à loja'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_pedidos.isEmpty) return const SizedBox.shrink();
    final agora = DateTime.now().add(_desvio);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: const Color(0xFFFFF7ED),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.accent, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const Icon(Icons.phone_in_talk, color: AppColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Encomendas por telefone a aguardar (${_pedidos.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                ),
              ),
            ]),
            const SizedBox(height: 2),
            const Text(
              'A contagem mostra quanto falta para o entregador ser chamado sozinho. '
              'Se a loja já disse que está pronto, toque em "Chamar estafeta já". '
              'Se precisar de mais tempo, adie com +5, +10, +15 min ou escolha a hora.',
              style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
            ),
            if (_semFuncaoNova)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'O nome do cliente aparece quando a função nova for aplicada no servidor.',
                  style: TextStyle(fontSize: 11, color: AppColors.textSubtle),
                ),
              ),
            for (final p in _pedidos) _linha(p, agora),
          ],
        ),
      ),
    );
  }
}
