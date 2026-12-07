import 'dart:convert';
import '../utils/io_compat.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/safe_image_picker.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../models/restaurant_model.dart';
import '../services/legal_fields_service.dart';
import '../services/multi_role_signup.dart';
import '../widgets/address_autocomplete_field.dart';
import '../widgets/legal_fields_section.dart';
import '../widgets/terms_link_text.dart';
import 'pending_approval_screen.dart';

class RegisterPartnerScreen extends StatefulWidget {
  const RegisterPartnerScreen({super.key, this.aoSubmeter});

  /// app-15-11: quando o registo é o ecrã de entrada (dentro do
  /// _RootNavigator), não se substitui a si próprio — avisa quem o mostrou
  /// para reler o estado. Vazio = foi aberto por cima (do login) e segue
  /// para o ecrã de análise como antes.
  final VoidCallback? aoSubmeter;

  @override
  State<RegisterPartnerScreen> createState() => _RegisterPartnerScreenState();
}

class _RegisterPartnerScreenState extends State<RegisterPartnerScreen> {
  final _formKey = GlobalKey<FormState>();

  // Step 1: Dados Básicos
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  final _cuisineController = TextEditingController();
  BusinessCategory _selectedCategory = BusinessCategory.restaurant;
  ll.LatLng? _pickupCoords;

  // Step 2: Dados do responsável (D3 — DSA art. 30 + DAC7, obrigatórios) +
  // documentos (opcionais). NIF/IBAN partilham os controladores do rascunho
  // e do resumo; a morada legal é a do estabelecimento (passo 1) — é essa
  // que o servidor grava em restaurants.address, por isso não há 2.º campo.
  final _nifController = TextEditingController();
  final _ibanController = TextEditingController();
  late final LegalFieldsController _legal = LegalFieldsController(
    nif: _nifController,
    iban: _ibanController,
    address: _addressController,
  );
  // Registo já feito mas dados legais por gravar (falha de rede a meio):
  // o próximo "Continuar" só repete a gravação — nunca o registo.
  String? _legalRolePending;
  XFile? _ownerDocFile;
  XFile? _activityDocFile;

  // Step 3: Conta de Acesso
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _acceptedTerms = false;
  // Parte 5 — só restaurantes escolhem aceitar reservas de mesa e/ou takeaway.
  // Gravados em reservations_enabled/takeaway_enabled; ligam os cartões do cliente.
  bool _acceptReservations = false;
  bool _acceptTakeaway = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String? _emailInlineError;

  // Step 4: Logo/Confirmação
  XFile? _logoFile;
  XFile? _coverFile;

  int _currentStep = 0;
  bool _isSubmitting = false;

  // Utilizador já autenticado (login com conta existente cuja submissão
  // anterior falhou antes de criar o `restaurants`/`service_providers`) —
  // não pede email/senha de novo, só retoma a criação do estabelecimento.
  bool _alreadyAuthenticated = false;

  static const _kDraftKey = 'bora_app.signup_draft.partner';

  @override
  void initState() {
    super.initState();
    final currentPartner = context.read<AuthStore>().currentPartner;
    if (currentPartner != null) {
      _alreadyAuthenticated = true;
      _emailController.text = currentPartner.email;
    }
    _recoverLostImage();
    _restoreDraft();
  }

  Future<void> _recoverLostImage() async {
    final lost = await SafeImagePicker.retrieveLostData();
    if (lost.isEmpty || !mounted) return;
    final file = lost.file;
    if (file == null) return;
    setState(() {
      if (_ownerDocFile == null) {
        _ownerDocFile = file;
      } else if (_activityDocFile == null) {
        _activityDocFile = file;
      } else if (_logoFile == null) {
        _logoFile = file;
      } else {
        _coverFile = file;
      }
    });
  }

  @override
  void dispose() {
    _legal.dispose();
    _nameController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _cuisineController.dispose();
    _nifController.dispose();
    _ibanController.dispose();
    super.dispose();
  }

