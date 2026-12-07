import 'dart:async';
import 'dart:convert';
import '../utils/io_compat.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'cartao_presente/cartao_presente_screen.dart';
import 'bora_mais_screen.dart';
import '../services/bora_mais_service.dart';
import '../utils/safe_image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/bora_support_fab.dart';

import '../auth/auth_store.dart';
import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../services/roles_service.dart';
import '../widgets/biometric_login_tile.dart';
import '../widgets/chamada_reforco_tile.dart';
import '../widgets/bora/bora_bottom_action_bar.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/livro_reclamacoes_entrada.dart';
import '../widgets/profile_switcher_button.dart';
import '../models/driver_model.dart';
import '../services/auth_admin_service.dart';
import '../services/wallet_service.dart';
import '../stores/driver_store.dart';
import '../stores/session_store.dart';
import 'cleaner/cleaner_home_screen.dart';
import 'ganhos_screen.dart';
import 'handyman/handyman_home_screen.dart';
import 'trabalhar_no_bora_screen.dart';
import 'washer/washer_home_screen.dart';
import 'client/moeda_guarda_screen.dart';
import 'client/reservation/my_reservation_lists_screen.dart';
import 'client/services/my_appointments_screen.dart';
import 'client_favorites_screen.dart';
import 'client_reservations_screen.dart';
import 'orders_screen.dart';
import 'client_addresses_screen.dart';
import 'client_billing_screen.dart';
import 'client_promo_code_screen.dart';
import 'edit_profile_screen.dart';
import 'client/checkin_premios_screen.dart';
import 'connect/connect_payments_screen.dart';
import 'connect/connect_statement_screen.dart';
import 'driver_permissions_screen.dart';
import 'legal_info_screen.dart';
import 'my_cards_screen.dart';
import 'referral_screen.dart';
import 'support_screen.dart';
import 'wallet_history_screen.dart';
import 'client/assistant/assistant_memory_screen.dart';
import '../services/assistant_service.dart';
import '../services/interruptores_app.dart';
import '../services/tvde_visibilidade.dart';
import 'client/notificacoes_preferencias_screen.dart';
import 'client/plano_casa_screen.dart';

