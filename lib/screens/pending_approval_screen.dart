import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_store.dart';
import '../config/bora_tema.dart';
import '../config/app_spacing.dart';
import '../stores/partner_appointments_store.dart';
import '../stores/restaurant_store.dart';
import '../stores/session_store.dart';
import '../widgets/aviso_atividade_banner.dart';
import '../widgets/bora/bora_primary_button.dart';

import '../l10n/tr.dart';
/// Tela mostrada APÓS parceiro submeter o signup com sucesso.
/// Status: ⏳ Pendente de aprovação admin (análise típica 24-48h).
///
/// Correcção Sessão 2026-05-26:
/// - Botão "Gerir a minha loja" leva direto ao painel partner (com badge "Pendente")
/// - Não apenas "Voltar ao Login"
///
/// Correcção 2026-07-18 (BUG parceiro-serviços preso neste ecrã pós-aprovação):
/// - O botão nunca confiava num valor local — agora reconsulta sempre o
///   `approval_status` fresco (service_providers ou restaurants, conforme a
///   categoria) antes de decidir se navega para o painel ou se avisa que
///   ainda está em análise/foi recusado.
class PendingApprovalScreen extends StatefulWidget {
  /// Nome da categoria escolhida no registo (`BusinessCategory.name`: restaurant,
  /// store, pharmacy, supermarket, beauty). Usado só para o texto refletir o tipo
  /// de negócio. Null → texto genérico ("O teu negócio").
  final String? categoryName;

  const PendingApprovalScreen({super.key, this.categoryName});

  /// PT-PT: "O teu salão / A tua loja / …" conforme a categoria.
  static String _businessNoun(String? category) {
    switch (category) {
      case 'beauty':
        return 'O teu salão'.tr;
      case 'store':
        return 'A tua loja'.tr;
      case 'pharmacy':
        return 'A tua farmácia'.tr;
      case 'supermarket':
        return 'O teu supermercado'.tr;
      case 'restaurant':
        return 'O teu restaurante'.tr;
      default:
        return 'O teu negócio'.tr;
    }
  }

  @override
  State<PendingApprovalScreen> createState() => _PendingApprovalScreenState();
}

class _PendingApprovalScreenState extends State<PendingApprovalScreen> {
  bool _isChecking = false;

  /// Reconsulta o estado de aprovação FRESCO (nunca confia num valor local
  /// antigo) e só navega para o painel de gestão se estiver realmente
  /// aprovado. Se ainda pending/rejected, avisa e mantém o utilizador aqui.
  Future<void> _handleManageStore() async {
    setState(() => _isChecking = true);

    try {
      final isRestaurant =
          widget.categoryName == null || widget.categoryName == 'restaurant';

      String? status;
      if (isRestaurant) {
        final userId = context.read<AuthStore>().userId;
        if (userId != null) {
          status =
              await context.read<RestaurantStore>().ownRestaurantApprovalStatus(userId);
        }
      } else {
        final provider = await context
            .read<PartnerAppointmentsStore>()
            .loadMyProvider(force: true);
        status = provider?.approvalStatus;
      }

      if (!mounted) return;

      if (status == 'approved') {
        await context.read<SessionStore>().setRole(UserRole.partner);
        if (!mounted) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
        return;
      }

      setState(() => _isChecking = false);
      final message = status == 'rejected'
          ? 'A candidatura foi recusada. Contacta o suporte para mais informação.'.tr
          : 'Ainda em análise. Tenta novamente dentro de algum tempo.'.tr;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isChecking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível verificar o estado. Tenta novamente.'.tr),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categoryName = widget.categoryName;

    return Scaffold(
      backgroundColor: context.tema.superficie,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Spacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: Spacing.xxl),
              // [20/10/2026] Parceiro de serviços: falta o comprovativo de
              // atividade (os restaurantes não veem isto — não são prestadores).
              const AvisoAtividadeBanner(
                  margem: EdgeInsets.only(bottom: Spacing.lg), emCandidatura: true),
              // Ícone de sucesso
              Icon(
                Icons.hourglass_bottom_rounded,
                size: 72,
                color: context.tema.nota,
              ),
              const SizedBox(height: Spacing.xl),

              // Título
              Text(
                'Submetido para Análise'.tr,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: context.tema.marcaTexto,
                ),
              ),
              const SizedBox(height: Spacing.lg),

              // Subtítulo
              Text(
                'Obrigado por se registar!'.tr,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: context.tema.pedra700,
                ),
              ),
              const SizedBox(height: Spacing.xl),

              // Card com detalhes
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Spacing.lg),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.info_outlined,
                            size: 20,
                            color: context.tema.nota,
                          ),
                          const SizedBox(width: Spacing.sm),
                          Expanded(
                            child: Text(
                              '{0} está sob análise'.trArgs([PendingApprovalScreen._businessNoun(categoryName)]),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Spacing.md),
                      Text(
                        'Verificaremos os teus documentos e dados (24-48h típico).'.tr,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.tema.pedra600,
                        ),
                      ),
                      const SizedBox(height: Spacing.md),
                      Text(
                        'Receberás uma notificação assim que formos aprovados.'.tr,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.tema.pedra600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Spacing.xxl),

              // Botão: Gerir a minha loja
              BoraPrimaryButton(
                label: _isChecking ? 'A verificar...'.tr : 'Gerir a Minha Loja'.tr,
                color: context.tema.acao,
                onPressed: _isChecking ? null : _handleManageStore,
              ),
              const SizedBox(height: Spacing.md),

              // Botão secundário: Voltar ao Login
              // app-15-11: igual ao "Terminar sessão" do Perfil. Antes fazia
              // a troca de rota do login a partir do ecrã de entrada, tirava o
              // _RootNavigator da árvore e o parceiro ficava preso no login.
              OutlinedButton(
                onPressed: () async {
                  context.read<AuthStore>().logout();
                  await context.read<SessionStore>().clearRole();
                  if (!context.mounted) return;
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
                child: Text('Voltar ao Login'.tr),
              ),

              const SizedBox(height: Spacing.xl),
            ],
          ),
        ),
      ),
    );
  }
}
