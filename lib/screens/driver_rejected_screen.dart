import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_store.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../stores/session_store.dart';
import '../widgets/bora/bora_accent_button.dart';
import 'driver_signup_screen.dart';
import '../l10n/tr.dart';

class DriverRejectedScreen extends StatelessWidget {
  const DriverRejectedScreen({super.key, this.reason = ''});

  final String reason;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.xxxl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(Spacing.xxl),
                decoration: BoxDecoration(
                  color: context.tema.erro.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.cancel_rounded,
                  size: 72,
                  color: context.tema.erro,
                ),
              ),
              const SizedBox(height: Spacing.xxxl),
              Text(
                'Candidatura rejeitada'.tr,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: context.tema.texto,
                ),
                textAlign: TextAlign.center,
              ),
              if (reason.isNotEmpty) ...[
                const SizedBox(height: Spacing.lg),
                Container(
                  padding: const EdgeInsets.all(Spacing.lg),
                  decoration: BoxDecoration(
                    color: context.tema.erro.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(context.tema.raioMd),
                    border: Border.all(
                      color: context.tema.erro.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline,
                          color: context.tema.erro, size: 18),
                      const SizedBox(width: Spacing.sm),
                      Expanded(
                        child: Text(
                          'Motivo: {0}'.trArgs([reason]),
                          style: TextStyle(
                            color: context.tema.erro,
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: Spacing.huge),
              BoraAccentButton(
                label: 'Submeter novamente'.tr,
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const DriverSignupScreen()),
                ),
              ),
              const SizedBox(height: Spacing.md),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed: () {
                    context.read<AuthStore>().logout();
                    context.read<SessionStore>().clearRole();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.tema.erro,
                    side: BorderSide(
                        color: context.tema.erro, width: 1.5),
                  ),
                  child: Text('Sair'.tr),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
