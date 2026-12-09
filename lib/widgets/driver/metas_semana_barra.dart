import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../l10n/tr.dart';
import '../../models/metas_semana_model.dart';
import '../../services/interruptores_app.dart';
import '../../services/metas_semana_service.dart';

/// nota-90 B31 (06/12/2026) — barra "Metas da semana" no início do estafeta.
///
/// "15 entregas = 5,00 €; 30 entregas = mais 7,00 €", pago no acerto de
/// segunda-feira. Some por completo com `feature_metas_semana` desligado (nasce
/// desligado) ou quando o servidor diz que não há metas nesta semana. Os
/// números vêm todos do servidor (`metas_semana_meu_progresso`); o ganho
/// aparece em número grande (regra do Danilo para o que o estafeta recebe).
class MetasSemanaBarra extends StatefulWidget {
  const MetasSemanaBarra({
    super.key,
    this.recarregarQuando,
    this.servico,
    this.ligadoParaTeste,
    this.margem = const EdgeInsets.only(top: 8),
    this.dados,
    this.comCartao = true,
    this.esconderValores = false,
  });

  /// O olho do topo do estafeta: esconde o bónus ganho (os degraus ficam).
  final bool esconderValores;

  /// topo-estafeta-uber (08/12/2026): o topo do estafeta já leu as metas (para
  /// a tira fina). Com `dados`, a barra só desenha — não lê nada outra vez.
  final MetasSemana? dados;

  /// `false` dentro de outro cartão (a página "Metas" do topo): sem sombra
  /// nem fundo próprio.
  final bool comCartao;

  /// Quando notifica (uma entrega acabou), a barra volta a ler o progresso.
  final Listenable? recarregarQuando;

  /// Para testes: serviço com RPC falsa.
  final MetasSemanaService? servico;

  /// Para testes: salta a leitura do interruptor.
  final bool? ligadoParaTeste;

  final EdgeInsets margem;

  @override
  State<MetasSemanaBarra> createState() => _MetasSemanaBarraState();
}

class _MetasSemanaBarraState extends State<MetasSemanaBarra> {
  static const _verde = Color(0xFF16A34A);

  late final MetasSemanaService _servico = widget.servico ?? MetasSemanaService();
  MetasSemana _m = const MetasSemana();
  bool _ligado = false;

  // O store dos pedidos notifica muitas vezes (tempo real): relê no máximo uma
  // vez a cada 15 s, e sempre uma última vez depois da última notificação.
  static const _intervalo = Duration(seconds: 15);
  DateTime? _lidoEm;
  Timer? _agendado;

  @override
  void initState() {
    super.initState();
    if (widget.dados != null) return;
    widget.recarregarQuando?.addListener(_pedirLeitura);
    _arrancar();
  }

  @override
  void dispose() {
    widget.recarregarQuando?.removeListener(_pedirLeitura);
    _agendado?.cancel();
    super.dispose();
  }

  void _pedirLeitura() {
    if (!_ligado || _agendado != null) return;
    final desde = _lidoEm == null ? _intervalo : DateTime.now().difference(_lidoEm!);
    final espera = desde >= _intervalo ? Duration.zero : _intervalo - desde;
    _agendado = Timer(espera, () {
      _agendado = null;
      _ler();
    });
  }

  Future<void> _arrancar() async {
    final ligado = widget.ligadoParaTeste ??
        await InterruptoresApp.instance.ligado(InterruptoresApp.metasSemana);
    if (!mounted) return;
    _ligado = ligado;
    if (ligado) await _ler();
  }

  Future<void> _ler() async {
    if (!_ligado) return;
    _lidoEm = DateTime.now();
    final m = await _servico.meuProgresso();
    if (mounted) setState(() => _m = m);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.dados ?? _m;
    if ((widget.dados == null && !_ligado) || !m.mostrar) {
      return const SizedBox.shrink();
    }
    final prox = m.proximo;
    final String frase;
    if (prox == null) {
      frase = 'Chegaste a todas as metas desta semana. Muito bem!'.tr;
    } else if (m.tetoEsgotado) {
      frase = 'O bónus desta semana já acabou para todos. Há metas novas na segunda-feira.'.tr;
    } else {
      frase = 'Faltam {0} entregas para mais {1}'.trArgs([m.faltam, eurosMeta(prox.bonusCents)]);
    }

    return Padding(
      padding: widget.margem,
      child: Material(
        key: const Key('metas_semana_barra'),
        color: widget.comCartao ? Theme.of(context).cardColor : Colors.transparent,
        elevation: widget.comCartao ? 2 : 0,
        borderRadius: BorderRadius.circular(14),
        child: Semantics(
          label: 'Metas da semana: {0} entregas, bónus {1}'
              .trArgs([m.entregas, eurosMeta(m.bonusGanhoCents)]),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.flag_outlined, color: _verde, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Metas da semana'.tr,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          Text(
                            '{0} de {1} entregas'.trArgs([m.entregas, m.alvoFinal]),
                            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          widget.esconderValores ? '•,•• €' : eurosMeta(m.bonusGanhoCents),
                          key: const Key('metas_semana_bonus'),
                          style: const TextStyle(
                              fontSize: 26, fontWeight: FontWeight.w800, color: _verde),
                        ),
                        Text('bónus ganho'.tr,
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _Barra(metas: m, cor: _verde),
                const SizedBox(height: 8),
                Text(frase,
                    key: const Key('metas_semana_frase'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('O bónus entra no acerto de segunda-feira.'.tr,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A barra com uma marca em cada degrau ("15 · +5,00 €").
class _Barra extends StatelessWidget {
  const _Barra({required this.metas, required this.cor});

  final MetasSemana metas;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    final fim = metas.alvoFinal;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              key: const Key('metas_semana_progresso'),
              value: metas.progresso,
              minHeight: 10,
              color: cor,
              backgroundColor: cor.withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 18,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final d in metas.degraus)
                  Positioned(
                    right: fim <= 0 ? 0 : (w - w * d.entregas / fim).clamp(0.0, w),
                    child: Text(
                      '${d.entregas} · +${eurosMeta(d.bonusCents)}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: d.atingido ? FontWeight.w700 : FontWeight.w500,
                        color: d.atingido ? cor : AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    });
  }
}
