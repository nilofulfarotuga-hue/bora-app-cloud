import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_store.dart';
import '../config/bora_tema.dart';
import '../config/app_spacing.dart';
import '../widgets/bora/bora_mascot.dart';
import '../widgets/bora/bora_primary_button.dart';

import '../l10n/tr.dart';

/// Ecrã "Esqueci-me da palavra-passe" — comum aos três papéis (cliente,
/// estafeta e parceiro). Pede o email e manda o Supabase enviar o link.
///
/// Regra de privacidade: a resposta é **sempre a mesma** quando o servidor
/// aceita o pedido, exista ou não a conta. Caso contrário este ecrã virava
/// um verificador de emails registados para quem o quisesse abusar.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  /// Email já escrito no ecrã de login, para não obrigar a repetir.
  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController =
      TextEditingController(text: widget.initialEmail);
  bool _isProcessing = false;
  bool _sent = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isProcessing = true);

    final outcome =
        await context.read<AuthStore>().resetPassword(_emailController.text);

    if (!mounted) return;
    setState(() => _isProcessing = false);

    switch (outcome) {
      case PasswordResetOutcome.ok:
        setState(() => _sent = true);
      case PasswordResetOutcome.rateLimited:
        _showError('Já pediste há pouco. Tenta daqui a alguns minutos.'.tr);
      case PasswordResetOutcome.emailNotSent:
        _showError(
          'Não conseguimos enviar o email neste momento. Tenta mais tarde ou fala connosco pelo apoio ao cliente.'.tr,
        );
      case PasswordResetOutcome.failed:
        _showError(
          'Não foi possível concluir o pedido. Verifica a ligação à internet e tenta outra vez.'.tr,
        );
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.superficie,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: context.tema.texto,
        // achado-28: o tema põe os ícones das barras a branco; sem isto a seta
        // de voltar não se via neste fundo claro.
        iconTheme: IconThemeData(color: context.tema.texto),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.xxl + 4,
            vertical: Spacing.xxl,
          ),
          child: _sent ? _buildSentState() : _buildForm(),
        ),
      ),
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: BoraMascot(
              variant: BoraMascotVariant.logo,
              size: 72,
              semanticLabel: 'BORA',
            ),
          ),
          const SizedBox(height: Spacing.xxl + 4),
          Text(
            'Esqueceu-se da palavra-passe?'.tr,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: context.tema.texto,
            ),
          ),
          const SizedBox(height: Spacing.xs + 2),
          Text(
            'Indica o email da tua conta Bora. Enviamos-te uma ligação para definires uma palavra-passe nova.'.tr,
            style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
          ),
          const SizedBox(height: Spacing.xxl + 4),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _isProcessing ? null : _submit(),
            decoration: InputDecoration(
              labelText: 'Email'.tr,
              prefixIcon: const Icon(Icons.mail_outline),
            ),
            validator: (value) {
              final email = (value ?? '').trim();
              if (email.isEmpty) return 'Indica o teu email.'.tr;
              if (!email.contains('@') || !email.contains('.')) {
                return 'Email inválido.'.tr;
              }
              return null;
            },
          ),
          const SizedBox(height: Spacing.xxl + 4),
          BoraPrimaryButton(
            label: 'Enviar ligação'.tr,
            loading: _isProcessing,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }

  Widget _buildSentState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Spacing.xxl),
        Center(
          child: Icon(
            Icons.mark_email_read_outlined,
            size: 72,
            color: context.tema.marcaTexto,
          ),
        ),
        const SizedBox(height: Spacing.xxl),
        Text(
          'Vê o teu email'.tr,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: context.tema.texto,
          ),
        ),
        const SizedBox(height: Spacing.md),
        Text(
          'Se este email estiver registado, enviámos-lhe uma ligação para definir uma palavra-passe nova. A ligação é válida durante 1 hora.'.tr,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
        ),
        const SizedBox(height: Spacing.md),
        Text(
          'Não recebeste? Vê a pasta de spam antes de pedir outra vez.'.tr,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: context.tema.textoSecundario),
        ),
        const SizedBox(height: Spacing.xxl + 4),
        BoraPrimaryButton(
          label: 'Voltar a entrar'.tr,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(height: Spacing.xs),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _sent = false),
            child: Text('Usar outro email'.tr),
          ),
        ),
      ],
    );
  }
}
