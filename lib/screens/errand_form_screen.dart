// FAVORES (errand) — Fase 3 UI Cliente
// Wizard 3 passos com rodapé sticky live (quote_order_pricing).
// UX 1–7: cards Normal/Expresso com tempos, paragem 1 linha, placeholder
// "Ex.: Vai à Farmácia Holon…", mensagem amigável forçar >€40, breakdown
// "ver detalhe", disclaimer receita-positiva (G1), resumo final com "~".
// Meta: a avó consegue pedir sem ajuda.
//
// 2026-06-21 — coords REAIS via autocomplete (sem placeholders fixos):
//   • Local do favor → BusinessAutocompleteField (RPC search_businesses)
//   • Entrega / paragem em casa → AddressAutocompleteField (Google)
//   • distância multi-segmento real (casa→favor→entrega) via MapsService
//   • guard de submissão + geocode fallback (texto livre) antes de submeter
//   • 8.4 atalhos de favores · 8.1 foto opcional "do que comprar"
import '../utils/io_compat.dart';

import 'dart:async' show Timer, unawaited;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/safe_image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/bora_tema.dart';
import '../services/limite_dinheiro_service.dart';
import '../services/favor_definicoes.dart';
import '../utils/favor_passos.dart'
    show
        coordenadasDoLocalContinuam,
        kPaletePellets,
        pelletsAcimaDoLimite,
        sacosDePelletsPedidos,
        textoExigeReceita,
        textoPareceFarmacia;
import '../services/maior_18_service.dart';
import '../services/agendar_pedido.dart' show kHorarioFavor, kLojaFavor;
import '../services/agendar_pedido_service.dart';
import '../services/auto_address.dart';
import '../widgets/auto_address_hint.dart';
import '../config/maps_config.dart';
import '../services/location_service.dart';
import '../services/maps_service.dart';
import '../services/order_photo_upload_service.dart';
import '../services/payment_service.dart';
import '../services/place_autocomplete_service.dart';
import '../stores/cart_store.dart';
import '../widgets/address_autocomplete_field.dart';
import '../widgets/agendar_pedido_seletor.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/business_autocomplete_field.dart';
import 'orders_screen.dart';
import 'payment_method_screen.dart';

import '../l10n/tr.dart';
import '../utils/euros.dart';

/// M10 09/11/2026: o texto da janela "Falta a foto da receita" (tem inglês).
const String kFavorFaltaReceitaTexto =
    'Na farmácia o estafeta só consegue comprar o medicamento com a receita. '
    'Tira uma foto ao SMS ou ao guia da receita (com o Número da receita e o '
    'Código de acesso e dispensa) e junta-a ao pedido. Se o estafeta vai buscar '
    'a receita em papel a tua casa, liga a paragem em tua casa e escolhe '
    '"Receita médica".';

/// M10 09/11/2026 (regra 08/10 do livro `livro-areas-favores-paragem-casa`):
/// Favor de farmácia sem a foto da receita não segue para o pagamento — a
/// farmácia só vende com o Número da receita e o Código de acesso e dispensa.
/// Exceção: o estafeta vai buscar a receita em papel a casa da cliente.
bool favorFarmaciaSemReceita({
  required bool pareceFarmacia,
  required bool temFotoReceita,
  required bool vaiBuscarReceitaACasa,
}) =>
    pareceFarmacia && !temFotoReceita && !vaiBuscarReceitaACasa;

enum _ErrandStep { what, where, when }

/// Dados para pré-preenchimento (N3 "Pedir de novo" no histórico).
class ErrandPrefill {
  const ErrandPrefill({
    required this.description,
    required this.location,
    this.hasPurchase = false,
    this.estimatedCents = 0,
    this.speed = 'normal',
    this.homeStop = false,
    this.homeStopReason,
    this.locationLat,
    this.locationLng,
  });

  final String description;
  final String location;
  final bool hasPurchase;
  final int estimatedCents;
  final String speed;
  final bool homeStop;
  final String? homeStopReason;

  /// nota-90 B34 (06/12/2026): coordenadas do local do favor quando já se
  /// sabem (restaurante encontrado pelo Amigo Bora). Valem enquanto o campo
  /// mostrar o texto de [location]; se o cliente o mudar, volta o autocomplete.
  final double? locationLat;
  final double? locationLng;
}

class ErrandFormScreen extends StatefulWidget {
  const ErrandFormScreen({super.key, this.prefill});

  /// N3 — pré-preenche o wizard a partir de um pedido anterior.
  final ErrandPrefill? prefill;

  @override
  State<ErrandFormScreen> createState() => _ErrandFormScreenState();
}

class _ErrandFormScreenState extends State<ErrandFormScreen> {
  _ErrandStep _step = _ErrandStep.what;
  final _descCtrl = TextEditingController();
  final _descFocus = FocusNode();
  final _estimateCtrl = TextEditingController();
  final _errandLocationCtrl = TextEditingController();
  final _dropoffCtrl = TextEditingController();
  final _homeCtrl = TextEditingController();

  bool _hasPurchase = false;
  // FAVOR-ESTAFETA (27/09): a cliente tem de responder Sim/Não à compra —
  // antes o interruptor vinha desligado e o favor "pega pellets" saiu sem
  // compra (estafeta adiantou o dinheiro sem o app saber).
  bool _purchaseAnswered = false;
  bool _homeStop = false;
  // 31/12/2026 (ordem do Danilo): o estafeta NUNCA leva o cartão do cliente —
  // 'cartao' saiu das opções. Quem paga com cartão escolhe "Sim, há compra".
  String _homeStopReason = 'outro'; // receita | dinheiro | outro
  String _speed = 'normal'; // normal | express

  /// 31/12/2026: o cliente tocou em "Agendar" (só no Normal). Sem hora
  /// escolhida não segue para o pagamento, senão o Favor saía para agora.
  bool _agendar = false;

  // Coordenadas REAIS — preenchidas pelo autocomplete ou geocode. NUNCA fixas.
  LatLng? _errandLocation;
  // B1 (20/10): texto da sugestão a que [_errandLocation] pertence. Enquanto
  // o campo mostrar este texto, as coordenadas da sugestão mandam na cotação.
  String? _textoDoLocal;
  LatLng? _dropoff;
  LatLng? _home;

  // Distância real do percurso (soma dos segmentos casa→favor→entrega).
  double _routeDistanceKm = 0;

  // 8.1 — foto opcional do que comprar.
  File? _requestPhotoFile;
  String? _requestPhotoUrl;
  bool _uploadingPhoto = false;

