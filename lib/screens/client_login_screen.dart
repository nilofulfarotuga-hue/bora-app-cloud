import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../services/biometric_auth_service.dart';
import '../services/login_prefs.dart';
import '../services/notification_service.dart';
import '../services/role_switch_helper.dart';
import '../stores/session_store.dart';
import '../widgets/biometric_enrollment_dialog.dart';
import '../widgets/bora/bora_mascot.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/entrada_social_botoes.dart';
import 'forgot_password_screen.dart';
import 'register_client_screen.dart';
import 'role_choice_screen.dart';

import '../l10n/tr.dart';
import '../services/checkout_site.dart';

/// A barra de topo de quem chega aqui a meio de uma compra ("Entrar ou criar
/// conta" + seta de voltar). Fundo claro, por isso o texto e a seta têm de ser
/// escuros: o tema da app põe-nos a branco (barras verdes) e, sem isto, o
/// título e a seta ficavam brancos sobre branco, invisíveis (achado-27,
/// 05/12/2026, visto na web publicada).
PreferredSizeWidget barraEntrarOuCriarConta() => AppBar(
      title: Text('Entrar ou criar conta'.tr),
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.textPrimary,
      iconTheme: const IconThemeData(color: AppColors.textPrimary),
      titleTextStyle: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      elevation: 0,
    );

class ClientLoginScreen extends StatefulWidget {
  const ClientLoginScreen({super.key, this.voltarAoChamador = false});

  /// Aberto por cima de um ecrã (ex.: "Finalizar pedido" sem conta, 26/10):
  /// mostra "Entrar ou criar conta", tem botão de voltar e, depois de entrar
  /// ou criar conta, faz `pop(true)` — a pessoa volta ao MESMO carrinho.
  final bool voltarAoChamador;

  @override
  State<ClientLoginScreen> createState() => _ClientLoginScreenState();
}