import '../l10n/tr.dart';
import 'client_login_screen.dart';
import '../utils/euros.dart';
import 'driver/minha_conta_screen.dart';
import '../config/bora_tema.dart';
import '../widgets/perfil_aparencia.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String? _photoUrl;
  XFile? _localPreview;
  bool _isUploading = false;
  bool _photoLoaded = false;
  bool _isDeletingAccount = false;
  bool _driverSyncing = false;

  // D3 (2026-09-22): opt-in de marketing (RGPD). Lê `users.marketing_opt_in`
  // e grava pela RPC `set_marketing_opt_in`. Se a coluna ou a função ainda
  // não existirem, o interruptor fica em `false` e nada rebenta.
  bool _marketingOptIn = false;
  bool _marketingSaving = false;

  // nota-90 B12 (05/12/2026): com o interruptor ligado, o botão único de
  // promoções dá lugar à entrada "Notificações" (escolha por categoria).
  bool _notificacoesAEscolha = false;
  // nota-90 B14: entrada "Cartão-presente" (interruptor desligado por defeito).
  bool _cartaoPresenteLigado = false;
  // nota-90 B32: entrada "Bora+" (interruptor desligado por defeito). Com o
  // interruptor desligado aparece na mesma a quem já assina, para poder
  // cancelar num toque.
  bool _boraMaisVisivel = false;
  bool _moedaGuardaLigada = false; // nota-90 B36
  // nota-90 B37: entrada "Casa no automático" (interruptor desligado por defeito).
  bool _planoCasaLigado = false;

  // MULTI-PAPEL: saber se o utilizador já é profissional de limpeza para
  // adaptar a entrada de Limpeza (convite vs "a minha limpeza").
  RolesSummary _roles = RolesSummary.empty();

  @override
  void initState() {
    super.initState();
    _loadPhotoUrl();
    _validateSession();
    _ensureDriverLoaded();
    _loadRoles();
    _loadMarketingOptIn();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.preferenciasNotificacoes)
        .then((ligado) {
      if (mounted && ligado) setState(() => _notificacoesAEscolha = true);
    });
    InterruptoresApp.instance
        .ligado(InterruptoresApp.cartaoPresente)
        .then((ligado) {
      if (mounted && ligado) setState(() => _cartaoPresenteLigado = true);
    });
    unawaited(_verBoraMais());
    InterruptoresApp.instance
        .ligado(InterruptoresApp.moedaGuarda)
        .then((ligado) {
      if (mounted && ligado) setState(() => _moedaGuardaLigada = true);
    });
    InterruptoresApp.instance.ligado(InterruptoresApp.planoCasa).then((ligado) {
      if (mounted && ligado) setState(() => _planoCasaLigado = true);
    });
    // Editar perfil (11/11/2026): uma mudança feita no painel ou aprovada no
    // Suporte aparece aqui logo, sem sair e voltar a entrar.
    final authStore = context.read<AuthStore>();
    if (authStore.role == AuthRole.client) {
      unawaited(authStore.syncClientContactFromServer());
    }
  }

  Future<void> _verBoraMais() async {
    final servico = BoraMaisService.instance;
    var ver = await servico.ligado();
    if (!ver) {
      try {
        ver = (await servico.estado()).assinante;
      } on BoraMaisErro {
        ver = false; // sem a migração do Bora+ a função não existe: fica escondido
      }
    }
    if (mounted && ver) setState(() => _boraMaisVisivel = true);
  }

  Future<void> _abrirEditarPerfil() async {
    final gravou = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const EditProfileScreen()),
    );
    if (gravou == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Perfil atualizado.'.tr)),
      );
    }
  }

  Future<void> _loadRoles() async {
    final r = await RolesService.mySummary();
    if (mounted) setState(() => _roles = r);
  }

  Future<void> _loadMarketingOptIn() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null || uid.isEmpty) return;
      final row = await Supabase.instance.client
          .from('users')
          .select('marketing_opt_in')
          .eq('id', uid)
          .maybeSingle();
      final valor = row?['marketing_opt_in'];
      if (mounted && valor is bool) setState(() => _marketingOptIn = valor);
    } catch (e) {
      // Coluna por criar, conta sem sessão Supabase (demo) ou sem rede:
      // fica em false, sem barulho.
      debugPrint('[profile_screen] marketing_opt_in não lido: $e');
    }
  }

  Future<void> _setMarketingOptIn(bool valor) async {
    final anterior = _marketingOptIn;
    setState(() {
      _marketingOptIn = valor;
      _marketingSaving = true;
    });
    try {
      final res = await Supabase.instance.client.rpc(
        'set_marketing_opt_in',
        params: {'p_opt_in': valor},
      );
      if (res is! Map || res['ok'] != true) {
        throw StateError('resposta inesperada: $res');
      }
      final gravado = res['marketing_opt_in'];
      if (mounted && gravado is bool) {
        setState(() => _marketingOptIn = gravado);
      }
    } catch (e) {
      debugPrint('[profile_screen] set_marketing_opt_in falhou: $e');
      if (!mounted) return;
      setState(() => _marketingOptIn = anterior);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível guardar a preferência. Tenta outra vez.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _marketingSaving = false);
    }
  }

  Future<void> _ensureDriverLoaded() async {
    final authStore = context.read<AuthStore>();
    if (authStore.role != AuthRole.driver) return;
    final driverStore = context.read<DriverStore>();
    if (driverStore.currentDriver != null) return;
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null || uid.isEmpty) return;
    if (!mounted) return;
    setState(() => _driverSyncing = true);
    try {
      await driverStore.syncDriverWithAuth(uid);
    } catch (e) {
      debugPrint('[profile_screen] driver sync error: $e');
    } finally {
      if (mounted) setState(() => _driverSyncing = false);
    }
  }

  /// Strategy D — Pre-emptively refresh the JWT when the profile screen opens,
  /// so by the time the user taps the avatar button, the session is fresh.
  /// If session is missing or refresh fails silently, the upload path itself
  /// has its own guards (refreshSession + Edge Function fallback).
  Future<void> _validateSession() async {
    final client = Supabase.instance.client;
    final session = client.auth.currentSession;
    if (session == null) {
      // No Supabase session — could be local-only auth (demo/cached client).
      // Don't disrupt; the upload path handles re-auth.
      return;
    }
    final nowS = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresAt = session.expiresAt; // seconds since epoch
    final aboutToExpire = expiresAt != null && expiresAt - nowS < 60;
    if (aboutToExpire) {
      try {
        await client.auth.refreshSession();
        debugPrint('[profile_screen] session refreshed on initState');
      } catch (e) {
        debugPrint('[profile_screen] initState refresh failed: ${e} — will retry inside _pickAndUploadAvatar');
      }
    }
  }

  Future<void> _loadPhotoUrl() async {
    // Priority: local account (survives session cache staleness) → Supabase
    // metadata → server refresh via getUser().
    final authStore = context.read<AuthStore>();
    final localUrl = authStore.currentPhotoUrl;
    if (localUrl.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _photoUrl = localUrl;
        _photoLoaded = true;
      });
      return;
    }

    final client = Supabase.instance.client;
    var user = client.auth.currentUser;
    var metaUrl = user?.userMetadata?['bora_photo_url'] as String?;

    // Local restored session can have stale metadata — ask the server.
    if ((metaUrl == null || metaUrl.isEmpty) && user != null) {
      try {
        final fresh = await client.auth.getUser();
        metaUrl = fresh.user?.userMetadata?['bora_photo_url'] as String?;
      } catch (_) {}
    }

    if (!mounted) return;
    if (metaUrl != null && metaUrl.isNotEmpty) {
      // Mirror back into AuthStore so subsequent reads are instant.
      unawaited(authStore.updateCurrentUserPhoto(metaUrl));
    }
    setState(() {
      _photoUrl = (metaUrl != null && metaUrl.isNotEmpty) ? metaUrl : null;
      _photoLoaded = true;
    });
  }

  /// Decodes the picked image, center-crops it to a square and resizes to
  /// 500x500 px. Returns null if decoding fails.
  Future<Uint8List?> _squareResize(Uint8List bytes) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final side =
        decoded.width < decoded.height ? decoded.width : decoded.height;
    final x = (decoded.width - side) ~/ 2;
    final y = (decoded.height - side) ~/ 2;
    final cropped =
        img.copyCrop(decoded, x: x, y: y, width: side, height: side);
    final resized = img.copyResize(
      cropped,
      width: 500,
      height: 500,
      interpolation: img.Interpolation.average,
    );
    return Uint8List.fromList(img.encodeJpg(resized, quality: 85));
  }

  Future<ImageSource?> _chooseImageSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: Text('Tirar foto'.tr),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: Text('Escolher da galeria'.tr),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndUploadAvatar() async {
    if (_isUploading) return;

    final supabase = Supabase.instance.client;
    var userId = supabase.auth.currentUser?.id;

    // If the AuthStore considers us logged-in as a client but the Supabase
    // session is missing (null) or still attached to the guest session,
    // try a silent re-auth using the cached client credentials so the
    // upload path ({uid}/avatar.jpg) matches the client's own RLS folder.
    final authStore = context.read<AuthStore>();
    final client = authStore.currentClient;
    final currentEmail = supabase.auth.currentUser?.email;
    final sessionIsGuest = currentEmail == 'guest@bora.com';

    if ((userId == null || sessionIsGuest) &&
        client != null &&
        client.email.isNotEmpty &&
        client.password.isNotEmpty &&
        client.email != 'cliente@bora.app') {
      try {
        await supabase.auth.signInWithPassword(
          email: client.email,
          password: client.password,
        );
        userId = supabase.auth.currentUser?.id;
      } catch (_) {
        // silent — fall through to the guard below
      }
    }

    if (userId == null) {
      if (!mounted) return;
      final isDemo = client?.email == 'cliente@bora.app';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isDemo
                ? 'Demo accounts não podem fazer upload de foto. Cria uma conta real.'.tr
                : 'Sessão expirada. Faz logout e login novamente.',
          ),
        ),
      );
      return;
    }

    // T1 FIX: Always refresh the JWT before upload to avoid stale-token 403.
    // The Supabase storage SDK does NOT auto-refresh before requests; it relies
    // on the existing session. An expired token (>1h session, background use)
    // causes StorageException(statusCode: 400/403) even though currentUser≠null.
    try {
      await supabase.auth.refreshSession();
      userId = supabase.auth.currentUser?.id;
    } catch (_) {
      // Refresh failed (offline / network) — proceed with existing token.
      // If the token is still valid, the upload succeeds; otherwise the catch
      // at the upload site will surface the error to the user.
    }

    if (userId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sessão inválida após refresh. Faz logout e login novamente.'.tr)),
      );
      return;
    }

    final chosen = await _chooseImageSource();
    if (chosen == null || !mounted) return;

    XFile? picked;
    try {
      picked = await SafeImagePicker.pickImage(
        source: chosen,
        maxWidth: 1200,
        imageQuality: 85,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao seleccionar imagem: {0}'.trArgs([e]))),
      );
      return;
    }

    if (picked == null || !mounted) return;

    setState(() {
      _localPreview = picked;
      _isUploading = true;
    });

    try {
      final rawBytes = await picked.readAsBytes();
      // Centre-crop square + resize to 500px (smaller upload, consistent UI).
      final processed = await _squareResize(rawBytes) ?? rawBytes;

      String? versionedUrl;

      // ── Strategy A: direct upload (fast path) ────────────────────────────
      try {
        final path = '$userId/avatar.jpg';
        final storage = Supabase.instance.client.storage;
        await storage
            .from('avatars')
            .uploadBinary(
              path,
              processed,
              fileOptions: const FileOptions(
                upsert: true,
                contentType: 'image/jpeg',
              ),
            )
            .timeout(const Duration(seconds: 8));

        final publicUrl = storage.from('avatars').getPublicUrl(path);
        final bust = DateTime.now().millisecondsSinceEpoch;
        versionedUrl = '$publicUrl?v=$bust';
        debugPrint('[profile_screen] direct upload OK: $versionedUrl');
      } catch (directErr) {
        // ── Strategy C: fallback to Edge Function `upload-avatar` ──────────
        // service_role bypasses RLS — handles stale-JWT corner cases.
        debugPrint('[profile_screen] direct upload failed (${directErr}) — falling back to upload-avatar Edge Function');
        try {
          final base64 = base64Encode(processed);
          final res = await Supabase.instance.client.functions
              .invoke('upload-avatar', body: {
                'fileBase64': base64,
                'contentType': 'image/jpeg',
              })
              .timeout(const Duration(seconds: 30));
          if (res.status != 200) {
            throw Exception('upload-avatar HTTP ${res.status}: ${res.data}');
          }
          final data = res.data is Map
              ? Map<String, dynamic>.from(res.data as Map)
              : <String, dynamic>{};
          versionedUrl = data['versioned_url'] as String?;
          if (versionedUrl == null) {
            throw Exception('upload-avatar response missing versioned_url');
          }
          debugPrint('[profile_screen] edge fn upload OK: $versionedUrl');
        } catch (edgeErr) {
          // Both strategies failed — surface the original direct error
          // (more actionable for debugging).
          throw Exception(
              'Direct upload: $directErr · Edge function: $edgeErr');
        }
      }

      // Single source of truth — AuthStore persists locally + to Supabase.
      // `authStore` is captured above (before async gaps).
      await authStore.updateCurrentUserPhoto(versionedUrl);

      if (!mounted) return;
      setState(() {
        _photoUrl = versionedUrl;
        _localPreview = null;
        _isUploading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Foto de perfil actualizada.'.tr)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _localPreview = null;
        _isUploading = false;
      });
      // Log full error for debugging (StorageException has statusCode field).
      debugPrint('[profile_screen] avatar upload error: $e · userId=$userId');
      // app-15-11: o erro técnico fica no registo; no ecrã, frase simples.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível enviar a foto. Tente outra vez.'.tr),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authStore = context.watch<AuthStore>();
    final driverStore = context.watch<DriverStore>();

    // Visitante (26/10): sem conta, o Perfil é a porta para entrar.
    if (authStore.isVisitante) return const _PerfilDoVisitante();
    if (!authStore.isLogged) {
      return Center(child: Text('Sessão terminada.'.tr));
    }

    final role = authStore.role;
    final displayName = authStore.displayName ?? 'Utilizador';
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraSupportFab(),
      // MULTI-PAPEL: o botão só aparece a quem tem mais do que um papel.
      appBar: BoraScreenAppBar(
        title: 'Perfil'.tr,
        // [03/10 · Mayra] Com texto: "Mudar de modo" (cliente ⇄ estafeta ⇄
        // limpeza ⇄ lavagem), à vista de quem não conhece o ícone.
        actions: const [ProfileSwitcherButton(comTexto: true)],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.only(
            bottom: BoraBottomActionBar.folgaInferior(context,
                base: Spacing.xxxl)),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              decoration:
                  const BoxDecoration(gradient: AppColors.headerGradient),
              padding: const EdgeInsets.fromLTRB(
                  Spacing.xxl, 0, Spacing.xxl, Spacing.xxxl),
              child: Column(
                children: [
                  _buildAvatar(initial: initial),
                  const SizedBox(height: 12),
                  Text(
                    displayName,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: context.tema.sobreBarraTopo,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    role == AuthRole.driver
                        ? 'Estafeta'.tr
                        : role == AuthRole.partner
                            ? 'Parceiro'
                            : 'Cliente',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                  // Editar perfil (11/11/2026): nome e telemóvel, como na
                  // Uber e na Glovo. Antes só se mudava a foto.
                  if (role == AuthRole.client) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const Key('perfil_editar_perfil'),
                      onPressed: _abrirEditarPerfil,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text('Editar perfil'.tr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.tema.sobreBarraTopo,
                        side: const BorderSide(color: Colors.white70),
                        shape: const StadiumBorder(),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 16),

            // ── Info card ──────────────────────────────────────────────────
            _SectionCard(
              children: [
                if (role == AuthRole.client) ...[
                  _InfoTile(
                    icon: Icons.email_outlined,
                    label: 'Email'.tr,
                    value: authStore.currentClient?.email ?? '-',
                  ),
                  _InfoTile(
                    icon: Icons.phone_outlined,
                    label: 'Telemóvel'.tr,
                    value: authStore.currentClient?.phone ?? '-',
                  ),
                ] else if (role == AuthRole.driver) ...[
                  if (_driverSyncing && driverStore.currentDriver == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: Spacing.lg),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  else ...[
                    _InfoTile(
                      icon: Icons.phone_outlined,
                      label: 'Telemóvel'.tr,
                      value: authStore.currentDriver?.phone ??
                          driverStore.currentDriver?.phone ??
                          '-',
                    ),
                    _InfoTile(
                      icon: Icons.directions_car_outlined,
                      label: 'Veículo'.tr,
                      value: driverStore.currentVehicleType.label,
                    ),
                    _InfoTile(
                      icon: Icons.badge_outlined,
                      label: 'Matrícula'.tr,
                      value: authStore.currentDriver?.licensePlate ?? '-',
                    ),
                  ],
                ] else if (role == AuthRole.partner) ...[
                  _InfoTile(
                    icon: Icons.email_outlined,
                    label: 'Email'.tr,
                    value: authStore.currentPartner?.email ?? '-',
                  ),
                  _InfoTile(
                    icon: Icons.phone_outlined,
                    label: 'Telefone'.tr,
                    value: authStore.currentPartner?.phone ?? '-',
                  ),
                  _InfoTile(
                    icon: Icons.location_on_outlined,
                    label: 'Morada'.tr,
                    value: authStore.currentPartner?.address ?? '-',
                  ),
                  _InfoTile(
                    icon: Icons.restaurant_outlined,
                    label: 'Tipo de cozinha'.tr,
                    value: authStore.currentPartner?.cuisineType ?? '-',
                  ),
                ],
              ],
            ),

            // ── L3 — Login com biometria (esconde-se sem biometria) ───────
            BiometricLoginTile(
              role: role == AuthRole.driver
                  ? 'driver'
                  : role == AuthRole.partner
                      ? 'partner'
                      : 'client',
            ),
            const SizedBox(height: 12),

            // ── Wallet (cliente: 2 cards saldo livre + tokens) ─────────────
            if (role == AuthRole.client) ...[
              const _WalletCardsBlock(),
              const SizedBox(height: 12),
            ] else if (role == AuthRole.driver) ...[
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: _TokenBalanceRow(),
              ),
              const SizedBox(height: 12),
            ],

            // ── Driver capabilities ────────────────────────────────────────
            if (role == AuthRole.driver) ...[
              _SectionCard(
                header: 'Serviços disponíveis',
                children: _vehicleCapabilities(driverStore.currentVehicleType)
                    .map(
                      (cap) => ListTile(
                        dense: true,
                        leading: Icon(Icons.check_circle_outline,
                            color: context.tema.sucesso, size: 20),
                        title: Text(cap, style: const TextStyle(fontSize: 14)),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: Spacing.lg),
                      ),
                    )
                    .toList(),
              ),
              // Sessão 2026-06-11 — estado das permissões críticas de
              // pedidos (FSI/notif/overlay/bateria) com correcção. A Play
              // revoga USE_FULL_SCREEN_INTENT na instalação (Android 14+);
              // sem este ecrã o estafeta não tinha onde ver o ❌.
              _SectionCard(
                children: [
                  // Missão m2 (08/11/2026): o semáforo de tudo o que a conta
                  // precisa (documentos, NIF, IBAN, recibo, dívida).
                  ListTile(
                    key: const Key('perfil_minha_conta'),
                    leading: Icon(Icons.fact_check_outlined,
                        color: context.tema.marcaTexto),
                    title: const Text('A minha conta'),
                    subtitle: const Text(
                        'Documentos, NIF, IBAN, recibo verde e pagamentos'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const MinhaContaScreen(),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.phonelink_ring_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Permissões de pedidos'.tr),
                    subtitle: Text(
                        'Ecrã bloqueado, notificações, bateria'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const DriverPermissionsScreen(),
                      ),
                    ),
                  ),
                  // [10/10] Consentimento da chamada de reforço (desligado
                  // por defeito; escondido se o servidor ainda não o tiver).
                  const ChamadaReforcoTile(),
                  // MULTI-PAPEL: a porta também tem de aparecer ao estafeta
                  // (a secção "Quick links" abaixo é só do cliente, por isso o
                  // convite ficava invisível para drivers).
                  // A PORTA (2026-08-29). Substitui o convite que era só da
                  // Limpeza: a lavagem não tinha convite nenhum e as entregas
                  // e corridas viviam noutro sítio. Uma entrada, quatro
                  // actividades, o estado real de cada uma.
                  ListTile(
                    leading: Icon(Icons.badge_outlined,
                        color: context.tema.marcaTexto),
                    title: Text(_roles.temAlgumPapel
                        ? 'O meu trabalho no Bora'.tr
                        : 'Quero trabalhar no Bora'),
                    subtitle: Text(_roles.temAlgumPapel
                        ? 'Vê o que já fazes e acrescenta actividades'.tr
                        // 04/11/2026: sem corridas com o Bora Motorista fechado.
                        : (TvdeVisibilidade.aberto
                            ? 'Entregas, corridas, limpeza, lavagem de carros ou Casa'
                            : 'Entregas, limpeza, lavagem de carros ou Casa')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const TrabalharNoBoraScreen()),
                    ).then((_) {
                      if (mounted) _loadRoles();
                    }),
                  ),
                  // Quem já é faxineiro continua a ter o atalho directo para o
                  // painel dele — a porta é para escolher, não para trabalhar.
                  if (_roles.hasCleaner)
                    ListTile(
                      leading: Icon(Icons.cleaning_services_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('A minha Limpeza'.tr),
                      subtitle:
                          Text('Gere as tuas limpezas e disponibilidade'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const CleanerHomeScreen()),
                      ).then((_) {
                        if (mounted) _loadRoles();
                      }),
                    ),
                  // OS MEUS GANHOS (2026-08-29): um so ecra para quem
                  // trabalha, com hoje, a semana e o acerto por semana ja
                  // somado de todos os papeis.
                  if (_roles.temAlgumPapel)
                    ListTile(
                      leading: Icon(Icons.payments_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('Os meus ganhos'.tr),
                      subtitle: Text(
                          'Hoje, esta semana e o acerto de cada semana'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const GanhosScreen()),
                      ),
                    ),
                  if (_roles.hasWasher)
                    ListTile(
                      leading: Icon(Icons.local_car_wash_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('A minha Lavagem'.tr),
                      subtitle: Text('Vê e aceita lavagens perto de ti'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const WasherHomeScreen()),
                      ).then((_) {
                        if (mounted) _loadRoles();
                      }),
                    ),
                  // CASA (31/10): o atalho do profissional da Casa e
                  // manutenção, no molde da Lavagem.
                  if (_roles.hasHandyman)
                    ListTile(
                      leading: Icon(Icons.handyman_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('A minha Casa'.tr),
                      subtitle: Text('Vê e aceita trabalhos perto de ti'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const HandymanHomeScreen()),
                      ).then((_) {
                        if (mounted) _loadRoles();
                      }),
                    ),
                  // Stripe Connect Fase 1 (2026-08-06).
                  ListTile(
                    leading: Icon(Icons.account_balance_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Receber pagamentos'.tr),
                    subtitle: Text('Configura como recebes pelo Bora'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ConnectPaymentsScreen(
                            connectRole: 'driver'),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.receipt_long_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Extrato'.tr),
                    subtitle:
                        Text('Movimentos, comissões e pagamentos'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ConnectStatementScreen(),
                      ),
                    ),
                  ),
                ],
              ),
            ],

            // ── Quick links ────────────────────────────────────────────────
            if (role == AuthRole.client)
              _SectionCard(
                children: [
                  ListTile(
                    leading: Icon(Icons.receipt_long_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Histórico de pedidos'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const OrdersScreen()),
                    ),
                  ),
                  // Bora Assistente (07/10): poupança e "a minha memória".
                  const _AssistenteTile(),
                  // Favoritos (04/10): o ♥ das lojas tinha onde se marcar mas
                  // não tinha onde se ver.
                  ListTile(
                    leading: Icon(Icons.favorite_border,
                        color: context.tema.marcaTexto),
                    title: Text('Lojas favoritas'.tr),
                    subtitle: Text('As lojas que guardaste com ♥'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ClientFavoritesScreen()),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.calendar_today_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Minhas Reservas'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ClientReservationsScreen()),
                    ),
                  ),
                  // Sessão 2026-06-11 — gap device: o ecrã existia mas só era
                  // alcançável do booking_success; cliente não tinha onde
                  // rever as marcações pagas (padrão Fresha/Booksy).
                  ListTile(
                    leading: Icon(Icons.content_cut,
                        color: context.tema.marcaTexto),
                    title: Text('As minhas marcações'.tr),
                    subtitle: Text('Barbearia e outros serviços'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const MyAppointmentsScreen()),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.format_list_bulleted,
                        color: context.tema.marcaTexto),
                    title: Text('Minhas Listas'.tr),
                    subtitle: Text('Fila de espera e avisos'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const MyReservationListsScreen()),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.account_balance_wallet_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Saldo Bora'.tr),
                    subtitle: Text('Saldo livre + tokens + histórico'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const WalletHistoryScreen()),
                    ),
                  ),
                  if (_boraMaisVisivel)
                    ListTile(
                      key: const Key('perfil_bora_mais'),
                      leading: Icon(Icons.verified_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('Bora+'.tr),
                      subtitle: Text(
                          'Entrega grátis nos teus pedidos. Cancelas quando quiseres.'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const BoraMaisScreen()),
                      ),
                    ),
                  if (_planoCasaLigado)
                    ListTile(
                      key: const Key('perfil_plano_casa'),
                      leading: Icon(Icons.event_repeat_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('Casa no automático'.tr),
                      subtitle: Text(
                          'Limpezas, cabaz da semana e farmácia num só calendário'
                              .tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const PlanoCasaScreen()),
                      ),
                    ),
                  if (_cartaoPresenteLigado)
                    ListTile(
                      key: const Key('perfil_cartao_presente'),
                      leading: Icon(Icons.card_giftcard,
                          color: context.tema.marcaTexto),
                      title: Text('Cartão-presente'.tr),
                      subtitle: Text('Oferecer saldo Bora ou usar um código'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const CartaoPresenteScreen()),
                      ),
                    ),
                  // nota-90 B36 (06/12/2026): tokens ao balcão das lojas parceiras.
                  if (_moedaGuardaLigada)
                    ListTile(
                      key: const Key('perfil_moeda_guarda'),
                      leading: Icon(Icons.qr_code_2,
                          color: context.tema.marcaTexto),
                      title: Text('Moeda da Guarda'.tr),
                      subtitle: Text('Ganha e usa tokens ao balcão das lojas'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const MoedaGuardaScreen()),
                      ),
                    ),
                  ListTile(
                    leading: Icon(Icons.credit_card_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Meus Cartões'.tr),
                    subtitle: Text('Cartões guardados para pagar num toque'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const MyCardsScreen()),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.location_on_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('As minhas moradas'.tr),
                    subtitle: Text('Casa, Trabalho e outros'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ClientAddressesScreen()),
                    ),
                  ),
                  // Fatura com NIF (28/10/2026): ver, mudar e apagar.
                  ListTile(
                    key: const Key('perfil_dados_de_faturacao'),
                    leading: Icon(Icons.receipt_long_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Dados de faturação'.tr),
                    subtitle: Text('NIF e nome para as tuas faturas'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ClientBillingScreen()),
                    ),
                  ),
                  // Bloco D (21/10/2026): os vales dos marcos do check-in.
                  ListTile(
                    key: const Key('perfil_os_meus_premios'),
                    leading: Icon(Icons.emoji_events_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Os meus prémios'.tr),
                    subtitle: Text('Prémios do check-in diário'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const CheckinPremiosScreen()),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.redeem_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Tenho um código'.tr),
                    subtitle: Text('Resgata tokens com um código promocional'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ClientPromoCodeScreen()),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.card_giftcard_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Convidar amigos'.tr),
                    subtitle: Text('1000 tokens (≈€5) para ti + para o teu amigo'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ReferralScreen()),
                    ),
                  ),
                  // A PORTA (2026-08-29). Substitui o convite que era só da
                  // Limpeza: a lavagem não tinha convite nenhum e as entregas
                  // e corridas viviam noutro sítio. Uma entrada, quatro
                  // actividades, o estado real de cada uma.
                  ListTile(
                    leading: Icon(Icons.badge_outlined,
                        color: context.tema.marcaTexto),
                    title: Text(_roles.temAlgumPapel
                        ? 'O meu trabalho no Bora'.tr
                        : 'Quero trabalhar no Bora'),
                    subtitle: Text(_roles.temAlgumPapel
                        ? 'Vê o que já fazes e acrescenta actividades'.tr
                        // 04/11/2026: sem corridas com o Bora Motorista fechado.
                        : (TvdeVisibilidade.aberto
                            ? 'Entregas, corridas, limpeza, lavagem de carros ou Casa'
                            : 'Entregas, limpeza, lavagem de carros ou Casa')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const TrabalharNoBoraScreen()),
                    ).then((_) {
                      if (mounted) _loadRoles();
                    }),
                  ),
                  // Quem já é faxineiro continua a ter o atalho directo para o
                  // painel dele — a porta é para escolher, não para trabalhar.
                  if (_roles.hasCleaner)
                    ListTile(
                      leading: Icon(Icons.cleaning_services_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('A minha Limpeza'.tr),
                      subtitle:
                          Text('Gere as tuas limpezas e disponibilidade'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const CleanerHomeScreen()),
                      ).then((_) {
                        if (mounted) _loadRoles();
                      }),
                    ),
                  // OS MEUS GANHOS (2026-08-29): um so ecra para quem
                  // trabalha, com hoje, a semana e o acerto por semana ja
                  // somado de todos os papeis.
                  if (_roles.temAlgumPapel)
                    ListTile(
                      leading: Icon(Icons.payments_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('Os meus ganhos'.tr),
                      subtitle: Text(
                          'Hoje, esta semana e o acerto de cada semana'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const GanhosScreen()),
                      ),
                    ),
                  if (_roles.hasWasher)
                    ListTile(
                      leading: Icon(Icons.local_car_wash_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('A minha Lavagem'.tr),
                      subtitle: Text('Vê e aceita lavagens perto de ti'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const WasherHomeScreen()),
                      ).then((_) {
                        if (mounted) _loadRoles();
                      }),
                    ),
                  // CASA (31/10): o atalho do profissional da Casa e
                  // manutenção, no molde da Lavagem.
                  if (_roles.hasHandyman)
                    ListTile(
                      leading: Icon(Icons.handyman_outlined,
                          color: context.tema.marcaTexto),
                      title: Text('A minha Casa'.tr),
                      subtitle: Text('Vê e aceita trabalhos perto de ti'.tr),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const HandymanHomeScreen()),
                      ).then((_) {
                        if (mounted) _loadRoles();
                      }),
                    ),
                  ListTile(
                    leading: Icon(Icons.support_agent_outlined,
                        color: context.tema.marcaTexto),
                    title: Text('Suporte'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SupportScreen()),
                    ),
                  ),
                ],
              ),

            // ── Comunicações + Sobre (todos os papéis) ─────────────────────
            // D3: opt-in de marketing (RGPD) · D1: informação legal do
            // operador (Lei n.º 144/2015, Livro de Reclamações).
            _SectionCard(
              children: [
                // nota-90 B0.1: Aparência (Automático / Claro / Escuro). Só
                // existe com os interruptores do visual v2 e do modo escuro
                // ligados; desligados não ocupa espaço nenhum.
                const PerfilAparenciaLinha(),
                // nota-90 B0.1: Tamanho da letra (interruptor
                // feature_letra_grande; desligado não ocupa espaço).
                const PerfilLetraLinha(),
                if (_notificacoesAEscolha)
                  ListTile(
                    key: const Key('perfil_notificacoes'),
                    leading: Icon(
                      Icons.notifications_outlined,
                      color: context.tema.marcaTexto,
                    ),
                    title: Text('Notificações'.tr),
                    subtitle: Text('Escolhe os avisos que queres receber'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificacoesPreferenciasScreen(),
                      ),
                    ),
                  )
                else
                  SwitchListTile(
                    secondary: Icon(
                      Icons.campaign_outlined,
                      color: context.tema.marcaTexto,
                    ),
                    title: const Text('Novidades e promoções'),
                    subtitle: const Text(
                      'Receber notificações com promoções e novidades da Bora. '
                      'Os avisos dos teus pedidos continuam sempre.',
                    ),
                    value: _marketingOptIn,
                    onChanged: _marketingSaving ? null : _setMarketingOptIn,
                  ),
                ListTile(
                  leading: Icon(
                    Icons.info_outline,
                    color: context.tema.marcaTexto,
                  ),
                  title: const Text('Sobre / Informação legal'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LegalInfoScreen()),
                  ),
                ),
                // [fechar-tudo-2026-11-10 · E2b] DL 156/2005, art. 5.º-B.
                const LivroReclamacoesEntrada(),
              ],
            ),

            // ── Admin panel ────────────────────────────────────────────────
            // Phase-2-B: gate now reads `app_metadata.role='admin'` via
            // AuthAdminService.isAdmin() (3-tier fallback for UI; server
            // is strict on app_metadata.role).
            if (AuthAdminService.isAdmin())
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.pushNamed(context, '/admin'),
                    icon: const Icon(Icons.admin_panel_settings_outlined),
                    label: Text('Painel Admin'.tr),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.tema.acao,
                      foregroundColor: context.tema.sobreAcao,
                      padding: const EdgeInsets.symmetric(vertical: Spacing.md),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
                      ),
                    ),
                  ),
                ),
              ),

            const SizedBox(height: Spacing.md),

            // ── Apagar conta (GDPR — BR §20.2) ─────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isDeletingAccount ? null : _confirmDeleteAccount,
                  icon: _isDeletingAccount
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: context.tema.erro),
                        )
                      : Icon(Icons.delete_forever,
                          color: context.tema.erro),
                  label: Text(
                    'Apagar conta'.tr,
                    style: TextStyle(color: context.tema.erro),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: context.tema.erro),
                    padding: const EdgeInsets.symmetric(vertical: Spacing.md),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: Spacing.md),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    authStore.logout();
                    await context.read<SessionStore>().clearRole();
                    if (!context.mounted) return;
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  icon: Icon(Icons.logout, color: context.tema.erro),
                  label: Text(
                    'Terminar sessão'.tr,
                    style: TextStyle(color: context.tema.erro),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: context.tema.erro),
                    padding: const EdgeInsets.symmetric(vertical: Spacing.md),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar({required String initial}) {
    ImageProvider? bgImage;
    if (_localPreview != null) {
      bgImage = boraLocalImage(_localPreview!.path);
    } else if (_photoUrl != null && _photoUrl!.isNotEmpty) {
      // ValueKey on the CircleAvatar forces rebuild when URL changes (bust).
      bgImage = NetworkImage(_photoUrl!);
    }

    final avatar = CircleAvatar(
      key: ValueKey(_photoUrl ?? _localPreview?.path ?? 'none'),
      radius: 44,
      backgroundColor: Colors.white.withValues(alpha: 0.2),
      backgroundImage: bgImage,
      child: bgImage == null
          ? Text(
              initial,
              style: TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.bold,
                color: context.tema.sobreBarraTopo,
              ),
            )
          : null,
    );

    // All 3 roles can upload a profile photo.
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: _isUploading ? null : _pickAndUploadAvatar,
          onLongPress: (_isUploading || _photoUrl == null || _photoUrl!.isEmpty)
              ? null
              : _confirmRemovePhoto,
          child: avatar,
        ),
        if (_isUploading)
          // Dim overlay + centred spinner, Uber-style.
          SizedBox(
            width: 96,
            height: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.35),
                  ),
                ),
                const SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 3,
                  ),
                ),
              ],
            ),
          ),
        if (!_isUploading && _photoLoaded)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: context.tema.superficie,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Icon(
                Icons.camera_alt,
                size: 16,
                color: context.tema.marcaTexto,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmRemovePhoto() async {
    final authStore = context.read<AuthStore>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remover foto de perfil?'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancelar'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: context.tema.erro),
            child: Text('Remover'.tr),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isUploading = true);
    try {
      final supabase = Supabase.instance.client;
      final uid = supabase.auth.currentUser?.id;
      if (uid != null) {
        try {
          await supabase.storage.from('avatars').remove(['$uid/avatar.jpg']);
        } catch (_) {}
      }
      await authStore.updateCurrentUserPhoto('');
      if (!mounted) return;
      setState(() {
        _photoUrl = null;
        _isUploading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Foto removida.'.tr)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUploading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao remover foto: {0}'.trArgs([e]))),
      );
    }
  }

  static List<String> _vehicleCapabilities(VehicleType type) {
    if (type == VehicleType.motorcycle) {
      return const [
        'Restaurantes parceiros e não parceiros',
        'Pequenas compras em loja',
      ];
    }
    return const [
      'Restaurantes',
      'Compras em loja',
      'Entregar compras',
      'Enviar pacotes e caixas',
    ];
  }

  // ── GDPR account deletion (BR §20.2) ────────────────────────────────────
  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Apagar conta'.tr),
        content: SingleChildScrollView(
          child: Text(
            'O que desaparece: o teu nome, o teu contacto, a tua morada, as tuas fotos e o acesso a esta conta. Não voltas a poder entrar com este email.\n\nO que fica guardado: as faturas dos pedidos que já fizeste. A lei portuguesa obriga a guardá-las 10 anos, mas ficam sem o teu nome.\n\nQueres mesmo apagar?'.tr,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancelar'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: context.tema.erro),
            child: Text('Apagar'.tr),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await _encerrarConta(confirmar: false);
  }

  /// Chama a Edge Function `delete-account` e SÓ diz que apagou se a resposta
  /// trouxer a prova.
  ///
  /// Até 2026-09-07 este ecrã olhava apenas para `status >= 400`. A função que
  /// estava no ar era uma página HTML que devolvia 200, e por isso a app dizia
  /// "Conta apagada." sem nada ter sido apagado, durante meses. Um 200 é o
  /// invólucro; a prova é o corpo.
  Future<void> _encerrarConta({required bool confirmar}) async {
    setState(() => _isDeletingAccount = true);

    try {
      final resposta = await Supabase.instance.client.functions.invoke(
        'delete-account',
        body: {'confirm': confirmar},
      );
      if (!mounted) return;

      final corpo = resposta.data;
      final dados = corpo is Map<String, dynamic> ? corpo : <String, dynamic>{};

      // 1. Trabalho em curso ou acerto por fechar — motivo real, não genérico.
      final bloqueios = (dados['blocked'] as List?)?.cast<String>() ?? const [];
      if (bloqueios.isNotEmpty) {
        setState(() => _isDeletingAccount = false);
        await _mostrarBloqueio(bloqueios);
        return;
      }

      // 2. Há saldo ou tokens a perder — mostrar quanto e pedir aceitação.
      if (dados['needs_confirmation'] == true) {
        setState(() => _isDeletingAccount = false);
        final perde = (dados['forfeit'] as Map?)?.cast<String, dynamic>() ?? {};
        final aceita = await _confirmarPerda(perde);
        if (aceita == true && mounted) await _encerrarConta(confirmar: true);
        return;
      }

      // 3. Só isto conta como sucesso: ok verdadeiro E prova no corpo.
      if (dados['ok'] != true || dados['prova'] == null) {
        setState(() => _isDeletingAccount = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'A conta NÃO foi apagada. O servidor não confirmou a eliminação. Fala connosco pelo suporte.'
                  .tr,
            ),
            duration: const Duration(seconds: 6),
          ),
        );
        return;
      }

      context.read<AuthStore>().logout();
      await context.read<SessionStore>().clearRole();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Conta apagada.'.tr)),
      );
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeletingAccount = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao apagar conta: {0}'.trArgs([e]))),
      );
    }
  }

  Future<void> _mostrarBloqueio(List<String> bloqueios) async {
    // Os códigos vêm no formato `etiqueta_em_curso:N` ou `acerto_..._por_fechar:N`.
    String legivel(String codigo) {
      final parte = codigo.split(':').first;
      if (parte.startsWith('acerto_estafeta')) {
        return 'Tens um acerto semanal por fechar. Assim que for pago, podes apagar a conta.';
      }
      if (parte.startsWith('acerto_parceiro')) {
        return 'A tua loja tem um acerto por fechar. Assim que for pago, podes apagar a conta.';
      }
      if (parte.startsWith('divida_estafeta')) {
        return 'Tens um valor em dívida por regularizar.';
      }
      if (parte.startsWith('nao_foi_possivel_verificar')) {
        return 'Não conseguimos confirmar se tens trabalho em curso. Tenta mais tarde.';
      }
      const nomes = {
        'pedidos': 'pedidos',
        'entregas': 'entregas',
        'reservas': 'reservas',
        'viagens': 'viagens',
        'marcacoes': 'marcações',
        'limpezas': 'limpezas',
      };
      final chave = parte.replaceAll('_em_curso', '');
      return 'Tens ${nomes[chave] ?? chave} em curso.';
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ainda não dá para apagar'.tr),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: bloqueios.map((b) => Text('• ${legivel(b)}')).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Entendi'.tr),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmarPerda(Map<String, dynamic> perde) {
    final saldo = (perde['saldo_livre_cents'] as num?)?.toInt() ?? 0;
    final tokens = (perde['tokens_por_usar'] as num?)?.toInt() ?? 0;
    final linhas = <String>[
      if (saldo > 0) '• ${(saldo / 100).toStringAsFixed(2)} € de saldo na carteira',
      if (tokens > 0) '• $tokens tokens por usar',
    ];

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Vais perder isto'.tr),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...linhas.map(Text.new),
            const SizedBox(height: 12),
            Text('Este valor não é devolvido nem transferido. Continuar?'.tr),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancelar'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: context.tema.erro),
            child: Text('Perder e apagar'.tr),
          ),
        ],
      ),
    );
  }
}