  // Missão maiores-18 (07/10/2026): a descrição pede tabaco ou álcool?
  // Pergunta-se ao servidor (texto_pede_maior_18) com debounce; o aviso é
  // só informativo — a marca do pedido é posta pelo trigger ao criar.
  bool _pedeMaior18 = false;
  Timer? _maior18Timer;
  int _maior18Seq = 0;

  Map<String, dynamic>? _quote;
  bool _quoting = false;
  String? _geoError;

  final _payment = PaymentService();
  late final PlaceAutocompleteService _geocoder;

  static const _maxAdvanceCents = 4000; // €40 — força paragem-casa
  // Limite do dinheiro: uma só fonte (platform_settings.max_cash_amount_cents),
  // a mesma que o servidor usa — ver LimiteDinheiroService (04/10/2026).
  static int get _maxCashCents => LimiteDinheiroService.maxCents;

  @override
  void initState() {
    super.initState();
    // A hora de um Favor deixado a meio não passa para este.
    final hora = AgendarPedidoEstado.instance;
    if (hora.escolhaPara(kLojaFavor)) hora.limpar();
    hora.addListener(_aoMudarHora);
    unawaited(hora.carregarConfig());
    LimiteDinheiroService.carregar();
    // 08/10: custo da paragem e limite do adiantamento vêm do servidor.
    FavorDefinicoes.carregar().then((_) {
      if (mounted) setState(() {});
    });
    _errandLocationCtrl.addListener(_aoMudarLocal);
    _geocoder = createPlaceAutocompleteService(googleApiKey);
    final p = widget.prefill;
    if (p != null) {
      _descCtrl.text = p.description;
      _errandLocationCtrl.text = p.location;
      if (p.locationLat != null && p.locationLng != null && p.location.trim().isNotEmpty) {
        _errandLocation = LatLng(p.locationLat!, p.locationLng!);
        _textoDoLocal = p.location.trim();
      }
      _hasPurchase = p.hasPurchase;
      _purchaseAnswered = true;
      if (p.estimatedCents > 0) {
        _estimateCtrl.text = (p.estimatedCents / 100).toStringAsFixed(2);
      }
      _speed = p.speed;
      _homeStop = p.homeStop;
      // Pedidos antigos podem trazer 'cartao': já não existe.
      if (p.homeStopReason != null && p.homeStopReason != 'cartao') {
        _homeStopReason = p.homeStopReason!;
      }
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _preencherMoradaSozinho());
  }

  bool _autoLocating = false;

  /// Favor de farmácia/medicamento/receita (descrição ou local) — mostra a
  /// ajuda da receita e o aviso de foto em falta (08/10/2026).
  bool get _pareceFarmacia =>
      textoPareceFarmacia(_descCtrl.text) ||
      textoPareceFarmacia(_errandLocationCtrl.text);
  bool _farmaciaVista = false;

  void _aoMudarLocal() {
    final agora = _pareceFarmacia;
    if (agora != _farmaciaVista && mounted) {
      setState(() => _farmaciaVista = agora);
    }
  }

  /// Ao ligar a paragem em casa, a casa é por defeito a morada de entrega
  /// (texto + coordenadas), e a cliente pode mudá-la. Pedido 74dd4ecc: a
  /// paragem chegou ao servidor sem morada e o estafeta saltou o passo 1.
  void _preencherCasaComEntrega() {
    if (_homeCtrl.text.trim().isNotEmpty) return;
    final entrega = _dropoffCtrl.text.trim();
    if (entrega.isEmpty) return;
    _homeCtrl.text = entrega;
    _home = _dropoff;
  }

  /// Morada de entrega preenchida sozinha ao abrir (padrão da app do motorista).
  /// REGRA DE 24/08: nunca trava — falhar deixa o campo vazio e escrevível.
  Future<void> _preencherMoradaSozinho() async {
    if (!mounted || _dropoffCtrl.text.trim().isNotEmpty) return;
    setState(() => _autoLocating = true);
    final s = await AutoAddress.descobrir();
    if (!mounted) return;
    setState(() {
      _autoLocating = false;
      if (s != null && _dropoffCtrl.text.trim().isEmpty) {
        _dropoffCtrl.text = s.morada;
      }
    });
  }


