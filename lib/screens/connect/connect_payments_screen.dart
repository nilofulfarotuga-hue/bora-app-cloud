import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/bora_tema.dart';
import '../../widgets/bora/bora_bottom_action_bar.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

import '../../l10n/tr.dart';
/// "Receber pagamentos" — Stripe Connect Express, Fase 1 (2026-08-06).
///
/// Mostra o estado da conta de recebimentos do próprio utilizador e abre o
/// onboarding (ou o painel de pagamentos) no browser externo. Para o parceiro
/// isto é "receber pelo Bora" — a palavra Stripe aparece o mínimo possível.
///
/// [connectRole]: 'partner' | 'provider' | 'driver' | 'cleaner'.
class ConnectPaymentsScreen extends StatefulWidget {
  const ConnectPaymentsScreen({super.key, required this.connectRole});

  final String connectRole;

  @override
  State<ConnectPaymentsScreen> createState() => _ConnectPaymentsScreenState();
}

class _ConnectPaymentsScreenState extends State<ConnectPaymentsScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Supabase.instance.client.rpc(
        'get_my_connect_status',
        params: {'p_role': widget.connectRole},
      );
      if (!mounted) return;
      setState(() {
        _status = res is Map ? Map<String, dynamic>.from(res) : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar o estado. Tenta novamente.'.tr;
        _loading = false;
      });
      debugPrint('[ConnectPayments] load error: $e');
    }
  }

  Future<void> _openOnboarding() async {
    setState(() => _busy = true);
    try {
      final res = await Supabase.instance.client.functions.invoke(
        'stripe-connect-onboard',
        body: {'role': widget.connectRole},
      );
      final data = res.data is Map ? Map<String, dynamic>.from(res.data) : null;
      final url = data?['url'] as String?;
      if (url == null || url.isEmpty) {
        throw Exception(data?['error'] ?? 'sem url');
      }
      final uri = Uri.parse(url);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text('Não foi possível abrir. Verifica a ligação e tenta de novo.'.tr),
          ),
        );
      }
      debugPrint('[ConnectPayments] onboarding error: $e');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // Ao voltar do browser o estado pode já ter mudado via webhook.
        _load();
      }
    }
  }

  String get _statusCode => (_status?['status'] as String?) ?? 'none';

  bool get _isEnabled => _statusCode == 'enabled';

  List<String> get _currentlyDue {
    final req = _status?['requirements'];
    if (req is Map && req['currently_due'] is List) {
      return (req['currently_due'] as List).map((e) => e.toString()).toList();
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(
        title: 'Receber pagamentos'.tr,
        actions: [
          IconButton(
            tooltip: 'Atualizar'.tr,
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 16, 16,
                    BoraBottomActionBar.folgaInferior(context, base: 16)),
                children: [
                  if (_error != null)
                    Card(
                      color: context.tema.erro.withValues(alpha: 0.08),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_error!,
                            style: TextStyle(color: context.tema.erro)),
                      ),
                    )
                  else ...[
                    _statusCard(),
                    const SizedBox(height: 16),
                    if (_currentlyDue.isNotEmpty && !_isEnabled) ...[
                      _missingDataCard(),
                      const SizedBox(height: 16),
                    ],
                    _actionButton(),
                    const SizedBox(height: 24),
                    Text(
                      'Os pagamentos são processados por uma entidade certificada. Depois de configurado, o dinheiro das tuas vendas cai diretamente na tua conta bancária, todas as semanas.'.tr,
                      style: TextStyle(
                          color: context.tema.textoSecundario, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _statusCard() {
    final (label, color, icon) = switch (_statusCode) {
      'enabled' => (
          'A receber normalmente'.tr,
          context.tema.sucesso,
          Icons.check_circle
        ),
      'pending' => (
          'Em verificação'.tr,
          context.tema.aviso,
          Icons.hourglass_top
        ),
      'restricted' => (
          'Bloqueado — faltam dados'.tr,
          context.tema.erro,
          Icons.error_outline
        ),
      'disabled' => (
          'Bloqueado — faltam dados'.tr,
          context.tema.erro,
          Icons.block
        ),
      _ => (
          'Ainda não configurado'.tr,
          context.tema.textoSecundario,
          Icons.account_balance_outlined
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(icon, size: 56, color: color),
            const SizedBox(height: 12),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            if (_statusCode == 'none') ...[
              const SizedBox(height: 8),
              Text(
                'Configura uma vez e recebe as tuas vendas diretamente na tua conta.'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.tema.textoSecundario),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _missingDataCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'O que falta:'.tr,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ..._currentlyDue.map(
              (key) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.chevron_right,
                        size: 18, color: context.tema.textoSecundario),
                    Expanded(child: Text(_ptRequirement(key))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Toca em "Continuar" para completar.'.tr,
              style:
                  TextStyle(color: context.tema.textoSecundario, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionButton() {
    final label = _isEnabled
        ? 'Ver os meus pagamentos'.tr
        : _statusCode == 'none'
            ? 'Começar'.tr
            : 'Continuar'.tr;
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: context.tema.acao,
          foregroundColor: context.tema.sobreAcao,
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
        onPressed: _busy ? null : _openOnboarding,
        icon: _busy
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: context.tema.sobreAcao),
              )
            : Icon(_isEnabled ? Icons.open_in_new : Icons.arrow_forward),
        label: Text(label),
      ),
    );
  }

  /// Traduz as chaves de requisitos da Stripe para PT-PT simples.
  String _ptRequirement(String key) {
    if (key.contains('external_account')) {
      return 'IBAN da tua conta bancária'.tr;
    }
    if (key.contains('verification.document') || key.contains('document')) {
      return 'Documento de identificação (frente e verso)'.tr;
    }
    if (key.contains('dob')) return 'Data de nascimento'.tr;
    if (key.contains('address')) return 'Morada'.tr;
    if (key.contains('phone')) return 'Número de telemóvel'.tr;
    if (key.contains('email')) return 'Email'.tr;
    if (key.contains('tos_acceptance')) return 'Aceitar os termos de utilização'.tr;
    if (key.contains('business_profile')) return 'Dados do negócio'.tr;
    if (key.contains('tax') || key.contains('vat')) return 'NIF / dados fiscais'.tr;
    if (key.contains('bank_account')) return 'Conta bancária'.tr;
    return 'Dados adicionais pedidos na verificação'.tr;
  }
}
