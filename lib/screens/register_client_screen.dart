import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../models/convite.dart';
import '../services/convite_service.dart';
import '../services/multi_role_signup.dart';
import '../stores/session_store.dart';
import '../utils/contact_validators.dart';
import '../widgets/bora/bora_mascot.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/entrada_social_botoes.dart';
import '../widgets/terms_link_text.dart';
import 'client_login_screen.dart';
import 'welcome_address_screen.dart';

import '../l10n/tr.dart';
import '../services/checkout_site.dart';

/// Sessão 2026-05-26 — refactor signup cliente alinhado com Uber/Glovo:
/// - Foto opcional REMOVIDA (causa de Activity recreation crash em Samsung A36).
///   Foto pode ser adicionada depois em ProfileScreen.
/// - Draft persistence (SharedPreferences) — sobrevive a kill do processo.
/// - "Continuar com Google" (e Apple no iPhone) — 09/11/2026, ver
///   `services/entrada_social_cliente.dart`. Interruptores no painel
///   (`login_google_ativo` / `login_apple_ativo`), já não por dart-define.
/// - Após signup OK → navega para WelcomeAddressScreen (morada opcional).
class RegisterClientScreen extends StatefulWidget {
  const RegisterClientScreen({super.key, this.voltarAoChamador = false});

  /// Aberto a partir do carrinho (26/10): no fim faz `pop(true)` em vez de
  /// abrir a morada de boas-vindas — a pessoa volta ao MESMO carrinho.
  final bool voltarAoChamador;

  @override
  State<RegisterClientScreen> createState() => _RegisterClientScreenState();
}