  void _aoMudarHora() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AgendarPedidoEstado.instance.removeListener(_aoMudarHora);
    _maior18Timer?.cancel();
    _errandLocationCtrl.removeListener(_aoMudarLocal);
    _descCtrl.dispose();
    _descFocus.dispose();
    _estimateCtrl.dispose();
    _errandLocationCtrl.dispose();
    _dropoffCtrl.dispose();
    _homeCtrl.dispose();
    _geocoder.dispose();
    super.dispose();
  }

  int get _estimatedCents {
    final raw = _estimateCtrl.text.trim().replaceAll(',', '.');
    final v = double.tryParse(raw) ?? 0;
    return (v * 100).round();
  }

  bool get _forcedHomeStopByEstimate =>
      _hasPurchase && _estimatedCents > _maxAdvanceCents;

  bool get _homeActive => _homeStop || _forcedHomeStopByEstimate;

  // ── Distância multi-segmento + quote ────────────────────────────────────
  Future<void> _computeRouteDistance() async {
    final favor = _errandLocation;
    final drop = _dropoff;
    if (favor == null || drop == null) {
      _routeDistanceKm = 0;
      return;
    }
    final legs = <List<LatLng>>[];
    if (_homeActive && _home != null) {
      legs.add([_home!, favor]); // casa → local do favor
    }
    legs.add([favor, drop]); // local do favor → entrega
    double total = 0;
    for (final leg in legs) {
      final km = await MapsService.getDistanceKm(leg[0], leg[1]) ??
          const Distance().as(LengthUnit.Kilometer, leg[0], leg[1]);
      total += km;
    }
    _routeDistanceKm = total;
  }

  Future<void> _refreshQuote() async {
    if (_errandLocation == null || _dropoff == null || _routeDistanceKm <= 0) {
      setState(() => _quote = null);
      return;
    }
    setState(() => _quoting = true);
    final input = <String, dynamic>{
      'service_type': 'errand',
      'distance_km': _routeDistanceKm,
      'errand_speed': _speed,
      'errand_home_stop': _homeActive,
      'errand_home_stop_reason': _homeActive ? _homeStopReason : null,
      'errand_has_purchase': _hasPurchase,
      'errand_estimated_purchase_cents': _estimatedCents,
      'errand_location_lat': _errandLocation!.latitude,
      'errand_location_lng': _errandLocation!.longitude,
      'dropoff_lat': _dropoff!.latitude,
      'dropoff_lng': _dropoff!.longitude,
      if (_homeActive && _home != null) ...{
        'pickup_lat': _home!.latitude,
        'pickup_lng': _home!.longitude,
      },
    };
    final q = await _payment.quoteOrder(input);
    if (!mounted) return;
    setState(() {
      _quote = q;
      _quoting = false;
    });
  }

  Future<void> _recomputeDistanceAndQuote() async {
    await _computeRouteDistance();
    await _refreshQuote();
  }

  /// Passo 1 — só o estimado/compra afeta o quote (distância inalterada).
  /// setState garante que o footer re-avalia `_canProceed()` a cada tecla
  /// (descrição / valor estimado), sem depender de mexer no toggle.
  void _onWhatChanged() {
    setState(() {
      if (_forcedHomeStopByEstimate && !_homeStop) {
        _homeStop = true;
        _homeStopReason = 'dinheiro';
        _preencherCasaComEntrega();
      }
      _farmaciaVista = _pareceFarmacia;
    });
    _agendarMaior18();
    if (_errandLocation != null && _dropoff != null) _refreshQuote();
  }

  void _agendarMaior18() {
    _maior18Timer?.cancel();
    final texto = _descCtrl.text.trim();
    if (texto.isEmpty) {
      if (_pedeMaior18) setState(() => _pedeMaior18 = false);
      return;
    }
    _maior18Timer = Timer(const Duration(milliseconds: 600), _verificarMaior18);
  }

  Future<void> _verificarMaior18() async {
    final seq = ++_maior18Seq;
    final texto = _descCtrl.text.trim();
    final pede = await Maior18Service.textoPedeMaior18(texto);
    if (!mounted || seq != _maior18Seq) return;
    if (pede != _pedeMaior18) setState(() => _pedeMaior18 = pede);
  }

  // ── Coords (autocomplete) ───────────────────────────────────────────────
  void _onErrandLocationSelected(String name, LatLng coords) {
    setState(() {
      _errandLocation = coords;
      _textoDoLocal = name.trim();
      _geoError = null;
    });
    _recomputeDistanceAndQuote();
  }

  /// O cliente mexeu no texto do "Local do favor". B1 (20/10): um eco com o
  /// mesmo texto da sugestão (teclado/IME a seguir à seleção) já não deita
  /// fora as coordenadas certas; só um texto diferente o faz, e aí o local é
  /// procurado de novo. O setState acontece sempre, para o "Próximo" acordar
  /// com a morada escrita à mão.
  void _onErrandLocationTyped(String texto) {
    if (coordenadasDoLocalContinuam(_textoDoLocal, texto)) return;
    setState(() {
      _errandLocation = null;
      _textoDoLocal = null;
    });
  }

  void _onDropoffSelected(String address, LatLng? coords) {
    if (coords == null) return;
    setState(() {
      _dropoff = coords;
      _geoError = null;
    });
    _recomputeDistanceAndQuote();
  }

  void _onHomeSelected(String address, LatLng? coords) {
    if (coords == null) return;
    setState(() {
      _home = coords;
      _geoError = null;
    });
    _recomputeDistanceAndQuote();
  }

  Future<void> _useMyLocationForHome() async {
    final loc = await LocationService.getCurrentLocation();
    if (!mounted) return;
    if (loc == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Não consegui obter a tua localização. Ativa o GPS ou escreve a morada.'.tr),
      ));
      return;
    }
    setState(() {
      _home = loc;
      _homeCtrl.text = 'A obter morada…'.tr;
      _geoError = null;
    });
    final addr = await LocationService.reverseGeocode(loc, googleApiKey);
    if (!mounted) return;
    setState(() => _homeCtrl.text = addr ?? 'A minha localização atual');
    _recomputeDistanceAndQuote();
  }

  // ── Geocode fallback (texto livre) — guard de submissão ─────────────────
  Future<bool> _ensureCoords() async {
    setState(() => _geoError = null);
    if (_errandLocation == null) {
      final c = await _geocodeOrNull(_errandLocationCtrl.text);
      if (c == null) return _failGeo('o local do favor'.tr);
      _errandLocation = c;
    }
    if (_dropoff == null) {
      final c = await _geocodeOrNull(_dropoffCtrl.text);
      if (c == null) return _failGeo('a morada de entrega'.tr);
      _dropoff = c;
    }
    if (_homeActive && _home == null) {
      final c = await _geocodeOrNull(_homeCtrl.text);
      if (c == null) return _failGeo('a morada da paragem em casa'.tr);
      _home = c;
    }
    return true;
  }

  Future<LatLng?> _geocodeOrNull(String text) async {
    final t = text.trim();
    if (t.isEmpty) return null;
    try {
      // Revisão B, ronda 1: a mesma procura da morada escrita do TVDE (melhor
      // na Guarda + conferida com a sugestão quando fica longe do centro),
      // nunca o 1.º resultado cru — era por aqui que os 11 km podiam voltar.
      return (await _geocoder.procurarMoradaEscrita(t))?.coords;
    } catch (_) {
      return null;
    }
  }

  bool _failGeo(String what) {
    if (mounted) {
      setState(() => _geoError =
          'Não consegui localizar {0}. Escolhe uma sugestão da lista ou acrescenta a cidade (ex.: Guarda).'
              .trArgs([what]));
    }
    return false;
  }

  // ── 8.1 Foto opcional ───────────────────────────────────────────────────
  Future<void> _pickRequestPhoto() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (_) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text('Tirar foto'.tr),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text('Escolher da galeria'.tr),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (src == null || !mounted) return;
    final x = await SafeImagePicker.pickImage(
        source: src, imageQuality: 70, maxWidth: 1200);
    if (x == null || !mounted) return;
    final file = File(x.path);
    setState(() {
      _requestPhotoFile = file;
      _uploadingPhoto = true;
    });
    try {
      final url = await OrderPhotoUploadService.uploadOrderPhoto(
        photoFile: file,
        pathPrefix: 'errand_request',
      );
      if (!mounted) return;
      setState(() {
        _requestPhotoUrl = url;
        _uploadingPhoto = false;
      });
    } catch (e) {
      debugPrint('[ErrandForm] upload foto falhou: $e');
      if (!mounted) return;
      setState(() {
        _uploadingPhoto = false;
        _requestPhotoFile = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Não foi possível enviar a foto. Tenta outra vez.'.tr)),
      );
    }
  }

  void _removeRequestPhoto() {
    setState(() {
      _requestPhotoFile = null;
      _requestPhotoUrl = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: Text('Pedir um favor'.tr),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
      ),
      body: SafeArea(
        child: Column(
          children: [
            _StepHeader(current: _step),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _stepBody(),
              ),
            ),
            _PriceFooter(
              quote: _quote,
              loading: _quoting,
              estimateApprox: _hasPurchase,
              onNext: _canProceed() ? _next : null,
              onBack: _step == _ErrandStep.what ? null : _back,
              nextLabel: _step == _ErrandStep.when
                  ? 'Continuar para pagamento'.tr
                  : 'Próximo',
            ),
          ],
        ),
      ),
    );
  }

  bool _canProceed() {
    switch (_step) {
      case _ErrandStep.what:
        return _descCtrl.text.trim().isNotEmpty &&
            // B1b (20/10): máximo de sacos de pellets por Favor (painel).
            !pelletsAcimaDoLimite(_descCtrl.text,
                max: FavorDefinicoes.pelletsMaxSacos) &&
            _purchaseAnswered &&
            (!_hasPurchase || _estimatedCents > 0) &&
            !_uploadingPhoto;
      case _ErrandStep.where:
        // Texto livre permitido — geocodificado em _next. Exige texto em cada
        // campo obrigatório (e na paragem em casa, se ativa).
        final favorOk = _errandLocation != null ||
            _errandLocationCtrl.text.trim().isNotEmpty;
        final dropOk =
            _dropoff != null || _dropoffCtrl.text.trim().isNotEmpty;
        final homeOk = !_homeActive ||
            _home != null ||
            _homeCtrl.text.trim().isNotEmpty;
        return favorOk && dropOk && homeOk;
      case _ErrandStep.when:
        return _quote != null &&
            !_quoting &&
            !_aAbrirPagamento &&
            !(_agendar && !AgendarPedidoEstado.instance.escolhaPara(kLojaFavor));
    }
  }

  /// [Favor duplicado · 03/10 · c20f61b8/1a2c3afe] Trava PRÓPRIA do botão
  /// "Continuar para pagamento": fica true do 1.º toque até o ecrã de
  /// pagamento fechar. Antes, depois de pagar, a app voltava a este formulário
  /// com tudo preenchido e o botão ativo — um 2.º toque criava outro Favor.
  bool _aAbrirPagamento = false;

  void _next() {
    if (_step == _ErrandStep.what) {
      setState(() => _step = _ErrandStep.where);
    } else if (_step == _ErrandStep.where) {
      _advanceFromWhere();
    } else {
      _goToCheckout();
    }
  }

  Future<void> _advanceFromWhere() async {
    final ok = await _ensureCoords();
    if (!ok || !mounted) return;
    await _recomputeDistanceAndQuote();
    if (!mounted) return;
    setState(() => _step = _ErrandStep.when);
  }

  void _back() {
    if (_step == _ErrandStep.where) {
      setState(() => _step = _ErrandStep.what);
    } else if (_step == _ErrandStep.when) {
      setState(() {
        _step = _ErrandStep.where;
        // "Agendar" sem hora escolhida: ao voltar, o seletor abre em "agora".
        _agendar = AgendarPedidoEstado.instance.escolhaPara(kLojaFavor);
      });
    }
  }

  Future<void> _goToCheckout() async {
    if (_aAbrirPagamento) return;
    setState(() => _aAbrirPagamento = true);
    try {
      await _goToCheckoutInner();
    } finally {
      if (mounted) setState(() => _aAbrirPagamento = false);
    }
  }

  Future<void> _goToCheckoutInner() async {
    final quote = _quote;
    if (quote == null) return;
    // Defensivo: coords já resolvidas no passo where→when, mas nunca submeter
    // sem coords reais.
    if (_errandLocation == null || _dropoff == null || (_homeActive && _home == null)) {
      final ok = await _ensureCoords();
      if (!ok || !mounted) return;
    }
    // B1b (20/10): o limite dos pellets vale também à saída — a descrição
    // pode ter mudado (pedido anterior, atalho) depois do passo 1.
    if (pelletsAcimaDoLimite(_descCtrl.text,
        max: FavorDefinicoes.pelletsMaxSacos)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Pellets: máximo {0} sacos por Favor. Pede o resto noutro Favor.'
              .trArgs(['${FavorDefinicoes.pelletsMaxSacos}']))));
      setState(() => _step = _ErrandStep.what);
      return;
    }
    // D4: cash > €40 com compra adiantada sem paragem-dinheiro = forçar paragem.
    final customerCents =
        ((quote['customer_total'] as num?)?.toDouble() ?? 0) * 100;
    if (_hasPurchase &&
        !(_homeStop && _homeStopReason == 'dinheiro') &&
        customerCents > _maxCashCents) {
      _showFriendlyCashDialog();
      return;
    }
    // Parte 3 (rodada 2) — motivo dinheiro exige valor a pegar em casa (> €0):
    // sem isto o estafeta ia sem saber quanto levar (bug do talão b7867337).
    if (_homeActive && _homeStopReason == 'dinheiro' && _estimatedCents <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Diz quanto dinheiro o estafeta leva de tua casa (valor acima de €0).'.tr)));
      return;
    }
    // M10 09/11/2026 (regra 08/10 do livro): na farmácia o Favor só segue com
    // a foto da receita (antes era só um aviso). Exceção: o estafeta vai
    // buscar a receita em papel a casa (paragem em casa, motivo "receita").
    if (favorFarmaciaSemReceita(
      // Revisão M10: só Favores COM compra e com texto de farmácia a sério
      // (levar uma receita ao pai ou "receita de bolo" não pedem foto).
      pareceFarmacia: _hasPurchase &&
          (textoExigeReceita(_descCtrl.text) ||
              textoExigeReceita(_errandLocationCtrl.text)),
      temFotoReceita: (_requestPhotoUrl ?? '').isNotEmpty,
      vaiBuscarReceitaACasa: _homeActive && _homeStopReason == 'receita',
    )) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('favor_falta_receita'),
          title: Text('Falta a foto da receita'.tr),
          content: Text(kFavorFaltaReceitaTexto.tr),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Juntar foto da receita'.tr),
            ),
          ],
        ),
      );
      if (!mounted) return;
      setState(() => _step = _ErrandStep.what);
      return;
    }
    final cart = context.read<CartStore>();
    cart.configureErrandSession(
      description: _descCtrl.text.trim(),
      location: _errandLocationCtrl.text.trim(),
      locationCoords: _errandLocation!,
      dropoff: _dropoff!,
      home: _homeActive ? _home : null,
      // Parte 3 (rodada 2) — a morada da paragem em casa (antes geocodificada e
      // DEITADA FORA), o dinheiro a pegar (motivo dinheiro = orçamento levado em
      // cash) e a perna de volta (pagar conta → devolver troco/comprovativo).
      homeStopAddress: _homeActive ? _homeCtrl.text.trim() : null,
      homeStopReason: _homeActive ? _homeStopReason : null,
      homeStopCashCents:
          (_homeActive && _homeStopReason == 'dinheiro') ? _estimatedCents : null,
      returnLeg: _homeActive && _homeStopReason == 'dinheiro',
      speed: _speed,
      hasPurchase: _hasPurchase,
      estimatedCents: _estimatedCents,
      quote: quote,
      distanceKm: _routeDistanceKm,
      dropoffStreet: _dropoffCtrl.text.trim(),
      requestPhotoUrl: _requestPhotoUrl,
    );
    if (!mounted) return;
    final confirmed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const PaymentMethodScreen()),
    );
    // Pedido criado: sai do formulário (como o carrinho), para não ficar à
    // mão um segundo "Continuar para pagamento" com tudo preenchido.
    if (confirmed == true && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const OrdersScreen()),
      );
    }
  }

  void _showFriendlyCashDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        // 16/11/2026: o limite vem do servidor (era "€40" escrito à mão).
        title: Text('Compra acima de {0}'.trArgs([LimiteDinheiroService.maxTexto])),
        content: Text(
            'Pagamento em dinheiro só até {0}. Como a compra passa esse valor, eu passo primeiro em tua casa para levantar o dinheiro. Fica mais seguro para os dois 🙂\n\nVais pagar mais €2 pela paragem.'
                .trArgs([LimiteDinheiroService.maxTexto])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Voltar a escolher'.tr),
          ),
          ElevatedButton(
            onPressed: () {
              setState(() {
                _homeStop = true;
                _homeStopReason = 'dinheiro';
              });
              Navigator.pop(context);
              _recomputeDistanceAndQuote();
            },
            child: Text('Ativar paragem em casa'.tr),
          ),
        ],
      ),
    );
  }

  Widget _stepBody() {
    switch (_step) {
      case _ErrandStep.what:
        return _StepWhat(
          descCtrl: _descCtrl,
          descFocus: _descFocus,
          estimateCtrl: _estimateCtrl,
          hasPurchase: _hasPurchase,
          purchaseAnswered: _purchaseAnswered,
          requestPhotoFile: _requestPhotoFile,
          uploadingPhoto: _uploadingPhoto,
          onShortcut: (text) {
            setState(() {
              _descCtrl.text = text;
              _descCtrl.selection =
                  TextSelection.collapsed(offset: text.length);
            });
            _descFocus.requestFocus();
          },
          onPickPhoto: _pickRequestPhoto,
          onRemovePhoto: _removeRequestPhoto,
          onHasPurchaseChanged: (v) {
            setState(() {
              _hasPurchase = v;
              _purchaseAnswered = true;
            });
            _onWhatChanged();
          },
          onChanged: _onWhatChanged,
          sacosPellets: sacosDePelletsPedidos(_descCtrl.text),
          pedeMaior18: _pedeMaior18,
          ajudaFarmacia: _pareceFarmacia,
        );
      case _ErrandStep.where:
        return _StepWhere(
              autoLocating: _autoLocating,
          errandLocationCtrl: _errandLocationCtrl,
          dropoffCtrl: _dropoffCtrl,
          homeCtrl: _homeCtrl,
          homeStop: _homeActive,
          forced: _forcedHomeStopByEstimate,
          homeStopReason: _homeStopReason,
          homeConfirmed: _home != null,
          geoError: _geoError,
          onHomeStopChanged: (v) {
            if (_forcedHomeStopByEstimate) return;
            setState(() {
              _homeStop = v;
              if (v) _preencherCasaComEntrega();
            });
            _recomputeDistanceAndQuote();
          },
          onReasonChanged: (r) {
            setState(() => _homeStopReason = r);
            _refreshQuote();
          },
          onErrandLocationSelected: _onErrandLocationSelected,
          onErrandLocationCleared: _onErrandLocationTyped,
          onDropoffSelected: _onDropoffSelected,
          onDropoffCleared: () {
            if (_dropoff != null) setState(() => _dropoff = null);
          },
          onHomeSelected: _onHomeSelected,
          onHomeCleared: () {
            if (_home != null) setState(() => _home = null);
          },
          onUseMyLocationForHome: _useMyLocationForHome,
          ajudaFarmacia: _pareceFarmacia,
        );
      case _ErrandStep.when:
        return _StepWhen(
          speed: _speed,
          quote: _quote,
          hasPurchase: _hasPurchase,
          homeStop: _homeActive,
          estimateCents: _estimatedCents,
          onAgendarChanged: (v) => setState(() => _agendar = v),
          onSpeedChanged: (s) {
            setState(() {
              _speed = s;
              // O Expresso vai logo: não leva hora marcada.
              if (s == 'express') _agendar = false;
            });
            if (s == 'express') AgendarPedidoEstado.instance.limpar();
            _refreshQuote();
          },
        );
    }
  }
}

