import '../utils/io_compat.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/safe_image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_store.dart';
import '../config/bora_tema.dart';
import '../models/driver_model.dart';
import '../services/driver_documentos.dart';
import '../services/driver_foto_upload.dart';
import '../services/legal_fields_service.dart';
import '../services/multi_role_signup.dart';
import '../services/tvde_visibilidade.dart';
import '../stores/session_store.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/legal_fields_section.dart';
import '../widgets/terms_link_text.dart';
import 'driver_pending_screen.dart';
import 'prestador/como_o_bora_decide_screen.dart';
import 'shared/comprovativo_atividade_screen.dart';
import '../l10n/tr.dart';
import '../widgets/regras_atividade_cartao.dart' show CaeNecessarioInfo;

class DriverSignupScreen extends StatefulWidget {
  const DriverSignupScreen({super.key});

  @override
  State<DriverSignupScreen> createState() => _DriverSignupScreenState();
}

class _DriverSignupScreenState extends State<DriverSignupScreen> {
  final _formKey = GlobalKey<FormState>();

  // Step 1: Dados pessoais
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController(text: '+351');
  final _addressController = TextEditingController();
  final _nifController = TextEditingController();

  // Step 2: Conta
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _acceptedTerms = false;
  bool _accountCreated = false;

  // Step 3: Documentos
  String _documentType = 'Cartão Cidadão';
  final _documentNumberController = TextEditingController();
  XFile? _selfieFile;
  XFile? _documentPhotoFile;
  XFile? _vehicleDocFile;
  XFile? _vehiclePhotoFile;

  // Step 4: Veículo + Pagamento
  VehicleType _vehicleType = VehicleType.motorcycle;
  final _licensePlateController = TextEditingController();
  // D1 (TVDE) — cor + marca/modelo do carro para o cartão do passageiro.
  final _vehicleColorController = TextEditingController();
  final _vehicleMakeModelController = TextEditingController();
  final _ibanController = TextEditingController();
  final _mbwayPhoneController = TextEditingController();

  // D3 (DSA art. 30 + DAC7) — nome legal, NIF, morada, IBAN, data de
  // nascimento e autocertificação, obrigatórios antes de ativar. Reutiliza os
  // controladores de NIF/morada/IBAN (rascunho + RPC) — uma verdade só.
  late final LegalFieldsController _legal = LegalFieldsController(
    nif: _nifController,
    address: _addressController,
    iban: _ibanController,
  );

  bool _isProcessing = false;
  int _currentStep = 0;

  static const _kDraftKey = 'bora_app.signup_draft.driver';

  @override
  void initState() {
    super.initState();
    _recoverLostImage();
    _restoreDraft();
  }

  @override
  void dispose() {
    _legal.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _nifController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _documentNumberController.dispose();
    _licensePlateController.dispose();
    _vehicleColorController.dispose();
    _vehicleMakeModelController.dispose();
    _ibanController.dispose();
    _mbwayPhoneController.dispose();
    super.dispose();
  }

  Future<void> _recoverLostImage() async {
    final lost = await SafeImagePicker.retrieveLostData();
    if (lost.isEmpty || !mounted) return;
    final file = lost.file;
    if (file == null) return;
    setState(() {
      if (_selfieFile == null) {
        _selfieFile = file;
      } else if (_documentPhotoFile == null) {
        _documentPhotoFile = file;
      } else if (_vehicleDocFile == null) {
        _vehicleDocFile = file;
      } else {
        _vehiclePhotoFile = file;
      }
    });
  }

