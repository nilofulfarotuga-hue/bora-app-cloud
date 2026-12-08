import '../../services/driver_foto_upload.dart'
    show DriverFotoUpload, FotoEnvioException;
import '../../utils/io_compat.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utils/safe_image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/bora_tema.dart';
import '../../config/app_spacing.dart';
import '../../services/legal_fields_service.dart';
import '../../services/tvde_visibilidade.dart';
import '../../widgets/bora/bora.dart';
import '../../widgets/legal_fields_section.dart';
import '../prestador/como_o_bora_decide_screen.dart';
import '../shared/comprovativo_atividade_screen.dart';
import '../../l10n/tr.dart';
import '../../widgets/regras_atividade_cartao.dart' show CaeNecessarioInfo;

/// MULTI-PAPEL — candidatura a estafeta/motorista para um utilizador JÁ
/// autenticado (tipicamente uma profissional de limpeza a adicionar o 2.º
/// papel). Não cria conta nova: chama `driver_register_or_update` (auth.uid,
/// approval_status='pending'). Reaproveita nome/telefone via [prefill].
class DriverRoleApplyScreen extends StatefulWidget {
  const DriverRoleApplyScreen({super.key, this.prefill});

  final Map<String, dynamic>? prefill; // name/phone/email/nif/photo_url

  @override
  State<DriverRoleApplyScreen> createState() => _DriverRoleApplyScreenState();
}