// ── B1b (20/10): limite dos pellets ────────────────────────────────────────
/// Aparece quando a descrição fala de pellets. Dentro do limite é só a
/// regra; acima dele fica vermelho e o "Próximo" não deixa seguir.
class _AvisoPellets extends StatelessWidget {
  const _AvisoPellets({required this.sacos, required this.max});

  final int sacos;

  /// Máximo de sacos (platform_settings.favor_pellets_max_sacos; recurso 2).
  final int max;

  @override
  Widget build(BuildContext context) {
    final acima = sacos > max;
    final texto = acima
        ? 'Pellets: máximo {0} sacos por Favor. Pede o resto noutro Favor.'
            .trArgs(['$max'])
        : 'Pellets: máximo {0} sacos por Favor.'.trArgs(['$max']);
    // Uma palete não tem número de sacos que se mostre.
    final pediste = acima && sacos < kPaletePellets
        ? ' ${'Pediste {0} sacos.'.trArgs(['$sacos'])}'
        : '';
    return Container(
      key: const ValueKey('aviso-pellets'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: acima ? context.tema.erro.withValues(alpha: 0.08) : context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: acima ? context.tema.erro : context.tema.divisor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(acima ? Icons.error_outline : Icons.info_outline,
              size: 18,
              color: acima ? context.tema.erro : context.tema.textoSecundario),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$texto$pediste',
              style: TextStyle(
                  fontSize: 13,
                  color: acima ? context.tema.erro : context.tema.texto),
            ),
          ),
        ],
      ),
    );
  }
}

