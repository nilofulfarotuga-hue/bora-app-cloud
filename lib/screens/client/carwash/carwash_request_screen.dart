import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';

import '../../../auth/auth_store.dart';
import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../config/maps_config.dart';
import '../../../models/carwash_models.dart';
import '../../../services/auto_address.dart';
import '../../../services/checkin_premios_service.dart';
import '../../../widgets/bora/bora_bottom_action_bar.dart';
import '../../../services/carwash_upload_service.dart';
import '../../../services/location_service.dart';
import '../../../stores/carwash_store.dart';
import '../../../stores/session_store.dart';
import '../../../utils/euros.dart';
import '../../../utils/safe_image_picker.dart';
import '../../../utils/telefone_internacional.dart';
import '../../complete_profile_screen.dart' show garantirContactoDoCliente;
import '../../../widgets/address_autocomplete_field.dart';
import '../../../widgets/checkout_legal_notice.dart';
import '../../../widgets/fatura_nif_card.dart';
import '../../../widgets/recibo_do_servico.dart';
import 'carwash_payment_flow.dart';
import 'carwash_tracking_screen.dart';

import '../../../l10n/tr.dart';

/// LAVAGEM AUTO — passo 2: onde está o carro, dados do carro, quando e pagamento.
///
/// REGRA DE 24/08, INVIOLÁVEL: a localização NUNCA trava o pedido.
/// O campo de escrever a morada está em primeiro plano; "Usar a minha
/// localização" é só um atalho opcional. GPS negado, desligado ou lento não
/// impede nada — o cliente escreve a morada e segue.
class CarwashRequestScreen extends StatefulWidget {
  const CarwashRequestScreen({
    super.key,
    required this.serviceType,
    required this.quote,
    this.repeatOf,
    this.premioParaUsar,
  });

  /// Prémio do check-in por usar (28/11/2026). Só os testes o trocam; em produção é
  /// [CheckinPremiosService.servicoParaUsar]('lavagem').
  @visibleForTesting
  final Future<PremioServico?> Function()? premioParaUsar;

  final CarwashServiceType serviceType;
  final CarwashQuote? quote;

  /// "Marcar de novo" (04/10/2026): mesmo carro (matrícula, modelo, cor),
  /// mesmo telefone e notas de uma lavagem antiga. A morada continua a ser
  /// onde o carro está agora.
  final CarwashBooking? repeatOf;

  @override
  State<CarwashRequestScreen> createState() => _CarwashRequestScreenState();
}

class _CarwashRequestScreenState extends State<CarwashRequestScreen> {
  final _formKey = GlobalKey<FormState>();

  final _addressCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _carCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  final _pickupNotesCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  double? _lat;
  double? _lng;
  bool _locating = false;

  /// A obter a morada sozinho ao abrir o ecrã. Estado discreto — nunca
  /// bloqueia o ecrã nem impede escrever por cima.
  bool _autoLocating = false;