class _ClientLoginScreenState extends State<ClientLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController(
    text: '',
  );
  final _passwordController = TextEditingController(
    text: '',
  );
  bool _isProcessing = false;
  bool _obscurePassword = true;
  // L1 — true quando o email foi pré-preenchido com o último login.
  bool _prefilledFromMemory = false;
  // L3 — true quando o aparelho tem biometria E há sessão guardada.
  bool _biometricAvailable = false;
  // MULTI-PAPEL (2026-08-06) — quando `my_roles()` devolve 2+ papéis, o
  // ecrã de escolha é renderizado INLINE (não via Navigator.push): esta
  // tela é devolvida directamente por `_RootNavigator` (sem Navigator
  // próprio), então um `pushReplacement` removeria o `_RootNavigator` da
  // árvore e travava a app depois de escolher o papel (ver CLAUDE.md,
  // "Navigation: _RootNavigator").
  List<Map<String, dynamic>>? _roleChoices;

  @override
  void initState() {
    super.initState();
    _prefillLastEmail();
    _checkBiometric();
  }

  /// L3 — mostra o botão "Entrar com biometria" se o aparelho suporta e o
  /// login biométrico foi ativado neste papel.
  Future<void> _checkBiometric() async {
    final bio = BiometricAuthService.instance;
    final available =
        await bio.isDeviceCapable && await bio.isEnabledFor('client');
    if (mounted && available) {
      setState(() => _biometricAvailable = true);
    }
  }

  /// L3 — digital/rosto → restaura a sessão Supabase guardada → entra.
  /// Fallback sempre disponível: os campos de palavra-passe continuam ali.
  Future<void> _biometricLogin() async {
    FocusScope.of(context).unfocus();
    setState(() => _isProcessing = true);

    final bio = BiometricAuthService.instance;
    final authStore = context.read<AuthStore>();
    final messenger = ScaffoldMessenger.of(context);

    final ok =
        await bio.authenticate('Entra na Bora com a tua digital ou rosto'.tr);
    if (!mounted) return;
    if (!ok) {
      setState(() => _isProcessing = false);
      return;
    }

    final token = await bio.readRefreshToken('client');
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() {
        _biometricAvailable = false;
        _isProcessing = false;
      });
      return;
    }

    final error = await authStore.restoreSessionWithRefreshToken(
      token,
      expectedRole: 'client',
    );
    if (!mounted) return;

    if (error != null) {
      if (error == 'invalid') {
        await bio.disableFor('client');
      }
      if (!mounted) return;
      setState(() {
        if (error == 'invalid') _biometricAvailable = false;
        _isProcessing = false;
      });
      messenger.showSnackBar(SnackBar(
        content: Text(error == 'invalid'
            ? 'Sessão biométrica expirada. Entra com a palavra-passe.'.tr
            : 'Sem ligação. Tenta novamente.'),
      ));
      return;
    }

    // Mesmos passos pós-login do caminho com palavra-passe.
    final authUser = Supabase.instance.client.auth.currentUser;
    if (authUser != null) {
      NotificationService.instance.saveTokenForClient(authUser.id).ignore();
    }

    await _finishClientLogin();
  }

  /// L1 — pré-preenche o campo de email com o último login bem-sucedido.
  Future<void> _prefillLastEmail() async {
    final remembered = await LoginPrefs.lastEmail('client');
    if (!mounted) return;
    if (remembered == null) {
      // 14/12/2026: pedido feito no site do clube → o email que lá escreveu.
      final doSite = CheckoutSite.instance.contacto?.email ?? '';
      if (doSite.isNotEmpty && _emailController.text.isEmpty) {
        setState(() => _emailController.text = doSite);
      }
      return;
    }
    setState(() {
      _emailController.text = remembered;
      _prefilledFromMemory = true;
    });
  }

  /// L1 — "Entrar com outra conta": limpa campos + esquece o email guardado.
  Future<void> _useAnotherAccount() async {
    await LoginPrefs.clearLastEmail('client');
    if (!mounted) return;
    setState(() {
      _prefilledFromMemory = false;
      _emailController.clear();
      _passwordController.clear();
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roleChoices = _roleChoices;
    if (roleChoices != null) {
      return RoleChoiceScreen(roles: roleChoices);
    }
    return Scaffold(
      backgroundColor: context.tema.superficie,
      appBar: widget.voltarAoChamador ? barraEntrarOuCriarConta() : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.xxl + 4,
            vertical: Spacing.xxl,
          ),
          child: Form(
            key: _formKey,
            // L2 (2026-06-12) — AutofillGroup liga os campos ao gestor de
            // senhas do Android (Google Password Manager / Samsung Pass).
            child: AutofillGroup(
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: widget.voltarAoChamador ? Spacing.lg : 56),
                if (widget.voltarAoChamador) ...[
                  Text(
                    'Para finalizar o pedido, entra na tua conta ou cria uma — o teu carrinho fica guardado.'
                        .tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: context.tema.textoSecundario,
                    ),
                  ),
                  const SizedBox(height: Spacing.lg),
                ],

                // ── Logo ──────────────────────────────────────────────
                const Center(
                  child: BoraMascot(
                    variant: BoraMascotVariant.logo,
                    size: 72,
                    semanticLabel: 'BORA',
                  ),
                ),
                const SizedBox(height: Spacing.sm),
                Center(
                  child: Text(
                    'Área do Cliente'.tr,
                    style: TextStyle(
                      fontSize: 14,
                      color: context.tema.textoSecundario,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),

                const SizedBox(height: Spacing.huge - 8),

                // ── Title ─────────────────────────────────────────────
                Text(
                  'Iniciar sessão'.tr,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                ),
                const SizedBox(height: Spacing.xs + 2),
                Text(
                  'Entra com a tua conta de cliente'.tr,
                  style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
                ),

                const SizedBox(height: Spacing.xxl + 4),

                // ── Email ─────────────────────────────────────────────
                Semantics(
                  identifier: 'fld_email',
                  child: TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: InputDecoration(
                      labelText: 'Email'.tr,
                      prefixIcon: const Icon(Icons.email_outlined),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Indica o teu email.'.tr;
                      }
                      if (!value.contains('@')) return 'Email inválido.'.tr;
                      return null;
                    },
                  ),
                ),
                if (_prefilledFromMemory)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed:
                          _isProcessing ? null : _useAnotherAccount,
                      child: Text('Entrar com outra conta'.tr),
                    ),
                  ),
                const SizedBox(height: Spacing.lg),

                // ── Password ──────────────────────────────────────────
                Semantics(
                  identifier: 'fld_password',
                  child: TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: 'Palavra-passe'.tr,
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? 'Mostrar palavra-passe'.tr
                            : 'Esconder palavra-passe'.tr,
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Indica a palavra-passe.'.tr;
                      }
                      return null;
                    },
                  ),
                ),

                const SizedBox(height: Spacing.xxl + 4),

                // ── Login button ──────────────────────────────────────
                Semantics(
                  identifier: 'btn_entrar',
                  child: BoraPrimaryButton(
                    label: 'Entrar'.tr,
                    loading: _isProcessing,
                    onPressed: _submit,
                  ),
                ),
                // ── L3 — biometria ────────────────────────────────────
                if (_biometricAvailable) ...[
                  const SizedBox(height: Spacing.sm),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing ? null : _biometricLogin,
                      icon: const Icon(Icons.fingerprint),
                      label: Text('Entrar com biometria'.tr),
                    ),
                  ),
                ],
                // ── Google (e Apple no iPhone) — 09/11/2026 ───────────
                const SizedBox(height: Spacing.lg),
                EntradaSocialBotoes(
                  separador: 'ou'.tr,
                  separadorEmCima: true,
                  desligado: _isProcessing,
                  aoEntrar: _depoisDaEntradaSocial,
                ),
                const SizedBox(height: Spacing.xs),

                // ── Forgot password ───────────────────────────────────
                Center(
                  child: TextButton(
                    onPressed: _isProcessing ? null : _forgotPassword,
                    child: Text('Esqueci-me da palavra-passe'.tr),
                  ),
                ),
                const SizedBox(height: Spacing.xs),

                // ── Create account ────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton(
                    onPressed: _isProcessing ? null : _criarConta,
                    child: Text('Criar conta'.tr),
                  ),
                ),

                const SizedBox(height: Spacing.lg),
                if (!widget.voltarAoChamador) ...[
                  Center(
                    child: TextButton(
                      onPressed: _isProcessing ? null : _verSemConta,
                      child: Text('Ver a app sem conta'.tr),
                    ),
                  ),
                  Center(
                    child: TextButton(
                      onPressed: _isProcessing ? null : _backToRoles,
                      child: Text('← Voltar à escolha de perfil'.tr),
                    ),
                  ),
                ],
              ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _criarConta() async {
    final criou = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            RegisterClientScreen(voltarAoChamador: widget.voltarAoChamador),
      ),
    );
    if (!mounted) return;
    if (widget.voltarAoChamador && criou == true) {
      Navigator.of(context).pop(true);
    }
  }

  /// Visitante (26/10): sem conta, vê lojas e produtos; a conta pede-se ao
  /// finalizar. Se o painel tiver desligado, avisa.
  Future<void> _verSemConta() async {
    final authStore = context.read<AuthStore>();
    final messenger = ScaffoldMessenger.of(context);
    if (!await authStore.visitantesPodemVer()) {
      messenger.showSnackBar(SnackBar(
        content: Text('De momento é preciso entrar para ver a app.'.tr),
      ));
      return;
    }
    await authStore.entrarComoVisitante();
  }

  void _backToRoles() {
    final sessionStore = context.read<SessionStore>();
    sessionStore.clearRole();
  }

  void _forgotPassword() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ForgotPasswordScreen(initialEmail: _emailController.text.trim()),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isProcessing = true);

    final authStore = context.read<AuthStore>();

    final success = await authStore.loginClientAsync(
      _emailController.text,
      _passwordController.text,
    );

    if (!mounted) return;

    if (!success) {
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Credenciais inválidas.'.tr)),
      );
      return;
    }

    // L2 — sinaliza ao Android que o login terminou: dispara o prompt
    // "Guardar palavra-passe?" do gestor de senhas.
    TextInput.finishAutofillContext();

    // L1 — lembra o email para pré-preencher no próximo login.
    LoginPrefs.saveLastEmail('client', _emailController.text).ignore();

    // Persist FCM token for this client device so push notifications work.
    final authUser = Supabase.instance.client.auth.currentUser;
    if (authUser != null) {
      NotificationService.instance.saveTokenForClient(authUser.id).ignore();
    }

    // L3 — oferece login biométrico (pergunta uma vez; antes do setRole
    // porque o _RootNavigator troca o ecrã assim que o papel muda).
    await maybeOfferBiometricEnrollment(context, 'client');
    if (!mounted) return;

    await _finishClientLogin();
  }

  /// Conta aberta com Google/Apple (o AuthStore já a pôs como cliente). No
  /// ecrã da raiz o `_RootNavigator` troca sozinho para a app; aberto por
  /// cima do carrinho, volta ao carrinho — o mesmo fim da palavra-passe.
  Future<void> _depoisDaEntradaSocial() async {
    if (_isProcessing) return; // a entrada por email trata de si
    await _finishClientLogin();
  }

  /// Pós-login partilhado (palavra-passe + biometria). MULTI-PAPEL
  /// (2026-08-05): se `my_roles()` devolver mais do que um papel utilizável
  /// (ex.: mr.kebab@bora.app é parceiro E cliente), mostra o ecrã de escolha
  /// em vez de entrar direto como cliente.
  Future<void> _finishClientLogin() async {
    final sessionStore = context.read<SessionStore>();

    // Aberto a partir do carrinho: entra como cliente e volta lá. A escolha
    // de perfil (multi-papel) fica para depois — quem está a pagar é cliente.
    if (widget.voltarAoChamador) {
      await sessionStore.setRole(UserRole.client);
      if (!mounted) return;
      setState(() => _isProcessing = false);
      Navigator.of(context).pop(true);
      return;
    }

    final roles = await fetchUiRoles();
    if (!mounted) return;

    if (roles.length >= 2) {
      setState(() {
        _isProcessing = false;
        _roleChoices = roles;
      });
      return;
    }

    await sessionStore.setRole(UserRole.client);
    if (!mounted) return;
    setState(() => _isProcessing = false);
    // No Navigator call — RootNavigator reacts automatically.
  }
}