// ── PASSO 1: O QUÊ ────────────────────────────────────────────────────────
class _StepWhat extends StatelessWidget {
  const _StepWhat({
    required this.descCtrl,
    required this.descFocus,
    required this.estimateCtrl,
    required this.hasPurchase,
    required this.purchaseAnswered,
    required this.requestPhotoFile,
    required this.uploadingPhoto,
    required this.onShortcut,
    required this.onPickPhoto,
    required this.onRemovePhoto,
    required this.onHasPurchaseChanged,
    required this.onChanged,
    this.sacosPellets,
    this.pedeMaior18 = false,
    this.ajudaFarmacia = false,
  });

  final TextEditingController descCtrl;
  final FocusNode descFocus;
  final TextEditingController estimateCtrl;
  final bool hasPurchase;
  final bool purchaseAnswered;
  final File? requestPhotoFile;
  final bool uploadingPhoto;
  final ValueChanged<String> onShortcut;
  final VoidCallback onPickPhoto;
  final VoidCallback onRemovePhoto;
  final ValueChanged<bool> onHasPurchaseChanged;
  final VoidCallback onChanged;

  /// B1b (20/10): sacos de pellets que a descrição pede (null = não fala de
  /// pellets; 0 = sem quantidade). Acima do máximo o "Próximo" fica desligado.
  final int? sacosPellets;

