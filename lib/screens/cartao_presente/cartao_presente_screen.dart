import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/cartao_presente.dart';
import '../../services/cartao_presente_service.dart';
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_primary_button.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import 'cartao_presente_comprar_screen.dart';
import 'cartao_presente_partilhar_screen.dart';
import 'cartao_presente_resgatar_screen.dart';

/// Cartão-presente Bora — a entrada no Perfil (nota-90 · B14, 05/12/2026):
/// oferecer um, usar um código, e ver os que já ofereci (com "Novo link" para
/// quando o link se perdeu).
class CartaoPresenteScreen extends StatefulWidget {
  const CartaoPresenteScreen({super.key, this.servico});

  /// Só para testes.
  final CartaoPresenteService? servico;

  @override
  State<CartaoPresenteScreen> createState() => _CartaoPresenteScreenState();
}

class _CartaoPresenteScreenState extends State<CartaoPresenteScreen> {
  List<CartaoPresenteMeu>? _meus;
  String? _erro;
  String? _aGerar;

  CartaoPresenteService get _servico =>
      widget.servico ?? CartaoPresenteService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_ler());
  }

  Future<void> _ler() async {
    setState(() => _erro = null);
    try {
      final lista = await _servico.meus();
      if (mounted) setState(() => _meus = lista);
    } on CartaoPresenteErro catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  Future<void> _abrir(Widget ecra) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ecra));
    if (mounted) unawaited(_ler());
  }

  Future<void> _novoLink(CartaoPresenteMeu c) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pedir um link novo?'.tr),
        content: Text(
            'O link antigo deixa de funcionar. Quem o tiver já não consegue usar o cartão com ele.'
                .tr),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar'.tr)),
          TextButton(
              key: const Key('cartao_novo_link_sim'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Pedir link novo'.tr)),
        ],
      ),
    );
    if (confirmou != true || !mounted) return;
    setState(() {
      _aGerar = c.id;
      _erro = null;
    });
    try {
      final novo = await _servico.novoLink(c.id);
      if (!mounted) return;
      setState(() => _aGerar = null);
      await _abrir(CartaoPresentePartilharScreen(
        valorCents: c.valorCents,
        codigo: novo.codigo,
        url: novo.url,
        validadeMeses: _mesesAte(c.expiraEm),
        paraNome: c.paraNome ?? '',
      ));
    } on CartaoPresenteErro catch (e) {
      if (!mounted) return;
      setState(() {
        _aGerar = null;
        _erro = e.mensagem;
      });
    }
  }

  static int _mesesAte(DateTime? fim) {
    if (fim == null) return 24;
    final dias = fim.difference(DateTime.now()).inDays;
    return dias <= 0 ? 0 : (dias / 30).ceil();
  }

  static String _dia(DateTime? d) {
    if (d == null) return '';
    final l = horaLisboa(d);
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dd(l.day)}/${dd(l.month)}/${l.year}';
  }

  static String _estado(CartaoPresenteMeu c) {
    if (c.emRevisao) return 'Em análise pela nossa equipa'.tr;
    switch (c.estado) {
      case 'por_pagar':
        return 'À espera do pagamento'.tr;
      case 'pago':
        return 'Por usar · válido até {0}'.trArgs([_dia(c.expiraEm)]);
      case 'resgatado':
        return 'Usado a {0}'.trArgs([_dia(c.resgatadoEm)]);
      case 'expirado':
        return 'Fora do prazo'.tr;
      case 'reembolsado':
        return 'Devolvido'.tr;
      default:
        return c.estado;
    }
  }

  @override
  Widget build(BuildContext context) {
    final meus = _meus;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: 'Cartão-presente'.tr),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _ler,
          child: ListView(
            padding: const EdgeInsets.all(Spacing.lg),
            children: [
              Text(
                'Oferece saldo Bora a quem quiseres. Quem recebe usa-o para pagar pedidos.'
                    .tr,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: Spacing.lg),
              BoraPrimaryButton(
                key: const Key('cartao_oferecer'),
                label: 'Oferecer um cartão-presente'.tr,
                icon: Icons.card_giftcard,
                onPressed: () => _abrir(const CartaoPresenteComprarScreen()),
              ),
              const SizedBox(height: Spacing.sm),
              OutlinedButton.icon(
                key: const Key('cartao_tenho_codigo'),
                onPressed: () => _abrir(const CartaoPresenteResgatarScreen()),
                icon: const Icon(Icons.redeem),
                label: Text('Tenho um código'.tr),
              ),
              const SizedBox(height: Spacing.xxl),
              Text('Os cartões que ofereci'.tr,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: Spacing.sm),
              if (_erro != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.sm),
                  child: Text(_erro!,
                      key: const Key('cartao_lista_erro'),
                      style: const TextStyle(color: AppColors.error)),
                ),
              if (meus == null && _erro == null)
                const Padding(
                  padding: EdgeInsets.all(Spacing.xl),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (meus != null && meus.isEmpty)
                Text('Ainda não ofereceste nenhum cartão-presente.'.tr,
                    style: const TextStyle(color: AppColors.textSecondary))
              else if (meus != null)
                for (final c in meus)
                  Card(
                    key: Key('cartao_meu_${c.id}'),
                    margin: const EdgeInsets.only(bottom: Spacing.sm),
                    child: ListTile(
                      leading: const Icon(Icons.card_giftcard,
                          color: AppColors.primary),
                      title: Text(
                        (c.paraNome ?? '').isEmpty
                            ? eurCents(c.valorCents)
                            : '{0} · para {1}'.trArgs(
                                [eurCents(c.valorCents), c.paraNome!]),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(_estado(c)),
                      trailing: !c.podeReenviar
                          ? null
                          : _aGerar == c.id
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2))
                              : TextButton(
                                  key: Key('cartao_novo_link_${c.id}'),
                                  onPressed: () => _novoLink(c),
                                  child: Text('Novo link'.tr),
                                ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
