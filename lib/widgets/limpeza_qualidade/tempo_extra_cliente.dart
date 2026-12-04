import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/cleaning_qualidade_models.dart';
import '../../services/limpeza_qualidade_service.dart';

/// App do CLIENTE — «Precisa de mais tempo?» com a limpeza em curso (adendo de 30/11 05:47).
///
/// 1. O cliente escolhe +1 h ou +2 h (máx. 3 h no total) e como paga.
/// 2. A PROFISSIONAL ACEITA PRIMEIRO (5 min). Não se cobra nada antes disso.
/// 3. Depois de aceite: cartão guardado → cobra sozinho; MB Way → aprovar no telemóvel (10 min);
///    dinheiro → fica logo combinado.
/// Preço, limites e prazos vêm do servidor (cleaning_tempo_extra_*). Desligado no painel → nada.
class TempoExtraCliente extends StatefulWidget {
  const TempoExtraCliente({
    super.key,
    required this.bookingId,
    this.api,
    this.intervalo = const Duration(seconds: 5),
    this.agora,
  });

  final String bookingId;
  final LimpezaQualidadeApi? api;
  final Duration intervalo;
  final DateTime Function()? agora;

  @override
  State<TempoExtraCliente> createState() => _TempoExtraClienteState();
}

class _TempoExtraClienteState extends State<TempoExtraCliente> {
  late final LimpezaQualidadeApi _api = widget.api ?? LimpezaQualidadeService();
  TempoExtraEstado _estado = TempoExtraEstado.nada;
  Timer? _timer;
  bool _ocupado = false;

  /// Pedidos já mandados cobrar (o cartão cobra-se uma vez; a Stripe também tem a chave).
  final Set<String> _cobrados = {};
  final _telCtrl = TextEditingController();

  DateTime get _agora => (widget.agora ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _ler();
    if (widget.intervalo > Duration.zero) {
      _timer = Timer.periodic(widget.intervalo, (_) {
        if (_estado.pedidoAberto != null) _ler();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _telCtrl.dispose();
    super.dispose();
  }

  Future<void> _ler() async {
    final e = await _api.tempoExtra(widget.bookingId);
    if (!mounted) return;
    setState(() => _estado = e);
    final p = e.pedidoAberto;
    if (p == null || p.estado != 'a_cobrar') return;
    if (p.metodo == 'card' && !_cobrados.contains(p.id)) {
      _cobrados.add(p.id);
      await _acao(() => _api.cobrarTempoExtra(p.id));
    } else if (p.metodo == 'mbway' && _cobrados.contains(p.id)) {
      await _api.confirmarTempoExtra(p.id).catchError((_) => 'a_cobrar');
    }
  }

  Future<void> _acao(Future<Object?> Function() f) async {
    if (_ocupado) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _ocupado = true);
    try {
      await f();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(mensagemQualidade(e).tr)));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _abrirPedido() async {
    final escolha = await showModalBottomSheet<({int horas, String metodo})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => EscolhaTempoExtra(estado: _estado),
    );
    if (escolha == null || !mounted) return;
    final chave = const Uuid().v4();
    // Equipa: o pedido vive na vaga 1 (o servidor novo diz qual).
    final reserva = _estado.bookingIdPedido ?? widget.bookingId;
    await _acao(() => _api.pedirTempoExtra(reserva, escolha.horas, escolha.metodo, chave));
    await _ler();
  }

  /// 3D Secure: o banco pediu confirmação ao cobrar o cartão guardado.
  Future<void> _confirmarNoBanco(TempoExtraPedido p) async {
    await _acao(() => _api.autenticarTempoExtra(p.id));
    await _ler();
  }

  Future<void> _pagarMbway(TempoExtraPedido p) async {
    final tel = _telCtrl.text.trim();
    if (tel.length < 9) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Escreve o número do MB Way.'.tr)));
      return;
    }
    _cobrados.add(p.id);
    await _acao(() => _api.cobrarTempoExtra(p.id, telefone: tel));
    await _ler();
  }