  /// Missão maiores-18: a descrição fala de tabaco/álcool (servidor).
  final bool pedeMaior18;

  /// O favor é de farmácia/medicamento/receita → cartão de ajuda.
  final bool ajudaFarmacia;

  static const _shortcuts = <(String, IconData, String)>[
    ('Farmácia', Icons.local_pharmacy_outlined, 'Vai à farmácia e compra '),
    (
      'Levantar encomenda',
      Icons.inventory_2_outlined,
      'Levanta a minha encomenda em '
    ),
    ('Pagar conta', Icons.receipt_long_outlined, 'Vai pagar esta conta: '),
    (
      'Buscar/entregar chaves',
      Icons.vpn_key_outlined,
      'Vai buscar/entregar as chaves em '
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('O que precisas?'.tr,
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        // 8.4 — atalhos de favores comuns (pré-preenchem a descrição).
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _shortcuts
              .map((s) => ActionChip(
                    avatar: Icon(s.$2, size: 18),
                    label: Text(s.$1),
                    onPressed: () => onShortcut(s.$3),
                  ))
              .toList(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: descCtrl,
          focusNode: descFocus,
          maxLines: 4,
          maxLength: 500,
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText:
                'Ex.: Vai à Farmácia Holon na Sé e compra Ben-u-ron 1g'.tr,
            labelText: 'Descreve o favor'.tr,
          ),
        ),
        if (sacosPellets != null) ...[
          _AvisoPellets(
              sacos: sacosPellets!, max: FavorDefinicoes.pelletsMaxSacos),
          const SizedBox(height: 8),
        ],
        if (pedeMaior18) ...[
          const Maior18Aviso(),
          const SizedBox(height: 8),
        ],
        if (ajudaFarmacia) ...[
          const _AjudaFarmacia(),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        // 8.1 — foto opcional do que comprar.
        _RequestPhoto(
          file: requestPhotoFile,
          uploading: uploadingPhoto,
          onPick: onPickPhoto,
          onRemove: onRemovePhoto,
        ),
        const SizedBox(height: 16),
        // G5 — disclaimer + receita positiva (G1)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.tema.marcaLavada,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            border: Border.all(color: context.tema.divisor),
          ),
          child: Text(
            // 08/10: a receita não obriga a passar em casa — basta a foto.
            'Não é permitido pedir itens ilegais ou armas.\nMedicamento com receita? Junta uma foto da receita — não é preciso o estafeta passar em tua casa.'.tr,
            style: const TextStyle(fontSize: 13),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'O estafeta tem de comprar alguma coisa?'.tr,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Ex.: comprar algo na loja — o estafeta adianta e tu pagas o talão.'.tr,
          style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
        ),
        const SizedBox(height: 4),
        Text(
          'Se for preciso pagar alguma coisa (ex.: botija de gás), escolhe Sim e pagas na app. O estafeta nunca leva o teu cartão.'
              .tr,
          key: const ValueKey('favor-nunca-leva-cartao'),
          style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text('Sim, há compra'.tr),
              selected: purchaseAnswered && hasPurchase,
              onSelected: (_) => onHasPurchaseChanged(true),
            ),
            ChoiceChip(
              label: Text('Não, só um recado'.tr),
              selected: purchaseAnswered && !hasPurchase,
              onSelected: (_) => onHasPurchaseChanged(false),
            ),
          ],
        ),
        if (hasPurchase) ...[
          const SizedBox(height: 8),
          TextField(
            controller: estimateCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Valor estimado da compra'.tr,
              hintText: 'Ex.: 15'.tr,
              prefixText: '€ ',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'É só uma estimativa — pagas o valor exato do talão.'.tr,
            style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
          ),
        ],
      ],
    );
  }
}

class _RequestPhoto extends StatelessWidget {
  const _RequestPhoto({
    required this.file,
    required this.uploading,
    required this.onPick,
    required this.onRemove,
  });

  final File? file;
  final bool uploading;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    if (file == null) {
      return OutlinedButton.icon(
        onPressed: uploading ? null : onPick,
        icon: const Icon(Icons.photo_camera_outlined),
        label: Text('Adicionar foto do que comprar (opcional)'.tr),
      );
    }
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image(
              image: boraLocalImage(file!.path),
              width: 64,
              height: 64,
              fit: BoxFit.cover),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            uploading ? 'A enviar foto…' : 'Foto adicionada ✓',
            style: TextStyle(color: context.tema.textoSecundario),
          ),
        ),
        if (uploading)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else ...[
          TextButton(onPressed: onPick, child: Text('Trocar'.tr)),
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.close),
            tooltip: 'Remover foto'.tr,
          ),
        ],
      ],
    );
  }
}