  // Âncoras para rolar até ao primeiro campo em falta.
  final _kMorada = GlobalKey();
  final _kMatricula = GlobalKey();
  final _kTelefone = GlobalKey();
  final _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    final antiga = widget.repeatOf;
    if (antiga != null) {
      _plateCtrl.text = antiga.plate;
      _carCtrl.text = antiga.carMakeModel;
      _colorCtrl.text = antiga.carColor;
      _phoneCtrl.text = antiga.clientPhone;
      _pickupNotesCtrl.text = antiga.pickupNotes;
    }
    // 28/11/2026: o telemóvel do perfil já vem escrito (não se pede duas vezes).
    if (_phoneCtrl.text.trim().isEmpty) {
      _phoneCtrl.text = context.read<AuthStore>().currentClient?.phone ?? '';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _preencherMoradaSozinho());
    (widget.premioParaUsar?.call() ?? CheckinPremiosService.instance.servicoParaUsar('lavagem')).then((p) {
      if (mounted && p != null) setState(() => _premio = p);
    });
  }

  // Prémio do check-in (28/11/2026): uma lavagem por fora grátis, ligado por defeito.
  PremioServico? _premio;
  bool _usarPremio = true;
  int get _descontoPremio {
    final p = _premio, q = widget.quote;
    if (p == null || !_usarPremio || q == null) return 0;
    return p.descontoEm(q.totalCents);
  }

  int get _aPagarCents => (widget.quote?.totalCents ?? 0) - _descontoPremio;
  bool get _premioCobreTudo => _descontoPremio > 0 && _aPagarCents <= 0;
  bool get _restoSoDinheiro => _descontoPremio > 0 && _aPagarCents > 0 && _aPagarCents < 50;

  String _metodoEfetivo(CarwashStore store) {
    if (_premioCobreTudo) return store.stripeEnabled ? 'card' : 'cash';
    if (_restoSoDinheiro) return 'cash';
    return _payment;
  }

  /// Preenche a morada sem o cliente tocar em nada.
  /// `preferirGps: true` porque aqui interessa onde o carro ESTÁ agora, não a
  /// morada de casa. Falhar é normal e não faz nada — o campo fica vazio e
  /// escrevível (regra de 24/08).
  Future<void> _preencherMoradaSozinho() async {
    if (!mounted || _addressCtrl.text.trim().isNotEmpty) return;
    setState(() => _autoLocating = true);
    final sessao = context.read<SessionStore>();
    final s = await AutoAddress.descobrir(
      homeStreet: sessao.homeStreet,
      homeCity: sessao.homeCity,
      homeLocation: sessao.homeLocation,
      preferirGps: true,
    );
    if (!mounted) return;
    setState(() {
      _autoLocating = false;
      // Se o cliente já começou a escrever entretanto, não lhe roubamos o texto.
      if (s != null && _addressCtrl.text.trim().isEmpty) {
        _addressCtrl.text = s.morada;
        _lat = s.coords?.latitude;
        _lng = s.coords?.longitude;
      }
    });
  }

  // Quando
  static const _chips = ['Agora', 'Daqui a 30 min', 'Daqui a 1 h', 'Escolher dia e hora'];
  int _whenChip = 0;
  DateTime? _customWhen;

  String _payment = 'cash';

  XFile? _clientPhoto;
  bool _submitting = false;

  // "Queres fatura com NIF?" (21/12/2026): fica gravado NESTA lavagem.
  final _faturaNif = FaturaNifController();

  @override
  void dispose() {
    _addressCtrl.dispose();
    _plateCtrl.dispose();
    _carCtrl.dispose();
    _colorCtrl.dispose();
    _pickupNotesCtrl.dispose();
    _phoneCtrl.dispose();
    _scrollCtrl.dispose();
    _faturaNif.dispose();
    super.dispose();
  }

  // ── localização: atalho, nunca obrigação ───────────────────────────────────
  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      final loc = await LocationService.getCurrentLocation();
      if (loc == null) {
        _softInfo('Não conseguimos apanhar a localização. Escreva a morada aqui em baixo — funciona na mesma.'.tr);
        return;
      }
      final addr = await LocationService.reverseGeocode(loc, googleApiKey);
      if (!mounted) return;
      setState(() {
        _lat = loc.latitude;
        _lng = loc.longitude;
        if (addr != null && addr.trim().isNotEmpty) _addressCtrl.text = addr;
      });
    } catch (_) {
      _softInfo('Não conseguimos apanhar a localização. Escreva a morada aqui em baixo — funciona na mesma.'.tr);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _softInfo(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
    );
  }

  DateTime _resolveWhen() {
    final now = DateTime.now();
    return switch (_whenChip) {
      1 => now.add(const Duration(minutes: 30)),
      2 => now.add(const Duration(hours: 1)),
      3 => _customWhen ?? now.add(const Duration(hours: 2)),
      _ => now,
    };
  }

  Future<void> _pickCustomWhen() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(hours: 2)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 2))),
    );
    if (t == null || !mounted) return;
    setState(() {
      _customWhen = DateTime(d.year, d.month, d.day, t.hour, t.minute);
      _whenChip = 3;
    });
  }

  Future<void> _pickClientPhoto() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: Text('Tirar foto agora'.tr),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: Text('Escolher da galeria'.tr),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (src == null) return;
    final f = await SafeImagePicker.pickImage(
      source: src,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (f != null && mounted) setState(() => _clientPhoto = f);
  }

  /// O primeiro campo obrigatório que falta. A regra vive em
  /// `CarwashFormCheck` (testada em `test/carwash_form_check_test.dart`);
  /// aqui só se traduz o campo na âncora a que se rola.
  (GlobalKey, String)? _primeiroEmFalta() {
    final falta = CarwashFormCheck.primeiroEmFalta(
      morada: _addressCtrl.text,
      matricula: _plateCtrl.text,
      telefone: _phoneCtrl.text,
    );
    if (falta == null) return null;
    final chave = switch (falta.campo) {
      CarwashCampo.morada => _kMorada,
      CarwashCampo.matricula => _kMatricula,
      CarwashCampo.telefone => _kTelefone,
    };
    return (chave, falta.mensagem);
  }

  Future<void> _submit() async {
    // [Pedido duplicado · 04/10] guarda de re-entrada: dois toques no mesmo
    // frame passavam os dois antes de o botão se desligar.
    if (_submitting) return;
    // Um botão que parece funcionar e não faz nada é pior do que um erro.
    // Antes: carregava-se e não acontecia NADA visível — os erros do Form
    // apareciam em campos fora do ecrã, acima do botão. Agora rola-se até ao
    // campo e diz-se o que falta.
    final falta = _primeiroEmFalta();
    if (falta != null) {
      final (chave, frase) = falta;
      final ctx = chave.currentContext;
      if (ctx != null) {
        await Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOut,
            alignment: 0.15);
      }
      _formKey.currentState?.validate(); // realça os campos
      if (mounted) _softInfo(frase);
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_faturaNif.nifPorCorrigir) {
      _softInfo('NIF inválido. Confere os 9 dígitos.'.tr);
      return;
    }
    // 28/11/2026 (Danilo): sem telemóvel válido não há pedido. Se o número
    // escrito aqui não se percebe, garante-se o do perfil (qualquer país,
    // passo "Falta só isto") — o servidor usa esse quando o daqui não vale.
    if (!telefoneGuardadoValido(_phoneCtrl.text)) {
      _submitting = true;
      final contactoOk =
          await garantirContactoDoCliente(context, categoria: 'lavagem');
      _submitting = false;
      if (!contactoOk || !mounted) return;
      final doPerfil = context.read<AuthStore>().currentClient?.phone;
      if (telefoneGuardadoValido(doPerfil)) _phoneCtrl.text = doPerfil!;
    }
    if (!mounted) return;
    setState(() => _submitting = true);
    final store = context.read<CarwashStore>();
    try {
      final when = _resolveWhen();
      final booking = await store.createBooking(
        serviceType: widget.serviceType,
        plate: _plateCtrl.text.trim(),
        clientPhone: _phoneCtrl.text.trim(),
        whenMode: _whenChip == 0 ? 'now' : 'later',
        scheduledAt: when,
        addressStreet: _addressCtrl.text.trim(),
        lat: _lat,
        lng: _lng,
        paymentMethod: _metodoEfetivo(store),
        carMakeModel: _carCtrl.text.trim(),
        carColor: _colorCtrl.text.trim(),
        pickupNotes: _pickupNotesCtrl.text.trim(),
        checkinValeId: _descontoPremio > 0 ? _premio?.valeId : null,
      );
      if (booking == null || !mounted) return;
      FaturaNifDoServico.gravar(_faturaNif, 'lavagem', booking.id).ignore();

      // Foto do cliente é opcional: se falhar o upload, o pedido segue na mesma.
      if (_clientPhoto != null) {
        try {
          final path = await CarwashUploadService.upload(
            _clientPhoto!,
            bookingId: booking.id,
            kind: 'client',
            tag: 'livre',
          );
          await store.attachClientPhoto(booking.id, path);
        } catch (_) {/* opcional — nunca estraga o pedido */}
      }

      // Pagamento — o pedido já existe, por isso nunca há PaymentIntent sem
      // pedido por trás (lição de 31/07). Se o pagamento falhar, o pedido fica
      // por pagar e o cliente pode tentar de novo no ecrã de acompanhamento.
      if (!mounted) return;
      // Pago pelo prémio (método 'premio') ou em dinheiro: nada a cobrar aqui.
      if (booking.paymentMethod == 'card' || booking.paymentMethod == 'mbway') {
        await CarwashPaymentFlow.pay(context, store, booking);
      }

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const CarwashTrackingScreen()),
      );
    } catch (e) {
      if (!mounted) return;
      _softInfo(_erroPt(e.toString()));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// O servidor fala em códigos; o cliente merece português.
  /// Nunca se mostra o código cru.
  String _erroPt(String raw) {
    if (raw.contains('checkin_premio_resto_so_dinheiro')) {
      return 'Com o prémio sobra tão pouco que só dá para pagar em dinheiro.'.tr;
    }
    if (raw.contains('checkin_premio_')) {
      if (mounted) setState(() => _premio = null);
      return 'O teu prémio já não está disponível. Pede outra vez sem o prémio.'.tr;
    }
    if (raw.contains('out_of_service_area')) {
      return 'Ainda não fazemos recolha nessa zona.'.tr;
    }
    if (raw.contains('carwash_disabled')) {
      return 'A Lavagem Auto está fechada de momento.'.tr;
    }
    if (raw.contains('card_mbway_not_enabled')) {
      return 'Cartão e MB WAY ainda não disponíveis nesta categoria. Pode pagar em dinheiro na entrega.'.tr;
    }
    if (raw.contains('plate_required')) return 'Falta a matrícula do carro.'.tr;
    if (raw.contains('phone_required') || raw.contains('SEM_TELEFONE')) {
      return 'Falta o seu telemóvel.'.tr;
    }
    if (raw.contains('SEM_MORADA')) {
      return 'Falta dizer onde está o carro (rua e número).'.tr;
    }
    if (raw.contains('scheduled_in_the_past')) {
      return 'Essa hora já passou. Escolha outra.'.tr;
    }
    if (raw.contains('not_authenticated')) {
      return 'Precisa de iniciar sessão para pedir.'.tr;
    }
    if (raw.contains('price_changed')) {
      return 'O preço mudou entretanto. Volte atrás e peça de novo.'.tr;
    }
    return 'Não foi possível criar o pedido. Tente outra vez.'.tr;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<CarwashStore>();
    final q = widget.quote;

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: Text(widget.serviceType.label),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
      ),
      // [botoes-navbar-eta 31/08] rodapé aprovado: 16 além do viewPadding,
      // toque ≥56 (SafeArea(minimum) dava max(sistema,16) e colava na navbar).
      bottomNavigationBar: BoraBottomActionBar(
        children: [
          // DL 24/2014 (ronda-fecho 2026-09-22): total numa linha, aviso de
          // livre resolução por baixo, e o botão diz "obrigação de pagar"
          // (art. 5.º, n.º 2). Tudo num só filho da barra para ela não
          // esticar cada linha a 56 px; o botão mantém o mínimo de 56.
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (q != null) ...[
                Text(
                  'Total: {0}'.trArgs([eur(q.totalEur)]), // app-15-11: "12,50 €"
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                ),
                const SizedBox(height: Spacing.sm),
              ],
              const CheckoutLegalNotice(kind: CheckoutLegalKind.servico),
              const SizedBox(height: Spacing.sm),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: FilledButton(
                  onPressed: _submitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.tema.acao,
                  ),
                  child: _submitting
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.tema.sobreAcao,
                          ),
                        )
                      // Duas linhas centradas se não couber a 360 px — nunca
                      // encolher a letra.
                      : Text(
                          'Encomenda com obrigação de pagar'.tr,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          controller: _scrollCtrl,
          // Folga no fim para o último cartão não ficar colado ao botão fixo
          // (era o que cortava a frase da foto a meio).
          padding: const EdgeInsets.fromLTRB(
              Spacing.lg, Spacing.lg, Spacing.lg, Spacing.huge),
          children: [
            // ── ONDE ESTÁ O CARRO ────────────────────────────────────────────
            _Titulo('Onde está o carro'.tr),
            AddressAutocompleteField(
              key: _kMorada,
              controller: _addressCtrl,
              labelText: 'Morada onde vamos buscar'.tr,
              prefixIcon: const Icon(Icons.place_outlined),
              onSelected: (address, ll.LatLng? coords) {
                setState(() {
                  _lat = coords?.latitude;
                  _lng = coords?.longitude;
                });
              },
              // Escrever à mão limpa as coordenadas antigas, mas nunca bloqueia.
              onChanged: (_) => setState(() {
                _lat = null;
                _lng = null;
              }),
              validator: (v) => (v == null || v.trim().length < 4)
                  ? 'Escreva a morada onde está o carro'.tr
                  : null,
            ),
            const SizedBox(height: Spacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: _autoLocating
                  // Discreto, e nunca bloqueia: o campo continua escrevivel.
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: Spacing.md, vertical: Spacing.sm),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                              width: 13, height: 13,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: Spacing.sm),
                          Text('A obter a sua localização...'.tr,
                              style: TextStyle(
                                  fontSize: 13, color: context.tema.textoSuave)),
                        ],
                      ),
                    )
                  : TextButton.icon(
                      onPressed: _locating ? null : _useMyLocation,
                      icon: _locating
                          ? const SizedBox(
                              width: 14, height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.my_location, size: 18),
                      label: Text('Usar a minha localização'.tr),
                    ),
            ),

            const SizedBox(height: Spacing.lg),

            // ── DADOS DO CARRO ───────────────────────────────────────────────
            _Titulo('O carro'.tr),
            TextFormField(
              key: _kMatricula,
              controller: _plateCtrl,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                UpperCaseTextFormatter(),
                LengthLimitingTextInputFormatter(12),
              ],
              decoration: InputDecoration(
                labelText: 'Matrícula'.tr,
                prefixIcon: const Icon(Icons.confirmation_number_outlined),
              ),
              validator: (v) => (v == null || v.trim().length < 4)
                  ? 'Escreva a matrícula'.tr
                  : null,
            ),
            const SizedBox(height: Spacing.md),
            TextFormField(
              controller: _carCtrl,
              decoration: InputDecoration(
                labelText: 'Marca e modelo (opcional)'.tr,
                prefixIcon: const Icon(Icons.directions_car_outlined),
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextFormField(
              controller: _colorCtrl,
              decoration: InputDecoration(
                labelText: 'Cor (opcional)'.tr,
                prefixIcon: const Icon(Icons.palette_outlined),
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextFormField(
              controller: _pickupNotesCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Onde está e com quem fica a chave'.tr,
                hintText: 'Ex.: garagem do prédio, chave com o porteiro'.tr,
                prefixIcon: const Icon(Icons.vpn_key_outlined),
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextFormField(
              key: _kTelefone,
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'O seu telemóvel'.tr,
                prefixIcon: const Icon(Icons.phone_outlined),
              ),
              validator: (v) => (v == null || v.trim().length < 9)
                  ? 'Escreva o seu telemóvel'.tr
                  : null,
            ),

            const SizedBox(height: Spacing.lg),

            // ── FOTO OPCIONAL ────────────────────────────────────────────────
            _FotoOpcional(
              foto: _clientPhoto,
              onPick: _pickClientPhoto,
              onClear: () => setState(() => _clientPhoto = null),
            ),

            const SizedBox(height: Spacing.lg),

            // ── QUANDO ───────────────────────────────────────────────────────
            _Titulo('Quando'.tr),
            Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.sm,
              children: [
                for (var i = 0; i < _chips.length; i++)
                  ChoiceChip(
                    label: Text(i == 3 && _customWhen != null
                        ? '${_customWhen!.day}/${_customWhen!.month} às '
                            '${_customWhen!.hour.toString().padLeft(2, '0')}:'
                            '${_customWhen!.minute.toString().padLeft(2, '0')}'
                        : _chips[i]),
                    selected: _whenChip == i,
                    onSelected: (_) {
                      if (i == 3) {
                        _pickCustomWhen();
                      } else {
                        setState(() => _whenChip = i);
                      }
                    },
                  ),
              ],
            ),

            const SizedBox(height: Spacing.lg),

            // ── PAGAMENTO ────────────────────────────────────────────────────
            if (_premio != null) ...[
              Container(
                key: const Key('lavagem_premio_checkin'),
                padding: const EdgeInsets.all(Spacing.md),
                decoration: BoxDecoration(
                  color: context.tema.marcaLavada,
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                  border: Border.all(color: context.tema.marca.withValues(alpha: 0.35)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.card_giftcard, color: context.tema.marcaTexto),
                    const SizedBox(width: Spacing.sm),
                    Expanded(
                      child: Text('Tens uma lavagem por fora grátis (prémio do check-in)'.tr,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    Switch(
                      key: const Key('lavagem_premio_usar'),
                      value: _usarPremio,
                      activeThumbColor: context.tema.acao,
                      onChanged: (v) => setState(() => _usarPremio = v),
                    ),
                  ]),
                  Text(
                    _usarPremio
                        ? 'Usar o meu prémio: menos {0}.'.trArgs([eur(_premio!.valorCents / 100.0)])
                        : 'Guardas o prémio para outra vez.'.tr,
                    style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
                  ),
                  if (_usarPremio && widget.serviceType != CarwashServiceType.exterior)
                    Padding(
                      padding: const EdgeInsets.only(top: Spacing.xs),
                      child: Text('O prémio paga a lavagem por fora. Pagas a diferença.'.tr,
                          key: const Key('lavagem_premio_diferenca'),
                          style: TextStyle(fontSize: 14, color: context.tema.textoSecundario)),
                    ),
                ]),
              ),
              const SizedBox(height: Spacing.lg),
            ],
            _Titulo('Pagamento'.tr),
            if (_premioCobreTudo)
              Padding(
                key: const Key('lavagem_premio_cobre_tudo'),
                padding: const EdgeInsets.only(bottom: Spacing.sm),
                child: Text('Não pagas nada: o prémio cobre esta lavagem.'.tr,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.primaryDark)),
              )
            else ...[
            if (_restoSoDinheiro)
              Text('Com o prémio sobra tão pouco que só dá para pagar em dinheiro.'.tr,
                  style: TextStyle(fontSize: 14, color: context.tema.textoSecundario)),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'cash',
              groupValue: _payment,
              onChanged: (v) => setState(() => _payment = v!),
              title: Text('Dinheiro'.tr),
              subtitle: Text('Paga ao lavador na entrega'.tr),
              secondary: const Icon(Icons.payments_outlined),
            ),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'card',
              groupValue: _payment,
              onChanged: store.stripeEnabled && !_restoSoDinheiro
                  ? (v) => setState(() => _payment = v!)
                  : null,
              title: Text('Cartão'.tr),
              subtitle: Text(store.stripeEnabled
                  ? 'Pagamento seguro'.tr
                  : 'Disponível brevemente'),
              secondary: const Icon(Icons.credit_card),
            ),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'mbway',
              groupValue: _payment,
              onChanged: store.stripeEnabled && !_restoSoDinheiro
                  ? (v) => setState(() => _payment = v!)
                  : null,
              title: Text('MB WAY'.tr),
              subtitle: Text(store.stripeEnabled
                  ? 'Recebe um pedido na app MB WAY'.tr
                  : 'Disponível brevemente'),
              secondary: const Icon(Icons.phone_iphone),
            ),
            ],

            if (q != null) ...[
              const SizedBox(height: Spacing.lg),
              Container(
                padding: const EdgeInsets.all(Spacing.lg),
                decoration: BoxDecoration(
                  color: context.tema.marcaLavada,
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                ),
                child: Column(children: [
                  // Prémio do check-in (28/11/2026): o servidor desconta o mesmo valor.
                  if (_descontoPremio > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Spacing.xs),
                      child: Row(children: [
                        Expanded(child: Text('Prémio do check-in'.tr)),
                        Text('- ${eur(_descontoPremio / 100.0)}', key: const Key('lavagem_premio_linha')),
                      ]),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Total a pagar'.tr,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Text(eur(_aPagarCents / 100.0),
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: context.tema.marcaTexto)),
                    ],
                  ),
                ]),
              ),
              const SizedBox(height: Spacing.xs),
              Text('Recolha e entrega incluídas. Sem taxas por cima.'.tr,
                  style: TextStyle(fontSize: 12, color: context.tema.textoSuave)),
            ],
            const SizedBox(height: Spacing.lg),
            FaturaNifDoServico(controller: _faturaNif),
          ],
        ),
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: context.tema.texto,
          ),
        ),
      );
}

/// Foto do carro — OPCIONAL. Convite leve, sem asterisco nem aviso legal.
/// Se o cliente não juntar, o pedido segue igual e não se volta a perguntar.
class _FotoOpcional extends StatelessWidget {
  const _FotoOpcional({
    required this.foto,
    required this.onPick,
    required this.onClear,
  });

  final XFile? foto;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.superficie2,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.photo_camera_outlined,
                  color: context.tema.textoSecundario),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(
                  foto == null
                      ? 'Quer juntar uma foto do carro?'.tr
                      : 'Foto juntada',
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto),
                ),
              ),
              if (foto == null)
                TextButton(onPressed: onPick, child: Text('Juntar'.tr))
              else
                TextButton(onPressed: onClear, child: Text('Remover'.tr)),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            'Se quiser, junte uma foto de como o carro está agora. É rápido e fica tudo claro entre nós desde o início.'.tr,
            style: TextStyle(
                fontSize: 12, color: context.tema.textoSecundario, height: 1.35),
          ),
        ],
      ),
    );
  }
}

/// Matrícula sempre em maiúsculas.
class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    return TextEditingValue(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}