class _RegisterClientScreenState extends State<RegisterClientScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _referralCodeController = TextEditingController();

  bool _isSubmitting = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _acceptedTerms = false;

  // nota-90 A2 (05/12/2026): convite por link. Só com o interruptor ligado.
  bool _conviteLigado = false;
  OrigemConvite _origemConvite = OrigemConvite.codigo;
  String? _avisoConvite;

  static const _kDraftKey = 'bora_app.signup_draft.client';

  @override
  void initState() {
    super.initState();
    _restoreDraft().then((_) {
      _usarContactoDoSite();
      _prepararConvite();
    });
  }

  /// nota-90 A2: quem chegou por um link de convite já traz o código (web, ou
  /// a app aberta pelo link no telemóvel). Quem instalou a app primeiro: a
  /// página do link copiou o código e este ecrã lê-o da área de transferência
  /// (iPhone e Android): só aqui, só se tiver o formato de um código da Bora
  /// (nunca se guarda outro texto), e diz-se à pessoa que foi lido. Também se
  /// pode colar ou escrever à mão.
  Future<void> _prepararConvite() async {
    try {
      final entrada = ConviteEntrada.instance;
      if (!await entrada.ligado() || !mounted) return;
      setState(() => _conviteLigado = true);
      if (_referralCodeController.text.trim().isNotEmpty) return;
      final pendente = await entrada.pendente();
      if (!mounted || _referralCodeController.text.trim().isNotEmpty) return;
      if (pendente != null) {
        setState(() {
          _referralCodeController.text = pendente.codigo;
          _origemConvite = pendente.origem;
          _avisoConvite =
              'Vieste por um convite: o código já está preenchido.'.tr;
        });
        return;
      }
      final plataforma = defaultTargetPlatform;
      if (kIsWeb ||
          (plataforma != TargetPlatform.iOS &&
              plataforma != TargetPlatform.android)) {
        return;
      }
      final copiado = await Clipboard.getData(Clipboard.kTextPlain);
      final codigo = CodigoConvite.daAreaDeTransferencia(copiado?.text);
      if (codigo == null ||
          !mounted ||
          _referralCodeController.text.trim().isNotEmpty) {
        return;
      }
      setState(() {
        _referralCodeController.text = codigo;
        _origemConvite = plataforma == TargetPlatform.iOS
            ? OrigemConvite.linkIos
            : OrigemConvite.linkAndroid;
        _avisoConvite =
            'Lemos o código que copiaste na página do convite. Se não for teu, apaga-o.'.tr;
      });
    } catch (e) {
      debugPrint('[Convite] preparar o registo falhou: $e');
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _referralCodeController.dispose();
    super.dispose();
  }

  void _saveDraft() {
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString('$_kDraftKey.name', _nameController.text);
      prefs.setString('$_kDraftKey.email', _emailController.text);
      prefs.setString('$_kDraftKey.phone', _phoneController.text);
      prefs.setString('$_kDraftKey.referral', _referralCodeController.text);
    });
  }

  Future<void> _restoreDraft() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final name = prefs.getString('$_kDraftKey.name') ?? '';
    final email = prefs.getString('$_kDraftKey.email') ?? '';
    final phone = prefs.getString('$_kDraftKey.phone') ?? '';
    final referral = prefs.getString('$_kDraftKey.referral') ?? '';
    if (name.isEmpty && email.isEmpty && phone.isEmpty && referral.isEmpty) {
      return;
    }
    setState(() {
      if (name.isNotEmpty) _nameController.text = name;
      if (email.isNotEmpty) _emailController.text = email;
      if (phone.isNotEmpty) _phoneController.text = phone;
      if (referral.isNotEmpty) _referralCodeController.text = referral;
    });
  }

  /// 14/12/2026: quem fez o pedido no site do clube já escreveu nome, email e
  /// telemóvel lá — entram aqui (são mais recentes do que um rascunho antigo).
  void _usarContactoDoSite() {
    final c = CheckoutSite.instance.contacto;
    if (c == null || !mounted) return;
    setState(() {
      if (c.nome.isNotEmpty) _nameController.text = c.nome;
      if (c.email.isNotEmpty) _emailController.text = c.email;
      if (c.telefone.isNotEmpty) _phoneController.text = c.telefone;
    });
  }

  void _clearDraft() {
    SharedPreferences.getInstance().then((prefs) {
      for (final key in ['name', 'email', 'phone', 'referral']) {
        prefs.remove('$_kDraftKey.$key');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: context.tema.superficie,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: Text('Criar conta'.tr),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              Spacing.xxl,
              Spacing.sm,
              Spacing.xxl,
              Spacing.xxxl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const BoraMascot(
                  variant: BoraMascotVariant.logo,
                  size: 56,
                  semanticLabel: 'BORA',
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                  'A tua app de entregas'.tr,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: context.tema.textoSuave),
                ),
                const SizedBox(height: 24),

                EntradaSocialBotoes(
                  separador: 'ou regista-te por email'.tr,
                  desligado: _isSubmitting,
                  aoEntrar: _depoisDaEntradaSocial,
                ),

                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Nome completo'.tr,
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                  onChanged: (_) => _saveDraft(),
                  validator: (v) => validarNomeCliente(v)?.tr,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'Email'.tr,
                    prefixIcon: const Icon(Icons.email_outlined),
                  ),
                  onChanged: (_) => _saveDraft(),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Indica o teu email.'.tr;
                    }
                    if (!emailBemFormado(v)) return 'Email inválido.'.tr;
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'Telemóvel'.tr,
                    prefixIcon: const Icon(Icons.phone_rounded),
                  ),
                  onChanged: (_) => _saveDraft(),
                  validator: (v) => validarTelemovelPt(v)?.tr,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'Palavra-passe'.tr,
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword
                          ? 'Mostrar palavra-passe'.tr
                          : 'Esconder palavra-passe'.tr,
                      icon: Icon(_obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  validator: (v) => (v == null || v.length < 6)
                      ? 'Mínimo 6 caracteres.'.tr
                      : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _confirmPasswordController,
                  obscureText: _obscureConfirm,
                  decoration: InputDecoration(
                    labelText: 'Confirmar palavra-passe'.tr,
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _obscureConfirm
                          ? 'Mostrar palavra-passe'.tr
                          : 'Esconder palavra-passe'.tr,
                      icon: Icon(_obscureConfirm
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                    ),
                  ),
                  validator: (v) {
                    if (v != _passwordController.text) {
                      return 'As palavras-passe não coincidem.'.tr;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _referralCodeController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: _conviteLigado
                        ? 'Tens um convite? (opcional)'.tr
                        : 'Código de convite (opcional)'.tr,
                    hintText: 'Ex: BORA-ABC-1234'.tr,
                    helperText: _avisoConvite,
                    helperMaxLines: 3,
                    prefixIcon: const Icon(Icons.card_giftcard_outlined),
                  ),
                  onChanged: (_) {
                    // Mexeu no código à mão: deixa de ser "o do link".
                    _origemConvite = OrigemConvite.codigo;
                    if (_avisoConvite != null) {
                      setState(() => _avisoConvite = null);
                    }
                    _saveDraft();
                  },
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  value: _acceptedTerms,
                  onChanged: _isSubmitting
                      ? null
                      : (v) => setState(() => _acceptedTerms = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  activeColor: context.tema.nota,
                  title: const TermsLinkText(),
                ),
                const SizedBox(height: 16),
                BoraPrimaryButton(
                  label: 'Criar conta'.tr,
                  loading: _isSubmitting,
                  color: context.tema.acao,
                  onPressed: _acceptedTerms ? _submit : null,
                ),
                const SizedBox(height: 20),
                // Wrap (09/11/2026): com letra grande o "Iniciar sessão" passa
                // para a linha de baixo em vez de transbordar (o Row rebentava).
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Já tenho conta?'.tr,
                        style: TextStyle(color: context.tema.pedra600)),
                    TextButton(
                      onPressed: () => widget.voltarAoChamador
                          // Veio do "Entrar ou criar conta": volta a ele.
                          ? Navigator.of(context).pop(false)
                          : Navigator.of(context).pushReplacement(
                              MaterialPageRoute(
                                builder: (_) => const ClientLoginScreen(),
                              ),
                            ),
                      child: Text(
                        'Iniciar sessão'.tr,
                        style: TextStyle(
                            color: context.tema.nota,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Conta aberta com Google/Apple (o AuthStore já a pôs como cliente): o
  /// mesmo fim do registo por email — código de convite, papel, rascunho
  /// apagado e a morada de boas-vindas (ou volta ao carrinho).
  Future<void> _depoisDaEntradaSocial() async {
    if (_isSubmitting) return; // o caminho do email trata da navegação
    final sessionStore = context.read<SessionStore>();
    setState(() => _isSubmitting = true);
    await _aplicarCodigoDeConvite();
    await sessionStore.setRole(UserRole.client);
    _clearDraft();
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (widget.voltarAoChamador) {
      Navigator.of(context).pop(true);
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const WelcomeAddressScreen()),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSubmitting = true);

    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;
    final name = _nameController.text.trim();
    // Grava sempre os 9 dígitos nacionais: o mesmo número escrito como
    // "+351 912 345 678" ou "912345678" tem de dar a MESMA ficha.
    final phone = normalizarTelemovelPt(_phoneController.text) ??
        _phoneController.text.trim();

    final authStore = context.read<AuthStore>();
    final sessionStore = context.read<SessionStore>();

    final error = await authStore.registerClientAsync(
      name: name,
      email: email,
      phone: phone,
      password: password,
      consentAcceptedAt: DateTime.now().toUtc(),
    );

    if (!mounted) return;

    if (error != null) {
      // MULTI-PAPEL (2026-07-31): estafeta/parceiro que também quer ser
      // cliente. Pede a palavra-passe, autentica e acrescenta só o papel de
      // cliente (não precisa de aprovação nem de linha em tabela nenhuma).
      if (isEmailAlreadyRegistered(error)) {
        final outcome = await promptSignInToAddProfile(
          context: context,
          email: email,
          perfil: 'cliente',
        );
        if (!mounted) return;
        if (outcome != ExistingAccountOutcome.signedIn) {
          setState(() => _isSubmitting = false);
          return; // Nunca criar perfil sem autenticar.
        }
        try {
          await Supabase.instance.client.rpc('add_client_role_to_me');
        } catch (e) {
          debugPrint('add_client_role_to_me falhou => $e');
        }
      } else {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
        return;
      }
    }

    await _aplicarCodigoDeConvite();

    await sessionStore.setRole(UserRole.client);
    _clearDraft();

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    // Navega para WelcomeAddressScreen — morada opcional + onboarding tooltip.
    // Após WelcomeAddressScreen, _RootNavigator detecta currentClient != null
    // e renderiza ClientMainScreen.
    if (widget.voltarAoChamador) {
      Navigator.of(context).pop(true);
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const WelcomeAddressScreen()),
    );
  }

  /// Código (opcional) escrito no registo. Falha nunca bloqueia o signup.
  /// Serve o registo por email e a entrada com Google/Apple.
  Future<void> _aplicarCodigoDeConvite() async {
    // O campo aceita DOIS tipos de código e o utilizador não tem de saber a
    // diferença: código de amigo (referral) e código promocional (ex.: o
    // BEMVINDO da publicidade). Tenta-se primeiro o referral; se o código não
    // existir nessa tabela, tenta-se o promocional antes de desistir.
    final referralCode = _referralCodeController.text.trim().toUpperCase();
    if (referralCode.isNotEmpty) {
      // nota-90 A2: com o convite por link ligado, o código vai pelo caminho
      // novo (que guarda de onde veio e o aparelho, para o antifraude). Sem
      // rede, o código fica guardado e é aplicado sozinho depois (06/12).
      final entrada = ConviteEntrada.instance;
      if (await entrada.ligado()) {
        final r = await entrada.aplicarNoRegisto(referralCode,
            origem: _origemConvite);
        final String? dizer;
        switch (r) {
          case ResultadoConvite.aplicado:
            dizer =
                'Convite aplicado. Os Bora Tokens chegam quando receberes o teu 1.º pedido.'.tr;
          case ResultadoConvite.proprioCodigo:
            dizer = 'Esse código é o teu: não dá para te convidares a ti.'.tr;
          case ResultadoConvite.jaTemConvite:
            dizer = 'Esta conta já entrou com um convite.'.tr;
          case ResultadoConvite.contaAntiga:
            dizer =
                'O convite é para contas novas: esta conta já tem pedidos entregues.'.tr;
          case ResultadoConvite.codigoInvalido:
            await _tentarCodigoPromocional(referralCode);
            return;
          case ResultadoConvite.erro:
            // Sem rede: o código ficou guardado e é aplicado sozinho assim
            // que houver resposta (com a conta aberta), com o aparelho e a
            // origem para o antifraude. Não se usa o caminho antigo aqui.
            dizer =
                'Sem rede agora: o convite fica guardado e é aplicado sozinho assim que houver ligação.'.tr;
          case ResultadoConvite.desligado:
            dizer = null;
        }
        if (dizer != null) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(dizer)));
          }
          return;
        }
      }
      try {
        await Supabase.instance.client.rpc(
          'client_register_with_referral',
          params: {'p_referral_code': referralCode},
        );
      } catch (e) {
        debugPrint('[Referral] "$referralCode" não é código de amigo => $e');
        if (e.toString().contains('invalid_referral_code')) {
          await _tentarCodigoPromocional(referralCode);
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Código de convite inválido ou expirado — conta criada à mesma.'.tr),
            ),
          );
        }
      }
    }
  }

  /// Segunda tentativa para o código escrito no registo: código promocional.
  ///
  /// Usa a MESMA RPC do ecrã "Tenho um código" (Perfil) — não há aqui nenhuma
  /// lógica de crédito de tokens, só a chamada. Falha nunca bloqueia o signup.
  Future<void> _tentarCodigoPromocional(String codigo) async {
    try {
      final res = await Supabase.instance.client
          .rpc('client_redeem_promo_tokens', params: {'p_code': codigo});
      if (!mounted) return;

      final m = res is Map ? res.cast<String, dynamic>() : const <String, dynamic>{};
      if ((m['valid'] as bool?) ?? false) {
        final tokens = (m['tokens_granted'] as num?)?.toInt() ?? 0;
        final euros = (m['euro_value'] as num?)?.toDouble() ?? (tokens * 0.005);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Recebeste {0} tokens (≈€{1}) — já estão na tua conta.'.trArgs([tokens, euros.toStringAsFixed(2)])),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_motivoEmPortugues(m['reason'] as String?))),
      );
    } catch (e) {
      debugPrint('[Promo] "$codigo" falhou => $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível usar o código — conta criada à mesma.'.tr),
          ),
        );
      }
    }
  }

  String _motivoEmPortugues(String? motivo) {
    switch (motivo) {
      case 'not_found':
        return 'Código não encontrado — conta criada à mesma.'.tr;
      case 'already_used':
        return 'Já tinhas usado este código — conta criada à mesma.'.tr;
      case 'expired':
        return 'Código expirado — conta criada à mesma.'.tr;
      case 'inactive':
        return 'Código já não está activo — conta criada à mesma.'.tr;
      case 'max_uses_reached':
        return 'Este código atingiu o limite de utilizações — conta criada à mesma.'.tr;
      default:
        return 'Não foi possível usar o código — conta criada à mesma.'.tr;
    }
  }
}