// ── PASSO 2: ONDE ─────────────────────────────────────────────────────────
class _StepWhere extends StatelessWidget {
  const _StepWhere({
    required this.autoLocating,
    required this.errandLocationCtrl,
    required this.dropoffCtrl,
    required this.homeCtrl,
    required this.homeStop,
    required this.forced,
    required this.homeStopReason,
    required this.homeConfirmed,
    required this.geoError,
    required this.onHomeStopChanged,
    required this.onReasonChanged,
    required this.onErrandLocationSelected,
    required this.onErrandLocationCleared,
    required this.onDropoffSelected,
    required this.onDropoffCleared,
    required this.onHomeSelected,
    required this.onHomeCleared,
    required this.onUseMyLocationForHome,
    this.ajudaFarmacia = false,
  });

  final bool autoLocating;
  final TextEditingController errandLocationCtrl;
  final TextEditingController dropoffCtrl;
  final TextEditingController homeCtrl;
  final bool homeStop;
  final bool forced;
  final String homeStopReason;
  final bool homeConfirmed;
  final String? geoError;
  final ValueChanged<bool> onHomeStopChanged;
  final ValueChanged<String> onReasonChanged;
  final void Function(String, LatLng) onErrandLocationSelected;
  final ValueChanged<String> onErrandLocationCleared;
  final void Function(String, LatLng?) onDropoffSelected;
  final VoidCallback onDropoffCleared;
  final void Function(String, LatLng?) onHomeSelected;
  final VoidCallback onHomeCleared;
  final VoidCallback onUseMyLocationForHome;
  final bool ajudaFarmacia;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Onde é o favor?'.tr,
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        BusinessAutocompleteField(
          controller: errandLocationCtrl,
          labelText: 'Local do favor'.tr,
          hintText: 'Ex.: Farmácia Holon ou uma morada'.tr,
          prefixIcon: const Icon(Icons.place_outlined),
          includeAddresses: true,
          onSelected: onErrandLocationSelected,
          onChanged: onErrandLocationCleared,
        ),
        const SizedBox(height: 12),
        AddressAutocompleteField(
          controller: dropoffCtrl,
          labelText: 'Onde entregar'.tr,
          prefixIcon: const Icon(Icons.home_outlined),
          // Sem coordenadas o passo seguinte barra: "Usar esta morada" procura
          // no mapa e, se não achar, avisa aqui (não deixa seguir às cegas).
          exigirCoordenadas: true,
          onSelected: onDropoffSelected,
          onChanged: (_) => onDropoffCleared(),
        ),
        AutoAddressHint(visible: autoLocating),
        if (ajudaFarmacia) ...[
          const SizedBox(height: 12),
          const _AjudaFarmacia(),
        ],
        const SizedBox(height: 20),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(forced
              ? 'Paragem em tua casa (obrigatória)'.tr
              : 'Precisas que eu passe primeiro em tua casa?'),
          subtitle: Text(forced
              ? 'Como a compra é mais de €40, passo em tua casa para levantar o dinheiro. +€2.'.tr
              : '(buscar receita, dinheiro ou outra coisa) — +€2'),
          value: homeStop,
          onChanged: forced ? null : onHomeStopChanged,
        ),
        if (!forced)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Só é preciso se o estafeta tiver de ir buscar alguma coisa a tua casa (objeto, papel, dinheiro acima de {0}). Custa mais {1}.'
                  .trArgs([
                FavorDefinicoes.adiantamentoMaxTexto,
                FavorDefinicoes.paragemCasaTexto,
              ]),
              style: TextStyle(
                  fontSize: 12, color: context.tema.textoSecundario),
            ),
          ),
        if (homeStop) ...[
          const SizedBox(height: 8),
          Text('Motivo:'.tr, style: TextStyle(color: context.tema.textoSecundario)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: const ['receita', 'dinheiro', 'outro']
                .map((r) => ChoiceChip(
                      label: Text(_reasonLabel(r)),
                      selected: homeStopReason == r,
                      onSelected: (_) => onReasonChanged(r),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
          AddressAutocompleteField(
            controller: homeCtrl,
            labelText: 'Morada da paragem em casa'.tr,
            prefixIcon: const Icon(Icons.house_outlined),
            exigirCoordenadas: true,
            onSelected: onHomeSelected,
            onChanged: (_) => onHomeCleared(),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: onUseMyLocationForHome,
            icon: const Icon(Icons.my_location, size: 18),
            label: Text('Usar a minha localização atual'.tr),
          ),
          if (homeConfirmed)
            Row(
              children: [
                Icon(Icons.check_circle,
                    color: context.tema.marcaTexto, size: 18),
                const SizedBox(width: 6),
                Text('Morada da paragem definida'.tr,
                    style: TextStyle(
                        fontSize: 12, color: context.tema.textoSecundario)),
              ],
            ),
        ],
        if (geoError != null) ...[
          const SizedBox(height: 12),
          Text(geoError!, style: TextStyle(color: context.tema.erro)),
        ],
      ],
    );
  }

  static String _reasonLabel(String r) {
    switch (r) {
      case 'receita':
        return 'Receita médica'.tr;
      case 'dinheiro':
        return 'Dinheiro'.tr;
      default:
        return 'Outro'.tr;
    }
  }
}

// ── PASSO 3: QUANDO + PAGAR ───────────────────────────────────────────────
class _StepWhen extends StatelessWidget {
  const _StepWhen({
    required this.speed,
    required this.quote,
    required this.hasPurchase,
    required this.homeStop,
    required this.estimateCents,
    required this.onSpeedChanged,
    required this.onAgendarChanged,
  });

  final String speed;
  final Map<String, dynamic>? quote;
  final bool hasPurchase;
  final bool homeStop;
  final int estimateCents;
  final ValueChanged<String> onSpeedChanged;
  final ValueChanged<bool> onAgendarChanged;