class _DriverRoleApplyScreenState extends State<DriverRoleApplyScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _ibanCtrl = TextEditingController();

  // D3 (DSA art. 30 + DAC7) — reutiliza o IBAN; NIF/nome vêm do prefill.
  late final LegalFieldsController _legal = LegalFieldsController(
    iban: _ibanCtrl,
  );

  // Valores aceites por drivers.vehicle_type.
  static const _vehicles = {
    'motorcycle': 'Mota / Scooter',
    'car': 'Carro (entregas)',
    'carro_passageiros': 'Carro (viagens / TVDE)',
  };
  String _vehicleType = 'motorcycle';

  XFile? _idDoc;
  XFile? _selfie;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    if (p != null) {
      _nameCtrl.text = (p['name'] as String?) ?? '';
      _phoneCtrl.text = (p['phone'] as String?) ?? '';
      _legal.legalName.text = (p['name'] as String?) ?? '';
      _legal.nif.text = (p['nif'] as String?) ?? '';
    }
  }

  @override
  void dispose() {
    _legal.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _plateCtrl.dispose();
    _ibanCtrl.dispose();
    super.dispose();
  }

  Future<void> _pick(bool isDoc) async {
    final x = await SafeImagePicker.pickImage(
        source: ImageSource.gallery, maxWidth: 1400, imageQuality: 85);
    if (x == null || !mounted) return;
    setState(() {
      if (isDoc) {
        _idDoc = x;
      } else {
        _selfie = x;
      }
    });
  }

  /// 22/10/2026: o mesmo envio do cadastro do estafeta (Edge
  /// `upload-driver-document`: tipo pelos bytes, HEIC vira JPEG, 3 tentativas,
  /// falha no e2e_log). Antes subia direto com `image/jpeg` cravado e caminho
  /// solto — o painel mostrava estas fotos partidas.
  Future<String?> _upload(XFile file, String tag) async {
    final selfie = tag == 'selfie';
    return DriverFotoUpload.enviar(
      bytes: await file.readAsBytes(),
      kind: selfie ? 'selfie' : 'document',
      rotulo: selfie ? 'selfie' : 'foto do documento'.tr,
    );
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    // D3 — PADRAO_BORA §1.2: rola até ao campo em falta e diz o que falta.
    final falta = await _legal.validateAndReveal();
    if (!mounted) return;
    if (falta != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Falta: {0}'.trArgs([falta]))));
      return;
    }
    if (_idDoc == null || _selfie == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Anexa o documento de identificação e uma selfie.'.tr)));
      return;
    }
    setState(() => _busy = true);
    try {
      final docPath = await _upload(_idDoc!, 'id_doc');
      final selfiePath = await _upload(_selfie!, 'selfie');
      final res = await Supabase.instance.client.rpc(
        'driver_register_or_update',
        params: {
          'p_name': _nameCtrl.text.trim(),
          'p_phone': _phoneCtrl.text.trim(),
          'p_vehicle_type': _vehicleType,
          'p_license_plate': _plateCtrl.text.trim(),
          'p_document_type': 'Cartão Cidadão',
          'p_document_photo_url': docPath,
          'p_registration_selfie_url': selfiePath,
          'p_iban': LegalFieldsValidators.normalizeIban(_ibanCtrl.text),
          'p_nif': LegalFieldsValidators.normalizeNif(_legal.nif.text),
          'p_address': _legal.address.text.trim(),
        },
      );
      final ok = res is Map && res['success'] == true;
      if (!mounted) return;
      if (!ok) {
        final reason = res is Map ? res['reason'] : null;
        throw Exception(reason ?? 'erro');
      }
      // D3 — só há sucesso depois de os dados legais ficarem gravados
      // (DSA art. 30 + DAC7; o admin não consegue aprovar sem eles).
      await _legal.save('driver');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Candidatura a estafeta enviada! Vamos rever em breve. 💚'.tr,
          ),
        ),
      );
      // [20/10/2026] Último passo: o comprovativo de atividade, quando conta
      // para a aprovação (candidatura nova com o interruptor ligado). Sem rede
      // segue em frente — o aviso no ecrã principal e o push tratam do resto.
      await ComprovativoAtividadeScreen.depoisDaCandidatura(context);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on LegalFieldsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } on FotoEnvioException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.mensagem), duration: const Duration(seconds: 6)));
    } catch (e) {
      if (!mounted) return;
      debugPrint('[role_apply] enviar: $e');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Não foi possível enviar. Verifica a ligação e tenta de novo.'.tr)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // M10 2.11 (09/11/2026): com o Bora Motorista fechado
      // (`tvde_app_visivel` = false) não se fala de motorista nem de viagens.
      appBar: BoraScreenAppBar(
          title: (TvdeVisibilidade.aberto
                  ? 'Ser estafeta / motorista'
                  : 'Ser estafeta')
              .tr),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: EdgeInsets.fromLTRB(Spacing.lg, Spacing.lg, Spacing.lg,
              BoraBottomActionBar.folgaInferior(context)),
          children: [
            Text(
              TvdeVisibilidade.aberto
                  ? ('Faz entregas e viagens quando quiseres — com a mesma conta. '
                          'Só precisamos dos dados do teu veículo e documentos.')
                      .tr
                  : ('Faz entregas quando quiseres — com a mesma conta. '
                          'Só precisamos dos dados do teu veículo e documentos.')
                      .tr,
              style: TextStyle(
                  color: context.tema.textoSecundario, height: 1.4),
            ),
            if (widget.prefill != null) ...[
              const SizedBox(height: Spacing.md),
              Container(
                padding: const EdgeInsets.all(Spacing.md),
                decoration: BoxDecoration(
                  color: context.tema.marcaLavada,
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                ),
                child: Row(children: [
                  Icon(Icons.check_circle, color: context.tema.marcaTexto, size: 20),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Text(
                      'Reaproveitámos o teu nome e telefone do perfil de limpeza.'.tr,
                      style:
                          TextStyle(color: context.tema.texto, fontSize: 13),
                    ),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: Spacing.lg),
            TextFormField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                  labelText: 'Nome completo *'.tr,
                  prefixIcon: const Icon(Icons.person_outline)),
              validator: (v) =>
                  (v ?? '').trim().length < 3 ? 'Indica o teu nome.'.tr : null,
            ),
            const SizedBox(height: Spacing.md),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                  labelText: 'Telemóvel *'.tr,
                  prefixIcon: const Icon(Icons.phone_outlined)),
              validator: (v) => (v ?? '').trim().length < 9
                  ? 'Indica um telemóvel válido.'.tr
                  : null,
            ),
            const SizedBox(height: Spacing.md),
            DropdownButtonFormField<String>(
              initialValue: _vehicleType,
              decoration: InputDecoration(
                  labelText: 'Veículo'.tr,
                  prefixIcon: const Icon(Icons.two_wheeler_outlined)),
              items: [
                for (final e in _vehicles.entries)
                  // 04/11/2026 (fechar-bora-motorista): "Carro (viagens /
                  // TVDE)" só com `tvde_app_visivel` aberto.
                  if (e.key != 'carro_passageiros' || TvdeVisibilidade.aberto)
                    DropdownMenuItem(value: e.key, child: Text(e.value.tr)),
              ],
              onChanged: (v) => setState(() => _vehicleType = v ?? 'motorcycle'),
            ),
            const SizedBox(height: Spacing.md),
            TextFormField(
              controller: _plateCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                  labelText: 'Matrícula *'.tr,
                  prefixIcon: const Icon(Icons.pin_outlined)),
              validator: (v) =>
                  (v ?? '').trim().length < 4 ? 'Indica a matrícula.'.tr : null,
            ),
            const SizedBox(height: Spacing.lg),
            // D3 — nome legal, NIF, morada, IBAN, data de nascimento e
            // autocertificação: obrigatórios antes de ativar (DSA art. 30 +
            // DAC7).
            // 08/12/2026 (cae-cadastro): o código de atividade certo, antes de enviar.
            const CaeNecessarioInfo(papel: 'estafeta'),
            LegalFieldsSection(controller: _legal, enabled: !_busy),
            const SizedBox(height: Spacing.lg),
            _DocPicker(
              label: 'Documento de identificação (CC) *'.tr,
              picked: _idDoc != null,
              onTap: () => _pick(true),
            ),
            const SizedBox(height: Spacing.md),
            _DocPicker(
              label: 'Selfie de verificação *'.tr,
              picked: _selfie != null,
              onTap: () => _pick(false),
              preview: _selfie,
            ),
            const SizedBox(height: Spacing.md),
            // [01/11/2026 · B8] Diretiva 2024/2831: como a app decide.
            const LigacaoComoOBoraDecide(),
            BoraPrimaryButton(
              label: _busy ? 'A enviar…'.tr : 'Enviar candidatura'.tr,
              icon: Icons.send,
              loading: _busy,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _DocPicker extends StatelessWidget {
  const _DocPicker({
    required this.label,
    required this.picked,
    required this.onTap,
    this.preview,
  });
  final String label;
  final bool picked;
  final VoidCallback onTap;
  final XFile? preview;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(context.tema.raioMd),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioMd),
          border: Border.all(
            color: picked ? context.tema.marca : context.tema.divisor,
            width: picked ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            if (preview != null && picked)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image(
                    image: boraLocalImage(preview!.path),
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover),
              )
            else
              Icon(picked ? Icons.check_circle : Icons.upload_file,
                  color: picked ? context.tema.marcaTexto : context.tema.textoSecundario),
            const SizedBox(width: Spacing.md),
            Expanded(
              child: Text(picked ? 'Anexado'.tr : label,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: context.tema.texto)),
            ),
            if (picked)
              Text('Trocar'.tr,
                  style: TextStyle(
                      color: context.tema.marcaTexto, fontWeight: FontWeight.w600))
            else
              Icon(Icons.chevron_right, color: context.tema.textoSuave),
          ],
        ),
      ),
    );
  }
}
