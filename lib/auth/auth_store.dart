import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/auth_links.dart';
import '../l10n/tr.dart';
import '../models/driver_model.dart';
import '../models/restaurant_model.dart';
import '../services/biometric_auth_service.dart';
import '../services/entrada_social_cliente.dart';
import '../services/floating_bubble_service.dart';
import '../services/foreground_service.dart';
import '../services/heartbeat_service.dart';
import '../services/notification_service.dart';
import '../services/push_token_service.dart';
import '../services/roles_service.dart';
import '../services/secure_credentials_store.dart';
import '../utils/constants.dart';
import '../services/definicoes_cache.dart';

enum AuthRole { client, driver, partner }

/// Desfecho de um pedido de email de recuperação de palavra-passe.
///
/// [ok] NÃO significa "a conta existe" — o Supabase responde 200 mesmo para
/// emails desconhecidos, de propósito, para não revelar quem tem conta.
enum PasswordResetOutcome {
  /// Pedido aceite pelo servidor. Mostrar sempre a mesma frase neutra.
  ok,

  /// 429 — o utilizador pediu outra vez cedo demais.
  rateLimited,

  /// O servidor aceitou o pedido mas falhou a enviar o email (SMTP).
  emailNotSent,

  /// Falha genérica (rede, servidor em baixo).
  failed,
}

class ClientAccount {
  const ClientAccount({
    required this.name,
    required this.email,
    required this.phone,
    required this.password,
    this.photoUrl = '',
  });

  final String name;
  final String email;
  final String phone;
  final String password;
  final String photoUrl;

  ClientAccount copyWith({String? photoUrl, String? name, String? phone}) =>
      ClientAccount(
        name: name ?? this.name,
        email: email,
        phone: phone ?? this.phone,
        password: password,
        photoUrl: photoUrl ?? this.photoUrl,
      );
}

class DriverAccount {
  const DriverAccount({
    required this.name,
    required this.email,
    required this.phone,
    required this.vehicleType,
    required this.licensePlate,
    required this.password,
    this.photoUrl = '',
  });

  final String name;
  final String email;
  final String phone;
  final VehicleType vehicleType;
  final String licensePlate;
  final String password;
  final String photoUrl;

  DriverAccount copyWith({String? photoUrl}) => DriverAccount(
        name: name,
        email: email,
        phone: phone,
        vehicleType: vehicleType,
        licensePlate: licensePlate,
        password: password,
        photoUrl: photoUrl ?? this.photoUrl,
      );
}

class PartnerAccount {
  const PartnerAccount({
    required this.restaurantName,
    required this.address,
    required this.phone,
    required this.email,
    required this.password,
    required this.photoUrl,
    required this.cuisineType,
  });

  final String restaurantName;
  final String address;
  final String phone;
  final String email;
  final String password;
  final String photoUrl;
  final String cuisineType;

  PartnerAccount copyWith({String? photoUrl}) => PartnerAccount(
        restaurantName: restaurantName,
        address: address,
        phone: phone,
        email: email,
        password: password,
        photoUrl: photoUrl ?? this.photoUrl,
        cuisineType: cuisineType,
      );
}

class AuthStore extends ChangeNotifier {
  AuthStore() {
    // 2026-07-31 (varredura de lançamento) — REMOVIDAS as contas de demo
    // hard-coded `cliente@bora.app` e `driver@bora.app` / telefone 910000000,
    // ambas com password '123456'. Viviam em memória e funcionavam OFFLINE,
    // logo eram porta de entrada em RELEASE para quem soubesse as credenciais.
    //
    // Continuam válidas (e intocadas) as duas contas de sistema, que são
    // contas REAIS no Supabase Auth, não hard-coded aqui:
    //   · guest@bora.com — modo convidado
    //   · demo@bora.app  — credencial de revisão da Google Play
    _authSubscription = _supabase.auth.onAuthStateChange.listen(
      _onAuthStateChange,
      // Quedas de rede chegam aqui como erro do stream (o SDK não termina a
      // sessão por elas) — regista e segue, a sessão fica como estava.
      onError: (Object e) =>
          debugPrint('AuthStore: erro no stream de auth (ignorado) => $e'),
    );

    _initFromPrefs();
    // Guest session is deferred — _initFromPrefs may re-auth as real user first.
  }

  final _supabase = Supabase.instance.client;
  StreamSubscription<AuthState>? _authSubscription;

  /// Mensagem devolvida quando o email já tem conta confirmada no Supabase
  /// Auth — comparação por identidade (==) permite ao caller distinguir este
  /// caso de outros erros sem re-parsear texto.
  static const String duplicatePartnerEmailMessage =
      'Este email já tem uma conta. Entra com a palavra-passe ou usa '
      '"Esqueci a palavra-passe" — não cries outra conta.';

  /// app-15-11 (varredura 9166, n.º 3): o 422 `weak_password` chegava em
  /// inglês ("Password should be at least…"); 5 vezes em 24 h. Diz-se em
  /// PT-PT o que falta, pelo texto que o servidor manda.
  static String mensagemPalavraPasseFraca(String? doServidor) {
    final m = (doServidor ?? '').toLowerCase();
    final minimo = RegExp(r'at least (\d+) characters').firstMatch(m);
    if (minimo != null) {
      return 'A palavra-passe tem de ter pelo menos ${minimo.group(1)} caracteres.';
    }
    if (m.contains('one character of each')) {
      return 'A palavra-passe tem de misturar letras minúsculas, maiúsculas e números.';
    }
    if (m.contains('known') || m.contains('pwned') || m.contains('easy to guess')) {
      return 'Essa palavra-passe é conhecida e fácil de adivinhar. Escolhe outra.';
    }
    return 'A palavra-passe é fraca. Escolhe outra mais forte.';
  }

  /// FONTE DE VERDADE DO PAPEL, e é só esta.
  ///
  /// O papel do utilizador autenticado lê-se do `user_metadata` do token, por
  /// esta chave. A app NÃO decide o papel por `user_roles` nem por
  /// `users.role` — essas tabelas existem para o servidor (RLS) e para o
  /// painel admin as gerir, e ler o papel de lá seria abrir a porta a três
  /// respostas diferentes para a mesma pergunta.
  ///
  /// Nota da investigação de 2026-08-27: quando o dono da Goola caía no
  /// wizard de criar conta, a suspeita era o papel estar divergente entre
  /// esses sítios. Não era — o papel vinha bem daqui. O que falhava era a
  /// ligação LOJA↔DONO, que era feita comparando `restaurants.email` com o
  /// email do login. Ver `partner_entry_screen.dart`.
  static const _kRole = 'bora_role';
  static const _kName = 'bora_name';
  static const _kPhone = 'bora_phone';
  static const _kEmail = 'bora_email';
  static const _kVehicleType = 'bora_vehicle_type';
  static const _kLicensePlate = 'bora_license_plate';
  static const _kRestaurantName = 'bora_restaurant_name';
  static const _kAddress = 'bora_address';
  static const _kPhotoUrl = 'bora_photo_url';
  static const _kCuisineType = 'bora_cuisine_type';
  static const _kConsentAcceptedAt = 'bora_consent_accepted_at';
  static const _kConsentVersion = 'bora_consent_version';

  /// Version of the Terms + Privacy text currently shown at signup (BR §20.1).
  /// Bump when the legal text changes to trigger re-consent in future flows.
  static const String currentConsentVersion = '1.0';

  static const _kClientAccount = 'bora_auth.client_account';
  static const _kDriverAccount = 'bora_auth.driver_account';
  static const _kPartnerAccount = 'bora_auth.partner_account';

  final Map<String, ClientAccount> _clientsByEmail = {};
  final Map<String, DriverAccount> _driversByEmail = {};
  final Map<String, DriverAccount> _driversByPhone = {};
  final Map<String, PartnerAccount> _partnersByEmail = {};

  ClientAccount? _currentClient;
  DriverAccount? _currentDriver;
  PartnerAccount? _currentPartner;
  RestaurantModel? _partnerRestaurant;
  // Anomalia #5 (fail-safe): default `pending` em vez de `approved`.
  // Se algum caller lê o status antes de loginDriverAsync popular, vê
  // 'pending' (UI bloqueia ir online) em vez de 'approved' (UI aberta).
  DriverStatus _currentDriverStatus = DriverStatus.pending;

  RestaurantModel? get partnerRestaurant => _partnerRestaurant;

  void setPartnerRestaurant(RestaurantModel restaurant) {
    _partnerRestaurant = restaurant;
    notifyListeners();
  }

  bool get isLogged =>
      _currentClient != null ||
      _currentDriver != null ||
      _currentPartner != null;

  bool get isLoggedIn => isLogged;

  String? get userId => _supabase.auth.currentUser?.id;

  /// True when the current Supabase session is the anonymous guest account
  /// (`_guestEmail`). Used by OrderStore to refuse writing orders with the
  /// guest UID, which would otherwise collapse all demo orders into a single
  /// "Cliente Demo" row and break user-scoped RLS / history queries.
  bool get isGuestSession =>
      _supabase.auth.currentUser?.email == _guestEmail;

  AuthRole? get role {
    if (_currentClient != null) return AuthRole.client;
    if (_currentDriver != null) return AuthRole.driver;
    if (_currentPartner != null) return AuthRole.partner;
    return null;
  }

  String? get displayName =>
      _currentClient?.name ??
      _currentDriver?.name ??
      _currentPartner?.restaurantName;

  ClientAccount? get currentClient => _currentClient;
  DriverAccount? get currentDriver => _currentDriver;
  PartnerAccount? get currentPartner => _currentPartner;
  DriverStatus get currentDriverStatus => _currentDriverStatus;

