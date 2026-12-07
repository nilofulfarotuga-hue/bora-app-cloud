import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../services/interruptores_app.dart';
import '../services/levantar_ja_service.dart';
import '../utils/euros.dart' as euros;

/// nota-90 B30 (06/12/2026) — cartão "Levantar já" no ecrã Ganhos do estafeta.
///
/// O valor disponível aparece GRANDE (regra do ganho em número grande). Um
/// toque pede tudo o que está disponível, com confirmação. Sem taxa, mínimo
/// 10 €, uma vez por dia. Interruptor `feature_levantar_ja` desligado (o
/// estado de fábrica) ou servidor sem a função: o cartão não ocupa lugar.
class LevantarJaCartao extends StatefulWidget {
  const LevantarJaCartao({
    super.key,
    this.servico = const LevantarJaService(),
    this.verInterruptor = true,
    this.depoisDeLevantar,
  });

  /// Só para testes: respostas sem ir ao servidor.
  final LevantarJaService servico;

  /// Só para testes: não ler o interruptor (o servidor também o confirma).
  final bool verInterruptor;

  /// Chamado depois de um levantamento aceite (o ecrã recarrega o acerto).
  final VoidCallback? depoisDeLevantar;

  @override
  State<LevantarJaCartao> createState() => LevantarJaCartaoState();
}

class LevantarJaCartaoState extends State<LevantarJaCartao> {
  LevantarJaSaldo _saldo = LevantarJaSaldo.desligado;
  bool _aPedir = false;
  String? _mensagem;
  bool _mensagemErro = false;

  @override
  void initState() {
    super.initState();
    recarregar();
  }

  /// Volta a ler o saldo (o ecrã chama ao puxar para atualizar).
  Future<void> recarregar() async {
    if (widget.verInterruptor &&
        !await InterruptoresApp.instance.ligado(InterruptoresApp.levantarJa)) {
      if (mounted) setState(() => _saldo = LevantarJaSaldo.desligado);
      return;
    }
    final s = await widget.servico.saldo();
    if (mounted) setState(() => _saldo = s);
  }

  Future<void> _levantar() async {
    final contas = _saldo.contas;
    if (contas == null || !_saldo.pode) return;
    final valor = contas.disponivelCents;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Levantar {0}?'.trArgs([euros.eurCents(valor)])),
        content: Text(_saldo.via == 'stripe'
            ? 'Vai já para a tua conta ligada. Sem taxa. Este valor sai do acerto de segunda-feira.'.tr
            : 'Pagamos por MB Way ou transferência em até {0} h. Sem taxa. Este valor sai do acerto de segunda-feira.'.trArgs([_saldo.prazoHoras])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar'.tr)),
          ElevatedButton(
            key: const ValueKey('levantar_ja_confirmar'),
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white),
            child: Text('Levantar'.tr),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _aPedir = true;
      _mensagem = null;
    });
    final r = await widget.servico.pedir(valor);
    if (!mounted) return;
    final l = r.levantamento;
    setState(() {
      _aPedir = false;
      _mensagemErro = !r.ok;
      _mensagem = r.ok && l != null
          ? (l.via == 'stripe'
              ? 'Pedido feito: {0} a caminho da tua conta.'.trArgs([euros.eurCents(l.valorCents)])
              : 'Pedido feito: recebes {0} até {1}.'.trArgs([
                  euros.eurCents(l.valorCents),
                  l.prazoAte == null ? '24 h' : levantarJaQuando(l.prazoAte!),
                ]))
          : levantarJaMotivo(r.erro ?? 'erro', minimoCents: _saldo.minimoCents);
    });
    await recarregar();
    if (r.ok) widget.depoisDeLevantar?.call();
  }

  @override
  Widget build(BuildContext context) {
    final contas = _saldo.contas;
    if (!_saldo.ligado || contas == null) return const SizedBox.shrink();
    final disponivel = contas.disponivelCents;
    final ultimo = _saldo.ultimos.isEmpty ? null : _saldo.ultimos.first;
    const cinza = TextStyle(fontSize: 12, color: AppColors.textSecondary);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        key: const ValueKey('levantar_ja_cartao'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FDF4),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFBBF7D0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bolt, color: AppColors.primary, size: 22),
                const SizedBox(width: 6),
                Text('Levantar já'.tr,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 6),
            Semantics(
              label: 'Disponível para levantar: {0}'.trArgs([euros.eurCents(disponivel)]),
              child: Text(
                euros.eurCents(disponivel),
                key: const ValueKey('levantar_ja_disponivel'),
                style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary),
              ),
            ),
            Text('disponível para levantar agora'.tr, style: cinza),
            const SizedBox(height: 8),
            Text(
              'Ganhaste {0} esta semana · dinheiro em mão {1}'.trArgs([
                euros.eurCents(contas.ganhoCents),
                euros.eurCents(contas.dinheiroEmMaoCents),
              ]),
              style: cinza,
            ),
            if (contas.levantadoSemanaCents > 0)
              Text(
                'Já levantaste {0} esta semana (sai do acerto de segunda).'.trArgs([euros.eurCents(contas.levantadoSemanaCents)]),
                key: const ValueKey('levantar_ja_levantado'),
                style: cinza,
              ),
            if (contas.dividasAntigasCents > 0)
              Text(
                'Descontado o que deves de semanas anteriores: {0}.'.trArgs([euros.eurCents(contas.dividasAntigasCents)]),
                style: cinza,
              ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                key: const ValueKey('levantar_ja_botao'),
                onPressed: (_saldo.pode && !_aPedir) ? _levantar : null,
                icon: _aPedir
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.account_balance_wallet_outlined),
                label: Text(_saldo.pode
                    ? 'Levantar {0}'.trArgs([euros.eurCents(disponivel)])
                    : 'Levantar'.tr),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade300,
                  disabledForegroundColor: Colors.grey.shade600,
                ),
              ),
            ),
            if (!_saldo.pode && _saldo.bloqueio != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  levantarJaMotivo(_saldo.bloqueio,
                      minimoCents: _saldo.minimoCents),
                  key: const ValueKey('levantar_ja_motivo'),
                  style: cinza,
                ),
              ),
            if (_mensagem != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _mensagem!,
                  key: const ValueKey('levantar_ja_mensagem'),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _mensagemErro
                          ? Colors.red.shade700
                          : AppColors.primary),
                ),
              ),
            if (ultimo != null && _mensagem == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Último: {0} · {1}'.trArgs([
                    euros.eurCents(ultimo.valorCents),
                    levantamentoEstadoTexto(ultimo),
                  ]),
                  key: const ValueKey('levantar_ja_ultimo'),
                  style: cinza,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              'Sem taxa · mínimo {0} · uma vez por dia'.trArgs([euros.eurCents(_saldo.minimoCents)]),
              style: cinza,
            ),
          ],
        ),
      ),
    );
  }
}