  Widget _cartao(Widget filho, {Color cor = AppColors.primary}) => Container(
        margin: const EdgeInsets.only(bottom: Spacing.lg),
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: cor.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cor.withValues(alpha: 0.4)),
        ),
        child: filho,
      );

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    if (!e.ligado) return const SizedBox.shrink();
    final p = e.pedidoAberto;

    if (p != null && p.estado == 'pedido') {
      final s = p.segundosParaResponder(_agora);
      return _cartao(
        Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Text(
              p.profissionais > 1
                  ? 'Pediste mais {0} h. À espera que as profissionais aceitem ({1} de {2}) — {3}. Ainda não pagas nada.'
                      .trArgs([p.horas, p.aceites, p.profissionais, '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'])
                  : 'Pediste mais {0} h. À espera que a profissional aceite ({1}). Ainda não pagas nada.'
                      .trArgs([p.horas, '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}']),
              key: const Key('limpeza_tempo_extra_a_espera'),
            ),
          ),
        ]),
      );
    }

    if (p != null && p.estado == 'a_cobrar') {
      if (p.metodo == 'mbway') {
        final enviado = _cobrados.contains(p.id);
        return _cartao(
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('A profissional aceitou! Paga {0} por MB Way.'.trArgs([euros(p.cents)]),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: Spacing.sm),
            if (!enviado) ...[
              TextField(
                key: const Key('limpeza_tempo_extra_tel'),
                controller: _telCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: 'Número do MB Way'.tr, isDense: true),
              ),
              const SizedBox(height: Spacing.sm),
              FilledButton(
                key: const Key('limpeza_tempo_extra_pagar_mbway'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                onPressed: _ocupado ? null : () => _pagarMbway(p),
                child: Text('Pagar com MB Way'.tr),
              ),
            ] else ...[
              Text('Aprova o pagamento na app MB Way. Tens {0} minutos.'.trArgs([
                ((p.pagarAte?.difference(_agora).inMinutes ?? 0).clamp(0, 60)) + 1
              ])),
              TextButton(
                onPressed: _ocupado
                    ? null
                    : () => _acao(() async {
                          await _api.confirmarTempoExtra(p.id);
                          await _ler();
                          return null;
                        }),
                child: Text('Já aprovei'.tr),
              ),
            ],
          ]),
        );
      }
      if (p.metodo == 'card' && p.requerAutenticacao) {
        return _cartao(
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('O teu banco pede confirmação para pagar {0}.'.trArgs([euros(p.cents)]),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: Spacing.sm),
            FilledButton(
              key: const Key('limpeza_tempo_extra_confirmar_banco'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: _ocupado ? null : () => _confirmarNoBanco(p),
              child: Text('Confirmar pagamento'.tr),
            ),
          ]),
        );
      }
      return _cartao(Text(
          p.metodo == 'cash'
              ? 'Combinado. Pagas {0} em dinheiro à profissional.'.trArgs([euros(p.cents)])
              : 'A profissional aceitou. A cobrar {0} no cartão…'.trArgs([euros(p.cents)]),
          key: const Key('limpeza_tempo_extra_a_cobrar')));
    }

    final ultimo = e.ultimo;
    final aviso = switch (ultimo?.estado) {
      'pago' => null,
      'recusado' || 'expirado' => 'A profissional não pode ficar mais tempo hoje. Não pagaste nada.'.tr,
      'falhou' => 'O pagamento do tempo extra não passou. A limpeza acaba à hora marcada.'.tr,
      _ => null,
    };
    final pagas = e.horasPagas;
    final botao = OutlinedButton.icon(
      key: const Key('limpeza_tempo_extra_botao'),
      onPressed: _ocupado ? null : _abrirPedido,
      icon: const Icon(Icons.more_time),
      label: Text('Precisa de mais tempo?'.tr),
    );
    final acaba = e.acabaAs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pagas > 0)
          _cartao(
            Text('Tempo extra confirmado: +{0} h.'.trArgs([pagas]),
                key: const Key('limpeza_tempo_extra_confirmado'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        if (aviso != null)
          _cartao(Text(aviso, key: const Key('limpeza_tempo_extra_aviso')), cor: AppColors.textSecondary),
        // Servidor novo: cartão «A limpeza acaba às HH:MM» com o botão dentro (adendo 30/11 05:47).
        if (acaba != null && e.emCurso)
          _cartao(
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.schedule, color: AppColors.primary, size: 20),
                const SizedBox(width: Spacing.sm),
                Expanded(
                  child: Text('A limpeza acaba às {0}'.trArgs([horaCurta(acaba)]),
                      key: const Key('limpeza_tempo_extra_acaba_as'),
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                ),
              ]),
              if (e.podePedir) ...[
                const SizedBox(height: Spacing.sm),
                botao,
              ] else if (e.semTempoPorOutraLimpeza && e.dentroDaJanela) ...[
                const SizedBox(height: Spacing.xs),
                Text(
                  'A profissional tem outra limpeza a seguir: hoje não dá para ficar mais tempo.'.tr,
                  key: const Key('limpeza_tempo_extra_sem_tempo'),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ]),
          )
        else if (e.podePedir)
          Padding(padding: const EdgeInsets.only(bottom: Spacing.lg), child: botao),
      ],
    );
  }
}