  @override
  Widget build(BuildContext context) {
    final q = quote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Quando precisas?'.tr,
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _SpeedCard(
          title: '🕐  Normal'.tr,
          subtitle: 'Até 3 horas'.tr,
          price: '€6',
          tagline: 'Escolhe Normal se não tens pressa.'.tr,
          selected: speed == 'normal',
          onTap: () => onSpeedChanged('normal'),
        ),
        const SizedBox(height: 10),
        _SpeedCard(
          title: '⚡  Expresso'.tr,
          subtitle: '45 a 60 minutos'.tr,
          price: '€10',
          tagline: 'Vai logo. Custa um pouco mais.'.tr,
          selected: speed == 'express',
          onTap: () => onSpeedChanged('express'),
        ),
        // 31/12/2026 (ordem do Danilo): "Entregar agora" ou "Agendar". Agendado,
        // o servidor só chama o estafeta perto da hora marcada.
        if (speed == 'normal') ...[
          const SizedBox(height: 10),
          AgendarPedidoSeletor(
            key: const Key('agendar-favor'),
            restaurantId: kLojaFavor,
            horas: kHorarioFavor,
            lojaFechadaAgora: false,
            aoMudarModo: onAgendarChanged,
          ),
        ],
        const SizedBox(height: 24),
        if (q != null) _Breakdown(quote: q, hasPurchase: hasPurchase),
        // [08/11/2026 · m1-dinheiro-favores] Favor com compra: se o preço na
        // loja passar do combinado, o estafeta pede aprovação na app.
        if (hasPurchase) ...[
          const SizedBox(height: 12),
          const _AvisoAprovacaoPreco(),
        ],
      ],
    );
  }
}

/// Aviso junto ao "Continuar para pagamento" de um Favor com compra.
class _AvisoAprovacaoPreco extends StatelessWidget {
  const _AvisoAprovacaoPreco();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('aviso-aprovacao-preco-favor'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.phone_android, size: 18, color: context.tema.marcaTexto),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Fica atento ao telemóvel: se o preço na loja for diferente, o estafeta vai pedir a tua aprovação e tens 3 minutos para responder.'
                  .tr,
              style: TextStyle(
                  fontSize: 13, height: 1.35, color: context.tema.texto),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedCard extends StatelessWidget {
  const _SpeedCard({
    required this.title,
    required this.subtitle,
    required this.price,
    required this.tagline,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String price;
  final String tagline;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(context.tema.raioMd),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? context.tema.marcaLavada : context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioMd),
          border: Border.all(
            color: selected ? context.tema.marca : context.tema.divisor,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(subtitle,
                      style: TextStyle(color: context.tema.textoSecundario)),
                  const SizedBox(height: 4),
                  Text(tagline, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            Text(price,
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.quote, required this.hasPurchase});
  final Map<String, dynamic> quote;
  final bool hasPurchase;

  @override
  Widget build(BuildContext context) {
    final base = (quote['base_fee'] as num?)?.toDouble() ?? 0;
    final home = (quote['home_stop_fee'] as num?)?.toDouble() ?? 0;
    final km = (quote['km_extra_fee'] as num?)?.toDouble() ?? 0;
    final purchase = (quote['purchase_estimate'] as num?)?.toDouble() ?? 0;
    final total = (quote['customer_total'] as num?)?.toDouble() ?? 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.tema.superficie2,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
      ),
      child: Column(
        children: [
          _Row(label: 'Favor'.tr, value: base),
          if (home > 0) _Row(label: 'Paragem em casa'.tr, value: home),
          if (km > 0) _Row(label: 'Km extra'.tr, value: km),
          if (hasPurchase) _Row(label: 'Compra (estimada)'.tr, value: purchase),
          const Divider(),
          _Row(
            label: hasPurchase ? 'Total ~' : 'Total',
            value: total,
            strong: true,
          ),
          if (hasPurchase) ...[
            const SizedBox(height: 4),
            Text(
              'O valor da compra ajusta-se ao talão real.'.tr,
              style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
            ),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.strong = false});
  final String label;
  final double value;
  final bool strong;
  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: strong ? 16 : 14,
      fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
      color: context.tema.texto,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(eur(value), style: style),
        ],
      ),
    );
  }
}

// ── Cabeçalho de progresso ────────────────────────────────────────────────
class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.current});
  final _ErrandStep current;
  @override
  Widget build(BuildContext context) {
    final idx = _ErrandStep.values.indexOf(current);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: List.generate(3, (i) {
          final active = i <= idx;
          return Expanded(
            child: Container(
              margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
              height: 6,
              decoration: BoxDecoration(
                color: active ? context.tema.marca : context.tema.divisor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ── Rodapé sticky com preço live ──────────────────────────────────────────
class _PriceFooter extends StatelessWidget {
  const _PriceFooter({
    required this.quote,
    required this.loading,
    required this.estimateApprox,
    required this.onNext,
    required this.onBack,
    required this.nextLabel,
  });

  final Map<String, dynamic>? quote;
  final bool loading;
  final bool estimateApprox;
  final VoidCallback? onNext;
  final VoidCallback? onBack;
  final String nextLabel;

  @override
  Widget build(BuildContext context) {
    final total = (quote?['customer_total'] as num?)?.toDouble();
    final priceLabel = total == null
        ? 'desde €6'.tr
        : '${estimateApprox ? "~" : ""}${eur(total)}';
    return Container(
      decoration: BoxDecoration(
        color: context.tema.superficie,
        boxShadow: context.tema.sombraNav,
      ),
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 12 + MediaQuery.of(context).padding.bottom),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Total'.tr, style: TextStyle(color: context.tema.textoSecundario)),
              Row(children: [
                Text(priceLabel,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800)),
                if (loading) ...[
                  const SizedBox(width: 6),
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ]),
            ],
          ),
          const Spacer(),
          if (onBack != null) ...[
            TextButton(onPressed: onBack, child: Text('Voltar'.tr)),
            const SizedBox(width: 8),
          ],
          ElevatedButton(
            onPressed: onNext,
            style: ElevatedButton.styleFrom(
              backgroundColor: context.tema.acao,
              foregroundColor: context.tema.sobreAcao,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
            child: Text(nextLabel),
          ),
        ],
      ),
    );
  }
}

/// Cartão de ajuda da farmácia (08/10/2026, pedido real 74dd4ecc): a cliente
/// ligou a paragem em casa por causa da receita, quando a farmácia só precisa
/// da foto. O estafeta adianta o dinheiro e recebe na entrega.
class _AjudaFarmacia extends StatelessWidget {
  const _AjudaFarmacia();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('ajuda_farmacia'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: context.tema.marca.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.local_pharmacy_outlined,
              color: context.tema.marcaTexto, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Medicamento com receita? Tira uma foto ao SMS ou ao guia da receita e junta-a aqui. A farmácia só precisa do Número da receita e do Código de acesso e dispensa (e do Código de direito de opção, se quiseres uma marca mais cara). Não é preciso o estafeta passar em tua casa: ele paga na farmácia e tu pagas-lhe na entrega (até {0}).'
                  .trArgs([FavorDefinicoes.adiantamentoMaxTexto]),
              style: const TextStyle(fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
