// lib/widgets/home/convite_amigos_faixa.dart
//
// Faixa "Convida um amigo" da home do cliente (nota-90 A2, 05/12/2026).
// Só aparece com o convite por link ligado no painel; o valor do prémio vem do
// servidor. Desligado, sem função ou sem rede, a faixa não aparece.
// Sem laranja: a home já tem o seu elemento laranja.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/convite.dart';
import '../../screens/referral_screen.dart';
import '../../services/convite_service.dart';
import '../../utils/euros.dart';

class ConviteAmigosFaixa extends StatefulWidget {
  const ConviteAmigosFaixa({super.key, this.entrada});

  /// Por omissão, [ConviteEntrada.instance].
  final ConviteEntrada? entrada;

  @override
  State<ConviteAmigosFaixa> createState() => _ConviteAmigosFaixaState();
}

class _ConviteAmigosFaixaState extends State<ConviteAmigosFaixa> {
  ConviteRegras? _regras;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar() async {
    final entrada = widget.entrada ?? ConviteEntrada.instance;
    if (!await entrada.ligado()) return;
    final regras = await entrada.api.regras();
    if (!mounted || !regras.ativo) return;
    setState(() => _regras = regras);
  }

  @override
  Widget build(BuildContext context) {
    final regras = _regras;
    if (regras == null) return const SizedBox.shrink();
    final premio = regras.premioConvidaCents;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.lg, 0, Spacing.lg, Spacing.lg),
      child: Material(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(Radii.lg),
        child: InkWell(
          key: const ValueKey('convite-faixa'),
          borderRadius: BorderRadius.circular(Radii.lg),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ReferralScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.md),
            child: Row(
              children: [
                const Icon(Icons.card_giftcard,
                    color: AppColors.primary, size: 28),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        premio != null && premio > 0
                            ? 'Convida um amigo e ganha {0}'.trArgs([eurCents(premio)])
                            : 'Convida um amigo e ganha Bora Tokens'.tr,
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Em Bora Tokens, para ti e para ele, quando ele receber o 1.º pedido.'.tr,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