// ─── Section card ──────────────────────────────────────────────────────────────

/// Perfil de quem está a ver a app sem conta (melhorias-paridade 26/10).
///
/// Sem isto o visitante só conseguia entrar finalizando um pedido: "Sair"
/// levava à escolha de perfil e "Sou Cliente" punha-o outra vez sem conta.
class _PerfilDoVisitante extends StatelessWidget {
  const _PerfilDoVisitante();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Perfil'.tr),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Spacing.lg),
            Icon(Icons.person_outline, size: 64, color: context.tema.marcaTexto),
            const SizedBox(height: Spacing.md),
            Text(
              'Estás a ver a Bora sem conta.'.tr,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              'Entra para veres os teus pedidos, o saldo e as reservas.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
            const SizedBox(height: Spacing.xl),
            BoraPrimaryButton(
              label: 'Entrar ou criar conta'.tr,
              icon: Icons.login,
              onPressed: () => Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
                ),
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextButton(
              onPressed: () {
                context.read<AuthStore>().logout(wipeBiometrics: false);
                context.read<SessionStore>().clearRole();
              },
              child: Text('← Voltar à escolha de perfil'.tr),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.children, this.header});

  final List<Widget> children;
  final String? header;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          boxShadow: context.tema.sombraCartao,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (header != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text(
                  header!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.tema.tintaMedia,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

// ─── Info tile ─────────────────────────────────────────────────────────────────

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: context.tema.marcaTexto, size: 22),
      title: Text(
        label,
        style: TextStyle(fontSize: 12, color: context.tema.tintaMedia),
      ),
      subtitle: Text(
        value.isEmpty ? '-' : value,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: context.tema.tintaForte,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    );
  }
}