  /// Re-fetches `drivers.approval_status` for the currently logged-in driver
  /// and updates [_currentDriverStatus] / notifies listeners. Safe to call
  /// repeatedly. Returns true if the local state changed (callers can use
  /// this to refresh dependent UI).
  ///
  /// Used by driver_home_screen on initState and AppLifecycleState.resumed
  /// to reflect admin approve/reject/ban without forcing logout-login (BUG 3).
  /// Fail-open: on any error, keeps cached value and logs.
  Future<bool> refreshApprovalStatus() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return false;
    if (_currentDriver == null) return false;
    try {
      final row = await _supabase
          .from('drivers')
          .select('approval_status')
          // Chave correta = user_id (= auth.uid()). Nos motoristas reais
          // id <> user_id; filtrar por id devolvia NULL → gate preso "em análise".
          .eq('user_id', uid)
          .maybeSingle();
      final statusStr = row?['approval_status'] as String? ?? 'pending';
      final fresh = DriverStatus.values.firstWhere(
        (s) => s.name == statusStr,
        orElse: () => DriverStatus.pending,
      );
      if (fresh == _currentDriverStatus) return false;
      _currentDriverStatus = fresh;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[AuthStore] refreshApprovalStatus failed: $e');
      return false;
    }
  }

  bool get hasClientAccounts => _clientsByEmail.isNotEmpty;
  bool get hasDriverAccounts => _driversByEmail.isNotEmpty;
  bool get hasPartnerAccounts => _partnersByEmail.isNotEmpty;

  /// Current user's avatar URL (empty string when not set). Reads from the
  /// local account object so it survives Supabase session cache staleness.
  String get currentPhotoUrl =>
      _currentClient?.photoUrl ??
      _currentDriver?.photoUrl ??
      _currentPartner?.photoUrl ??
      '';

  /// Persists a new avatar URL for the currently logged-in user.
  /// Writes to: (1) in-memory account, (2) SharedPreferences, (3) Supabase
  /// user_metadata. notifyListeners() is called so UI widgets rebuild.
  ///
  /// Grava nome e telemóvel do cliente actual em `public.users`, no metadata
  /// do auth e no estado local.
  ///
  /// Sessão `tudo-04-09-noite` (2026-09-04): 60 dos 74 clientes estavam sem
  /// nome e 69 sem telemóvel, e não havia caminho nenhum na app para os
  /// preencher depois do registo — o ecrã de perfil só os MOSTRAVA. Este é
  /// esse caminho, usado pelo ecrã de completar perfil e pelo checkout.
  ///
  /// Escreve nos dois sítios de propósito: `public.users` é o que o painel
  /// admin e as Edge Functions leem; o metadata do auth é o que repovoa
  /// `public.users` se a linha for recriada (ver `handle_new_auth_user`).
  ///
  /// Devolve `null` quando correu bem, ou a mensagem de erro em PT-PT.
  Future<String?> updateClientContact({
    required String name,
    required String phone,
  }) async {
    final client = _currentClient;
    if (client == null) return 'Sessão não iniciada.';

    final n = name.trim();
    final p = phone.trim();
    if (n.isEmpty || p.isEmpty) return 'Preencha o nome e o telemóvel.';

    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid != null) {
        await _supabase
            .from('users')
            .update({'name': n, 'phone': p}).eq('id', uid);
        await _supabase.auth.updateUser(
          UserAttributes(data: {_kName: n, _kPhone: p}),
        );
      }
    } catch (e) {
      debugPrint('updateClientContact falhou => $e');
      return 'Não foi possível guardar. Verifique a ligação e tente de novo.';
    }

    final updated = client.copyWith(name: n, phone: p);
    _currentClient = updated;
    if (updated.email.isNotEmpty) _clientsByEmail[updated.email] = updated;
    _persistClient(updated);
    notifyListeners();
    return null;
  }

  /// "Editar perfil" do cliente (missão editar-perfil-2026-11-11).
  ///
  /// Grava pela RPC `client_update_my_profile`: o servidor valida (nome 2–60,
  /// telemóvel PT de 9 dígitos), só deixa mudar a PRÓPRIA conta (o id vem do
  /// token), grava em `public.users` e no metadata do login, e guarda o
  /// antes/depois em `user_profile_changes`. O estado local só muda depois de
  /// o servidor confirmar — com a rede em baixo nada se perde nem se finge.
  ///
  /// [phone] vazio = não mexe no telemóvel. Devolve `null` quando correu bem,
  /// ou a mensagem de erro em PT-PT.
  Future<String?> editClientProfile({
    required String name,
    String? phone,
  }) async {
    final client = _currentClient;
    if (client == null) {
      return 'A tua sessão terminou. Entra outra vez na tua conta.';
    }
    final tel = (phone ?? '').trim();

    final Object? res;
    try {
      res = await _supabase.rpc('client_update_my_profile', params: {
        'p_name': name.trim(),
        'p_phone': tel.isEmpty ? null : tel,
      }).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      return 'A ligação está lenta. Verifica a internet e tenta de novo.';
    } catch (e) {
      debugPrint('editClientProfile falhou => $e');
      return 'Não foi possível guardar. Verifica a ligação e tenta de novo.';
    }

    if (res is! Map) {
      return 'Não foi possível guardar. Tenta de novo.';
    }
    if (res['ok'] != true) {
      final erro = res['erro'];
      return erro is String && erro.isNotEmpty
          ? erro
          : 'Não foi possível guardar. Tenta de novo.';
    }

    final nome = (res['name'] as String?)?.trim();
    final telGravado = (res['phone'] as String?)?.trim();
    _applyClientContact(
      (nome == null || nome.isEmpty) ? client.name : nome,
      (telGravado == null || telGravado.isEmpty) ? client.phone : telGravado,
    );
    // O servidor já mudou o metadata; isto põe a sessão guardada neste
    // telemóvel em dia, para o nome não voltar ao antigo ao reabrir a app.
    unawaited(_syncSessionContactMetadata());
    return null;
  }

  /// Traz nome/telemóvel de `public.users` para a app. Uma mudança feita no
  /// painel admin ou aprovada no Suporte passa a aparecer no Perfil e no
  /// "Olá, X!" sem o cliente ter de sair e voltar a entrar. Silencioso: sem
  /// rede, sem sessão ou sem linha, fica tudo como está.
  Future<void> syncClientContactFromServer() async {
    try {
      final client = _currentClient;
      final uid = _supabase.auth.currentUser?.id;
      if (client == null || uid == null) return;
      final row = await _supabase
          .from('users')
          .select('name, phone')
          .eq('id', uid)
          .maybeSingle()
          .timeout(const Duration(seconds: 10));
      if (row == null || !identical(client, _currentClient)) return;
      final n = (row['name'] as String?)?.trim() ?? '';
      final p = (row['phone'] as String?)?.trim() ?? '';
      final nome = n.isNotEmpty ? n : client.name;
      final tel = p.isNotEmpty ? p : client.phone;
      if (nome == client.name && tel == client.phone) return;
      _applyClientContact(nome, tel);
      await _syncSessionContactMetadata();
    } catch (e) {
      debugPrint('syncClientContactFromServer => $e');
    }
  }

  void _applyClientContact(String name, String phone) {
    final client = _currentClient;
    if (client == null) return;
    if (client.name == name && client.phone == phone) return;
    final updated = client.copyWith(name: name, phone: phone);
    _currentClient = updated;
    if (updated.email.isNotEmpty) _clientsByEmail[updated.email] = updated;
    _persistClient(updated);
    notifyListeners();
  }

  /// Best-effort: o metadata do login é de onde a app relê o nome ao abrir.
  Future<void> _syncSessionContactMetadata() async {
    final client = _currentClient;
    if (client == null || _supabase.auth.currentUser == null) return;
    try {
      await _supabase.auth.updateUser(
        UserAttributes(data: {_kName: client.name, _kPhone: client.phone}),
      );
    } catch (e) {
      debugPrint('AuthStore: metadata do contacto não atualizado => $e');
    }
  }

  /// [url] may be empty to clear the photo.
  Future<void> updateCurrentUserPhoto(String url) async {
    if (_currentClient != null) {
      final updated = _currentClient!.copyWith(photoUrl: url);
      _currentClient = updated;
      if (updated.email.isNotEmpty) _clientsByEmail[updated.email] = updated;
      _persistClient(updated);
    } else if (_currentDriver != null) {
      final updated = _currentDriver!.copyWith(photoUrl: url);
      _currentDriver = updated;
      if (updated.email.isNotEmpty) _driversByEmail[updated.email] = updated;
      if (updated.phone.isNotEmpty) _driversByPhone[updated.phone] = updated;
      _persistDriver(updated);
    } else if (_currentPartner != null) {
      final updated = _currentPartner!.copyWith(photoUrl: url);
      _currentPartner = updated;
      if (updated.email.isNotEmpty) _partnersByEmail[updated.email] = updated;
      _persistPartner(updated);
    } else {
      return;
    }

    // Push to Supabase user_metadata (best-effort — local state is already
    // saved so a server failure doesn't lose the change on restart).
    try {
      await _supabase.auth.updateUser(
        UserAttributes(data: {_kPhotoUrl: url}),
      );
    } catch (e) {
      debugPrint('AuthStore: updateUser photoUrl failed => $e');
    }

    // Push to public tables so other devices and admin screens see the photo.
    // UPSERT for users (row may not exist — no auto-create trigger from auth).
    // UPDATE for drivers/restaurants (row always exists after signup/onboarding).
    final uid = _supabase.auth.currentUser?.id;
    if (uid != null) {
      try {
        if (_currentClient != null) {
          await _supabase
              .from('users')
              .upsert({'id': uid, 'photo_url': url});
        } else if (_currentDriver != null) {
          await _supabase
              .from('drivers')
              .update({'photo_url': url})
              .eq('user_id', uid);
        } else if (_currentPartner != null) {
          final restaurantId = _partnerRestaurant?.id;
          if (restaurantId != null) {
            await _supabase
                .from('restaurants')
                .update({'photo_url': url})
                .eq('id', restaurantId);
          }
        }
      } catch (e) {
        debugPrint('AuthStore: updateCurrentUserPhoto public table => $e');
      }
    }

    notifyListeners();
  }

  Timer? _sessaoCaidaTimer;

  void _onAuthStateChange(AuthState state) {
    final session = state.session;

    if (session == null) {
      // [15/10/2026 · Sabores de Casa] Sessão caída com a conta em memória
      // deixava os ecrãs abertos como se estivesse ligado, e tudo o que se
      // gravava ia sem login ("Não foi possível ler as percentagens").
      //
      // No gotrue 2.27.3 (supabase_flutter 2.18.3) o signedOut só chega em
      // saída real: refresh token recusado pelo servidor (sessionExpired),
      // sessão guardada sem dados (sessionMissing), uma saída noutro
      // separador do browser (sem razão), ou o nosso próprio signOut()
      // (userInitiated). Queda de rede nunca chega aqui — vai como erro do
      // stream. O userInitiated é sempre da app (Sair, troca de papel, login,
      // recuperação de palavra-passe): quem o chamou já tratou do ecrã.
      //
      // Espera 2 s antes de expulsar: noutro separador, um login novo chega
      // primeiro como "saiu" e logo a seguir como "entrou" — se a sessão
      // voltar entretanto, ninguém é expulso.
      if (state.event == AuthChangeEvent.signedOut &&
          state.signOutReason != SignOutReason.userInitiated &&
          isLogged) {
        _sessaoCaidaTimer?.cancel();
        _sessaoCaidaTimer = Timer(const Duration(seconds: 2), () {
          if (_supabase.auth.currentSession == null && isLogged) {
            terminarSessaoCaida();
          }
        });
      }
      return;
    }
    _sessaoCaidaTimer?.cancel(); // a sessão voltou dentro da tolerância

    // Recuperação de palavra-passe: o Supabase cria uma sessão temporária ao
    // abrir o link do email. NÃO hidratar conta aqui — isso "logaria" o
    // utilizador direto no ecrã principal do seu papel antes de escolher a
    // nova palavra-passe. main.dart escuta este evento à parte e abre o
    // ResetPasswordScreen.
    if (state.event == AuthChangeEvent.passwordRecovery) return;

    // L3 — o Supabase roda o refresh token a cada refresh; mantém o token
    // biométrico guardado em dia (só para papéis com biometria ativa e
    // email coincidente). Fire-and-forget.
    if (state.event == AuthChangeEvent.tokenRefreshed ||
        state.event == AuthChangeEvent.signedIn) {
      BiometricAuthService.instance.syncRefreshedToken(session).ignore();
    }

    // Entrar com Google/Apple (cliente, 09/11/2026): a sessão chega pela
    // ligação de volta (telemóvel) ou com a página recarregada (web). Vem
    // antes do "já há conta em memória" porque quem era estafeta neste
    // aparelho e escolheu o Google no ecrã do cliente entra como cliente.
    if ((state.event == AuthChangeEvent.signedIn ||
            state.event == AuthChangeEvent.initialSession) &&
        EntradaSocialCliente.contaSocial(session.user)) {
      unawaited(_talvezConcluirEntradaSocial(session));
    }

    if (_currentClient != null ||
        _currentDriver != null ||
        _currentPartner != null) {
      return;
    }

    _hydrateAccountFromSession(session);
  }

  /// Constrói a conta em memória a partir dos metadados da sessão Supabase.
  /// Usado pelo listener onAuthStateChange e pelo restauro biométrico (L3).
  void _hydrateAccountFromSession(Session session) {
    final meta = session.user.userMetadata ?? {};
    final boraRole = meta[_kRole] as String?;

    switch (boraRole) {
      case 'client':
        final email = session.user.email ?? '';
        final account = ClientAccount(
          name: meta[_kName] as String? ?? '',
          email: email,
          phone: meta[_kPhone] as String? ?? '',
          password: '',
          photoUrl: meta[_kPhotoUrl] as String? ?? '',
        );
        _clientsByEmail[email] = account;
        _currentClient = account;
        notifyListeners();
        // Editar perfil (11/11/2026): o metadata pode estar atrás de
        // public.users (mudança feita no painel ou aprovada no Suporte).
        unawaited(syncClientContactFromServer());
        break;

      case 'driver':
        final email = session.user.email ?? '';
        final phone = meta[_kPhone] as String? ?? '';
        final vtStr = meta[_kVehicleType] as String? ?? 'car';
        final account = DriverAccount(
          name: meta[_kName] as String? ?? '',
          email: email,
          phone: phone,
          // fromDb aceita nomes do enum E o canónico da DB ('carro_passageiros').
          vehicleType: VehicleTypeDb.fromDb(vtStr),
          licensePlate: meta[_kLicensePlate] as String? ?? '',
          password: '',
        );
        _driversByEmail[email] = account;
        if (phone.isNotEmpty) _driversByPhone[phone] = account;
        _currentDriver = account;
        notifyListeners();
        // [TVDE P0 2026-07-02] Fonte de verdade = coluna DB. O metadata pode
        // estar desatualizado (ex.: admin mudou para 'carro_passageiros') e
        // sem isto a aba TVDE desaparecia ao reabrir o app (hydrate só lia o
        // metadata). Fire-and-forget: corrige e notifica quando chegar.
        unawaited(_refreshDriverVehicleTypeFromDb(session.user.id, email));
        break;

      case 'partner':
        final email = session.user.email ?? '';
        final account = PartnerAccount(
          restaurantName: meta[_kRestaurantName] as String? ?? '',
          address: meta[_kAddress] as String? ?? '',
          phone: meta[_kPhone] as String? ?? '',
          email: email,
          password: '',
          photoUrl: meta[_kPhotoUrl] as String? ?? '',
          cuisineType: meta[_kCuisineType] as String? ?? '',
        );
        _partnersByEmail[email] = account;
        _currentPartner = account;
        notifyListeners();
        break;

      default:
        break;
    }
  }

  /// [TVDE P0 2026-07-02] Reconcilia o vehicleType do driver em memória com a
  /// coluna `drivers.vehicle_type` (fonte de verdade, chave = user_id). O
  /// hydrate por metadata podia devolver 'car'/'motorcycle' num motorista
  /// 'carro_passageiros' → _RootNavigator não mostrava o modo TVDE.
  Future<void> _refreshDriverVehicleTypeFromDb(
      String userId, String email) async {
    try {
      final row = await _supabase
          .from('drivers')
          .select('vehicle_type')
          .eq('user_id', userId)
          .maybeSingle();
      final vtDb = row?['vehicle_type'] as String?;
      if (vtDb == null || vtDb.isEmpty) return;
      final current = _currentDriver;
      if (current == null || current.email != email) return;
      final resolved = VehicleTypeDb.fromDb(vtDb);
      if (resolved == current.vehicleType) return;
      final account = DriverAccount(
        name: current.name,
        email: current.email,
        phone: current.phone,
        vehicleType: resolved,
        licensePlate: current.licensePlate,
        password: current.password,
        photoUrl: current.photoUrl,
      );
      _driversByEmail[email] = account;
      if (current.phone.isNotEmpty) _driversByPhone[current.phone] = account;
      _currentDriver = account;
      notifyListeners();
    } catch (_) {
      // Sem rede/na dúvida mantém o que o metadata deu — não bloqueia o login.
    }
  }

  /// L3 — restaura a sessão Supabase a partir do refresh token guardado em
  /// secure storage (login biométrico). Devolve null em sucesso, 'invalid'
  /// quando o token foi revogado/expirou ou o papel não bate (o ecrã deve
  /// apagar o token e cair para a palavra-passe), 'error' em falha de rede.
  Future<String?> restoreSessionWithRefreshToken(
    String refreshToken, {
    required String expectedRole,
  }) async {
    try {
      // Igual aos logins por palavra-passe: limpa sessão guest/obsoleta
      // antes, para auth.currentUser nunca ficar com UID errado.
      try {
        await _supabase.auth.signOut();
      } catch (_) {}

      final res = await _supabase.auth.setSession(refreshToken);
      final user = res.user;
      final session = res.session;
      if (user == null || session == null) return 'invalid';

      final meta = user.userMetadata ?? {};
      final role = meta[_kRole] as String?;
      // Contas legadas/demo de cliente podem não ter role nos metadados —
      // mesma tolerância do loginClientAsync.
      //
      // MULTI-PERFIL (2026-08-29): o `bora_role` é o modo em que a app ficou,
      // não a lista do que a pessoa é. Quem tem o papel em `user_roles` entra
      // pela biometria como entra pela palavra-passe.
      var roleOk =
          role == expectedRole || (expectedRole == 'client' && role == null);
      if (!roleOk) {
        roleOk = await _temPapelNoServidor(expectedRole);
        if (roleOk) {
          debugPrint(
              'AuthStore: restoreSession — "$expectedRole" confirmado em user_roles');
        }
      }
      if (!roleOk) {
        debugPrint(
            'AuthStore: restoreSession wrong role "$role" (expected "$expectedRole")');
        try {
          await _supabase.auth.signOut();
        } catch (_) {}
        return 'invalid';
      }

      _hydrateAccountFromSession(session);
      debugPrint(
          'AuthStore: biometric session restored — uid=${user.id} role=$expectedRole');
      return null;
    } on AuthException catch (e) {
      debugPrint('AuthStore: restoreSession AuthException => ${e.message}');
      return 'invalid';
    } catch (e) {
      debugPrint('AuthStore: restoreSession error => $e');
      return 'error';
    }
  }

  // ── Guest session ─────────────────────────────────────────────────────────

  static const _guestEmail = 'guest@bora.com';

  /// Sessão de convidado SEM palavra-passe na app (melhorias-paridade 26/10,
  /// item 2). Até 01/09 a app entrava com uma palavra-passe escrita aqui; foi
  /// mudada no servidor (a conta pedia corridas reais) e desde aí dava 400/422
  /// em cada arranque. Agora a sessão vem da Edge `sessao-convidado`, que
  /// guarda a palavra-passe só no servidor, e só existe quando a definição
  /// `sessao_convidado_ativa` está ligada (as guardas do banco — o convidado
  /// só VÊ — têm de estar aplicadas primeiro). Desligada, o visitante navega
  /// sem sessão nenhuma e nada vai para a consola como erro.
  ///
  /// [G3 · 01/11/2026] A Edge `sessao-convidado` NÃO está publicada no
  /// servidor (confirmado: `get_edge_function` → "Function not found"). Até
  /// estar, nem se pergunta o interruptor nem se chama a função — ligá-lo no
  /// painel dava um 404 em cada arranque. O painel mostra o interruptor
  /// trancado com a explicação. Publicada a função: pôr isto a `true`.
  static const bool edgeSessaoConvidadoPublicada = false;

  Future<void> _ensureGuestSession() async {
    if (!edgeSessaoConvidadoPublicada) return;
    if (_supabase.auth.currentUser != null) return;
    try {
      final ativa = await lerDefinicao(_supabase, 'sessao_convidado_ativa');
      if (ativa != true) return;
      final res = await _supabase.functions.invoke('sessao-convidado');
      final data = res.data;
      if (data is Map &&
          data['ok'] == true &&
          data['refresh_token'] is String) {
        await _supabase.auth.setSession(data['refresh_token'] as String);
        debugPrint('AuthStore: sessão de convidado OK');
      }
    } on FunctionException catch (e) {
      // 404 = função não publicada: sem ruído (o visitante navega sem sessão).
      if (e.status != 404) {
        debugPrint('AuthStore: sessão de convidado indisponível => $e');
      }
    } catch (e) {
      debugPrint('AuthStore: sessão de convidado indisponível => $e');
    }
  }

  // ── Visitante (melhorias-paridade 26/10, item 2) ──────────────────────────
  //
  // "Sou Cliente" abre a página inicial sem pedir conta; a conta só se pede ao
  // finalizar (garantirContactoDoCliente). O painel desliga isto com a
  // definição `visitantes_sem_conta`.
  static const _kVisitante = 'bora_visitante_cliente';
  bool _visitante = false;

  /// Cliente a ver a app sem conta (nunca verdadeiro com conta aberta).
  bool get isVisitante => _visitante && _currentClient == null;

  /// O painel deixa ver sem conta? Na dúvida (sem rede), deixa.
  Future<bool> visitantesPodemVer() async {
    try {
      final v = await lerDefinicao(_supabase, 'visitantes_sem_conta');
      return v != false;
    } catch (_) {
      return true;
    }
  }

  Future<void> entrarComoVisitante() async {
    _visitante = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kVisitante, true);
    } catch (_) {}
    unawaited(_ensureGuestSession());
  }

  void _esquecerVisitante() {
    if (!_visitante) return;
    _visitante = false;
    SharedPreferences.getInstance()
        .then((p) => p.remove(_kVisitante))
        .catchError((_) => false);
  }

  /// Public wrapper — ensures a valid Supabase session exists before order
  /// insertion. No-op if already authenticated. Re-signs-in as guest if not.
  Future<void> ensureSessionForOrder() => _ensureGuestSession();

  Future<void> _signInBackground({
    required String email,
    required String password,
    required String tag,
  }) async {
    try {
      await _supabase.auth.signInWithPassword(email: email, password: password);
      debugPrint(
          'AuthStore: $tag signed in — uid=${_supabase.auth.currentUser?.id}');
    } catch (e) {
      debugPrint('AuthStore: $tag signIn error => $e');
    }
  }

  Future<void> _signOutBackground({bool pararEstafeta = false}) async {
    if (pararEstafeta) await _pararServicoDoEstafeta();
    // fecho-tudo 07/12/2026 (E2): este aparelho deixa de tocar pela conta que
    // sai (chamada da loja, ofertas de estafeta). Antes do signOut: precisa
    // do JWT. Nunca rebenta nem demora mais de 4 s.
    await PushTokenService.sairDoAparelho();
    try {
      await _supabase.auth.signOut();
    } catch (e) {
      debugPrint('AuthStore: signOut error => $e');
    }
    // No guest fallback after logout — driver flow must not inherit a guest
    // UID as driverId. Client anonymous ordering uses auth_service.dart instead.
  }

  /// [ronda 04/10 · app-estafeta #1 — caso Ney] Sair da conta com o
  /// estafeta/motorista online deixava o serviço em segundo plano vivo: ele
  /// continuava a bater o `driver_heartbeat_by_id` e, como o servidor põe
  /// online quem bate com GPS vivo, o estafeta "saído" voltava a receber
  /// pedidos que nunca via. Agora, ANTES de largar a sessão (o UPDATE precisa
  /// do JWT): pára todos os batimentos da app, pára o serviço em segundo
  /// plano (e apaga o id + token que ele usa), apaga a bolinha e põe offline
  /// pelo MESMO caminho do botão Offline (`drivers.is_online=false` por
  /// `user_id`, DriverStore.updateDriverOnlineStatus). Tudo com limite de
  /// tempo e sem rebentar: sair da conta nunca fica preso à rede.
  Future<void> _pararServicoDoEstafeta() async {
    try {
      await HeartbeatService.pararTodos();
    } catch (e) {
      debugPrint('AuthStore: parar batimentos => $e');
    }
    try {
      await BoraForegroundService.clearDriverId();
    } catch (e) {
      debugPrint('AuthStore: limpar id do serviço => $e');
    }
    try {
      await BoraForegroundService.stop();
    } catch (e) {
      debugPrint('AuthStore: parar serviço => $e');
    }
    try {
      await BoraBubbleService.setDriverOnline(false);
    } catch (e) {
      debugPrint('AuthStore: bolinha => $e');
    }
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    try {
      // IDENTIDADE (16/09): user_id manda. Mesmo caminho do botão Offline.
      await _supabase
          .from('drivers')
          .update({'is_online': false})
          .eq('user_id', uid)
          .timeout(const Duration(seconds: 6));
      debugPrint('AuthStore: estafeta posto offline antes de sair');
    } catch (e) {
      debugPrint('AuthStore: pôr offline ao sair => $e');
    }
  }

  // ─── Client ───────────────────────────────────────────────────────────────

  String? registerClient({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || password.isEmpty) {
      return 'Preencha todos os campos obrigatórios.';
    }
    if (_clientsByEmail.containsKey(normalizedEmail)) {
      return 'Já existe uma conta com este e-mail.';
    }
    final account = ClientAccount(
      name: name.trim(),
      email: normalizedEmail,
      phone: phone.trim(),
      password: password,
    );
    _clientsByEmail[normalizedEmail] = account;
    _currentClient = account;
    _currentDriver = null;
    _currentPartner = null;
    notifyListeners();
    _persistClient(account);
    unawaited(
      _supabase.auth
          .signUp(
            email: normalizedEmail,
            password: password,
            data: {
              _kRole: 'client',
              _kName: name.trim(),
              _kPhone: phone.trim()
            },
          )
          .then<void>((_) {})
          .catchError((e) {
            debugPrint(
                'AuthStore: registerClient background signUp error => $e');
          }),
    );
    return null;
  }

  Future<String?> registerClientAsync({
    required String name,
    required String email,
    required String phone,
    required String password,
    DateTime? consentAcceptedAt,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedName = name.trim();
    final normalizedPhone = phone.trim();

    if (normalizedEmail.isEmpty || password.isEmpty || normalizedName.isEmpty) {
      return 'Preencha todos os campos obrigatórios.';
    }

    try {
      final res = await _supabase.auth.signUp(
        email: normalizedEmail,
        password: password,
        data: {
          _kRole: 'client',
          _kName: normalizedName,
          _kPhone: normalizedPhone,
          if (consentAcceptedAt != null)
            _kConsentAcceptedAt: consentAcceptedAt.toUtc().toIso8601String(),
          if (consentAcceptedAt != null) _kConsentVersion: currentConsentVersion,
        },
      );

      final user = res.user;
      if (user == null) {
        return 'Não foi possível criar a conta. Tente novamente.';
      }

      if (res.session == null) {
        try {
          await _supabase.auth.signInWithPassword(
            email: normalizedEmail,
            password: password,
          );
        } catch (_) {}
      }

      final account = ClientAccount(
        name: normalizedName,
        email: normalizedEmail,
        phone: normalizedPhone,
        password: password,
      );
      _clientsByEmail[normalizedEmail] = account;
      _currentClient = account;
      _currentDriver = null;
      _currentPartner = null;
      notifyListeners();
      _persistClient(account);
      return null;
    } on AuthException catch (e) {
      // [Varredura web 16/09] 422 user_already_exists chegava em inglês
      // ("User already registered") e a pessoa ficava presa a tentar criar
      // conta com um email que já tem conta (7× no mesmo estafeta, 4× em
      // clientes no iPhone/Android nas últimas 24 h). Diz-se em PT-PT o que
      // fazer: entrar, ou recuperar a palavra-passe.
      if (e.code == 'user_already_exists') {
        return duplicatePartnerEmailMessage;
      }
      if (e.code == 'weak_password') return mensagemPalavraPasseFraca(e.message);
      return e.message;
    } catch (e) {
      return 'Erro ao criar conta. Tente novamente.';
    }
  }

  bool loginClient(String email, String password) {
    final account = _clientsByEmail[email.trim().toLowerCase()];
    if (account == null || account.password != password) return false;
    _currentClient = account;
    _currentDriver = null;
    _currentPartner = null;
    notifyListeners();
    _persistClient(account);
    _signInBackground(
        email: email.trim().toLowerCase(),
        password: password,
        tag: 'loginClient');
    return true;
  }

  Future<bool> loginClientAsync(String email, String password) async {
    final normalizedEmail = email.trim().toLowerCase();

    debugPrint(
        '[AuthStore] loginClientAsync → normalizedEmail=$normalizedEmail');

    // Clear any stale or guest session BEFORE attempting login. Without this,
    // auth.currentUser.id keeps returning the guest UID while Supabase
    // signInWithPassword is awaited — any order created in between would be
    // persisted with the guest UID (root cause of 39/42 orders tagged as
    // 'f9ad894e-42a2-44ca-a4b0-2546bdb11cb9' / 'Cliente Demo' in the DB).
    try {
      await _supabase.auth.signOut();
    } catch (_) {}

    try {
      final res = await _supabase.auth
          .signInWithPassword(email: normalizedEmail, password: password);
      final user = res.user;
      if (user == null) {
        debugPrint('[AuthStore] loginClientAsync → signIn returned null user');
        return false;
      }

      final meta = user.userMetadata ?? {};

      // UMA CONTA, UMA PESSOA, TODOS OS PERFIS (2026-08-29).
      //
      // Aqui estava a expulsão. Lia-se `bora_role` — que é UM campo só, o do
      // último papel usado — e fazia-se signOut a quem não dissesse 'client'.
      // Resultado, nos `auth_logs` de um cliente real a 28/08: login 200
      // seguido de logout no MESMO segundo, quatro vezes. A palavra-passe
      // estava certa; era a app que o deitava fora por ele também ser
      // estafeta.
      //
      // Cliente não tem aprovação nem candidatura: quem tem conta pode ser
      // cliente. Por isso não se pergunta nada — garante-se o papel e segue.
      // A verdade de quem é o quê vive em `user_roles`, que acumula; o
      // `bora_role` é só o modo em que a app está, e trocar de modo não é
      // motivo para pôr ninguém fora.
      try {
        await _supabase.rpc('add_client_role_to_me');
      } catch (e) {
        // Não bloqueia: sem rede, o papel entra na próxima vez. Expulsar por
        // causa disto seria repetir o defeito que se está a corrigir.
        debugPrint('[AuthStore] loginClientAsync → add_client_role_to_me: $e');
      }

      final local = _clientsByEmail[normalizedEmail];
      final account = local ??
          ClientAccount(
            name: meta[_kName] as String? ?? '',
            email: normalizedEmail,
            phone: meta[_kPhone] as String? ?? '',
            password: password,
            photoUrl: meta[_kPhotoUrl] as String? ?? '',
          );
      _currentClient = account;
      _currentDriver = null;
      _currentPartner = null;
      notifyListeners();
      _clientsByEmail[normalizedEmail] = account;
      _persistClient(account);
      debugPrint(
          '[AuthStore] loginClientAsync → SUCCESS uid=${user.id} email=$normalizedEmail');
      return true;
    } catch (e) {
      debugPrint('AuthStore: loginClientAsync error => $e');
      return false;
    }
  }

  // ─── Cliente: entrar com Google / Apple (09/11/2026) ─────────────────────

  bool _aConcluirEntradaSocial = false;

  /// Sessão nova de uma conta Google/Apple: conclui como cliente quando a
  /// entrada começou num ecrã de cliente (marca pendente) ou quando a conta é
  /// nova e ainda não tem modo (`bora_role` vazio — só os ecrãs do cliente
  /// oferecem o Google, por isso é cliente).
  Future<void> _talvezConcluirEntradaSocial(Session session) async {
    if (_aConcluirEntradaSocial) return;
    _aConcluirEntradaSocial = true;
    try {
      final user = session.user;
      final pendente = await EntradaSocialCliente.consumirPendente();
      final papel =
          ((user.userMetadata ?? const {})[_kRole] as String? ?? '').trim();
      if (!pendente && papel.isNotEmpty) return; // entrada normal de sempre
      if (pendente) unawaited(EntradaSocialCliente.fecharPaginaDeEntrada());
      await concluirEntradaSocialCliente(user);
    } catch (e) {
      debugPrint('AuthStore: entrada com Google/Apple => $e');
    } finally {
      _aConcluirEntradaSocial = false;
    }
  }

  /// O mesmo fim do [loginClientAsync] e do [registerClientAsync], para quem
  /// entrou com Google/Apple: papel de cliente no servidor, conta em memória
  /// e o `_RootNavigator` abre a app (TermsGate → ClientMainScreen, que pede
  /// o telemóvel em falta com o CompleteProfileScreen).
  ///
  /// A linha em `public.users` (nome do Google, papel 'client') já a criou o
  /// gatilho `handle_new_auth_user` quando a conta nasceu.
  @visibleForTesting
  Future<void> concluirEntradaSocialCliente(User user) async {
    final meta = user.userMetadata ?? const <String, dynamic>{};
    String campo(String chave) => (meta[chave] as String? ?? '').trim();
    final email = (user.email ?? '').trim().toLowerCase();
    final nome = [campo(_kName), campo('full_name'), campo('name')]
        .firstWhere((n) => n.isNotEmpty, orElse: () => '');

    final account = ClientAccount(
      name: nome,
      email: email,
      phone: campo(_kPhone),
      password: '', // não há palavra-passe: a sessão é do Google/Apple
      photoUrl: campo(_kPhotoUrl),
    );
    if (email.isNotEmpty) _clientsByEmail[email] = account;
    _currentClient = account;
    _currentDriver = null;
    _currentPartner = null;
    notifyListeners();
    _persistClient(account);

    // Igual ao login por email: garante o papel de cliente (acumula).
    try {
      await _supabase.rpc('add_client_role_to_me');
    } catch (e) {
      debugPrint('AuthStore: entrada social → add_client_role_to_me: $e');
    }

    // Conta nova: grava o modo e o nome como o registo por email grava, para
    // o arranque seguinte e o painel (admin_list_clients lê bora_name).
    // Quem já tinha modo (ex.: estafeta que também é cliente) fica como está,
    // igual ao login por email.
    final dados = <String, dynamic>{
      if (campo(_kRole).isEmpty) _kRole: 'client',
      if (campo(_kName).isEmpty && nome.isNotEmpty) _kName: nome,
    };
    if (dados.isEmpty) return;
    try {
      await _supabase.auth.updateUser(UserAttributes(data: dados));
    } catch (e) {
      debugPrint('AuthStore: entrada social → updateUser: $e');
    }
  }

  // ─── Driver ───────────────────────────────────────────────────────────────

  /// Legacy shortcut: creates driver + auto-logs in without approval.
  /// Bypasses BR §7 (admin approval with documents + IBAN).
  /// Production flow: use DriverSignupScreen → DriverPendingScreen.
  /// Kept for admin tooling / tests.
  @Deprecated('Use DriverSignupScreen flow (BR §7). This bypasses approval.')
  Future<String?> registerDriverAsync({
    required String name,
    required String email,
    required String phone,
    required VehicleType vehicleType,
    required String licensePlate,
    required String password,
    DateTime? consentAcceptedAt,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedPhone = phone.trim();

    if (name.trim().isEmpty || normalizedEmail.isEmpty || password.isEmpty) {
      return 'Preencha todos os campos obrigatórios.';
    }

    try {
      final res = await _supabase.auth.signUp(
        email: normalizedEmail,
        password: password,
        data: {
          _kRole: 'driver',
          _kName: name.trim(),
          _kEmail: normalizedEmail,
          _kPhone: normalizedPhone,
          _kVehicleType: vehicleType.name,
          _kLicensePlate: licensePlate.trim(),
          if (consentAcceptedAt != null)
            _kConsentAcceptedAt: consentAcceptedAt.toUtc().toIso8601String(),
          if (consentAcceptedAt != null) _kConsentVersion: currentConsentVersion,
        },
      );

      final user = res.user;
      if (user == null) {
        return 'Não foi possível criar a conta. Tente novamente.';
      }

      if (res.session == null) {
        try {
          await _supabase.auth.signInWithPassword(
            email: normalizedEmail,
            password: password,
          );
        } catch (_) {}
      }

      try {
        await _supabase.from('drivers').upsert({
          'id': user.id,
          'user_id': user.id,
          'name': name.trim(),
          'phone': normalizedPhone,
          'email': normalizedEmail,
          // Canónico da DB (carPassengers → 'carro_passageiros'); .name daria
          // uma 5.ª grafia e o dispatch/aba TVDE não reconheciam (P0 2026-07-02).
          'vehicle_type': vehicleType.dbValue,
          'license_plate': licensePlate.trim(),
          'is_online': false,
          'lat': kGuardaLat,
          'lng': kGuardaLng,
          'status': 'pending',
          if (consentAcceptedAt != null)
            'consent_accepted_at': consentAcceptedAt.toUtc().toIso8601String(),
          if (consentAcceptedAt != null)
            'consent_version': currentConsentVersion,
        });
      } catch (e) {
        debugPrint(
            'AuthStore: registerDriverAsync - drivers upsert error => $e');
      }

      final account = DriverAccount(
        name: name.trim(),
        email: normalizedEmail,
        phone: normalizedPhone,
        vehicleType: vehicleType,
        licensePlate: licensePlate.trim(),
        password: password,
      );
      _driversByEmail[normalizedEmail] = account;
      if (normalizedPhone.isNotEmpty) {
        _driversByPhone[normalizedPhone] = account;
      }
      _currentDriver = account;
      _currentClient = null;
      _currentPartner = null;
      notifyListeners();
      _persistDriver(account);
      return null;
    } on AuthException catch (e) {
      // [Varredura web 16/09] idem ao cliente: email já com conta → PT-PT.
      if (e.code == 'user_already_exists') {
        return duplicatePartnerEmailMessage;
      }
      if (e.code == 'weak_password') return mensagemPalavraPasseFraca(e.message);
      return e.message;
    } catch (e) {
      return 'Erro ao criar conta. Tente novamente.';
    }
  }

  Future<bool> loginDriverAsync(String email, String password) async {
    final normalizedEmail = email.trim().toLowerCase();

    debugPrint(
        '[AuthStore] loginDriverAsync → normalizedEmail=$normalizedEmail');

    // Clear any stale or guest session BEFORE attempting login.
    // Without this, if signInWithPassword throws (user not found, wrong
    // password), the old/guest session stays active and auth.currentUser.id
    // would return the wrong UID for all subsequent driver operations.
    try {
      await _supabase.auth.signOut();
      debugPrint(
          '[AuthStore] loginDriverAsync → signOut OK (cleared previous session)');
    } catch (_) {}

    try {
      final res = await _supabase.auth
          .signInWithPassword(email: normalizedEmail, password: password);
      final user = res.user;

      if (user == null) {
        debugPrint('[AuthStore] loginDriverAsync → signIn returned null user');
        return false;
      }

      debugPrint(
          '[AuthStore] loginDriverAsync → auth.currentUser.id=${user.id}');

      final meta = user.userMetadata ?? {};
      final role = meta[_kRole] as String?;

      // UMA CONTA, TODOS OS PERFIS (2026-08-29). Era `role != 'driver'` →
      // signOut. Quem se candidatou a estafeta e depois usou a app como
      // cliente ficava com `bora_role: 'client'` e deixava de conseguir
      // entrar na SUA PRÓPRIA área de estafeta.
      //
      // O que decide é ter perfil de estafeta, não o modo em que a app
      // ficou da última vez. A linha em `drivers` é lida logo a seguir; se
      // não existir, aí sim não é estafeta — e devolve-se falso com a sessão
      // MANTIDA, para o ecrã poder dizer "ainda não és estafeta,
      // candidata-te" em vez de a pessoa levar com um erro de palavra-passe.
      if (role != 'driver') {
        debugPrint(
            '[AuthStore] loginDriverAsync → bora_role="$role"; confirmo pelo perfil');
      }

      debugPrint(
          '[AuthStore] loginDriverAsync → SUCCESS uid=${user.id} role=$role');

      final vtStr = meta[_kVehicleType] as String? ?? 'car';
      final phone = meta[_kPhone] as String? ?? '';
      // Fetch driver status from DB to enforce approval gate.
      DriverStatus driverStatus = DriverStatus.approved;
      // Fonte de verdade do tipo de veículo = coluna DB (canónica, p.ex.
      // 'carro_passageiros'). Necessária para rotear o motorista TVDE para o
      // modo passageiros. Fallback para o metadata se a coluna vier vazia.
      String? vtDb;
      try {
        final row = await _supabase
            .from('drivers')
            .select('approval_status, vehicle_type')
            // Chave correta = user_id (= auth.uid()). Por id, no motorista TVDE
            // (id <> user_id) vinha NULL → vehicle_type não detetado → não roteava
            // para o modo passageiros.
            .eq('user_id', user.id)
            .maybeSingle();
        // Sem linha em `drivers` (quem só faz limpeza ou lavagem) o estafeta
        // está "por aprovar", igual ao que `refreshApprovalStatus` conclui.
        // Dava 'approved' e o ecrã do estafeta abria por instantes a quem
        // não o é. Só a consulta a FALHAR é que segue como aprovado.
        final statusStr = row?['approval_status'] as String? ??
            (row == null ? 'pending' : 'approved');
        vtDb = row?['vehicle_type'] as String?;
        driverStatus = DriverStatus.values.firstWhere(
          (s) => s.name == statusStr,
          orElse: () => DriverStatus.approved,
        );
      } catch (_) {}

      final account = DriverAccount(
        name: meta[_kName] as String? ?? '',
        email: normalizedEmail,
        phone: phone,
        vehicleType: (vtDb != null && vtDb.isNotEmpty)
            ? VehicleTypeDb.fromDb(vtDb)
            // fromDb aceita nomes do enum e grafias legadas ('carPassengers').
            : VehicleTypeDb.fromDb(vtStr),
        licensePlate: meta[_kLicensePlate] as String? ?? '',
        password: password,
      );
      _currentDriver = account;
      _currentDriverStatus = driverStatus;
      _currentClient = null;
      _currentPartner = null;
      notifyListeners();
      _driversByEmail[normalizedEmail] = account;
      if (phone.isNotEmpty) _driversByPhone[phone] = account;
      _persistDriver(account);
      return true;
    } catch (e) {
      debugPrint('[AuthStore] loginDriverAsync → FAILED: $e');
      // [Estafeta web 16/09] Palavra-passe errada tem de ser dita como tal —
      // o ecrã mostra "Palavra-passe incorrecta" + "Esqueci a palavra-passe",
      // em vez de deixar a pessoa cair no registo (7 × 400 seguidos de um
      // signup 422 no mesmo estafeta, a 16/09).
      if (e is AuthApiException &&
          (e.code == 'invalid_credentials' ||
              e.message.toLowerCase().contains('invalid login'))) {
        lastDriverLoginError = 'invalid_credentials';
      } else {
        lastDriverLoginError = 'other';
      }
      return false;
    }
  }

  /// Motivo da última falha de login do estafeta: 'invalid_credentials' |
  /// 'other' | null. Só para o ecrã escolher a mensagem certa.
  String? lastDriverLoginError;

  /// Página para onde o Supabase reencaminha depois do clique no email de
  /// recuperação. Fonte única em `lib/config/auth_links.dart` — tem de estar
  /// na allow-list "Redirect URLs" do Supabase Auth (dashboard).
  static const String _passwordResetRedirect = passwordResetRedirect;

  Future<PasswordResetOutcome> resetDriverPassword(String email) =>
      resetPassword(email);

  /// Pede o email de recuperação. Serve os três papéis (cliente, estafeta,
  /// parceiro) — do lado do Supabase é sempre a mesma operação `/recover`.
  ///
  /// Devolve o desfecho em vez de o engolir: o ecrã precisa de distinguir
  /// "pedimos demasiadas vezes seguidas" de "o servidor de email está em
  /// baixo", senão o utilizador fica à espera de um email que nunca chega
  /// sem perceber porquê. Nunca revela se a conta existe — isso é decidido
  /// pelo ecrã, que mostra sempre a mesma frase em [PasswordResetOutcome.ok].
  Future<PasswordResetOutcome> resetPassword(String email) async {
    try {
      await _supabase.auth.resetPasswordForEmail(
        email.trim().toLowerCase(),
        redirectTo: _passwordResetRedirect,
      );
      return PasswordResetOutcome.ok;
    } on AuthException catch (e) {
      debugPrint('AuthStore: resetPassword AuthException => ${e.statusCode} ${e.message}');
      // 429 = demasiados pedidos seguidos (limite do Supabase Auth).
      if (e.statusCode == '429' ||
          e.message.toLowerCase().contains('rate limit') ||
          e.message.toLowerCase().contains('security purposes')) {
        return PasswordResetOutcome.rateLimited;
      }
      // 500 + "error sending" = SMTP mal configurado no dashboard. Para o
      // utilizador é indistinguível de avaria — mas o log diz a verdade.
      if (e.message.toLowerCase().contains('sending')) {
        return PasswordResetOutcome.emailNotSent;
      }
      return PasswordResetOutcome.failed;
    } catch (e) {
      debugPrint('AuthStore: resetPassword error => $e');
      return PasswordResetOutcome.failed;
    }
  }

  bool loginDriver(String phone, String password) {
    final account = _driversByPhone[phone.trim()];
    if (account == null || account.password != password) return false;
    _currentDriver = account;
    _currentClient = null;
    _currentPartner = null;
    notifyListeners();
    _persistDriver(account);
    _signInBackground(
        email: account.email, password: password, tag: 'loginDriver');
    return true;
  }

  // ─── Partner ──────────────────────────────────────────────────────────────

  String? registerPartner({
    required String restaurantName,
    required String address,
    required String phone,
    required String email,
    required String password,
    required String photoUrl,
    required String cuisineType,
    DateTime? consentAcceptedAt,
  }) {
    final normalizedEmail = email.trim().toLowerCase();
    if (restaurantName.trim().isEmpty ||
        normalizedEmail.isEmpty ||
        password.isEmpty) {
      return 'Preencha todos os campos obrigatórios.';
    }
    if (_partnersByEmail.containsKey(normalizedEmail)) {
      return 'Já existe um parceiro registado com este email.';
    }
    final partner = PartnerAccount(
      restaurantName: restaurantName.trim(),
      address: address.trim(),
      phone: phone.trim(),
      email: normalizedEmail,
      password: password,
      photoUrl: photoUrl.trim(),
      cuisineType: cuisineType.trim(),
    );
    _partnersByEmail[normalizedEmail] = partner;
    _persistPartner(partner);
    _currentPartner = partner;
    _currentClient = null;
    _currentDriver = null;
    notifyListeners();
    unawaited(
      _supabase.auth
          .signUp(
            email: normalizedEmail,
            password: password,
            data: {
              _kRole: 'partner',
              _kName: restaurantName.trim(),
              _kRestaurantName: restaurantName.trim(),
              _kAddress: address.trim(),
              _kPhone: phone.trim(),
              _kPhotoUrl: photoUrl.trim(),
              _kCuisineType: cuisineType.trim(),
              if (consentAcceptedAt != null)
                _kConsentAcceptedAt:
                    consentAcceptedAt.toUtc().toIso8601String(),
              if (consentAcceptedAt != null)
                _kConsentVersion: currentConsentVersion,
            },
          )
          .then<void>((_) {})
          .catchError((e) {
            debugPrint(
                'AuthStore: registerPartner background signUp error => $e');
          }),
    );
    return null;
  }

  /// Async version of registerPartner — awaits Supabase signUp before
  /// committing local state. Required for production onboarding: the sync
  /// version (registerPartner) races Supabase and can leave a partner logged-in
  /// locally with no real account in the DB.
  ///
  /// [photoUrl] is optional — pass empty string to register without photo.
  /// Returns null on success, human-readable error message on failure.
  Future<String?> registerPartnerAsync({
    required String restaurantName,
    required String address,
    required String phone,
    required String email,
    required String password,
    required String photoUrl,
    required String cuisineType,
    DateTime? consentAcceptedAt,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (restaurantName.trim().isEmpty ||
        normalizedEmail.isEmpty ||
        password.isEmpty) {
      return 'Preencha todos os campos obrigatórios.';
    }
    if (_partnersByEmail.containsKey(normalizedEmail)) {
      return 'Já existe um parceiro registado com este email.';
    }
    try {
      final res = await _supabase.auth.signUp(
        email: normalizedEmail,
        password: password,
        data: {
          _kRole: 'partner',
          _kName: restaurantName.trim(),
          _kRestaurantName: restaurantName.trim(),
          _kAddress: address.trim(),
          _kPhone: phone.trim(),
          _kPhotoUrl: photoUrl.trim(),
          _kCuisineType: cuisineType.trim(),
          if (consentAcceptedAt != null)
            _kConsentAcceptedAt:
                consentAcceptedAt.toUtc().toIso8601String(),
          if (consentAcceptedAt != null)
            _kConsentVersion: currentConsentVersion,
        },
      );

      final user = res.user;
      if (user == null) {
        return 'Não foi possível criar a conta. Tente novamente.';
      }

      // Supabase devolve um user "fantasma" com identities vazio quando o
      // email já tem conta confirmada (proteção anti-enumeração) — não
      // lança AuthException, por isso é preciso detetar aqui explicitamente.
      if (user.identities == null || user.identities!.isEmpty) {
        return duplicatePartnerEmailMessage;
      }

      // Ensure session is active (some Supabase configs require email confirm).
      if (res.session == null) {
        try {
          await _supabase.auth.signInWithPassword(
            email: normalizedEmail,
            password: password,
          );
        } catch (_) {}
      }

      final partner = PartnerAccount(
        restaurantName: restaurantName.trim(),
        address: address.trim(),
        phone: phone.trim(),
        email: normalizedEmail,
        password: password,
        photoUrl: photoUrl.trim(),
        cuisineType: cuisineType.trim(),
      );
      _partnersByEmail[normalizedEmail] = partner;
      _currentPartner = partner;
      _currentClient = null;
      _currentDriver = null;
      notifyListeners();
      _persistPartner(partner);
      return null;
    } on AuthException catch (e) {
      // Caso real (validado ao vivo contra este projecto Supabase): conta já
      // confirmada => 422 code=user_already_exists, NÃO o "user fantasma"
      // de identities vazio. Sem este check, o erro chegava em inglês e sem
      // isDuplicateEmail, e o ecrã não voltava ao passo "Conta de Acesso".
      if (e.code == 'user_already_exists') {
        return duplicatePartnerEmailMessage;
      }
      if (e.code == 'weak_password') return mensagemPalavraPasseFraca(e.message);
      // Restantes erros do Supabase — mostra tal qual.
      return e.message;
    } catch (e) {
      return 'Erro ao criar conta. Tente novamente.';
    }
  }

  /// Novo: registra parceiro com documentos (NIF, IBAN, owner_doc_url, activity_doc_url).
  /// Documentos são OPCIONAIS — validação de formato só se preenchidos.
  /// Workflow: 1) registerPartnerAsync (cria auth user) → 2) invocar Edge Function
  /// register-partner (insere restaurants com approval_status='pending').
  /// Retorna { restaurantId, approvalStatus } ou erro.
  Future<Map<String, dynamic>?> registerPartnerWithDocumentsAsync({
    required String restaurantName,
    required String address,
    required String phone,
    required String email,
    required String password,
    required String cuisineType,
    required String category,
    double? lat,
    double? lng,
    String? nif,
    String? iban,
    String? ownerDocUrl,
    String? activityDocUrl,
    String? photoUrl,
    String? coverUrl,
    bool reservationsEnabled = false,
    bool takeawayEnabled = false,
    DateTime? consentAcceptedAt,
  }) async {
    // Step 1: Cria auth user via registerPartnerAsync
    final authError = await registerPartnerAsync(
      restaurantName: restaurantName,
      address: address,
      phone: phone,
      email: email,
      password: password,
      photoUrl: '',
      cuisineType: cuisineType,
      consentAcceptedAt: consentAcceptedAt,
    );

    if (authError != null) {
      debugPrint('[AuthStore] registerPartnerWithDocumentsAsync: registerPartnerAsync failed => $authError');
      return {
        'error': authError,
        'isDuplicateEmail': authError == duplicatePartnerEmailMessage,
      };
    }

    return _submitRestaurantEdgeFunction(
      restaurantName: restaurantName,
      address: address,
      phone: phone,
      email: email,
      cuisineType: cuisineType,
      category: category,
      lat: lat,
      lng: lng,
      nif: nif,
      iban: iban,
      ownerDocUrl: ownerDocUrl,
      activityDocUrl: activityDocUrl,
      photoUrl: photoUrl,
      coverUrl: coverUrl,
      reservationsEnabled: reservationsEnabled,
      takeawayEnabled: takeawayEnabled,
    );
  }

  /// Retoma o registo de um parceiro que JÁ está autenticado (login com conta
  /// existente) mas ainda não tem `restaurants`/`service_providers` — caso da
  /// conta de acesso criada numa tentativa anterior cuja submissão falhou.
  /// Ao contrário de [registerPartnerWithDocumentsAsync], NÃO chama
  /// [registerPartnerAsync] (isso tentaria criar de novo o auth user e falha
  /// sempre com "email já existe", prendendo o utilizador num loop mesmo já
  /// autenticado). Usa a sessão Supabase corrente — a Edge Function
  /// register-partner só precisa do JWT (extrai o user_id de lá).
  Future<Map<String, dynamic>?> resumePartnerRegistrationAsync({
    required String restaurantName,
    required String address,
    required String phone,
    required String cuisineType,
    required String category,
    double? lat,
    double? lng,
    String? nif,
    String? iban,
    String? ownerDocUrl,
    String? activityDocUrl,
    String? photoUrl,
    String? coverUrl,
    bool reservationsEnabled = false,
    bool takeawayEnabled = false,
  }) async {
    final partner = _currentPartner;
    if (partner == null) {
      return {
        'error': 'Sessão expirada. Faz login novamente.',
        'isDuplicateEmail': false,
      };
    }
    return _submitRestaurantEdgeFunction(
      restaurantName: restaurantName,
      address: address,
      phone: phone,
      email: partner.email,
      cuisineType: cuisineType,
      category: category,
      lat: lat,
      lng: lng,
      nif: nif,
      iban: iban,
      ownerDocUrl: ownerDocUrl,
      activityDocUrl: activityDocUrl,
      photoUrl: photoUrl,
      coverUrl: coverUrl,
      reservationsEnabled: reservationsEnabled,
      takeawayEnabled: takeawayEnabled,
    );
  }

  /// Invoca a Edge Function register-partner c/ service_role (Step 2 do
  /// workflow de registo). Extraído para ser partilhado por
  /// [registerPartnerWithDocumentsAsync] (fluxo novo, cria conta primeiro) e
  /// [resumePartnerRegistrationAsync] (fluxo de retomada, já autenticado).
  Future<Map<String, dynamic>?> _submitRestaurantEdgeFunction({
    required String restaurantName,
    required String address,
    required String phone,
    required String email,
    required String cuisineType,
    required String category,
    double? lat,
    double? lng,
    String? nif,
    String? iban,
    String? ownerDocUrl,
    String? activityDocUrl,
    String? photoUrl,
    String? coverUrl,
    bool reservationsEnabled = false,
    bool takeawayEnabled = false,
  }) async {
    try {
      final response = await _supabase.functions.invoke(
        'register-partner',
        body: {
          'restaurantName': restaurantName,
          'address': address,
          'phone': phone,
          'email': email,
          'cuisineType': cuisineType,
          'category': category,
          'lat': lat,
          'lng': lng,
          'nif': nif,
          'iban': iban,
          'ownerDocUrl': ownerDocUrl,
          'activityDocUrl': activityDocUrl,
          'photoUrl': photoUrl,
          'coverUrl': coverUrl,
          'reservationsEnabled': reservationsEnabled,
          'takeawayEnabled': takeawayEnabled,
        },
      );

      if (response.status != 201) {
        debugPrint('[AuthStore] register-partner EF returned ${response.status}: ${response.data}');
        // A conta de acesso (email+senha) JÁ foi criada no passo anterior —
        // não é um problema de email/password. O backend já devolve uma
        // mensagem específica em `error` (ex.: "NIF formato inválido") —
        // mostra-a em vez do texto genérico, para o utilizador saber o que
        // corrigir sem contactar o suporte.
        final responseData = response.data;
        final backendError =
            responseData is Map ? responseData['error']?.toString() : null;
        return {
          'error': (backendError != null && backendError.trim().isNotEmpty)
              ? backendError
              : 'A tua conta de acesso foi criada, mas houve um erro ao registar o estabelecimento. Contacta o suporte — não precisas de repetir o email e a palavra-passe.',
          'isDuplicateEmail': false,
        };
      }

      final data = Map<String, dynamic>.from(response.data as Map);
      return {
        'restaurant_id': data['restaurant_id'],
        'provider_id': data['provider_id'],
        'approval_status': data['status'],
        'message': data['message'],
      };
    } catch (e) {
      debugPrint('[AuthStore] _submitRestaurantEdgeFunction failed => $e');
      return {
        'error':
            'A tua conta de acesso foi criada, mas houve um erro de ligação ao registar o estabelecimento. Contacta o suporte — não precisas de repetir o email e a palavra-passe.',
        'isDuplicateEmail': false,
      };
    }
  }

  bool loginPartner(String email, String password) {
    final account = _partnersByEmail[email.trim().toLowerCase()];
    if (account == null || account.password != password) return false;
    _currentPartner = account;
    _currentClient = null;
    _currentDriver = null;
    notifyListeners();
    _persistPartner(account);
    _signInBackground(
        email: email.trim().toLowerCase(),
        password: password,
        tag: 'loginPartner');
    return true;
  }

  Future<bool> loginPartnerAsync(String email, String password) async {
    final normalizedEmail = email.trim().toLowerCase();

    final local = _partnersByEmail[normalizedEmail];
    if (local != null && local.password == password) {
      _currentPartner = local;
      _currentClient = null;
      _currentDriver = null;
      notifyListeners();
      // BUG 3 (2026-07-17): esperar a sessão real do Supabase Auth aqui —
      // sem isto, o dashboard do parceiro abre com auth.uid() ainda nulo e
      // os toggles (reservationsEnabled/takeawayEnabled/curbsideEnabled)
      // falham em silêncio contra a RLS "auth.uid() IS NOT NULL" da tabela
      // restaurants, revertendo ao reabrir a app.
      await _signInBackground(
          email: normalizedEmail,
          password: password,
          tag: 'loginPartnerAsync-local');
      return true;
    }

    try {
      final res = await _supabase.auth
          .signInWithPassword(email: normalizedEmail, password: password);
      final user = res.user;
      if (user == null) return false;

      final meta = user.userMetadata ?? {};

      // UMA CONTA, TODOS OS PERFIS (2026-08-29). Era `!= 'partner'` → falso,
      // e o lojista que tivesse feito um pedido como cliente deixava de poder
      // entrar na sua própria loja. Confirma-se pelo papel em `user_roles`,
      // que acumula, e não pelo modo em que a app ficou.
      if ((meta[_kRole] as String?) != 'partner') {
        final tem = await _temPapelNoServidor('partner');
        if (!tem) {
          debugPrint('[AuthStore] loginPartnerAsync → sem papel de parceiro');
          return false;
        }
        debugPrint('[AuthStore] loginPartnerAsync → papel confirmado em user_roles');
      }

      final account = PartnerAccount(
        restaurantName: meta[_kRestaurantName] as String? ?? '',
        address: meta[_kAddress] as String? ?? '',
        phone: meta[_kPhone] as String? ?? '',
        email: normalizedEmail,
        password: password,
        photoUrl: meta[_kPhotoUrl] as String? ?? '',
        cuisineType: meta[_kCuisineType] as String? ?? '',
      );
      _currentPartner = account;
      _currentClient = null;
      _currentDriver = null;
      notifyListeners();
      _partnersByEmail[normalizedEmail] = account;
      _persistPartner(account);
      return true;
    } catch (e) {
      debugPrint('AuthStore: loginPartnerAsync error => $e');
      return false;
    }
  }

  // ─── Lookups ──────────────────────────────────────────────────────────────

  PartnerAccount? partnerAccountByEmail(String email) =>
      _partnersByEmail[email.trim().toLowerCase()];

  DriverAccount? driverAccountByPhone(String phone) =>
      _driversByPhone[phone.trim()];

  DriverAccount? driverAccountByEmail(String email) =>
      _driversByEmail[email.trim().toLowerCase()];

  /// Os papéis desta pessoa, lidos do servidor (`my_roles`).
  ///
  /// `user_roles` é a única fonte que aguenta acumulação — uma linha por
  /// papel. O `user_metadata.bora_role` guarda só o modo em que a app está e
  /// **nunca** deve ser usado para decidir se alguém pode entrar.
  Future<bool> _temPapelNoServidor(String papel) async {
    try {
      final res = await _supabase.rpc('my_roles');
      final lista = (res as List?) ?? const [];
      return lista.any((e) => (e as Map)['role'] == papel);
    } catch (e) {
      debugPrint('AuthStore: my_roles falhou => $e');
      // Na dúvida NÃO se expulsa. Um erro de rede não pode fechar a porta a
      // quem tem o papel — foi assim que se perdeu um cliente real.
      return false;
    }
  }

  // ─── Troca de papel (multi-papel) ──────────────────────────────────────────

  /// MULTI-PAPEL (2026-08-05) — activa [role] na sessão Supabase Auth já
  /// aberta, SEM signOut/signIn novo: `user_roles` permite que a mesma conta
  /// tenha várias linhas (ex.: cliente + parceiro), e o JWT actual já serve
  /// para todas. Só troca qual conta local (`_currentClient` /
  /// `_currentDriver` / `_currentPartner`) fica activa — `PartnerEntryScreen`
  /// e `_RootNavigator` resolvem o resto sozinhos a partir daí.
  /// Devolve false se não houver sessão activa (não devia acontecer, quem
  /// chama já veio de um login bem-sucedido) ou, para `driver`, se este
  /// dispositivo nunca carregou os dados desse papel (precisa de matrícula/
  /// veículo, que não vêm do `user_metadata` genérico).
  Future<bool> switchToRole(AuthRole role) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return false;
    final email = (user.email ?? '').trim().toLowerCase();
    final meta = user.userMetadata ?? {};

    switch (role) {
      case AuthRole.client:
        final account = _clientsByEmail[email] ??
            ClientAccount(
              name: meta[_kName] as String? ?? '',
              email: email,
              phone: meta[_kPhone] as String? ?? '',
              password: '',
              photoUrl: meta[_kPhotoUrl] as String? ?? '',
            );
        _currentClient = account;
        _currentDriver = null;
        _currentPartner = null;
        _clientsByEmail[email] = account;
        notifyListeners();
        _persistClient(account);
        return true;

      case AuthRole.partner:
        // SO ENTRA QUEM E (2026-08-29). Isto montava a conta de parceiro a
        // partir do metadata e devolvia `true` a QUALQUER pessoa — e desde que
        // o ecra de escolha deixou de fazer logout, um cliente que carregasse
        // em "Sou Parceiro" caia no assistente de criar loja, que para ele e
        // um beco. A porta so abre a quem tem o papel.
        if (_partnersByEmail[email] == null &&
            !await _temPapelNoServidor('partner')) {
          debugPrint('AuthStore: switchToRole(partner) — sem papel de parceiro');
          return false;
        }
        final account = _partnersByEmail[email] ??
            PartnerAccount(
              restaurantName: meta[_kRestaurantName] as String? ?? '',
              address: meta[_kAddress] as String? ?? '',
              phone: meta[_kPhone] as String? ?? '',
              email: email,
              password: '',
              photoUrl: meta[_kPhotoUrl] as String? ?? '',
              cuisineType: meta[_kCuisineType] as String? ?? '',
            );
        _currentPartner = account;
        _currentClient = null;
        _currentDriver = null;
        _partnersByEmail[email] = account;
        notifyListeners();
        _persistPartner(account);
        return true;

      case AuthRole.driver:
        // Se este aparelho nunca carregou os dados de estafeta (matrícula,
        // veículo) vai buscá-los à base em vez de recusar a troca. Recusar
        // obrigava a pessoa a sair e a escrever a palavra-passe outra vez —
        // que é exactamente o que esta troca existe para evitar.
        //
        // PORTÃO POR PAPEL (02/10/2026): quem só faz limpeza ou lavagem não
        // tem linha em `drivers` — e não precisa. Com um desses papéis
        // aprovado entra pela mesma porta; o `PortaoDoPrestador` abre o ecrã
        // de trabalho certo.
        final estafeta =
            _driversByEmail[email] ?? await _carregarEstafetaDaBase(email);
        final account =
            estafeta ?? await _contaDePrestadorSemEstafeta(email, meta);
        if (account == null) return false;
        // Só a conta de estafeta a sério fica em memória para as próximas
        // trocas: a de quem só faz limpeza é montada sem veículo real, e se a
        // pessoa passar a estafeta tem de se ler outra vez da base.
        if (estafeta != null) _driversByEmail[email] = account;
        _currentDriver = account;
        _currentClient = null;
        _currentPartner = null;
        notifyListeners();
        _persistDriver(account);
        return true;
    }
  }

  /// Monta a conta de estafeta a partir da base, para a troca de perfil
  /// funcionar num aparelho onde só se entrou como cliente.
  Future<DriverAccount?> _carregarEstafetaDaBase(String email) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final row = await _supabase
          .from('drivers')
          .select('name, phone, vehicle_type, license_plate, approval_status')
          .eq('user_id', uid)
          .maybeSingle();
      if (row == null) return null;
      final vt = VehicleType.values.firstWhere(
        (v) => v.dbValue == (row['vehicle_type'] as String? ?? ''),
        orElse: () => VehicleType.motorcycle,
      );
      return DriverAccount(
        name: (row['name'] as String?) ?? '',
        phone: (row['phone'] as String?) ?? '',
        email: email,
        password: '',
        vehicleType: vt,
        licensePlate: (row['license_plate'] as String?) ?? '',
      );
    } catch (e) {
      debugPrint('AuthStore: _carregarEstafetaDaBase => $e');
      return null;
    }
  }

  /// Conta de trabalho para quem tem a limpeza, a lavagem ou a Casa aprovada e
  /// não tem perfil de estafeta. Devolve null a quem não tem nenhuma aprovada.
  Future<DriverAccount?> _contaDePrestadorSemEstafeta(
    String email,
    Map<String, dynamic> meta,
  ) async {
    final papeis = await RolesService.mySummary();
    if (!papeis.cleanerApproved &&
        !papeis.washerApproved &&
        !papeis.handymanApproved) {
      return null;
    }
    // Sem linha em `drivers` o estado do estafeta é "por aprovar" — é isso
    // que faz o `_RootNavigator` passar pelo portão por papel.
    _currentDriverStatus = DriverStatus.pending;
    return DriverAccount(
      name: meta[_kName] as String? ?? '',
      phone: meta[_kPhone] as String? ?? '',
      email: email,
      password: '',
      vehicleType: VehicleType.motorcycle,
      licensePlate: '',
    );
  }

  // ─── Logout ───────────────────────────────────────────────────────────────

  /// Larga a conta ACTIVA em memória mas **mantém a sessão Supabase**.
  ///
  /// É o que "Mudar modo" precisa: a pessoa não está a sair da app, está a
  /// escolher outro perfil da mesma conta. Fazer `logout()` aqui — como se
  /// fazia até 2026-08-29 nos três ecrãs — deitava o JWT fora e obrigava a
  /// escrever a palavra-passe outra vez a seguir.
  void clearActiveAccountsKeepingSession() {
    _currentClient = null;
    _currentDriver = null;
    _currentPartner = null;
    _partnerRestaurant = null;
    notifyListeners();
  }

  /// [wipeBiometrics]: true (default) em logout explícito ("Sair"/"Terminar
  /// sessão") — apaga também os tokens biométricos (L3, regra de segurança).
  /// Trocas de papel/modo (RoleScreen, "Mudar modo", gates de aprovação)
  /// passam false para o login biométrico continuar disponível.
  void logout({bool wipeBiometrics = true}) {
    // Clear FCM binding BEFORE wiping state so the previous user stops
    // receiving pushes on this device. Fire-and-forget — logout must not
    // block on network failure.
    NotificationService.instance.clearTokenForCurrentUser().ignore();
    if (wipeBiometrics) {
      BiometricAuthService.instance.disableAll().ignore();
    }
    // Quem estava como estafeta (ou com batimento a correr) sai offline e
    // sem serviço em segundo plano — ver _pararServicoDoEstafeta.
    final pararEstafeta = _currentDriver != null ||
        HeartbeatService.relogioAtivo ||
        _supabase.auth.currentUser?.userMetadata?['bora_role'] == 'driver';
    _currentClient = null;
    _currentDriver = null;
    _currentPartner = null;
    _partnerRestaurant = null;
    _currentDriverStatus = DriverStatus.pending; // fail-safe default (anomalia #5)
    _esquecerVisitante();
    notifyListeners();
    _clearPersistedAccounts();
    _signOutBackground(pararEstafeta: pararEstafeta);
  }

  /// Sessão caída: limpa a conta como o "Sair", mas sem apagar a biometria
  /// (L3) nem o papel escolhido — o [_RootNavigator] abre assim a entrada
  /// certa (cliente, estafeta ou parceiro). Fecha os ecrãs abertos por cima
  /// (ex.: "Editar produto") e avisa que a sessão terminou.
  ///
  /// Sem ciclo: o signOut() do logout chega como userInitiated, que o
  /// [_onAuthStateChange] ignora, e a conta já está limpa.
  void terminarSessaoCaida() {
    _sessaoCaidaTimer?.cancel();
    if (isLogged) logout(wipeBiometrics: false);
    NotificationService.navigatorKey.currentState
        ?.popUntil((route) => route.isFirst);
    final ctx = NotificationService.navigatorKey.currentContext;
    if (ctx == null) return;
    ScaffoldMessenger.maybeOf(ctx)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('A tua sessão terminou. Entra outra vez.'.tr),
        duration: const Duration(seconds: 8),
      ));
  }

  /// Para os ecrãs que gravam: true quando a chamada falhou porque a sessão
  /// caiu mesmo. Com a sessão ainda no aparelho, um 401 pode ser só o token
  /// de acesso fora de prazo (ex.: relógio do aparelho atrasado) — tenta-se
  /// renovar primeiro e só conta como caída se o servidor recusar.
  static Future<bool> sessaoCaiu([Object? erro]) async {
    if (!falhaPorSessao(erro)) return false;
    final auth = Supabase.instance.client.auth;
    if (auth.currentSession == null) return true;
    try {
      await auth.refreshSession();
      return false; // renovou: era só o token, a sessão está viva
    } on AuthRetryableFetchException {
      return false; // rede — não é sessão caída
    } catch (_) {
      return true; // servidor recusou a renovação
    }
  }

  /// true quando uma chamada falhou por causa da sessão: já não há sessão
  /// no aparelho, ou o servidor recusou o login (401 / JWT inválido ou
  /// expirado). Não tenta renovar — para isso, [sessaoCaiu].
  static bool falhaPorSessao([Object? erro]) {
    if (Supabase.instance.client.auth.currentSession == null) return true;
    if (erro is PostgrestException) {
      return const {'401', 'PGRST301', 'PGRST302', 'PGRST303'}
              .contains(erro.code) ||
          erro.message.contains('JWT expired');
    }
    if (erro is AuthException) return erro.statusCode == '401';
    if (erro is StorageException) {
      return erro.statusCode == '401' ||
          erro.message.toLowerCase().contains('jwt');
    }
    if (erro is FunctionException) return erro.status == 401;
    return false;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SharedPreferences persistence
  // ─────────────────────────────────────────────────────────────────────────

  /// Ao reabrir a app só fica ativa a conta do papel que estava em uso.
  ///
  /// Cicatriz (30/12/2026, Ovos Fulfaro): numa conta com vários papéis, a
  /// sessão do Supabase (`bora_role` = client) ligava o cliente enquanto os
  /// dados do aparelho ainda estavam a ser lidos, e a loja ligava-se depois
  /// SEM o desligar. Com os dois ativos, o OrderStore pedia só os pedidos
  /// feitos como cliente e o pedido da loja piscava e desaparecia do painel.
  void _soOPapelRestaurado(AuthRole papel) {
    final restaurada = switch (papel) {
      AuthRole.client => _currentClient != null,
      AuthRole.driver => _currentDriver != null,
      AuthRole.partner => _currentPartner != null,
    };
    if (!restaurada) return;
    if (papel != AuthRole.client) _currentClient = null;
    if (papel != AuthRole.driver) _currentDriver = null;
    if (papel != AuthRole.partner) _currentPartner = null;
  }

  // ── FIX: _initFromPrefs now RE-AUTHENTICATES with Supabase after
  // restoring a session from SharedPreferences. Previously it only
  // restored the local account objects without touching the Supabase
  // auth session. If the token had expired, _ensureGuestSession would
  // create a guest session, making auth.currentUser?.id return the
  // guest uid instead of the driver's real uid. This broke:
  //   - DriverStore.syncDriverWithAuth (wrong uid)
  //   - toggleAvailability (DB update on wrong row, 0 rows affected)
  //   - DispatchEngine.findEligibleDrivers (driver appears offline)
  //
  // Now: restore local state → re-auth with Supabase → guest only if
  // no real account was restored.
  Future<void> _initFromPrefs() async {
    // Declared outside try so the catch block can access it for role-aware
    // decisions about whether to create a guest session.
    String? roleStr;
    try {
      final prefs = await SharedPreferences.getInstance();
      // 01/11/2026: não apaga um "Sou Cliente" sem conta tocado enquanto
      // esta leitura ainda corria (entrarComoVisitante já pôs true).
      _visitante = _visitante || (prefs.getBool(_kVisitante) ?? false);

      // ── Restore local account objects ─────────────────────────────────
      // SEC (2026-06-12) — a password vem do secure storage (Keystore);
      // o campo 'password' no JSON é LEGADO (instalações antigas) e, quando
      // presente, é migrado: re-persistimos a conta, o que grava a password
      // no secure storage e regrava o JSON sem ela.
      final clientJson = prefs.getString(_kClientAccount);
      if (clientJson != null) {
        try {
          final map = jsonDecode(clientJson) as Map<String, dynamic>;
          final email = map['email'] as String? ?? '';
          final legacyPassword = map['password'] as String? ?? '';
          var password = await SecureCredentialsStore.read('client');
          if (password.isEmpty) password = legacyPassword;
          final account = ClientAccount(
            name: map['name'] as String? ?? '',
            email: email,
            phone: map['phone'] as String? ?? '',
            password: password,
            photoUrl: map['photoUrl'] as String? ?? '',
          );
          if (email.isNotEmpty) _clientsByEmail[email] = account;
          if (legacyPassword.isNotEmpty) _persistClient(account);
        } catch (_) {}
      }

      final driverJson = prefs.getString(_kDriverAccount);
      if (driverJson != null) {
        final map = jsonDecode(driverJson) as Map<String, dynamic>;
        final phone = map['phone'] as String? ?? '';
        final email = map['email'] as String? ?? '';
        final legacyPassword = map['password'] as String? ?? '';
        var password = await SecureCredentialsStore.read('driver');
        if (password.isEmpty) password = legacyPassword;
        final account = DriverAccount(
          name: map['name'] as String? ?? '',
          email: email,
          phone: phone,
          // fromDb aceita nomes do enum e grafias legadas ('carPassengers').
          vehicleType:
              VehicleTypeDb.fromDb(map['vehicleType'] as String? ?? 'car'),
          licensePlate: map['licensePlate'] as String? ?? '',
          password: password,
          photoUrl: map['photoUrl'] as String? ?? '',
        );
        if (email.isNotEmpty) _driversByEmail[email] = account;
        if (phone.isNotEmpty) _driversByPhone[phone] = account;
        if (legacyPassword.isNotEmpty) _persistDriver(account);
      }

      final partnerJson = prefs.getString(_kPartnerAccount);
      if (partnerJson != null) {
        final map = jsonDecode(partnerJson) as Map<String, dynamic>;
        final email = map['email'] as String;
        final legacyPassword = map['password'] as String? ?? '';
        var password = await SecureCredentialsStore.read('partner');
        if (password.isEmpty) password = legacyPassword;
        final account = PartnerAccount(
          restaurantName: map['restaurantName'] as String,
          address: map['address'] as String,
          phone: map['phone'] as String,
          email: email,
          password: password,
          photoUrl: map['photoUrl'] as String? ?? '',
          cuisineType: map['cuisineType'] as String? ?? '',
        );
        _partnersByEmail[email] = account;
        if (legacyPassword.isNotEmpty) _persistPartner(account);
      }

      // ── Restore active session ────────────────────────────────────────
      roleStr = prefs.getString('bora_app.user_role');
      bool restoredRealSession = false;

      if (roleStr == 'driver' && driverJson != null) {
        final map = jsonDecode(driverJson) as Map<String, dynamic>;
        final email = map['email'] as String? ?? '';
        final phone = map['phone'] as String? ?? '';
        _currentDriver = _driversByEmail[email] ?? _driversByPhone[phone];
        _soOPapelRestaurado(AuthRole.driver);
        // SEC — a conta já traz a password do secure storage (ou legada).
        final password = _currentDriver?.password ?? '';

        if (_currentDriver != null && email.isNotEmpty && password.isNotEmpty) {
          // ── FIX CRITICAL: Re-authenticate with Supabase so that
          // auth.currentUser?.id returns the DRIVER's real uid, not
          // the guest uid. Without this, DriverStore gets the wrong id,
          // toggleAvailability writes to the wrong DB row, and the
          // DispatchEngine never finds an online driver.
          final currentUid = _supabase.auth.currentUser?.id;
          final meta = _supabase.auth.currentUser?.userMetadata ?? {};
          final isAlreadyDriver = meta[_kRole] == 'driver' &&
              _supabase.auth.currentUser?.email == email;

          if (!isAlreadyDriver) {
            debugPrint(
                'AuthStore: restoring driver Supabase session for $email');
            try {
              await _supabase.auth.signInWithPassword(
                email: email,
                password: password,
              );
              debugPrint(
                  'AuthStore: driver session restored — uid=${_supabase.auth.currentUser?.id}');
              restoredRealSession = true;
            } catch (e) {
              debugPrint('AuthStore: driver session restore failed => $e');
              // Cannot verify driver identity — clear local state so
              // _RootNavigator routes to DriverLoginScreen.
              _currentDriver = null;
              // Sign out any partial/wrong session so auth.currentUser is
              // null, not a guest or other user's UID.
              try {
                await _supabase.auth.signOut();
              } catch (_) {}
            }
          } else {
            debugPrint(
                'AuthStore: Supabase already has driver session — uid=$currentUid');
            restoredRealSession = true;
          }
        }
      } else if (roleStr == 'client' && clientJson != null) {
        try {
          final map = jsonDecode(clientJson) as Map<String, dynamic>;
          final email = map['email'] as String? ?? '';
          _currentClient = _clientsByEmail[email];
          _soOPapelRestaurado(AuthRole.client);
          // SEC — a conta já traz a password do secure storage (ou legada).
          final password = _currentClient?.password ?? '';

          if (_currentClient != null &&
              email.isNotEmpty &&
              password.isNotEmpty) {
            final isAlreadyClient = _supabase.auth.currentUser?.email == email;
            if (!isAlreadyClient) {
              try {
                await _supabase.auth.signInWithPassword(
                  email: email,
                  password: password,
                );
                restoredRealSession = true;
              } catch (_) {}
            } else {
              restoredRealSession = true;
            }
          }
        } catch (_) {}
      } else if (roleStr == 'partner' && partnerJson != null) {
        final map = jsonDecode(partnerJson) as Map<String, dynamic>;
        final email = map['email'] as String;
        _currentPartner = _partnersByEmail[email];
        _soOPapelRestaurado(AuthRole.partner);
        // SEC — a conta já traz a password do secure storage (ou legada).
        final password = _currentPartner?.password ?? '';

        if (_currentPartner != null &&
            email.isNotEmpty &&
            password.isNotEmpty) {
          final isAlreadyPartner = _supabase.auth.currentUser?.email == email;
          if (!isAlreadyPartner) {
            try {
              await _supabase.auth.signInWithPassword(
                email: email,
                password: password,
              );
              restoredRealSession = true;
            } catch (_) {}
          } else {
            restoredRealSession = true;
          }
        }
      }

      // Only fall back to guest session for client/anonymous flow.
      // Driver flow must NEVER use a guest UID — doing so makes
      // auth.currentUser?.id return a guest UUID instead of the driver's
      // real Supabase UID, which breaks DB queries, availability toggle,
      // and dispatch stream subscriptions.
      if (!restoredRealSession && roleStr != 'driver') {
        await _ensureGuestSession();
      }

      if (_currentClient != null ||
          _currentDriver != null ||
          _currentPartner != null) {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('AuthStore: _initFromPrefs error => $e');
      // Never create a guest session for driver role — it would make
      // auth.currentUser?.id return a guest UID, corrupting driverId.
      if (roleStr != 'driver') {
        await _ensureGuestSession();
      }
    }
  }

  void _persistClient(ClientAccount account) {
    _esquecerVisitante(); // 26/10: com conta, deixa de ser visitante.
    // SEC — password no Keystore (write ignora vazias); JSON sem segredos.
    SecureCredentialsStore.write('client', account.password).ignore();
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(
        _kClientAccount,
        jsonEncode({
          'email': account.email,
          'phone': account.phone,
          'name': account.name,
          'photoUrl': account.photoUrl,
        }),
      );
    });
  }

  void persistDriverFromSignup(DriverAccount account) {
    _currentDriver = account;
    _driversByEmail[account.email] = account;
    if (account.phone.isNotEmpty) _driversByPhone[account.phone] = account;
    _persistDriver(account);
    notifyListeners();
  }

  void _persistDriver(DriverAccount account) {
    // SEC — password no Keystore (write ignora vazias); JSON sem segredos.
    SecureCredentialsStore.write('driver', account.password).ignore();
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(
        _kDriverAccount,
        jsonEncode({
          'email': account.email,
          'phone': account.phone,
          'name': account.name,
          'vehicleType': account.vehicleType.name,
          'licensePlate': account.licensePlate,
          'photoUrl': account.photoUrl,
        }),
      );
    });
  }

  void _persistPartner(PartnerAccount account) {
    // SEC — password no Keystore (write ignora vazias); JSON sem segredos.
    SecureCredentialsStore.write('partner', account.password).ignore();
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(
        _kPartnerAccount,
        jsonEncode({
          'email': account.email,
          'restaurantName': account.restaurantName,
          'address': account.address,
          'phone': account.phone,
          'photoUrl': account.photoUrl,
          'cuisineType': account.cuisineType,
        }),
      );
    });
  }

  void _clearPersistedAccounts() {
    // SEC — limpa também as passwords no secure storage.
    SecureCredentialsStore.clearAll().ignore();
    SharedPreferences.getInstance().then((prefs) {
      prefs.remove(_kClientAccount);
      prefs.remove(_kDriverAccount);
      prefs.remove(_kPartnerAccount);
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _sessaoCaidaTimer?.cancel();
    super.dispose();
  }
}
