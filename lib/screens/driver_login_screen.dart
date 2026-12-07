import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../services/biometric_auth_service.dart';
import '../services/login_prefs.dart';
import '../services/notification_service.dart';
import '../services/roles_service.dart';
import '../stores/driver_store.dart';
import '../stores/session_store.dart';
import '../widgets/biometric_enrollment_dialog.dart';
import '../widgets/bora/bora_primary_button.dart';
import 'driver_pending_screen.dart';
import 'forgot_password_screen.dart';
import 'driver_rejected_screen.dart';
import 'driver_signup_screen.dart';
import 'trabalhar_no_bora_screen.dart';
import '../l10n/tr.dart';

class DriverLoginScreen extends StatefulWidget {
  const DriverLoginScreen({super.key});

  @override
  State<DriverLoginScreen> createState() => _DriverLoginScreenState();
}

class _DriverLoginScreenState extends State<DriverLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController(
    text: '',
  );
  final _passwordController = TextEditingController(
    text: '',
  );
  bool _isProcessing = false;
  bool _obscurePassword = true;
  bool _hasPendingDraft = false;
  // L1 — true quando o email foi pré-preenchido com o último login.
  bool _prefilledFromMemory = false;

  static const _kDraftKey = 'bora_app.signup_draft.driver';

  // L3 — true quando o aparelho tem biometria E há sessão guardada.
  bool _biometricAvailable = false;

  @override
  void initState() {
    super.initState();
    _checkPendingDraft();
    _prefillLastEmail();
    _checkBiometric();
  }

  /// L3 — mostra o botão "Entrar com biometria" se o aparelho suporta e o
  /// login biométrico foi ativado neste papel.
  Future<void> _checkBiometric() async {
    final bio = BiometricAuthService.instance;
    final available =
        await bio.isDeviceCapable && await bio.isEnabledFor('driver');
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

    final token = await bio.readRefreshToken('driver');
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
      expectedRole: 'driver',
    );
    if (!mounted) return;

    if (error != null) {
      if (error == 'invalid') {
        await bio.disableFor('driver');
      }
      if (!mounted) return;
      setState(() {
        if (error == 'invalid') _biometricAvailable = false;
        _isProcessing = false;
      });
      messenger.showSnackBar(SnackBar(
        content: Text(error == 'invalid'
            ? 'Sessão biométrica expirada. Entra com a palavra-passe.'.tr
            : 'Sem ligação. Tenta novamente.'.tr),
      ));
      return;
    }

    final authUser = Supabase.instance.client.auth.currentUser;
    if (authUser == null) {
      setState(() => _isProcessing = false);
      return;
    }

    debugPrint('[DriverLogin] biometric restore OK uid=${authUser.id}');
    await _finishDriverLogin(authUser);
  }

  /// L1 — pré-preenche o campo de email com o último login bem-sucedido.
  Future<void> _prefillLastEmail() async {
    final remembered = await LoginPrefs.lastEmail('driver');
    if (remembered == null || !mounted) return;
    setState(() {
      _emailController.text = remembered;
      _prefilledFromMemory = true;
    });
  }

  /// L1 — "Entrar com outra conta": limpa campos + esquece o email guardado.
  Future<void> _useAnotherAccount() async {
    await LoginPrefs.clearLastEmail('driver');
    if (!mounted) return;
    setState(() {
      _prefilledFromMemory = false;
      _emailController.clear();
      _passwordController.clear();
    });
  }

  Future<void> _checkPendingDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('$_kDraftKey.name') ?? '';
    if (name.isNotEmpty && mounted) {
      setState(() => _hasPendingDraft = true);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.superficie,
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
                if (_hasPendingDraft)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Material(
                      color: context.tema.notaSuave,
                      borderRadius: BorderRadius.circular(context.tema.raioMd),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(context.tema.raioMd),
                        onTap: _continuarCandidatura,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Icon(Icons.edit_note, color: context.tema.nota),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Tens uma candidatura em progresso. Continuar?'.tr,
                                  style: TextStyle(
                                    color: context.tema.nota,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(Icons.arrow_forward_ios, size: 16, color: context.tema.nota),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 32),

                // ── Logo ──────────────────────────────────────────────
                Center(
                  child: RichText(
                    text: TextSpan(
                      children: [
                        TextSpan(
                          text: 'BO',
                          style: TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w900,
                            color: context.tema.marcaTexto,
                            letterSpacing: 2,
                          ),
                        ),
                        TextSpan(
                          text: 'RA',
                          style: TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w900,
                            color: context.tema.nota,
                            letterSpacing: 2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: context.tema.seloNeutroFundo,
                      borderRadius: BorderRadius.circular(context.tema.raioMd),
                    ),
                    child: Text(
                      'Área do Estafeta'.tr,
                      style: TextStyle(
                        fontSize: 14,
                        color: context.tema.seloNeutroTexto,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 40),

                // ── Title ─────────────────────────────────────────────
                Text(
                  'Entrar como estafeta'.tr,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Use o email e palavra-passe da sua conta.'.tr,
                  style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
                ),

                const SizedBox(height: 28),

                // ── Email ─────────────────────────────────────────────
                Semantics(
                  identifier: 'fld_email',
                  child: TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.email],
                    decoration: InputDecoration(
                      labelText: 'Email'.tr,
                      prefixIcon: const Icon(Icons.email_outlined),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Indica o email.'.tr;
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
                const SizedBox(height: 16),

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

                const SizedBox(height: 28),

                // ── Login button ──────────────────────────────────────
                Semantics(
                  identifier: 'btn_entrar_driver',
                  child: BoraPrimaryButton(
                    label: 'Entrar'.tr,
                    loading: _isProcessing,
                    color: context.tema.destaque,
                    onPressed: _submit,
                  ),
                ),
                // ── L3 — biometria ────────────────────────────────────
                if (_biometricAvailable) ...[
                  const SizedBox(height: Spacing.md),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: _isProcessing ? null : _biometricLogin,
                      icon: const Icon(Icons.fingerprint),
                      label: Text('Entrar com biometria'.tr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.tema.nota,
                        side: BorderSide(
                            color: context.tema.nota, width: 1.5),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: Spacing.md),

                // ── Create account ────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton(
                    onPressed: _isProcessing ? null : _goToSignup,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.tema.nota,
                      side: BorderSide(
                          color: context.tema.nota, width: 1.5),
                    ),
                    child: Text('Criar conta'.tr),
                  ),
                ),

                const SizedBox(height: Spacing.md),
                Center(
                  child: TextButton(
                    onPressed: _isProcessing ? null : _forgotPassword,
                    child: Text('Esqueci-me da palavra-passe'.tr),
                  ),
                ),
                Center(
                  child: TextButton(
                    onPressed: _isProcessing ? null : _backToRoles,
                    child: Text('← Voltar à escolha de perfil'.tr),
                  ),
                ),
              ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _backToRoles() {
    final sessionStore = context.read<SessionStore>();
    sessionStore.clearRole();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isProcessing = true);

    final authStore = context.read<AuthStore>();

    final success = await authStore.loginDriverAsync(
      _emailController.text,
      _passwordController.text,
    );

    if (!mounted) return;

    if (!success) {
      setState(() => _isProcessing = false);
      // [Estafeta web 16/09] Palavra-passe errada NUNCA cai em registo: diz-se
      // "Palavra-passe incorrecta" com a ligação "Esqueci a palavra-passe".
      final senhaErrada = authStore.lastDriverLoginError == 'invalid_credentials';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(senhaErrada
              ? 'Palavra-passe incorrecta. Se já tens conta, não cries outra.'.tr
              : 'Email ou palavra-passe incorretos.'.tr),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Esqueci a palavra-passe'.tr,
            onPressed: _forgotPassword,
          ),
        ),
      );
      return;
    }

    // L2 — sinaliza ao Android que o login terminou: dispara o prompt
    // "Guardar palavra-passe?" do gestor de senhas.
    TextInput.finishAutofillContext();

    // L1 — lembra o email para pré-preencher no próximo login.
    LoginPrefs.saveLastEmail('driver', _emailController.text).ignore();

    // Guard: confirm that Supabase session is the real driver, not a guest
    // fallback. loginDriverAsync always calls signInWithPassword, but this
    // double-check prevents any race where the session was overwritten.
    final authUser = Supabase.instance.client.auth.currentUser;
    // UMA CONTA, TODOS OS PERFIS (PADRAO §1.25; corrigido 16/09): o que decide
    // é ter linha em `drivers` (lida em _finishDriverLogin por user_id), não
    // o `bora_role` — que é só o modo em que a app ficou da última vez. Quem
    // usou a app como cliente ontem levava aqui um signOut + "Erro de
    // autenticação" com a palavra-passe certa.
    if (authUser == null) {
      debugPrint('[DriverLogin] sem sessão depois do login — aborta');
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro de autenticação. Tente novamente.'.tr)),
      );
      return;
    }

    debugPrint('[DriverLogin] auth.currentUser.id=${authUser.id}');

    await _finishDriverLogin(authUser);
  }

  /// Pós-login partilhado (palavra-passe + biometria): approval gate →
  /// configura DriverStore → FCM → opt-in biometria → setRole.
  Future<void> _finishDriverLogin(User authUser) async {
    final authStore = context.read<AuthStore>();
    final driverStore = context.read<DriverStore>();
    final sessionStore = context.read<SessionStore>();

    // ── Verificar approval_status ────────────────────────────────────────
    Map<String, dynamic>? driverRow;
    var consultaFalhou = false;
    try {
      // IDENTIDADE (16/09): user_id manda — por `id` a linha não vinha em
      // contas com id ≠ user_id e o gate assumia "approved" às cegas.
      driverRow = await Supabase.instance.client
          .from('drivers')
          .select('approval_status, rejection_reason')
          .eq('user_id', authUser.id)
          .maybeSingle();
    } catch (_) {
      // Rede/RLS a falhar não é "não é estafeta": segue como antes.
      consultaFalhou = true;
    }

    if (!mounted) return;

    final approvalStatus =
        driverRow?['approval_status'] as String? ?? 'approved';

    // PORTÃO POR PAPEL (02/10/2026): entra quem tiver QUALQUER papel
    // aprovado. Perfil de estafeta em falta, pendente ou recusado não prende
    // quem já tem a limpeza ou a lavagem aprovada — o `_RootNavigator` abre o
    // ecrã de trabalho do papel aprovado (ver `PortaoDoPrestador`).
    final estafetaPorAprovar = !consultaFalhou &&
        (driverRow == null || approvalStatus != 'approved');
    if (estafetaPorAprovar) {
      final papeis = await RolesService.mySummary();
      if (!mounted) return;
      if (papeis.cleanerApproved ||
          papeis.washerApproved ||
          papeis.handymanApproved) {
        // Põe o estado do estafeta no valor real (sem linha conta como
        // pendente) para o `_RootNavigator` passar pelo portão.
        await authStore.refreshApprovalStatus();
        if (!mounted) return;
        // Sem oferta de biometria aqui: o restauro biométrico desta porta
        // exige o papel de estafeta, que esta pessoa pode não ter.
        await sessionStore.setRole(UserRole.driver);
        if (!mounted) return;
        setState(() => _isProcessing = false);
        return;
      }
      // Sem linha em `drivers` e com outra candidatura em análise: diz-se
      // qual, em vez de mandar a pessoa candidatar-se a estafeta.
      if (driverRow == null &&
          (papeis.cleanerPending ||
              papeis.washerPending ||
              papeis.handymanPending)) {
        setState(() => _isProcessing = false);
        // Regra 1.18: um caso por papel, sem "o resto é a lavagem".
        final aviso = switch (papeis) {
          RolesSummary(cleanerPending: true) =>
            'A tua candidatura à limpeza está em análise. Avisamos-te assim que estiver decidida.'.tr,
          RolesSummary(washerPending: true) =>
            'A tua candidatura à lavagem de carros está em análise. Avisamos-te assim que estiver decidida.'.tr,
          _ =>
            'A tua candidatura à Casa e manutenção está em análise. Avisamos-te assim que estiver decidida.'.tr,
        };
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(aviso),
          duration: const Duration(seconds: 8),
        ));
        return;
      }
    }

    // Sem linha em `drivers` esta conta ainda não é estafeta: diz-se isso e
    // mantém-se a sessão (nunca se expulsa por causa do perfil).
    if (driverRow == null && !consultaFalhou) {
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Esta conta ainda não tem perfil de trabalho. Toca em "Criar conta" para te candidatares.'.tr),
        duration: const Duration(seconds: 8),
      ));
      return;
    }

    if (approvalStatus == 'pending') {
      // L3 — bounce de aprovação, não "Sair": preserva biometria.
      authStore.logout(wipeBiometrics: false);
      setState(() => _isProcessing = false);
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const DriverPendingScreen()),
      );
      return;
    }

    if (approvalStatus == 'rejected') {
      final reason = driverRow?['rejection_reason'] as String? ?? '';
      // L3 — bounce de aprovação, não "Sair": preserva biometria.
      authStore.logout(wipeBiometrics: false);
      setState(() => _isProcessing = false);
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => DriverRejectedScreen(reason: reason)),
      );
      return;
    }
    // ─────────────────────────────────────────────────────────────────────

    // L3 — o restauro biométrico não passa por loginDriverAsync, por isso
    // _currentDriverStatus ficaria no default 'pending' e o driver_home
    // mostrava o ecrã de análise a um estafeta aprovado. Idempotente no
    // caminho com palavra-passe.
    await authStore.refreshApprovalStatus();
    if (!mounted) return;

    final account = authStore.currentDriver;
    if (account != null) {
      driverStore.configurePrimaryDriver(
        name: account.name,
        phone: account.phone,
        vehicleType: account.vehicleType,
        licensePlate: account.licensePlate,
        driverId: authUser.id,
      );
    }

    // Persist FCM token so the dispatch engine can notify this driver via push.
    // Fire-and-forget: non-critical, must not block navigation.
    NotificationService.instance.saveTokenForDriver(authUser.id);

    // L3 — oferece login biométrico (pergunta uma vez; antes do setRole
    // porque o _RootNavigator troca o ecrã assim que o papel muda).
    await maybeOfferBiometricEnrollment(context, 'driver');
    if (!mounted) return;

    await sessionStore.setRole(UserRole.driver);
    if (!mounted) return;
    setState(() => _isProcessing = false);
    // No Navigator call — RootNavigator reacts automatically.
  }

  /// A candidatura de estafeta que ficou a meio retoma-se onde estava.
  void _continuarCandidatura() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const DriverSignupScreen()),
    );
  }

  void _goToSignup() {
    // Esta porta serve entregas, corridas, limpeza e lavagem. Ia directa ao
    // registo de estafeta, que cria logo a linha em `drivers` — e quem só
    // queria limpar casas ficava com uma ficha de estafeta pendente, sem
    // carta nem veículo (02/10/2026). Agora escolhe-se primeiro a actividade.
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TrabalharNoBoraScreen()),
    );
  }

  void _forgotPassword() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ForgotPasswordScreen(initialEmail: _emailController.text.trim()),
      ),
    );
  }
}