/// «14:05» na hora do aparelho (Portugal).
String horaCurta(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// Folha de baixo: +1 h / +2 h e a forma de pagar. Devolve (horas, metodo) ou null.
class EscolhaTempoExtra extends StatefulWidget {
  const EscolhaTempoExtra({super.key, required this.estado});
  final TempoExtraEstado estado;

  @override
  State<EscolhaTempoExtra> createState() => _EscolhaTempoExtraState();
}

class _EscolhaTempoExtraState extends State<EscolhaTempoExtra> {
  late int _horas = widget.estado.opcoesHoras.first;
  late String _metodo = widget.estado.metodos.contains(widget.estado.metodoReserva)
      ? widget.estado.metodoReserva
      : widget.estado.metodos.first;

  /// O meio de pagamento aparece numa linha com «Trocar»; só abre a lista quando se toca.
  bool _aTrocar = false;

  String _nomeMetodo(String m) => switch (m) {
        'card' => 'Cartão •••• {0}'.trArgs([widget.estado.cartaoLast4 ?? '']),
        'mbway' => 'MB Way'.tr,
        _ => 'Dinheiro'.tr,
      };

  @override
  Widget build(BuildContext context) {
    final e = widget.estado;
    // Equipa: preço/h × n.º de profissionais (cada uma recebe a sua parte).
    final porHora = e.centsPorHoraTotal;
    final total = _horas * porHora;
    final proxima = e.proximaAs;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            Spacing.lg, Spacing.lg, Spacing.lg, Spacing.lg + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Precisa de mais tempo?'.tr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: Spacing.xs),
            Text('A profissional aceita primeiro. Só pagas depois de ela aceitar.'.tr,
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: Spacing.md),
            Wrap(spacing: Spacing.sm, children: [
              for (final h in e.opcoesHoras)
                ChoiceChip(
                  key: Key('limpeza_tempo_extra_h$h'),
                  label: Text('+{0} h · {1}'.trArgs([h, euros(h * porHora)])),
                  selected: _horas == h,
                  selectedColor: AppColors.primaryLight,
                  onSelected: (_) => setState(() => _horas = h),
                ),
            ]),
            // Conflito: o servidor já diz quanto tempo dá antes da limpeza seguinte dela.
            if (e.limiteMotivo == 'outra_limpeza' && proxima != null) ...[
              const SizedBox(height: Spacing.xs),
              Text(
                'A profissional tem outra limpeza às {0}: dá no máximo +{1} h.'
                    .trArgs([horaCurta(proxima), e.horasRestantes]),
                key: const Key('limpeza_tempo_extra_limite'),
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ],
            if (e.profissionais > 1) ...[
              const SizedBox(height: Spacing.xs),
              Text('São {0} profissionais: {1} por hora cada uma. Todas têm de aceitar.'
                      .trArgs([e.profissionais, euros(e.centsPorHora)]),
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            ],
            const SizedBox(height: Spacing.md),
            // Meio de pagamento visível, com «Trocar».
            Row(children: [
              Expanded(
                child: Text('Pagas com: {0}'.trArgs([_nomeMetodo(_metodo)]),
                    key: const Key('limpeza_tempo_extra_meio'),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              if (e.metodos.length > 1)
                TextButton(
                  key: const Key('limpeza_tempo_extra_trocar'),
                  onPressed: () => setState(() => _aTrocar = !_aTrocar),
                  child: Text('Trocar'.tr),
                ),
            ]),
            if (_aTrocar)
              for (final m in e.metodos)
                ListTile(
                  key: Key('limpeza_tempo_extra_m_$m'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  onTap: () => setState(() {
                    _metodo = m;
                    _aTrocar = false;
                  }),
                  leading: Icon(_metodo == m ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: _metodo == m ? AppColors.primary : AppColors.textSubtle),
                  title: Text(_nomeMetodo(m)),
                ),
            const SizedBox(height: Spacing.sm),
            Text('Total: {0} ({1} por hora)'.trArgs([euros(total), euros(porHora)]),
                key: const Key('limpeza_tempo_extra_total'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: Spacing.md),
            FilledButton(
              key: const Key('limpeza_tempo_extra_pedir'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary, minimumSize: const Size.fromHeight(48)),
              onPressed: () => Navigator.pop(context, (horas: _horas, metodo: _metodo)),
              child: Text((_horas == 1 ? 'Pedir mais 1 hora — {1}' : 'Pedir mais {0} horas — {1}')
                  .trArgs([_horas, euros(total)])),
            ),
          ],
        ),
      ),
    );
  }
}