  void _saveDraft() {
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString('$_kDraftKey.name', _nameController.text);
      prefs.setString('$_kDraftKey.address', _addressController.text);
      prefs.setString('$_kDraftKey.phone', _phoneController.text);
      prefs.setString('$_kDraftKey.email', _emailController.text);
      prefs.setString('$_kDraftKey.cuisine', _cuisineController.text);
      prefs.setString('$_kDraftKey.category', _selectedCategory.name);
      prefs.setString('$_kDraftKey.nif', _nifController.text);
      prefs.setString('$_kDraftKey.iban', _ibanController.text);
      prefs.setString('$_kDraftKey.legalName', _legal.legalName.text);
      prefs.setString('$_kDraftKey.birthDate', _legal.birthDateIso ?? '');
    });
  }

  Future<void> _restoreDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('$_kDraftKey.name');
    if (name == null || !mounted) return;
    setState(() {
      if (name.isNotEmpty) _nameController.text = name;
      final address = prefs.getString('$_kDraftKey.address') ?? '';
      if (address.isNotEmpty) _addressController.text = address;
      final phone = prefs.getString('$_kDraftKey.phone') ?? '';
      if (phone.isNotEmpty) _phoneController.text = phone;
      // Já autenticado: o email é o da conta existente, não o do rascunho
      // (podem divergir se uma tentativa anterior falhou a meio do fluxo).
      if (!_alreadyAuthenticated) {
        final email = prefs.getString('$_kDraftKey.email') ?? '';
        if (email.isNotEmpty) _emailController.text = email;
      }
      final cuisine = prefs.getString('$_kDraftKey.cuisine') ?? '';
      if (cuisine.isNotEmpty) _cuisineController.text = cuisine;
      final categoryName = prefs.getString('$_kDraftKey.category');
      if (categoryName != null) {
        try {
          _selectedCategory = BusinessCategory.values
              .firstWhere((c) => c.name == categoryName);
        } catch (_) {}
      }
      final nif = prefs.getString('$_kDraftKey.nif') ?? '';
      if (nif.isNotEmpty) _nifController.text = nif;
      final iban = prefs.getString('$_kDraftKey.iban') ?? '';
      if (iban.isNotEmpty) _ibanController.text = iban;
      final legalName = prefs.getString('$_kDraftKey.legalName') ?? '';
      if (legalName.isNotEmpty) _legal.legalName.text = legalName;
      final birth = DateTime.tryParse(
        prefs.getString('$_kDraftKey.birthDate') ?? '',
      );
      if (birth != null) _legal.birthDate.value = birth;
    });
  }

  void _clearDraft() {
    SharedPreferences.getInstance().then((prefs) {
      for (final key in [
        'name',
        'address',
        'phone',
        'email',
        'cuisine',
        'category',
        'nif',
        'iban',
        'legalName',
        'birthDate',
      ]) {
        prefs.remove('$_kDraftKey.$key');
      }
    });
  }

  Future<void> _pickDocument(bool isOwnerDoc) async {
    try {
      final picked = await SafeImagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (picked != null && mounted) {
        setState(() {
          if (isOwnerDoc) {
            _ownerDocFile = picked;
          } else {
            _activityDocFile = picked;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao seleccionar documento: $e')),
        );
      }
    }
  }

  Future<void> _pickLogo(ImageSource source) async {
    try {
      final picked = await SafeImagePicker.pickImage(
        source: source,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (picked != null && mounted) setState(() => _logoFile = picked);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao seleccionar imagem: $e')),
        );
      }
    }
  }

  void _showLogoOptions() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt, color: context.tema.nota),
              title: const Text('Tirar foto'),
              onTap: () {
                Navigator.pop(context);
                _pickLogo(ImageSource.camera);
              },
            ),
            ListTile(
              leading:
                  Icon(Icons.photo_library, color: context.tema.nota),
              title: const Text('Escolher da galeria'),
              onTap: () {
                Navigator.pop(context);
                _pickLogo(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCover(ImageSource source) async {
    try {
      final picked = await SafeImagePicker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked != null && mounted) setState(() => _coverFile = picked);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao seleccionar imagem: $e')),
        );
      }
    }
  }

  void _showCoverOptions() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt, color: context.tema.nota),
              title: const Text('Tirar foto'),
              onTap: () {
                Navigator.pop(context);
                _pickCover(ImageSource.camera);
              },
            ),
            ListTile(
              leading:
                  Icon(Icons.photo_library, color: context.tema.nota),
              title: const Text('Escolher da galeria'),
              onTap: () {
                Navigator.pop(context);
                _pickCover(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  bool _validateStep1() {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indica o nome do estabelecimento')),
      );
      return false;
    }
    if (_addressController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indica a morada')),
      );
      return false;
    }
    if (_phoneController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indique o telefone')),
      );
      return false;
    }
    return true;
  }

  bool _validateStep3() {
    // Já autenticado: email vem da conta existente e não pede senha de novo
    // (ver _alreadyAuthenticated em initState).
    if (!_alreadyAuthenticated) {
      if (_emailController.text.trim().isEmpty ||
          !_emailController.text.contains('@')) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Email inválido')),
        );
        return false;
      }
      if (_passwordController.text.length < 6) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('A palavra-passe tem de ter pelo menos 6 caracteres')),
        );
        return false;
      }
      if (_confirmPasswordController.text != _passwordController.text) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('As palavras-passe não coincidem')),
        );
        return false;
      }
    }
    if (!_acceptedTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aceite os termos e condições')),
      );
      return false;
    }
    return true;
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? true)) return;
    // D3 — defesa em profundidade: o passo 2 já validou, mas o resumo é o
    // último sítio onde se pode carregar sem os dados legais.
    final falta = _legal.firstMissingLabel();
    if (falta != null) {
      setState(() => _currentStep = 1);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Falta: $falta')));
      return;
    }

    setState(() => _isSubmitting = true);

    // Registo já feito numa tentativa anterior: só falta gravar os dados
    // legais — não se volta a criar conta nem estabelecimento.
    if (_legalRolePending != null) {
      if (!await _guardarDadosLegais(_legalRolePending!)) return;
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _irParaPendente();
      return;
    }

    final authStore = context.read<AuthStore>();

    try {
      // Upload logo se selecionado
      String? logoUrl;
      if (_logoFile != null) {
        try {
          final bytes = await _logoFile!.readAsBytes();
          final ext = _logoFile!.path.contains('.')
              ? _logoFile!.path.split('.').last.toLowerCase()
              : 'jpg';
          final response = await Supabase.instance.client.functions.invoke(
            'upload-restaurant-asset',
            body: {
              'restaurantId': 'temp-${DateTime.now().millisecondsSinceEpoch}',
              'kind': 'logo',
              'fileBase64': base64Encode(bytes),
              'contentType': 'image/$ext',
            },
          );
          if (response.status == 200 && response.data is Map) {
            final data = Map<String, dynamic>.from(response.data as Map);
            if (data['success'] == true) {
              logoUrl = data['public_url'] as String;
            }
          }
        } catch (e) {
          debugPrint('RegisterPartnerScreen: logo upload failed => $e');
        }
      }

      // Upload capa se selecionada
      String? coverUrl;
      if (_coverFile != null) {
        try {
          final bytes = await _coverFile!.readAsBytes();
          final ext = _coverFile!.path.contains('.')
              ? _coverFile!.path.split('.').last.toLowerCase()
              : 'jpg';
          final response = await Supabase.instance.client.functions.invoke(
            'upload-restaurant-asset',
            body: {
              'restaurantId': 'temp-${DateTime.now().millisecondsSinceEpoch}',
              'kind': 'cover',
              'fileBase64': base64Encode(bytes),
              'contentType': 'image/$ext',
            },
          );
          if (response.status == 200 && response.data is Map) {
            final data = Map<String, dynamic>.from(response.data as Map);
            if (data['success'] == true) {
              coverUrl = data['public_url'] as String;
            }
          }
        } catch (e) {
          debugPrint('RegisterPartnerScreen: cover upload failed => $e');
        }
      }

      // Upload documentos se selecionados
      String? ownerDocUrl;
      String? activityDocUrl;

      if (_ownerDocFile != null) {
        try {
          final bytes = await _ownerDocFile!.readAsBytes();
          final ext = _ownerDocFile!.path.split('.').last.toLowerCase();
          final response = await Supabase.instance.client.functions.invoke(
            'upload-restaurant-asset',
            body: {
              'restaurantId': 'temp-${DateTime.now().millisecondsSinceEpoch}',
              'kind': 'owner_doc',
              'fileBase64': base64Encode(bytes),
              'contentType': 'image/$ext',
            },
          );
          if (response.status == 200 && response.data is Map) {
            final data = Map<String, dynamic>.from(response.data as Map);
            if (data['success'] == true) {
              // RGPD: doc sensível vai para bucket privado restaurant-documents
              // (decisão server-side). Guardamos só o path — admin renderiza
              // via PrivateBucketImage com signed URL.
              ownerDocUrl = data['path'] as String?;
            }
          }
        } catch (e) {
          debugPrint('RegisterPartnerScreen: owner_doc upload failed => $e');
        }
      }

      if (_activityDocFile != null) {
        try {
          final bytes = await _activityDocFile!.readAsBytes();
          final ext = _activityDocFile!.path.split('.').last.toLowerCase();
          final response = await Supabase.instance.client.functions.invoke(
            'upload-restaurant-asset',
            body: {
              'restaurantId': 'temp-${DateTime.now().millisecondsSinceEpoch}',
              'kind': 'activity_doc',
              'fileBase64': base64Encode(bytes),
              'contentType': 'image/$ext',
            },
          );
          if (response.status == 200 && response.data is Map) {
            final data = Map<String, dynamic>.from(response.data as Map);
            if (data['success'] == true) {
              // RGPD: idem ao owner_doc — bucket privado, guarda só o path.
              activityDocUrl = data['path'] as String?;
            }
          }
        } catch (e) {
          debugPrint('RegisterPartnerScreen: activity_doc upload failed => $e');
        }
      }

      // Já autenticado (login com conta existente sem restaurante criado)
      // → retoma sem recriar a conta de acesso; caso contrário, fluxo novo.
      final result = _alreadyAuthenticated
          ? await authStore.resumePartnerRegistrationAsync(
              restaurantName: _nameController.text,
              address: _addressController.text,
              phone: _phoneController.text,
              cuisineType: _cuisineController.text,
              category: _selectedCategory.name,
              lat: _pickupCoords?.latitude,
              lng: _pickupCoords?.longitude,
              nif: LegalFieldsValidators.normalizeNif(_nifController.text),
              iban: LegalFieldsValidators.normalizeIban(_ibanController.text),
              ownerDocUrl: ownerDocUrl,
              activityDocUrl: activityDocUrl,
              photoUrl: logoUrl,
              coverUrl: coverUrl,
              reservationsEnabled: _acceptReservations,
              takeawayEnabled: _acceptTakeaway,
            )
          : await authStore.registerPartnerWithDocumentsAsync(
              restaurantName: _nameController.text,
              address: _addressController.text,
              phone: _phoneController.text,
              email: _emailController.text,
              password: _passwordController.text,
              cuisineType: _cuisineController.text,
              category: _selectedCategory.name,
              lat: _pickupCoords?.latitude,
              lng: _pickupCoords?.longitude,
              nif: LegalFieldsValidators.normalizeNif(_nifController.text),
              iban: LegalFieldsValidators.normalizeIban(_ibanController.text),
              ownerDocUrl: ownerDocUrl,
              activityDocUrl: activityDocUrl,
              photoUrl: logoUrl,
              coverUrl: coverUrl,
              reservationsEnabled: _acceptReservations,
              takeawayEnabled: _acceptTakeaway,
              consentAcceptedAt: DateTime.now().toUtc(),
            );

      if (result == null || result['error'] != null) {
        if (!mounted) return;
        final specificError = result?['error'] as String?;
        final isDuplicateEmail = result?['isDuplicateEmail'] == true;

        // MULTI-PAPEL (2026-07-31): cliente/estafeta que também quer ser
        // parceiro. Em vez de prender o utilizador no erro "email já
        // registado", pede a palavra-passe, autentica e RETOMA o registo —
        // cria só a linha de parceiro que falta. Ver multi_role_signup.dart.
        if (isDuplicateEmail && !_alreadyAuthenticated) {
          final outcome = await promptSignInToAddProfile(
            context: context,
            email: _emailController.text.trim().toLowerCase(),
            perfil: 'parceiro',
          );
          if (!mounted) return;
          if (outcome == ExistingAccountOutcome.signedIn) {
            setState(() {
              _alreadyAuthenticated = true;
              _isSubmitting = false;
            });
            // Nunca cria perfil sem autenticar — só chega aqui com sessão.
            await _submit();
            return;
          }
        }
        debugPrint('[RegisterPartnerScreen] registerPartnerWithDocumentsAsync failed => $specificError');
        setState(() {
          _isSubmitting = false;
          if (isDuplicateEmail) {
            _emailInlineError = specificError;
            _currentStep = 2; // volta ao passo "Conta de Acesso"
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              specificError ??
                  'Não foi possível criar a conta. Verifica o email e a palavra-passe, ou fala com a Bora.',
            ),
          ),
        );
        return;
      }

      _clearDraft();

      // Se logo foi enviado após creation, atualiza foto do parceiro
      if (logoUrl != null) {
        try {
          if (result.containsKey('provider_id') && result['provider_id'] != null) {
            final providerId = result['provider_id'] as String;
            await Supabase.instance.client
                .from('service_providers')
                .update({'photo_url': logoUrl})
                .eq('id', providerId);
          } else {
            final restaurantId = result['restaurant_id'] as String;
            await Supabase.instance.client
                .from('restaurants')
                .update({'photo_url': logoUrl})
                .eq('id', restaurantId);
          }
          await authStore.updateCurrentUserPhoto(logoUrl);
        } catch (e) {
          debugPrint('RegisterPartnerScreen: logo update post-creation => $e');
        }
      }

      if (!mounted) return;

      // D3 — só há sucesso depois de os dados legais ficarem gravados
      // (restaurants → 'partner'; service_providers → 'provider').
      final role = result['provider_id'] != null ? 'provider' : 'partner';
      if (!await _guardarDadosLegais(role)) return;
      if (!mounted) return;
      setState(() => _isSubmitting = false);

      _irParaPendente();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  /// Grava os dados legais do responsável. Em falha mostra a causa, guarda o
  /// papel em [_legalRolePending] e devolve false — o ecrã fica como está.
  Future<bool> _guardarDadosLegais(String role) async {
    try {
      await _legal.save(role);
      _legalRolePending = null;
      return true;
    } on LegalFieldsException catch (e) {
      _legalRolePending = role;
      if (!mounted) return false;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${e.message} O estabelecimento já ficou registado — '
            'toca em "Continuar" para gravar os dados fiscais.',
          ),
        ),
      );
      return false;
    }
  }

  // Navega para PendingApprovalScreen (não muda role aqui — PendingApprovalScreen
  // oferece opção de "Gerir a Minha Loja" que chama setRole quando necessário)
  void _irParaPendente() {
    final aoSubmeter = widget.aoSubmeter;
    if (aoSubmeter != null) {
      aoSubmeter();
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            PendingApprovalScreen(categoryName: _selectedCategory.name),
      ),
    );
  }

  Future<void> _continue() async {
    if (_currentStep == 0 && !_validateStep1()) return;
    if (_currentStep == 1) {
      // D3 — PADRAO_BORA §1.2: rola até ao campo em falta e diz o que falta.
      final falta = await _legal.validateAndReveal();
      if (!mounted) return;
      if (falta != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Falta: $falta')));
        return;
      }
    }
    if (_currentStep == 2 && !_validateStep3()) return;
    if (_currentStep < 3) {
      setState(() => _currentStep++);
    } else {
      _submit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: context.tema.superficie,
      appBar: AppBar(
        title: const Text(
          'Criar conta de parceiro',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        elevation: 0,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Stepper(
            // Nested dentro de SingleChildScrollView — sem isto, o ListView
            // interno do Stepper disputa o gesto de arrastar com o scroll
            // externo e a tela fica presa (não desce até ao botão de submeter).
            physics: const NeverScrollableScrollPhysics(),
            currentStep: _currentStep,
              onStepContinue: _continue,
          onStepCancel: _currentStep > 0
              ? () => setState(() => _currentStep--)
              : null,
          steps: [
            // Step 1: Dados Básicos
            Step(
              title: const Text('Dados do Estabelecimento'),
              isActive: _currentStep >= 0,
              state: _currentStep > 0 ? StepState.complete : StepState.indexed,
              content: Column(
                children: [
                  // Parte 4 (rodada 2) — o TIPO é o 1º campo: os campos seguintes
                  // (tipo de cozinha, reservas/takeaway) só aparecem para
                  // restaurante; farmácia/loja/supermercado não veem comida.
                  DropdownButtonFormField<BusinessCategory>(
                    value: _selectedCategory,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de negócio',
                      prefixIcon: Icon(Icons.category_outlined),
                    ),
                    items: BusinessCategory.values
                        .map(
                          (category) => DropdownMenuItem(
                            value: category,
                            child: Text(category.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() => _selectedCategory = value);
                      _saveDraft();
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    onChanged: (_) => _saveDraft(),
                    decoration: const InputDecoration(
                      labelText: 'Nome do estabelecimento',
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  AddressAutocompleteField(
                    controller: _addressController,
                    labelText: 'Endereço completo',
                    onSelected: (address, coords) {
                      setState(() => _pickupCoords = coords);
                      _saveDraft();
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _phoneController,
                    onChanged: (_) => _saveDraft(),
                    decoration: const InputDecoration(
                      labelText: 'Telefone',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_selectedCategory == BusinessCategory.restaurant) ...[
                    TextFormField(
                      controller: _cuisineController,
                      onChanged: (_) => _saveDraft(),
                      decoration: const InputDecoration(
                        labelText: 'Tipo de cozinha',
                        prefixIcon: Icon(Icons.restaurant_menu),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ],
              ),
            ),

                // Step 2: Responsável (D3 — obrigatório) + Documentos (opcionais)
            Step(
                  title: const Text('Responsável & Documentos'),
              isActive: _currentStep >= 1,
              state: _currentStep > 1 ? StepState.complete : StepState.indexed,
              content: Column(
                children: [
                      LegalFieldsSection(
                        controller: _legal,
                        legalNameLabel:
                            'Nome completo do responsável (como no documento)',
                        showAddress: false,
                        enabled: !_isSubmitting,
                        onChanged: _saveDraft,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Documentos (opcionais) — ajudam a aprovar mais depressa.',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.tema.pedra600,
                    ),
                  ),
                      const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () => _pickDocument(true),
                    child: Container(
                      height: 100,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: context.tema.pedra100,
                        borderRadius: BorderRadius.circular(context.tema.raioSm),
                        border: Border.all(color: context.tema.pedra300),
                      ),
                      alignment: Alignment.center,
                      child: _ownerDocFile == null
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.upload_file,
                                    color: context.tema.pedra600),
                                const SizedBox(height: 4),
                                const Text('Documento Proprietário (opcional)'),
                              ],
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.check_circle,
                                    color: context.tema.sucessoVivo),
                                const SizedBox(width: 8),
                                Text(_ownerDocFile!.path.split('/').last),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () => _pickDocument(false),
                    child: Container(
                      height: 100,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: context.tema.pedra100,
                        borderRadius: BorderRadius.circular(context.tema.raioSm),
                        border: Border.all(color: context.tema.pedra300),
                      ),
                      alignment: Alignment.center,
                      child: _activityDocFile == null
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.upload_file,
                                    color: context.tema.pedra600),
                                const SizedBox(height: 4),
                                const Text('Documento Atividade (opcional)'),
                              ],
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.check_circle,
                                    color: context.tema.sucessoVivo),
                                const SizedBox(width: 8),
                                Text(_activityDocFile!.path.split('/').last),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
            ),

            // Step 3: Conta de Acesso
            Step(
              title: const Text('Conta de Acesso'),
              isActive: _currentStep >= 2,
              state: _currentStep > 2 ? StepState.complete : StepState.indexed,
              content: Column(
                children: [
                  if (_alreadyAuthenticated)
                    Card(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      child: Padding(
                        padding: const EdgeInsets.all(Spacing.md),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle,
                                color: context.tema.marcaTexto),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Sessão iniciada como ${_emailController.text}. '
                                'Não precisas de repetir email/palavra-passe — só falta '
                                'concluir o registo do estabelecimento.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      onChanged: (_) {
                        _saveDraft();
                        if (_emailInlineError != null) {
                          setState(() => _emailInlineError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Email',
                        prefixIcon: const Icon(Icons.email_outlined),
                        errorText: _emailInlineError,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      decoration: InputDecoration(
                        labelText: 'Palavra-passe',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'Mostrar palavra-passe'
                              : 'Esconder palavra-passe',
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirmPasswordController,
                      obscureText: _obscureConfirmPassword,
                      decoration: InputDecoration(
                        labelText: 'Confirmar palavra-passe',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _obscureConfirmPassword
                              ? 'Mostrar palavra-passe'
                              : 'Esconder palavra-passe',
                          icon: Icon(
                            _obscureConfirmPassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscureConfirmPassword = !_obscureConfirmPassword;
                            });
                          },
                        ),
                      ),
                    ),
                  ],
                  // Parte 5 — toggles opcionais só para restaurantes.
                  if (_selectedCategory == BusinessCategory.restaurant) ...[
                    const SizedBox(height: Spacing.md),
                    SwitchListTile(
                      value: _acceptReservations,
                      onChanged: _isSubmitting
                          ? null
                          : (v) => setState(() => _acceptReservations = v),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Aceito reservas de mesa'),
                      subtitle: const Text(
                          'Os clientes podem reservar mesa no teu restaurante.'),
                    ),
                    SwitchListTile(
                      value: _acceptTakeaway,
                      onChanged: _isSubmitting
                          ? null
                          : (v) => setState(() => _acceptTakeaway = v),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Aceito ir buscar (takeaway)'),
                      subtitle: const Text(
                          'Os clientes podem levantar o pedido no balcão.'),
                    ),
                  ],
                  const SizedBox(height: Spacing.xl),
                  CheckboxListTile(
                    value: _acceptedTerms,
                    onChanged: _isSubmitting
                        ? null
                        : (v) => setState(() => _acceptedTerms = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: const TermsLinkText(),
                  ),
                ],
              ),
            ),

            // Step 4: Logo e Confirmação
            Step(
              title: const Text('Logo & Confirmação'),
              isActive: _currentStep >= 3,
              state: _currentStep > 3 ? StepState.complete : StepState.indexed,
              content: Column(
                children: [
                  Center(
                    child: GestureDetector(
                      onTap: _isSubmitting ? null : _showLogoOptions,
                      child: Container(
                        height: 120,
                        width: 120,
                        decoration: BoxDecoration(
                          color: context.tema.pedra100,
                          borderRadius: BorderRadius.circular(context.tema.raioLg),
                          border: Border.all(color: context.tema.pedra300),
                          image: _logoFile != null
                              ? DecorationImage(
                                  image: boraLocalImage(_logoFile!.path),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: _logoFile == null
                            ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_a_photo_outlined,
                                      color: context.tema.pedra600, size: 28),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Logo\n(quadrada)',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: context.tema.pedra700),
                                  ),
                                ],
                              )
                            : Align(
                                alignment: Alignment.bottomRight,
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(Icons.check_circle,
                                      color: context.tema.sucessoVivo, size: 24),
                                ),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Logo do estabelecimento (opcional) — aparece nas listas '
                    'e no ícone',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: context.tema.pedra600),
                  ),
                  const SizedBox(height: Spacing.lg),
                  GestureDetector(
                    onTap: _isSubmitting ? null : _showCoverOptions,
                    child: Container(
                      height: 110,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: context.tema.pedra100,
                        borderRadius: BorderRadius.circular(context.tema.raioMd),
                        border: Border.all(color: context.tema.pedra300),
                        image: _coverFile != null
                            ? DecorationImage(
                                image: boraLocalImage(_coverFile!.path),
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: _coverFile == null
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.panorama_outlined,
                                    color: context.tema.pedra600, size: 28),
                                const SizedBox(height: 6),
                                Text(
                                  'Capa\n(retangular)',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: context.tema.pedra700),
                                ),
                              ],
                            )
                          : Align(
                              alignment: Alignment.bottomRight,
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Icon(Icons.check_circle,
                                    color: context.tema.sucessoVivo, size: 28),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Capa do estabelecimento (opcional) — aparece no topo da '
                    'página',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: context.tema.pedra600),
                  ),
                  const SizedBox(height: Spacing.xl),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Spacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Resumo:', style: theme.textTheme.titleSmall),
                          const SizedBox(height: 12),
                          Text('Nome: ${_nameController.text}'),
                              Text('Responsável: ${_legal.legalName.text}'),
                          Text('Email: ${_emailController.text}'),
                          if (_nifController.text.isNotEmpty)
                            Text('NIF: ${_nifController.text}'),
                          if (_ibanController.text.isNotEmpty)
                            Text('IBAN: ${_ibanController.text}'),
                          if (_ownerDocFile != null)
                            const Text('✓ Documento Proprietário'),
                          if (_activityDocFile != null)
                            const Text('✓ Documento Atividade'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Spacing.xl),
                  Text(
                    'Ao submeter, a sua conta ficará pendente de análise (24-48h).',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.tema.pedra600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
          ),
          ),
        ),
      ),
    );
  }
}