  void _saveDraft() {
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString('$_kDraftKey.name', _nameController.text);
      prefs.setString('$_kDraftKey.email', _emailController.text);
      prefs.setString('$_kDraftKey.phone', _phoneController.text);
      prefs.setString('$_kDraftKey.address', _addressController.text);
      prefs.setString('$_kDraftKey.nif', _nifController.text);
      prefs.setString('$_kDraftKey.docType', _documentType);
      prefs.setString('$_kDraftKey.docNumber', _documentNumberController.text);
      prefs.setString('$_kDraftKey.vehicleType', _vehicleType.name);
      prefs.setString('$_kDraftKey.plate', _licensePlateController.text);
      prefs.setString('$_kDraftKey.vColor', _vehicleColorController.text);
      prefs.setString('$_kDraftKey.vMakeModel', _vehicleMakeModelController.text);
      prefs.setString('$_kDraftKey.iban', _ibanController.text);
      prefs.setString('$_kDraftKey.mbway', _mbwayPhoneController.text);
      prefs.setString('$_kDraftKey.legalName', _legal.legalName.text);
      prefs.setString('$_kDraftKey.birthDate', _legal.birthDateIso ?? '');
      prefs.setString('$_kDraftKey.step', _currentStep.toString());
      prefs.setBool('$_kDraftKey.accountCreated', _accountCreated);
    });
  }

  Future<void> _restoreDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('$_kDraftKey.name');
    if (name == null || !mounted) return;
    setState(() {
      if (name.isNotEmpty) _nameController.text = name;
      final email = prefs.getString('$_kDraftKey.email') ?? '';
      if (email.isNotEmpty) _emailController.text = email;
      final phone = prefs.getString('$_kDraftKey.phone') ?? '';
      if (phone.isNotEmpty) _phoneController.text = phone;
      final address = prefs.getString('$_kDraftKey.address') ?? '';
      if (address.isNotEmpty) _addressController.text = address;
      final nif = prefs.getString('$_kDraftKey.nif') ?? '';
      if (nif.isNotEmpty) _nifController.text = nif;
      final docType = prefs.getString('$_kDraftKey.docType');
      if (docType != null) _documentType = docType;
      final docNumber = prefs.getString('$_kDraftKey.docNumber') ?? '';
      if (docNumber.isNotEmpty) _documentNumberController.text = docNumber;
      final vehicleTypeName = prefs.getString('$_kDraftKey.vehicleType');
      if (vehicleTypeName != null) {
        try {
          _vehicleType =
              VehicleType.values.firstWhere((v) => v.name == vehicleTypeName);
          // 26/11/2026 (arquivo-tvde-total): com o Bora Motorista fechado um
          // rascunho antigo de "Carro — Passageiros" volta como "Carro"
          // (entregas) — o botão de passageiros não se desenha.
          if (!TvdeVisibilidade.aberto &&
              _vehicleType == VehicleType.carPassengers) {
            _vehicleType = VehicleType.car;
          }
        } catch (_) {}
      }
      final plate = prefs.getString('$_kDraftKey.plate') ?? '';
      if (plate.isNotEmpty) _licensePlateController.text = plate;
      final vColor = prefs.getString('$_kDraftKey.vColor') ?? '';
      if (vColor.isNotEmpty) _vehicleColorController.text = vColor;
      final vMakeModel = prefs.getString('$_kDraftKey.vMakeModel') ?? '';
      if (vMakeModel.isNotEmpty) {
        _vehicleMakeModelController.text = vMakeModel;
      }
      final iban = prefs.getString('$_kDraftKey.iban') ?? '';
      if (iban.isNotEmpty) _ibanController.text = iban;
      final mbway = prefs.getString('$_kDraftKey.mbway') ?? '';
      if (mbway.isNotEmpty) _mbwayPhoneController.text = mbway;
      final legalName = prefs.getString('$_kDraftKey.legalName') ?? '';
      if (legalName.isNotEmpty) _legal.legalName.text = legalName;
      final birth = DateTime.tryParse(
        prefs.getString('$_kDraftKey.birthDate') ?? '',
      );
      if (birth != null) _legal.birthDate.value = birth;
      _accountCreated = prefs.getBool('$_kDraftKey.accountCreated') ?? false;
      final step = int.tryParse(prefs.getString('$_kDraftKey.step') ?? '');
      if (step != null && step >= 0 && step <= 3) _currentStep = step;
    });
  }

  void _clearDraft() {
    SharedPreferences.getInstance().then((prefs) {
      for (final key in [
        'name',
        'email',
        'phone',
        'address',
        'nif',
        'docType',
        'docNumber',
        'vehicleType',
        'plate',
        'iban',
        'mbway',
        'legalName',
        'birthDate',
        'step',
        'accountCreated',
      ]) {
        prefs.remove('$_kDraftKey.$key');
      }
    });
    context.read<SessionStore>().clearDriverSignupDraft();
  }

  // ── Photo helpers ──────────────────────────────────────────────────────────

  Future<void> _pickPhoto({
    required ImageSource source,
    required void Function(XFile) onPicked,
  }) async {
    try {
      final picked = await SafeImagePicker.pickImage(
        source: source,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (picked != null && mounted) setState(() => onPicked(picked));
    } catch (e) {
      debugPrint('[driver_signup] imagem: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Não foi possível escolher a imagem. Tenta de novo.'.tr)),
        );
      }
    }
  }

  void _showPhotoOptions(void Function(XFile) onPicked) {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt, color: context.tema.nota),
              title: Text('Câmara'.tr),
              onTap: () {
                Navigator.pop(context);
                _pickPhoto(source: ImageSource.camera, onPicked: onPicked);
              },
            ),
            ListTile(
              leading:
                  Icon(Icons.photo_library, color: context.tema.nota),
              title: Text('Galeria'.tr),
              onTap: () {
                Navigator.pop(context);
                _pickPhoto(source: ImageSource.gallery, onPicked: onPicked);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Fotos já enviadas nesta candidatura (`kind:caminho` → endereço), para um
  /// segundo toque em "Enviar" não as mandar outra vez.
  final Map<String, String> _fotosEnviadas = {};

  /// 22/10/2026: o tipo vem dos bytes (antes: `image/$ext` → `image/jpg`,
  /// recusado pelo bucket), 3 tentativas, e a falha sobe — nunca é engolida.
  Future<String> _uploadPhoto(XFile file, String kind, String rotulo) async {
    final chave = '$kind:${file.path}';
    final jaFoi = _fotosEnviadas[chave];
    if (jaFoi != null) return jaFoi;
    final bytes = await file.readAsBytes();
    final url = await DriverFotoUpload.enviar(
        bytes: bytes, kind: kind, rotulo: rotulo);
    _fotosEnviadas[chave] = url;
    return url;
  }

  // ── Step 2: Create account ─────────────────────────────────────────────────

  Future<void> _createAccount() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_acceptedTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Aceita os termos para continuar.'.tr)),
      );
      return;
    }

    setState(() => _isProcessing = true);
    FocusScope.of(context).unfocus();

    try {
      final supabase = Supabase.instance.client;
      final email = _emailController.text.trim().toLowerCase();
      final password = _passwordController.text;
      final name = _nameController.text.trim();
      final phone = _phoneController.text.trim();
      final consentAcceptedAt = DateTime.now().toUtc();

      // MULTI-PAPEL (2026-07-31): se já existe conta com este email (cliente
      // ou parceiro), não rebentar — pedir a palavra-passe, autenticar e criar
      // só a linha de estafeta que falta. Ver services/multi_role_signup.dart.
      try {
        final res = await supabase.auth.signUp(
          email: email,
          password: password,
          data: {
            'bora_role': 'driver',
            'bora_name': name,
            'bora_phone': phone,
            'bora_consent_accepted_at': consentAcceptedAt.toIso8601String(),
            'bora_consent_version': AuthStore.currentConsentVersion,
          },
        );

        final user = res.user;
        if (user == null) throw Exception('Não foi possível criar a conta.');

        if (res.session == null) {
          await supabase.auth
              .signInWithPassword(email: email, password: password);
        }
      } catch (e) {
        if (!isEmailAlreadyRegistered(e)) rethrow;
        if (!mounted) return;
        final outcome = await promptSignInToAddProfile(
          context: context,
          email: email,
          perfil: 'estafeta',
        );
        if (outcome != ExistingAccountOutcome.signedIn) {
          if (!mounted) return;
          setState(() => _isProcessing = false);
          return; // Nunca criar perfil sem autenticar.
        }
      }

      // RPC with basic data to create driver row (approval_status=pending)
      final address = _addressController.text.trim();
      final nif = _nifController.text.trim();
      await supabase.rpc('driver_register_or_update', params: {
        'p_name': name,
        'p_phone': phone,
        'p_vehicle_type': 'motorcycle',
        'p_address': address.isEmpty ? null : address,
        'p_nif': nif.isEmpty ? null : nif,
      });

      // Persist driver in AuthStore so _RootNavigator sees driver != null
      final authStore = context.read<AuthStore>();
      authStore.persistDriverFromSignup(DriverAccount(
        name: name,
        email: email,
        phone: phone,
        vehicleType: VehicleType.motorcycle,
        licensePlate: '',
        password: password,
      ));

      setState(() {
        _accountCreated = true;
        _isProcessing = false;
        _currentStep = 2;
      });
      _saveDraft();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Conta criada! Podes adicionar fotos e dados.'.tr)),
        );
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      final msg = e.message.toLowerCase().contains('already registered') ||
              e.message.toLowerCase().contains('user already')
          ? 'Este email já tem uma candidatura. Faz login ou usa um email diferente.'.tr
          : e.message;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      debugPrint('[driver_signup] erro: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Não foi possível concluir. Verifica a ligação e tenta de novo.'.tr)),
      );
    }
  }

  // ── Step 4: Final submit ───────────────────────────────────────────────────

  Future<void> _submitFinal() async {
    // D3 — PADRAO_BORA §1.2: nunca falhar calado. Rola até ao campo em falta
    // e diz o que falta antes de qualquer chamada à rede.
    final falta = await _legal.validateAndReveal();
    if (!mounted) return;
    if (falta != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Falta: {0}'.trArgs([falta]))));
      return;
    }
    // 22/10/2026 (Danilo: "tudo que é pra ele tirar foto tem que aparecer"):
    // a selfie e a foto do documento são obrigatórias — sem elas a candidatura
    // chegava ao painel vazia.
    final fotosEmFalta = <String>[
      if (_selfieFile == null) 'foto pessoal (selfie)'.tr,
      if (_documentPhotoFile == null) 'foto do documento'.tr,
    ];
    if (fotosEmFalta.isNotEmpty) {
      setState(() => _currentStep = 2);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Falta: {0}.'.trArgs([juntarComE(fotosEmFalta)]))));
      return;
    }
    if (_isProcessing) return; // toque duplo
    setState(() => _isProcessing = true);
    FocusScope.of(context).unfocus();

    try {
      final supabase = Supabase.instance.client;

      // Fotos primeiro. Cada uma tenta 3 vezes; se falhar, pára aqui com a
      // frase certa e NÃO submete (antes o erro era engolido e o estafeta
      // ficava sem fotos sem ninguém saber). A falha fica no e2e_log.
      String? selfieUrl;
      String? docUrl;
      String? vehicleDocUrl;
      String? vehicleUrl;
      try {
        selfieUrl =
            await _uploadPhoto(_selfieFile!, 'selfie', 'foto pessoal (selfie)'.tr);
        docUrl = await _uploadPhoto(
            _documentPhotoFile!, 'document', 'foto do documento'.tr);
        if (_vehicleDocFile != null) {
          vehicleDocUrl = await _uploadPhoto(
              _vehicleDocFile!, 'vehicle_doc', 'foto do documento do veículo'.tr);
        }
        if (_vehiclePhotoFile != null) {
          vehicleUrl = await _uploadPhoto(
              _vehiclePhotoFile!, 'vehicle', 'foto do veículo'.tr);
        }
      } on FotoEnvioException catch (e) {
        if (!mounted) return;
        setState(() {
          _isProcessing = false;
          _currentStep = 2;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.mensagem),
          duration: const Duration(seconds: 6),
        ));
        return;
      }

      final iban = _ibanController.text.replaceAll(' ', '').toUpperCase();
      final mbwayPhone = _mbwayPhoneController.text.trim();
      final licensePlate = _vehicleType != VehicleType.bicycle
          ? _licensePlateController.text.trim().toUpperCase()
          : '';

      // RPC update with all remaining data
      final rpcRes = await supabase.rpc('driver_register_or_update', params: {
        'p_name': _nameController.text.trim(),
        'p_phone': _phoneController.text.trim(),
        // R1: usar o mapeamento canónico (carPassengers → 'carro_passageiros'),
        // NUNCA o enum cru (.name daria 'carPassengers' e o dispatch falharia).
        'p_vehicle_type': _vehicleType.dbValue,
        'p_license_plate': licensePlate.isEmpty ? null : licensePlate,
        'p_document_type': _documentType,
        'p_document_number': _documentNumberController.text.trim().isEmpty
            ? null
            : _documentNumberController.text.trim(),
        'p_document_photo_url': docUrl,
        'p_vehicle_photo_url': vehicleUrl,
        'p_vehicle_doc_url': vehicleDocUrl,
        'p_registration_selfie_url': selfieUrl,
        'p_iban': iban.isEmpty ? null : iban,
        'p_nif': _nifController.text.trim().isEmpty
            ? null
            : _nifController.text.trim(),
        'p_mbway_phone': mbwayPhone.isEmpty ? null : mbwayPhone,
        'p_address': _addressController.text.trim().isEmpty
            ? null
            : _addressController.text.trim(),
        // D1 (TVDE) — cor + marca/modelo do carro.
        'p_vehicle_color': _vehicleColorController.text.trim().isEmpty
            ? null
            : _vehicleColorController.text.trim(),
        'p_vehicle_make_model': _vehicleMakeModelController.text.trim().isEmpty
            ? null
            : _vehicleMakeModelController.text.trim(),
      });

      final rpcMap =
          rpcRes is Map ? rpcRes.cast<String, dynamic>() : <String, dynamic>{};
      final ok = (rpcMap['success'] as bool?) ?? false;
      if (!ok) {
        final reason = (rpcMap['reason'] as String?) ?? 'unknown';
        if (!mounted) return;
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro no registo: {0}'.trArgs([reason]))),
        );
        return;
      }

      if (!mounted) return;

      // D3 — grava os dados legais ANTES do logout (a RPC usa auth.uid()).
      // Se falhar, fica-se no ecrã com a causa; a RPC de cima é idempotente,
      // por isso voltar a carregar em "Enviar" repete tudo sem estragos.
      try {
        await _legal.save('driver');
      } on LegalFieldsException catch (e) {
        if (!mounted) return;
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
        return;
      }
      if (!mounted) return;

      // [20/10/2026] Último passo, ainda COM sessão (o logout vem a seguir):
      // o comprovativo de atividade, quando conta para a aprovação.
      await ComprovativoAtividadeScreen.depoisDaCandidatura(context);
      if (!mounted) return;

      // Clear draft + logout → DriverPendingScreen (limpa a stack do signup
      // para não voltar ao login nem ficar preso — estilo Glovo).
      // L3 — limpeza pós-registo, não "Sair": preserva biometria.
      context.read<AuthStore>().logout(wipeBiometrics: false);
      _clearDraft();

      // app-15-11 (varredura 9166, n.º 2): fica a raiz (_RootNavigator) por
      // baixo. Antes tiravam-se todas as rotas, a raiz saía da árvore e "Sair"
      // e "Usar a app como cliente" mudavam o estado sem ninguém o mostrar: o
      // estafeta novo ficava preso neste ecrã.
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const DriverPendingScreen()),
        (route) => route.isFirst,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      debugPrint('[driver_signup] erro: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Não foi possível concluir. Verifica a ligação e tenta de novo.'.tr)),
      );
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Candidatura de Estafeta'.tr),
      body: Form(
        key: _formKey,
        child: Stepper(
          currentStep: _currentStep,
          onStepContinue: () {
            if (_currentStep == 0) {
              // Nunca bloqueia — avança mesmo com campos vazios (Danilo valida
              // manualmente depois). Ver regra "cadastro nunca bloqueia".
              setState(() => _currentStep = 1);
              return;
            }
            if (_currentStep == 1) {
              if (!_accountCreated) {
                _createAccount();
              } else {
                setState(() => _currentStep = 2);
              }
              return;
            }
            if (_currentStep < 3) {
              setState(() => _currentStep++);
              _saveDraft();
            }
          },
          onStepCancel: () {
            if (_currentStep > 0) {
              // Don't go back to step 1 (account) if already created
              if (_currentStep == 2 && _accountCreated) {
                // Can still go back to step 1 for viewing, just skip step 2
              }
              setState(() => _currentStep--);
            }
          },
          onStepTapped: (step) {
            // Allow tapping any step (no restrictions)
            setState(() => _currentStep = step);
          },
          controlsBuilder: (context, details) {
            if (_currentStep == 1 && !_accountCreated) {
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: BoraPrimaryButton(
                  label: 'Criar Conta'.tr,
                  loading: _isProcessing,
                  color: context.tema.acao,
                  onPressed: _acceptedTerms ? _createAccount : null,
                ),
              );
            }
            if (_currentStep == 3) {
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // [01/11/2026 · B8] Diretiva 2024/2831: como a app decide.
                    const LigacaoComoOBoraDecide(),
                    BoraPrimaryButton(
                      label: 'Enviar Candidatura'.tr,
                      loading: _isProcessing,
                      color: context.tema.acao,
                      onPressed: _submitFinal,
                    ),
                  ],
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  ElevatedButton(
                    onPressed: details.onStepContinue,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.tema.acao,
                      foregroundColor: context.tema.sobreAcao,
                    ),
                    child: Text('Continuar'.tr),
                  ),
                  if (_currentStep > 0) ...[
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: details.onStepCancel,
                      child: Text('Voltar'.tr),
                    ),
                  ],
                ],
              ),
            );
          },
          steps: [
            // ── STEP 1: Dados Pessoais ──────────────────────────────
            Step(
              title: Text('Dados Pessoais'.tr),
              isActive: _currentStep >= 0,
              state: _currentStep > 0 ? StepState.complete : StepState.indexed,
              content: Column(
                children: [
                  TextFormField(
                    controller: _nameController,
                    onChanged: (_) => _saveDraft(),
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Nome completo'.tr,
                      prefixIcon: const Icon(Icons.person_outline),
                    ),
                    // Sem validator bloqueante — cadastro nunca trava.
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _phoneController,
                    onChanged: (_) => _saveDraft(),
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Telefone (opcional)'.tr,
                      prefixIcon: const Icon(Icons.phone_outlined),
                    ),
                  ),
                ],
              ),
            ),

            // ── STEP 2: Conta de Acesso ─────────────────────────────
            Step(
              title: Text('Conta de Acesso'.tr),
              subtitle: _accountCreated
                  ? Text('Conta criada ✓'.tr)
                  : null,
              isActive: _currentStep >= 1,
              state: _accountCreated ? StepState.complete : StepState.indexed,
              content: _accountCreated
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(Icons.check_circle, color: context.tema.marcaTexto),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Conta criada com sucesso. Podes continuar a preencher os restantes dados.'.tr,
                              style: TextStyle(color: context.tema.textoSecundario),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        TextFormField(
                          controller: _emailController,
                          onChanged: (_) => _saveDraft(),
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: 'Email *'.tr,
                            prefixIcon: const Icon(Icons.email_outlined),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Obrigatório'.tr;
                            }
                            final t = v.trim();
                            if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$')
                                .hasMatch(t)) {
                              return 'Email inválido'.tr;
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: 'Palavra-passe *'.tr,
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Mostrar palavra-passe'.tr
                                  : 'Esconder palavra-passe'.tr,
                              icon: Icon(_obscurePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined),
                              onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword),
                            ),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return 'Obrigatório'.tr;
                            if (v.length < 6) return 'Mínimo 6 caracteres'.tr;
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _confirmController,
                          obscureText: _obscureConfirm,
                          decoration: InputDecoration(
                            labelText: 'Confirmar palavra-passe *'.tr,
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _obscureConfirm
                                  ? 'Mostrar palavra-passe'.tr
                                  : 'Esconder palavra-passe'.tr,
                              icon: Icon(_obscureConfirm
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined),
                              onPressed: () => setState(
                                  () => _obscureConfirm = !_obscureConfirm),
                            ),
                          ),
                          validator: (v) => v != _passwordController.text
                              ? 'Palavras-passe não coincidem'.tr
                              : null,
                        ),
                        const SizedBox(height: 12),
                        CheckboxListTile(
                          value: _acceptedTerms,
                          onChanged: _isProcessing
                              ? null
                              : (v) =>
                                  setState(() => _acceptedTerms = v ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          activeColor: context.tema.nota,
                          title: const TermsLinkText(),
                        ),
                      ],
                    ),
            ),

            // ── STEP 3: Documentos (selfie + documento obrigatórios) ─
            Step(
              title: Text('Documentos & Fotos'.tr),
              subtitle: Text('Selfie e foto do documento obrigatórias'.tr),
              isActive: _currentStep >= 2,
              state: _currentStep > 2 ? StepState.complete : StepState.indexed,
              content: Column(
                children: [
                  // Selfie
                  Center(
                    child: GestureDetector(
                      onTap: () => _showPhotoOptions((f) => _selfieFile = f),
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: context.tema.superficie,
                          border: Border.all(
                            color: _selfieFile != null
                                ? context.tema.marca
                                : context.tema.divisor,
                            width: 2,
                          ),
                        ),
                        child: _selfieFile != null
                            ? ClipOval(
                                child: Image(
                                  image: boraLocalImage(_selfieFile!.path),
                                  fit: BoxFit.cover,
                                  width: 120,
                                  height: 120,
                                ),
                              )
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.camera_alt,
                                      size: 32, color: context.tema.nota),
                                  const SizedBox(height: 4),
                                  Text('Selfie (obrigatória)'.tr,
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: context.tema.textoSecundario)),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: _documentType,
                    decoration: InputDecoration(
                      labelText: 'Tipo de documento de identificação'.tr,
                      prefixIcon: const Icon(Icons.badge_outlined),
                    ),
                    items: const [
                      'Cartão Cidadão',
                      'Bilhete de Identidade',
                      'Título de Residência',
                      'Passaporte',
                    ]
                        .map((t) => DropdownMenuItem(value: t, child: Text(t.tr)))
                        .toList(),
                    onChanged: (v) {
                      setState(() => _documentType = v!);
                      _saveDraft();
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _documentNumberController,
                    onChanged: (_) => _saveDraft(),
                    decoration: InputDecoration(
                      labelText: 'Número do documento (opcional)'.tr,
                      prefixIcon: const Icon(Icons.numbers),
                      helperText: 'Número do CC ou BI sem espaços'.tr,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _PhotoPicker(
                    label: 'Foto do documento de identificação (frente) — obrigatória'.tr,
                    file: _documentPhotoFile,
                    onTap: () =>
                        _showPhotoOptions((f) => _documentPhotoFile = f),
                  ),
                  const SizedBox(height: 12),
                  _PhotoPicker(
                    label:
                        'Foto do documento do veículo (carta de condução ou livrete) — opcional'.tr,
                    file: _vehicleDocFile,
                    onTap: () => _showPhotoOptions((f) => _vehicleDocFile = f),
                  ),
                  const SizedBox(height: 12),
                  _PhotoPicker(
                    label:
                        'Foto do veículo (mota, bicicleta ou carro) — opcional'.tr,
                    file: _vehiclePhotoFile,
                    onTap: () =>
                        _showPhotoOptions((f) => _vehiclePhotoFile = f),
                  ),
                ],
              ),
            ),

            // ── STEP 4: Veículo + Pagamento + Submeter ──────────────
            Step(
              title: Text('Veículo, Pagamento & Dados fiscais'.tr),
              isActive: _currentStep >= 3,
              content: Column(
                children: [
                  SegmentedButton<VehicleType>(
                    segments: [
                      ButtonSegment(
                        value: VehicleType.motorcycle,
                        label: Text('Moto'.tr),
                        icon: const Icon(Icons.two_wheeler),
                      ),
                      ButtonSegment(
                        value: VehicleType.car,
                        label: Text('Carro'.tr),
                        icon: const Icon(Icons.directions_car),
                      ),
                      ButtonSegment(
                        value: VehicleType.bicycle,
                        label: Text('Bicicleta'.tr),
                        icon: const Icon(Icons.pedal_bike),
                      ),
                      // 04/11/2026 (fechar-bora-motorista): o cadastro de
                      // motorista de passageiros só aparece com
                      // `tvde_app_visivel` aberto. 26/11/2026
                      // (arquivo-tvde-total): o rascunho antigo já não o
                      // mostra — volta como "Carro" ao ler o rascunho.
                      if (TvdeVisibilidade.aberto)
                        ButtonSegment(
                          value: VehicleType.carPassengers,
                          label: Text('Carro — Passageiros'.tr),
                          icon: const Icon(Icons.local_taxi),
                        ),
                    ],
                    selected: {_vehicleType},
                    onSelectionChanged: (s) {
                      setState(() {
                        _vehicleType = s.first;
                        if (_vehicleType == VehicleType.bicycle) {
                          _licensePlateController.clear();
                        }
                      });
                      _saveDraft();
                    },
                  ),
                  if (_vehicleType != VehicleType.bicycle) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _licensePlateController,
                      onChanged: (_) => _saveDraft(),
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: 'Matrícula (opcional)'.tr,
                        prefixIcon: const Icon(Icons.confirmation_number_outlined),
                      ),
                    ),
                    // D1 (TVDE) — carro visível ao passageiro no cartão.
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _vehicleMakeModelController,
                      onChanged: (_) => _saveDraft(),
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Marca e modelo (ex.: Renault Clio)'.tr,
                        prefixIcon: const Icon(Icons.directions_car_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _vehicleColorController,
                      onChanged: (_) => _saveDraft(),
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Cor do carro (ex.: Cinzento)'.tr,
                        prefixIcon: const Icon(Icons.palette_outlined),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _mbwayPhoneController,
                    onChanged: (_) => _saveDraft(),
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Número MBWay para receber pagamentos (opcional)'.tr,
                      prefixIcon: const Icon(Icons.phone_android),
                      hintText: '+351 9XX XXX XXX'.tr,
                    ),
                    // Sem validator bloqueante — cadastro nunca trava.
                  ),
                  const SizedBox(height: 20),
                  // D3 — obrigatório por lei antes de ativar (DSA art. 30 +
                  // DAC7). O servidor recusa o "aprovar" enquanto faltar algo;
                  // o botão "Enviar Candidatura" valida isto primeiro.
                  // 08/12/2026 (cae-cadastro): o código de atividade certo, antes de enviar.
                  const CaeNecessarioInfo(papel: 'estafeta'),
                  LegalFieldsSection(
                    controller: _legal,
                    enabled: !_isProcessing,
                    onChanged: _saveDraft,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────────

class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker({
    required this.label,
    required this.file,
    required this.onTap,
  });

  final String label;
  final XFile? file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 80,
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioMd),
          border: Border.all(
            color: file != null ? context.tema.marca : context.tema.divisor,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.hardEdge,
        child: file != null
            ? Image(
                image: boraLocalImage(file!.path),
                fit: BoxFit.cover,
                width: double.infinity)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_photo_alternate_outlined,
                      color: context.tema.nota, size: 28),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(label,
                        style: TextStyle(
                            color: context.tema.textoSecundario, fontSize: 13)),
                  ),
                ],
              ),
      ),
    );
  }
}