// ─── Wallet cards block (cliente — saldo livre + tokens) ─────────────────────
// Shows TWO cards (saldo livre verde + tokens amarelo) tappable → wallet history.
// Wallet free balance comes from `client_wallets` (since 2026-04-30).
// Texto rodapé "Saldo não reembolsável em dinheiro" para compliance PT.

class _WalletCardsBlock extends StatelessWidget {
  const _WalletCardsBlock();

  @override
  Widget build(BuildContext context) {
    // Check-in diário (13/10): o saldo de tokens muda fora deste ecrã; cada
    // aviso reconstrói e o future (que nasce no build) volta a ler o saldo.
    return ValueListenableBuilder<int>(
      valueListenable: WalletService.saldoMudou,
      builder: (context, _, __) => _cartoes(context),
    );
  }

  Widget _cartoes(BuildContext context) {
    return FutureBuilder<WalletBalance>(
      future: WalletService.instance.getBalance(),
      builder: (ctx, snap) {
        final loading = snap.connectionState == ConnectionState.waiting;
        final b = snap.data;
        // Sessão 3B: card adapta cor ao estado (verde / amarelo / vermelho).
        final isNeg = b?.isNegative ?? false;
        final isBlocked = b?.isBlocked ?? false;
        final isWarning = b?.isWarning ?? false;
        final cardColor = isBlocked
            ? context.tema.erroFundo
            : (isWarning
                ? context.tema.avisoFundo
                : (isNeg ? context.tema.erroFundo : context.tema.sucessoFundo));
        final borderColor = isBlocked
            ? context.tema.erroTraco
            : (isWarning
                ? context.tema.avisoTraco
                : (isNeg ? Colors.red.shade200 : context.tema.sucessoTraco));
        final iconColor = isBlocked || isNeg
            ? context.tema.erroTexto
            : (isWarning ? context.tema.avisoVivo : context.tema.sucessoVivo);
        final subtitle = isBlocked
            ? 'Não pode fazer pedidos · regularize'.tr
            : (isNeg
                ? 'Saldo devedor — descontado na próxima compra'.tr
                : 'Livre — nunca expira');
        final valueColor = isNeg ? context.tema.erroTexto : null;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              _walletTile(
                context,
                color: cardColor,
                borderColor: borderColor,
                icon: Icons.account_balance_wallet,
                iconColor: iconColor,
                title: 'Saldo Bora'.tr,
                subtitle: subtitle,
                // app-15-11: sem leitura não se mostra "0,00 €" como se fosse o saldo.
                value: loading ? null : (b?.freeFormatted ?? '—'),
                valueColor: valueColor,
              ),
              if (!loading && isBlocked) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: context.tema.erroFundo,
                    border: Border.all(color: context.tema.erroTraco),
                    borderRadius: BorderRadius.circular(context.tema.raioSm),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber, color: context.tema.erroTexto, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Carteira em dívida grave. Liquide para fazer novos pedidos.'.tr,
                          style: TextStyle(
                            fontSize: 11,
                            color: context.tema.erroForte,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _walletTile(
                context,
                color: context.tema.ouroFundo,
                borderColor: context.tema.ouroTraco,
                icon: Icons.toll,
                iconColor: context.tema.ouroTexto,
                title: 'Tokens'.tr,
                subtitle: loading
                    ? 'Até 50% desconto no checkout'.tr
                    : 'Até 50% desconto · ≈${eur(((b?.tokensValueCents ?? 0) / 100))}',
                value: loading ? null : '${b?.tokensBalance ?? 0}',
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'Saldo não reembolsável em dinheiro.'.tr,
                  style: TextStyle(fontSize: 11, color: context.tema.tintaLeve),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _walletTile(
    BuildContext context, {
    required Color color,
    required Color borderColor,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String? value,
    Color? valueColor,
  }) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const WalletHistoryScreen()),
      ),
      borderRadius: BorderRadius.circular(context.tema.raioMd),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(context.tema.raioMd),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: context.tema.tintaForte)),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 11, color: context.tema.tintaMedia)),
                ],
              ),
            ),
            value == null
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Text(
                    value,
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: valueColor),
                  ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: context.tema.tintaApagada, size: 20),
          ],
        ),
      ),
    );
  }
}

// ─── Token balance row ────────────────────────────────────────────────────────
// Fetches the active token balance via get_user_tokens() RPC and displays it.
// Works for both client and driver — uses the currently authenticated user ID.

// BUG #6 (2026-05-12) — Stateful + WidgetsBindingObserver para refrescar
// tokens automaticamente quando a app volta ao foreground (resumed).
// Antes era StatelessWidget com FutureBuilder cuja future era recriada por
// cada rebuild — mas sem trigger de rebuild quando focus muda. Resultado:
// saldo desactualizado até pull-to-refresh manual.
class _TokenBalanceRow extends StatefulWidget {
  const _TokenBalanceRow();

  @override
  State<_TokenBalanceRow> createState() => _TokenBalanceRowState();
}

class _TokenBalanceRowState extends State<_TokenBalanceRow>
    with WidgetsBindingObserver {
  final _client = Supabase.instance.client;
  late Future<int?> _balanceFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _balanceFuture = _fetch();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() => _balanceFuture = _fetch());
    }
  }

  /// app-15-11: `null` = não se conseguiu ler (falha de rede). Antes dava 0
  /// e o perfil dizia "0 tokens" a quem tinha tokens.
  Future<int?> _fetch() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return 0;
    try {
      final v = await _client
          .rpc('get_user_tokens', params: {'p_user_id': userId});
      return (v as num?)?.toInt() ?? 0;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = _client.auth.currentUser?.id;

    if (userId == null) return const SizedBox.shrink();

    return FutureBuilder<int?>(
      future: _balanceFuture,
      builder: (context, snapshot) {
        final balance = snapshot.data;
        final isLoading = snapshot.connectionState == ConnectionState.waiting;

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: context.tema.ouroFundo,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            border: Border.all(color: context.tema.ouroTraco),
          ),
          child: Row(
            children: [
              Icon(Icons.monetization_on, color: context.tema.ouro, size: 22),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bora Tokens'.tr,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.tema.tintaMedia,
                    ),
                  ),
                  isLoading
                      ? SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.tema.ouro,
                          ),
                        )
                      : Text(
                          balance == null ? '—' : '{0} tokens'.trArgs([balance]),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Entrada do Bora Assistente no perfil: mostra "Já poupaste €X" (lido de
/// `assistant_client_stats`) e abre "A minha memória". Escondida quando o
/// interruptor `assistant_enabled` está desligado.
class _AssistenteTile extends StatefulWidget {
  const _AssistenteTile();

  @override
  State<_AssistenteTile> createState() => _AssistenteTileState();
}

class _AssistenteTileState extends State<_AssistenteTile> {
  double? _poupanca;

  @override
  void initState() {
    super.initState();
    AssistantFlags.carregar();
    AssistantService.stats().then((s) {
      if (!mounted || s == null) return;
      setState(() => _poupanca =
          ((s['savings_realized_cents'] as num?) ?? 0).toDouble() / 100);
    }).catchError((Object e) {
      debugPrint('[Perfil] assistente stats: $e');
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AssistantFlags.enabled,
      builder: (context, ligado, _) {
        if (!ligado) return const SizedBox.shrink();
        final p = _poupanca;
        // Amigo Bora (08/11/2026): com a personalidade ligada a entrada chama-se
        // "O que o Amigo Bora sabe de mim" (resumo, lembrar, esquecer tudo).
        final amigo = AssistantFlags.personalidade.value;
        return ListTile(
          leading: Icon(Icons.auto_awesome, color: context.tema.marcaTexto),
          title: Text(amigo
              ? 'O que o Amigo Bora sabe de mim'.tr
              : 'Bora Assistente'.tr),
          subtitle: Text(p == null
              ? 'A tua poupança e a tua memória'.tr
              : 'Já poupaste {0}'.trArgs([eur(p)])),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AssistantMemoryScreen()),
          ),
        );
      },
    );
  }
}
