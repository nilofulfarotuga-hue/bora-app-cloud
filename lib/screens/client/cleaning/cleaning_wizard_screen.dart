import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';

import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../config/maps_config.dart';
import '../../../services/checkin_premios_service.dart';
import '../../../services/limpeza_qualidade_service.dart';
import '../../../services/place_autocomplete_service.dart';
import '../../../models/cleaning_qualidade_models.dart';
import '../../../widgets/limpeza_qualidade/escolha_extras_limpeza.dart';
import '../../../widgets/address_autocomplete_field.dart';
import '../../../widgets/card_mandate_notice.dart';
import '../../../models/cleaning_models.dart';
import '../../../stores/cart_store.dart';
import '../../../stores/cleaning_store.dart';
import '../../../utils/falha_servidor.dart';
import '../../../utils/hora_lisboa.dart';
import '../../../widgets/bora/bora.dart';
import '../../../widgets/checkout_legal_notice.dart';
import '../../../widgets/fatura_nif_card.dart';
import '../../../widgets/recibo_do_servico.dart';
import '../../complete_profile_screen.dart' show garantirContactoDoCliente;
import 'cleaning_payment_flow.dart';
import 'cleaning_tracking_screen.dart';

import '../../../l10n/tr.dart';

/// LIMPEZA — wizard de 3 passos (tipo Helpling/Oscar):
///   1. Serviço (tamanho/horas, tipo, produtos, recorrência) + preço live
///   2. Quando & Onde (data/hora, morada, notas)
///   3. Profissional & Pagamento (lista disponível + resumo + confirmar)
/// Preço SEMPRE server-side (RPC cleaning_quote); aqui só se mostra.
class CleaningWizardScreen extends StatefulWidget {
  const CleaningWizardScreen(
      {super.key,
      this.repeatOf,
      this.agora,
      this.procurarMorada,
      this.garantirContacto,
      this.premioParaUsar,
      this.qualidadeApi});

  /// Extras contados em tempo (30/11/2026). Só os testes o trocam.
  @visibleForTesting
  final LimpezaQualidadeApi? qualidadeApi;

  /// Prémio do check-in por usar (28/11/2026). Só os testes o trocam; em produção é
  /// [CheckinPremiosService.servicoParaUsar]('limpeza').
  @visibleForTesting
  final Future<PremioServico?> Function()? premioParaUsar;

  /// Porta do telemóvel antes de confirmar (28/11/2026). Só os testes a
  /// trocam; em produção é sempre [garantirContactoDoCliente].
  @visibleForTesting
  final Future<bool> Function(BuildContext context)? garantirContacto;

  /// Procura das coordenadas da morada ESCRITA (sem sugestão tocada). Só os
  /// testes a trocam; em produção é a procura do TVDE/Favores
  /// ([PlaceAutocompleteService.procurarMoradaEscrita]).
  @visibleForTesting
  final Future<ll.LatLng?> Function(String morada)? procurarMorada;

  /// Relógio do ecrã — só os testes o trocam (para marcar no dia da mudança
  /// de hora). Em produção é sempre o instante real do telemóvel.
  @visibleForTesting
  final DateTime Function()? agora;

  /// "Marcar de novo" (04/10/2026): começa com o mesmo serviço, a mesma
  /// morada e a mesma profissional (se estiver disponível) de uma limpeza
  /// antiga. O cliente só escolhe o dia. Preço continua a vir do servidor.
  final CleaningBooking? repeatOf;

  @override
  State<CleaningWizardScreen> createState() => _CleaningWizardScreenState();
}

class _CleaningWizardScreenState extends State<CleaningWizardScreen> {
  // ─── Extras contados em tempo (30/11/2026, missão limpeza-extras) ───
  // Só aparecem com o interruptor «extras_ligados» do painel e com 1 profissional.
  late final LimpezaQualidadeApi _qualidade = widget.qualidadeApi ?? LimpezaQualidadeService();
  List<CleaningExtra> _extrasCatalogo = const [];
  int _extrasCentsHora = 1200;
  Set<String> _extras = {};

  Future<void> _carregarExtras() async {
    final defs = await _qualidade.definicoes();
    if (!defs.extrasLigados) return;
    final cat = await _qualidade.catalogoExtras();
    final cph = await _qualidade.centsPorHora();
    if (!mounted) return;
    setState(() {
      _extrasCatalogo = cat;
      _extrasCentsHora = cph;
    });
  }

  bool get _mostraExtras => _extrasCatalogo.isNotEmpty && _equipa == 1;

  int _step = 0;

  // "Queres fatura com NIF?" (21/12/2026): fica gravado NESTA limpeza.
  final _faturaNif = FaturaNifController();

  // Passo 1 — serviço
  String _pricingMode = 'fixed';
  String _homeSize = 't2';
  int _hours = 2;
  int _minHours = 2;
  String _cleaningType = 'standard';
  String _productsBy = 'client';
  String _recurrence = 'single';
  CleaningQuote? _quote;
  bool _quoteLoading = false;

  /// Porque falhou o último preço (null = não falhou). Escolhe a frase:
  /// sem permissão nunca culpa a ligação (erros-visitante-2026-12-15).
  FalhaServidor? _quoteFalha;

  /// Equipa (19/11/2026): quantas profissionais. Só no modo "Por horas";
  /// o máximo vem de `cleaning_max_professionals`.
  int _teamSize = 1;
  int _maxPros = 3;

  /// Profissionais que contam para o preço e para a reserva.
  int get _equipa => _pricingMode == 'hourly' ? _teamSize : 1;

  // Passo 2 — quando & onde
  /// INSTANTE (UTC) em que o relógio de Lisboa marca a hora escolhida. A Bora
  /// só opera em Portugal: o dia e a hora que o cliente vê e escolhe são os de
  /// Lisboa, seja qual for o fuso do telemóvel (regra 1.27 do PADRAO_BORA).
  /// O servidor guarda o mesmo instante (`scheduled_at` é timestamptz).
  DateTime? _scheduledAt;
  int _leadHours = 12;

  /// Taxa de deslocação mínima quando se cancela com a profissional a
  /// caminho (regra de 24/11/2026), lida de `platform_settings`.
  int _cancelDeslocacaoMinCents = 500;
  final _streetCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _postalCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  bool _addressPrefilled = false;

  /// Coordenadas DA MORADA DA LIMPEZA (19/11/2026). Antes iam as do carrinho
  /// (`cart.deliveryLocation`, a morada de entregas): uma cliente de Celorico
  /// com a morada de entregas na Guarda ficava sem taxa de deslocação e a
  /// oferta ia para quem não cobre a zona. Agora:
  ///  - sugestão tocada no campo da rua → coordenadas dessa sugestão;
  ///  - morada escrita à mão → procura-se ao avançar do passo 2 (nunca trava:
  ///    se não achar, segue sem coordenadas e o servidor cobra taxa 0);
  ///  - qualquer mudança na rua/cidade/código postal apaga-as.
  /// A distância e a taxa vêm SEMPRE do servidor (`cleaning_quote_at`).
  ll.LatLng? _addrCoords;
  late final PlaceAutocompleteService _places =
      createPlaceAutocompleteService(googleApiKey);

  /// Só a resposta do pedido de preço mais recente conta (a morada e as
  /// escolhas podem mudar com um pedido ainda a caminho).
  int _quoteSeq = 0;

  // Passo 3 — profissional & pagamento
  List<AvailableCleaner> _cleaners = const [];
  bool _cleanersLoading = false;
  String? _requestedCleanerId; // null = primeira disponível
  String _paymentMethod = 'cash';

  // Prémio do check-in (28/11/2026, caso Divan): entra na marcação normal, ligado por defeito.
  PremioServico? _premio;
  bool _usarPremio = true;

  /// Quanto o prémio desconta no total deste orçamento (o servidor é que decide de verdade).
  int get _descontoPremio {
    final p = _premio, q = _quote;
    if (p == null || !_usarPremio || q == null) return 0;
    return p.descontoEm(q.totalCents);
  }

  int get _aPagarCents => (_quote?.totalCents ?? 0) - _descontoPremio;
  bool get _premioCobreTudo => _descontoPremio > 0 && _aPagarCents <= 0;

  /// Resto de 1 a 49 cêntimos: o cartão e o MB Way não aceitam (mínimo da Stripe), só dinheiro.
  bool get _restoSoDinheiro => _descontoPremio > 0 && _aPagarCents > 0 && _aPagarCents < 50;

  /// O método que vai para o servidor: com o prémio a cobrir tudo, 'card' (o servidor marca 'premio'
  /// e não se cobra nada); sem cartão ligado, dinheiro a 0 €.
  String _metodoEfetivo(CleaningStore store) {
    if (_premioCobreTudo) return store.stripeEnabled ? 'card' : 'cash';
    if (_restoSoDinheiro) return 'cash';
    return _paymentMethod;
  }

  /// Trava de re-entrada LOCAL do botão de avançar (PADRAO_BORA 3.13).
  ///
  /// O "Cancelar/Voltar" já tinha sido solto do `busy` global (ver nota na
  /// barra de baixo); faltava o botão da direita, que é o que CRIA e COBRA.
  ///
  /// Aqui a trava não é só cosmética: a RPC `create_cleaning_booking` **não
  /// tem guarda contra duplicado** — valida antecedência, método de pagamento
  /// e disponibilidade da profissional, e nada mais. Dois toques = duas
  /// reservas. Por isso a trava fecha ANTES do primeiro `await` e só abre
  /// quando TODO o fluxo acaba — reserva criada E pagamento resolvido —, e
  /// não a meio, como fazia o `busy` do store (que largava assim que o
  /// `createBooking` devolvia, deixando o pagamento a descoberto).
  bool _avancando = false;

  @override
  void initState() {
    super.initState();
    _carregarExtras();
    final antiga = widget.repeatOf;
    if (antiga != null) {
      _pricingMode = antiga.pricingMode;
      if (antiga.homeSize != null) _homeSize = antiga.homeSize!;
      if (antiga.hours != null) _hours = antiga.hours!;
      _cleaningType = antiga.cleaningType;
      _productsBy = antiga.productsBy;
      _streetCtrl.text = antiga.addressStreet;
      _cityCtrl.text = antiga.addressCity;
      _postalCtrl.text = antiga.addressPostal;
      _notesCtrl.text = antiga.notes;
      _addressPrefilled = antiga.addressStreet.isNotEmpty;
      if (antiga.lat != null && antiga.lng != null) {
        _addrCoords = ll.LatLng(antiga.lat!, antiga.lng!);
      }
      _requestedCleanerId = antiga.cleanerId;
      if (antiga.isTeam) _teamSize = antiga.teamSize;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final store = context.read<CleaningStore>();
      store.refreshStripeEnabled();
      _prefillAddress();
      _refreshQuote();
      unawaited((widget.premioParaUsar?.call() ?? CheckinPremiosService.instance.servicoParaUsar('limpeza'))
          .then((p) {
        if (mounted && p != null) setState(() => _premio = p);
      }));
      final lead = await store.getSettingInt('cleaning_min_lead_hours', 12);
      final minH = await store.getSettingInt('cleaning_min_hours', 2);
      final maxPros =
          await store.getSettingInt('cleaning_max_professionals', 3);
      final deslocMin = await store.getSettingInt(
          'cleaning_cancel_travel_comp_cents', _cancelDeslocacaoMinCents);
      if (!mounted) return;
      setState(() {
        _cancelDeslocacaoMinCents = deslocMin;
        _leadHours = lead;
        _minHours = minH;
        _maxPros = maxPros < 1 ? 1 : maxPros;
        if (_teamSize > _maxPros) _teamSize = _maxPros;
        if (_hours < _minHours) _hours = _minHours;
      });
    });
  }

  @override
  void dispose() {
    _streetCtrl.dispose();
    _cityCtrl.dispose();
    _postalCtrl.dispose();
    _notesCtrl.dispose();
    _faturaNif.dispose();
    super.dispose();
  }

  void _prefillAddress() {
    if (_addressPrefilled) return;
    final cart = context.read<CartStore>();
    if (cart.dropoffStreet.isNotEmpty) _streetCtrl.text = cart.dropoffStreet;
    if (cart.dropoffCity.isNotEmpty) _cityCtrl.text = cart.dropoffCity;
    if (cart.dropoffPostalCode.isNotEmpty) {
      _postalCtrl.text = cart.dropoffPostalCode;
    }
    // As coordenadas do carrinho só valem enquanto a morada for a do carrinho
    // (que veio com elas). Mudou uma letra → apagam-se ([_moradaMudou]).
    if (cart.dropoffStreet.isNotEmpty) _addrCoords = cart.deliveryLocation;
    _addressPrefilled = true;
  }

  Future<void> _refreshQuote() async {
    final seq = ++_quoteSeq;
    setState(() => _quoteLoading = true);
    final coords = _addrCoords;
    final store = context.read<CleaningStore>();
    final quote = await store.quote(
          cleaningType: _cleaningType,
          pricingMode: _pricingMode,
          homeSize: _pricingMode == 'fixed' ? _homeSize : null,
          hours: _pricingMode == 'hourly' ? _hours : null,
          recurrence: _recurrence,
          productsBy: _productsBy,
          lat: coords?.latitude,
          lng: coords?.longitude,
          teamSize: _equipa,
        );
    if (!mounted || seq != _quoteSeq) return;
    setState(() {
      _quote = quote;
      _quoteFalha = quote == null
          ? (store.ultimaFalhaOrcamento ?? FalhaServidor.outra)
          : null;
      _quoteLoading = false;
    });
  }

  // ── morada da limpeza ─────────────────────────────────────────────────────

  String get _moradaEscrita => [
        _streetCtrl.text.trim(),
        '${_postalCtrl.text.trim()} ${_cityCtrl.text.trim()}'.trim(),
      ].where((p) => p.isNotEmpty).join(', ');

  /// O cliente mexeu na morada: as coordenadas antigas já não são dela.
  void _moradaMudou() {
    if (_addrCoords == null) return;
    setState(() => _addrCoords = null);
    _refreshQuote();
  }

  /// Sugestão tocada no campo da rua: coordenadas certas + preço com a taxa.
  /// Preenche a cidade e o código postal a partir da sugestão quando os traz.
  void _sugestaoEscolhida(String morada, ll.LatLng? coords) {
    final postal = RegExp(r'\b\d{4}-\d{3}\b').firstMatch(morada)?.group(0);
    final partes = morada
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty && p.toLowerCase() != 'portugal')
        .toList();
    setState(() {
      _addrCoords = coords;
      if (postal != null) _postalCtrl.text = postal;
      if (partes.length >= 2) {
        final cidade =
            partes.last.replaceAll(RegExp(r'\d{4}-\d{3}'), '').trim();
        if (cidade.isNotEmpty) _cityCtrl.text = cidade;
      }
    });
    _refreshQuote();
  }

  /// Morada escrita sem sugestão: procura as coordenadas (a mesma procura do
  /// TVDE e dos Favores). Falhou → segue sem elas; nunca trava a marcação.
  Future<void> _resolverMoradaEscrita() async {
    if (_addrCoords != null) return;
    final texto = _moradaEscrita;
    if (texto.isEmpty) return;
    ll.LatLng? achada;
    try {
      final procurar = widget.procurarMorada;
      achada = procurar != null
          ? await procurar(texto)
          : (await _places.procurarMoradaEscrita(texto))?.coords;
    } catch (_) {
      achada = null;
    }
    if (!mounted || achada == null) return;
    setState(() => _addrCoords = achada);
  }

  // ── navegação entre passos ────────────────────────────────────────────────

  DateTime _agora() => widget.agora?.call() ?? DateTime.now();

  /// Instante mais cedo permitido (agora + antecedência). Compara-se sempre
  /// instante com instante, por isso não depende do fuso do telemóvel.
  DateTime get _earliestAllowed =>
      _agora().add(Duration(hours: _leadHours));

  Future<void> _goNext() async {
    if (_avancando) return;
    setState(() => _avancando = true);
    try {
      await _avancarPasso();
    } finally {
      if (mounted) setState(() => _avancando = false);
    }
  }

  Future<void> _avancarPasso() async {
    if (_step == 0) {
      if (_quote == null) {
        _snack(mensagemSemOrcamentoLimpeza(_quoteFalha));
        return;
      }
      setState(() => _step = 1);
      return;
    }
    if (_step == 1) {
      if (_scheduledAt == null) {
        _snack('Escolhe a data e hora da limpeza.'.tr);
        return;
      }
      if (_scheduledAt!.isBefore(_earliestAllowed)) {
        _snack('A limpeza tem de ser agendada com pelo menos {0} h de antecedência.'.trArgs([_leadHours]));
        return;
      }
      if (_streetCtrl.text.trim().isEmpty || _cityCtrl.text.trim().isEmpty) {
        _snack('Preenche a morada da limpeza.'.tr);
        return;
      }
      // Preço com a morada da limpeza (taxa de deslocação do servidor) ANTES
      // de mostrar o resumo e de pagar.
      final semCoords = _addrCoords == null;
      await _resolverMoradaEscrita();
      if (!mounted) return;
      if (semCoords || _quote == null || _quoteLoading) await _refreshQuote();
      if (!mounted) return;
      if (_quote == null) {
        _snack(mensagemSemOrcamentoLimpeza(_quoteFalha));
        return;
      }
      if (_quote!.outOfArea) {
        _snack(CleaningLabels.outOfAreaMessage(_quote!.maxDistanceKm));
        return;
      }
      setState(() => _step = 2);
      await _loadCleaners();
      return;
    }
    await _confirm();
  }

  void _goBack() {
    if (_step == 0) {
      Navigator.pop(context);
    } else {
      setState(() => _step -= 1);
    }
  }

  Future<void> _loadCleaners() async {
    final scheduled = _scheduledAt;
    final quote = _quote;
    if (scheduled == null || quote == null) return;
    setState(() => _cleanersLoading = true);
    final loc = _addrCoords;
    final list = await context.read<CleaningStore>().listAvailableCleaners(
          scheduledAt: scheduled,
          durationMin: quote.durationMin,
          lat: loc?.latitude,
          lng: loc?.longitude,
        );
    if (!mounted) return;
    setState(() {
      _cleaners = list;
      _cleanersLoading = false;
      if (_requestedCleanerId != null &&
          !list.any((c) => c.id == _requestedCleanerId)) {
        _requestedCleanerId = null;
      }
    });
  }

  Future<void> _confirm() async {
    final store = context.read<CleaningStore>();
    final scheduled = _scheduledAt;
    if (scheduled == null) return;
    if (_quote?.outOfArea == true) {
      _snack(CleaningLabels.outOfAreaMessage(_quote!.maxDistanceKm));
      return;
    }
    if (_faturaNif.nifPorCorrigir) {
      _snack('NIF inválido. Confere os 9 dígitos.'.tr);
      return;
    }
    // 28/11/2026 (Danilo): sem telemóvel não há pedido. A morada já vem
    // deste assistente; aqui só se garante o telemóvel ("Falta só isto").
    final contactoOk = await (widget.garantirContacto?.call(context) ??
        garantirContactoDoCliente(context, categoria: 'limpeza'));
    if (!contactoOk || !mounted) return;
    try {
      final loc = _addrCoords;
      final criada = await store.createBooking(
        cleaningType: _cleaningType,
        pricingMode: _pricingMode,
        homeSize: _pricingMode == 'fixed' ? _homeSize : null,
        hours: _pricingMode == 'hourly' ? _hours : null,
        scheduledAt: scheduled,
        recurrence: _recurrence,
        productsBy: _productsBy,
        paymentMethod: _metodoEfetivo(store),
        addressStreet: _streetCtrl.text.trim(),
        addressCity: _cityCtrl.text.trim(),
        addressPostal: _postalCtrl.text.trim(),
        lat: loc?.latitude,
        lng: loc?.longitude,
        notes: _notesCtrl.text.trim(),
        requestedCleanerId: _requestedCleanerId,
        teamSize: _equipa,
        checkinValeId: _descontoPremio > 0 ? _premio?.valeId : null,
      );
      if (!mounted || criada == null) return;
      var booking = criada;
      FaturaNifDoServico.gravar(_faturaNif, 'limpeza', booking.id).ignore();

      // Extras (30/11/2026): juntam-se ANTES de pagar; o servidor recalcula o total.
      if (_mostraExtras && _extras.isNotEmpty) {
        try {
          final m = await _qualidade.juntarExtras(booking.id, _extras.toList());
          if (m != null) booking = CleaningBooking.fromSupabase(m);
        } catch (e) {
          _snack(mensagemQualidade(e).tr);
        }
        if (!mounted) return;
      }

      // Pagamento online ("vai" 2026-07-05): cartão retém já; MB Way cobra já.
      // Se falhar/abandonar, a reserva fica 'unpaid' e o tracking mostra o
      // banner "Pagar agora" para retomar.
      // Pago pelo prémio (método 'premio') ou em dinheiro: não há nada a cobrar aqui.
      if (booking.paymentMethod == 'card' || booking.paymentMethod == 'mbway') {
        final paid = await CleaningPaymentFlow.pay(context, store, booking);
        if (!mounted) return;
        if (!paid) {
          _snack('Reserva criada — falta concluir o pagamento no ecrã da reserva.'.tr);
        }
      }
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
            builder: (_) => CleaningTrackingScreen(
                booking: booking, acabadaDeMarcar: true)),
      );
    } catch (e) {
      final msg = e.toString();
      String friendly = 'Não foi possível criar a reserva. Tenta de novo.'.tr;
      if (msg.contains('checkin_premio_resto_so_dinheiro')) {
        friendly = 'Com o prémio sobra tão pouco que só dá para pagar em dinheiro.'.tr;
      } else if (msg.contains('checkin_premio_')) {
        // o vale já foi usado, expirou ou não é deste cliente: tira-se o prémio do ecrã
        setState(() => _premio = null);
        friendly = 'O teu prémio já não está disponível. Confirma outra vez sem o prémio.'.tr;
      } else if (msg.contains('lead_time_too_short')) {
        friendly = 'A limpeza tem de ser agendada com mais antecedência.'.tr;
      } else if (msg.contains('card_mbway_not_yet_enabled')) {
        friendly =
            'Cartão e MB Way ficam disponíveis brevemente — usa dinheiro.'.tr;
      } else if (msg.contains('cleaning_disabled')) {
        friendly = 'As limpezas estão temporariamente indisponíveis.'.tr;
      } else if (msg.contains('cleaner_not_available')) {
        friendly = 'Essa profissional já não está disponível — escolhe outra.'.tr;
      } else if (msg.contains('equipa_so_por_horas') ||
          msg.contains('equipa_invalida')) {
        friendly =
            'Mais do que uma profissional só no modo Por hora.'.tr;
      } else if (msg.contains('fora_da_area_limpeza')) {
        // O número vem do servidor (no orçamento ou na própria mensagem).
        final doErro = double.tryParse(
            RegExp(r'mais de (\d+(?:[.,]\d+)?) km').firstMatch(msg)?.group(1)
                    ?.replaceAll(',', '.') ??
                '');
        friendly = CleaningLabels.outOfAreaMessage(
                _quote?.maxDistanceKm ?? doErro);
      }
      _snack(friendly);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  static const _stepTitles = ['Serviço', 'Quando & Onde', 'Confirmar'];

  @override
  Widget build(BuildContext context) {
    final store = context.watch<CleaningStore>();
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Limpeza — {0}'.trArgs([_stepTitles[_step]])),
      body: Column(
        children: [
          _StepHeader(step: _step, titles: _stepTitles),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Spacing.lg),
              child: switch (_step) {
                0 => _buildStepService(),
                1 => _buildStepWhenWhere(),
                _ => _buildStepConfirm(store),
              },
            ),
          ),
          _buildBottomBar(),
        ],
      ),
    );
  }

  // Sem `store`: a barra de baixo deixou de depender do `busy` global — os dois
  // botões vivem agora do estado deste ecrã (`_step` e `_avancando`).
  Widget _buildBottomBar() {
    final isLast = _step == 2;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.lg,
          Spacing.sm,
          Spacing.lg,
          Spacing.md,
        ),
        child: isLast
            // DL 24/2014 (ronda-fecho 2026-09-22): no último passo o aviso de
            // livre resolução vai imediatamente acima do botão que fecha o
            // pedido, e esse botão diz "obrigação de pagar" (art. 5.º, n.º 2).
            // O rótulo é comprido: fica sozinho, à largura toda, para caber em
            // duas linhas a 360 px (ao lado do "Voltar" sobravam 131 px). O
            // "Voltar" desce para baixo e continua SEMPRE vivo — ver a nota
            // no ramo do `Row`.
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CheckoutLegalNotice(kind: CheckoutLegalKind.servico),
                  const SizedBox(height: Spacing.sm),
                  BoraPrimaryButton(
                    label: 'Encomenda com obrigação de pagar'.tr,
                    loading: _avancando,
                    // Fora da área da limpeza: botão desligado (19/11/2026).
                    onPressed: _quote?.outOfArea == true ? null : _goNext,
                  ),
                  TextButton(
                    onPressed: _goBack,
                    child: Text(
                      'Voltar',
                      style: TextStyle(color: context.tema.textoSecundario),
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  // A saída está SEMPRE viva. Estava presa ao `busy` global do
                  // store — bastava outra operação a meio para o "Cancelar"
                  // morrer e o utilizador ficar fechado no assistente (mesma
                  // cicatriz do ecrã de avaliação do TVDE, corrida real
                  // 05/09/2026). `_goBack` não cria nada: no passo 0 fecha,
                  // nos outros recua um passo.
                  TextButton(
                    onPressed: _goBack,
                    child: Text(
                      _step == 0 ? 'Cancelar' : 'Voltar',
                      style: TextStyle(color: context.tema.textoSecundario),
                    ),
                  ),
                  const SizedBox(width: Spacing.md),
                  Expanded(
                    child: BoraPrimaryButton(
                      label: 'Continuar',
                      icon: Icons.arrow_forward,
                      loading: _avancando,
                      onPressed: _goNext,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  // ── Passo 1: serviço ──────────────────────────────────────────────────────

  Widget _buildStepService() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Como queres pagar a limpeza?'.tr),
        _choiceRow([
          _choice('Por tamanho'.tr, _pricingMode == 'fixed', () {
            setState(() => _pricingMode = 'fixed');
            _refreshQuote();
          }),
          _choice('Por hora'.tr, _pricingMode == 'hourly', () {
            setState(() => _pricingMode = 'hourly');
            _refreshQuote();
          }),
        ]),
        const SizedBox(height: Spacing.lg),
        if (_pricingMode == 'fixed') ...[
          _sectionTitle('Tamanho da casa'.tr),
          _choiceRow([
            for (final e in CleaningLabels.sizes.entries)
              _choice(e.value, _homeSize == e.key, () {
                setState(() => _homeSize = e.key);
                _refreshQuote();
              }),
          ]),
        ] else ...[
          _sectionTitle('Quantas horas? (mín. {0} h)'.trArgs([_minHours])),
          Row(
            children: [
              IconButton(
                onPressed: _hours > _minHours
                    ? () {
                        setState(() => _hours -= 1);
                        _refreshQuote();
                      }
                    : null,
                tooltip: 'Menos uma hora'.tr,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$_hours h',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto)),
              IconButton(
                onPressed: _hours < 12
                    ? () {
                        setState(() => _hours += 1);
                        _refreshQuote();
                      }
                    : null,
                tooltip: 'Mais uma hora'.tr,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          if (_maxPros > 1) ...[
            const SizedBox(height: Spacing.md),
            _sectionTitle('Quantas profissionais?'.tr),
            _choiceRow([
              for (var n = 1; n <= _maxPros; n++)
                _choice('$n', _teamSize == n, () {
                  setState(() => _teamSize = n);
                  _refreshQuote();
                }),
            ]),
            if (_teamSize > 1)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.xs),
                child: Text(
                  'Cada profissional faz {0} h, todas à mesma hora.'
                      .trArgs([_hours]),
                  style: TextStyle(
                      color: context.tema.textoSecundario, fontSize: 13),
                ),
              ),
          ],
        ],
        // Casa grande no modo por tamanho: sugere a equipa (19/11/2026).
        if (_pricingMode == 'fixed' &&
            (_homeSize == 't3' || _homeSize == 't4plus') &&
            _maxPros > 1)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.md),
            child: InkWell(
              key: const Key('limpeza_sugere_equipa'),
              borderRadius: BorderRadius.circular(context.tema.raioMd),
              onTap: _passarParaEquipa,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(Spacing.md),
                decoration: BoxDecoration(
                  color: context.tema.marcaLavada,
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                ),
                child: Row(
                  children: [
                    Icon(Icons.groups_outlined, color: context.tema.marcaTexto),
                    const SizedBox(width: Spacing.sm),
                    Expanded(
                      child: Text(
                        'Casa grande ou vivenda? Com 2 profissionais fica pronto mais depressa'
                            .tr,
                        style: TextStyle(
                            color: context.tema.texto,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: context.tema.marcaTexto),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: Spacing.lg),
        _sectionTitle('Tipo de limpeza'.tr),
        _choiceRow([
          _choice('Standard'.tr, _cleaningType == 'standard', () {
            setState(() => _cleaningType = 'standard');
            _refreshQuote();
          }),
          _choice('Profunda'.tr, _cleaningType == 'deep', () {
            setState(() => _cleaningType = 'deep');
            _refreshQuote();
          }),
          _choice('Pós-obras'.tr, _cleaningType == 'post_works', () {
            setState(() => _cleaningType = 'post_works');
            _refreshQuote();
          }),
        ]),
        const SizedBox(height: Spacing.lg),
        _sectionTitle('Produtos de limpeza'.tr),
        Padding(
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: Text(
            'Quer que a profissional leve os produtos de limpeza, ou prefere que ela use os seus (de casa)?'.tr,
            style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
          ),
        ),
        _choiceRow([
          _choice('Uso os meus (de casa)'.tr, _productsBy == 'client', () {
            setState(() => _productsBy = 'client');
            _refreshQuote();
          }),
          _choice('A profissional leva'.tr, _productsBy == 'cleaner', () {
            setState(() => _productsBy = 'cleaner');
            _refreshQuote();
          }),
        ]),
        const SizedBox(height: Spacing.lg),
        _sectionTitle('Repetir?'.tr),
        _choiceRow([
          for (final e in CleaningLabels.recurrences.entries)
            _choice(e.value, _recurrence == e.key, () {
              setState(() => _recurrence = e.key);
              _refreshQuote();
            }),
        ]),
        if (_recurrence != 'single')
          Padding(
            padding: const EdgeInsets.only(top: Spacing.sm),
            child: Text(
              'Com recorrência tens desconto e tentamos sempre a mesma profissional.'.tr,
              style:
                  TextStyle(color: context.tema.textoSecundario, fontSize: 13),
            ),
          ),
        const SizedBox(height: Spacing.xl),
        _QuoteCard(
          quote: _quote,
          loading: _quoteLoading,
          falha: _quoteFalha,
          onRetry: _refreshQuote,
        ),
        if (_mostraExtras) ...[
          const SizedBox(height: Spacing.lg),
          EscolhaExtrasLimpeza(
            catalogo: _extrasCatalogo,
            escolhidos: _extras,
            centsPorHora: _extrasCentsHora,
            onChanged: (v) => setState(() => _extras = v),
          ),
        ],
      ],
    );
  }

  /// Aviso da casa grande: passa a "Por hora" com 2 profissionais e as horas
  /// de cada uma = metade do tempo da casa (arredondado para cima).
  void _passarParaEquipa() {
    final minutos = _quote?.durationMin ?? 240;
    var porPro = (minutos / 60 / 2).ceil();
    if (porPro < _minHours) porPro = _minHours;
    if (porPro > 12) porPro = 12;
    setState(() {
      _pricingMode = 'hourly';
      _teamSize = 2;
      _hours = porPro;
    });
    _refreshQuote();
  }

  // ── Passo 2: quando & onde ────────────────────────────────────────────────

  Future<void> _pickDateTime() async {
    // Os selectores trabalham com o relógio de Lisboa (paredeLisboa lê só dia
    // e hora); o que se guarda é o instante correspondente (instanteDeLisboa).
    final earliest = _earliestAllowed;
    final initial = _scheduledAt ?? earliest.add(const Duration(hours: 1));
    final primeiro = paredeLisboa(earliest);
    final inicial = paredeLisboa(initial.isBefore(earliest) ? earliest : initial);
    final horaInicial = paredeLisboa(initial);
    final ultimo = paredeLisboa(_agora().add(const Duration(days: 60)));
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(inicial.year, inicial.month, inicial.day),
      firstDate: DateTime(primeiro.year, primeiro.month, primeiro.day),
      lastDate: DateTime(ultimo.year, ultimo.month, ultimo.day),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime:
          TimeOfDay(hour: horaInicial.hour, minute: horaInicial.minute),
    );
    if (time == null || !mounted) return;
    setState(() {
      // DateTime.utc só para levar os campos: o fuso do telemóvel não entra.
      _scheduledAt = instanteDeLisboa(
          DateTime.utc(date.year, date.month, date.day, time.hour, time.minute));
    });
  }

  Widget _buildStepWhenWhere() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Data e hora'.tr),
        InkWell(
          borderRadius: BorderRadius.circular(context.tema.raioMd),
          onTap: _pickDateTime,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(Spacing.md),
            decoration: BoxDecoration(
              color: context.tema.superficie,
              borderRadius: BorderRadius.circular(context.tema.raioMd),
              border: Border.all(color: context.tema.divisor),
            ),
            child: Row(
              children: [
                Icon(Icons.event, color: context.tema.marcaTexto),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Text(
                    _scheduledAt == null
                        ? 'Escolher data e hora'.tr
                        : _fmtDateTime(_scheduledAt!),
                    style: TextStyle(
                      color: _scheduledAt == null
                          ? context.tema.textoSecundario
                          : context.tema.texto,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: context.tema.textoSuave),
              ],
            ),
          ),
        ),
        // 31/10/2026: mínimo zero (cleaning_min_lead_hours = 0) não mostra
        // "Antecedência mínima: 0 h".
        if (_leadHours > 0)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.xs),
            child: Text(
              'Antecedência mínima: {0} h.'.trArgs([_leadHours]),
              style: TextStyle(color: context.tema.textoSuave, fontSize: 12),
            ),
          ),
        const SizedBox(height: Spacing.lg),
        _sectionTitle('Morada da limpeza'.tr),
        // Com sugestões (como no TVDE): a sugestão traz as coordenadas da
        // CASA a limpar. Não trava nada fora da Guarda — o limite da limpeza
        // é o `max_distance_km` do servidor, mais nenhum.
        AddressAutocompleteField(
          controller: _streetCtrl,
          labelText: 'Rua e número'.tr,
          prefixIcon: const Icon(Icons.home),
          // A procura da morada escrita faz-se ao avançar, com a cidade e o
          // código postal juntos (a rua sozinha cai numa rua da Guarda).
          confirmarAoSair: false,
          onSelected: _sugestaoEscolhida,
          onChanged: (_) => _moradaMudou(),
        ),
        const SizedBox(height: Spacing.md),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _cityCtrl,
                onChanged: (_) => _moradaMudou(),
                decoration: InputDecoration(labelText: 'Cidade'.tr),
              ),
            ),
            const SizedBox(width: Spacing.md),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _postalCtrl,
                onChanged: (_) => _moradaMudou(),
                keyboardType: TextInputType.number,
                decoration:
                    InputDecoration(labelText: 'Código postal'.tr),
              ),
            ),
          ],
        ),
        if (_addrCoords != null && _quote != null && !_quoteLoading)
          _TravelInfo(quote: _quote!),
        const SizedBox(height: Spacing.lg),
        _sectionTitle('Notas para a profissional (opcional)'.tr),
        TextField(
          controller: _notesCtrl,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: 'Ex.: tenho um cão, atenção à cozinha, campainha B…'.tr,
          ),
        ),
      ],
    );
  }

  // ── Passo 3: profissional & pagamento ─────────────────────────────────────

  Widget _buildStepConfirm(CleaningStore store) {
    final quote = _quote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Profissional'.tr),
        if (_equipa > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: Text(
              'A que escolheres fica na equipa; as outras vagas vão para as primeiras disponíveis.'
                  .tr,
              style: TextStyle(
                  color: context.tema.textoSecundario, fontSize: 13),
            ),
          ),
        if (_cleanersLoading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(Spacing.lg),
              child: CircularProgressIndicator(),
            ),
          )
        else ...[
          _CleanerOption(
            selected: _requestedCleanerId == null,
            onTap: () => setState(() => _requestedCleanerId = null),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, color: context.tema.marcaTexto),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Text('Primeira disponível (recomendado)'.tr,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: context.tema.texto)),
                ),
              ],
            ),
          ),
          for (final c in _cleaners)
            _CleanerOption(
              selected: _requestedCleanerId == c.id,
              onTap: () => setState(() => _requestedCleanerId = c.id),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: context.tema.marcaLavada,
                    backgroundImage: c.photoUrl.isNotEmpty
                        ? NetworkImage(c.photoUrl)
                        : null,
                    child: c.photoUrl.isEmpty
                        ? Icon(Icons.person, color: context.tema.marcaTexto)
                        : null,
                  ),
                  const SizedBox(width: Spacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(c.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: context.tema.texto)),
                            ),
                            if (c.isFavorite)
                              Padding(
                                padding: const EdgeInsets.only(left: Spacing.xs),
                                child: Icon(Icons.favorite,
                                    size: 14, color: context.tema.erro),
                              ),
                          ],
                        ),
                        Text(
                          c.ratingsCount > 0
                              ? '★ {0} · {1} limpezas'.trArgs([c.ratingAvg.toStringAsFixed(1), c.cleaningsDone])
                              : c.cleaningsDone > 0
                                  ? '{0} limpezas'.trArgs([c.cleaningsDone])
                                  : 'Nova na plataforma',
                          style: TextStyle(
                              color: context.tema.textoSecundario, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (_cleaners.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
              child: Text(
                'Nenhuma profissional livre neste horário — podes reservar na mesma e nós encontramos a primeira disponível.'.tr,
                style:
                    TextStyle(color: context.tema.textoSecundario, fontSize: 13),
              ),
            ),
        ],
        const SizedBox(height: Spacing.lg),
        if (_premio != null) ...[
          _PremioCartao(
            premio: _premio!,
            usar: _usarPremio,
            diferenca: _usarPremio && _cleaningType != 'standard',
            onMudar: (v) => setState(() => _usarPremio = v),
          ),
          const SizedBox(height: Spacing.lg),
        ],
        _sectionTitle('Pagamento'.tr),
        if (_premioCobreTudo)
          Container(
            key: const Key('limpeza_premio_cobre_tudo'),
            width: double.infinity,
            padding: const EdgeInsets.all(Spacing.md),
            decoration: BoxDecoration(color: context.tema.marcaLavada, borderRadius: BorderRadius.circular(context.tema.raioLg)),
            child: Text('Não pagas nada: o prémio cobre esta limpeza.'.tr,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.primaryDark)),
          )
        else ...[
        if (_restoSoDinheiro)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: Text('Com o prémio sobra tão pouco que só dá para pagar em dinheiro.'.tr,
                style: TextStyle(fontSize: 14, color: context.tema.textoSecundario)),
          ),
        _PaymentOption(
          icon: Icons.euro,
          label: 'Dinheiro (no local)'.tr,
          selected: _paymentMethod == 'cash' || _restoSoDinheiro,
          enabled: true,
          onTap: () => setState(() => _paymentMethod = 'cash'),
        ),
        _PaymentOption(
          icon: Icons.credit_card,
          label: store.stripeEnabled ? 'Cartão' : 'Cartão — brevemente',
          selected: _paymentMethod == 'card' && !_restoSoDinheiro,
          enabled: store.stripeEnabled && !_restoSoDinheiro,
          onTap: () => setState(() => _paymentMethod = 'card'),
        ),
        _PaymentOption(
          icon: Icons.phone_iphone,
          label: store.stripeEnabled ? 'MB Way' : 'MB Way — brevemente',
          selected: _paymentMethod == 'mbway' && !_restoSoDinheiro,
          enabled: store.stripeEnabled && !_restoSoDinheiro,
          onTap: () => setState(() => _paymentMethod = 'mbway'),
        ),
        // Mandato PSD2 — só no cartão e só até o 1.º ficar guardado.
        if (_paymentMethod == 'card' && !_restoSoDinheiro) const CardMandateNotice(),
        ],
        const SizedBox(height: Spacing.lg),
        _sectionTitle('Resumo'.tr),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(Spacing.lg),
          decoration: BoxDecoration(
            color: context.tema.superficie,
            borderRadius: BorderRadius.circular(context.tema.raioLg),
            border: Border.all(color: context.tema.divisor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _summaryRow(
                  'Serviço'.tr,
                  '${CleaningLabels.types[_cleaningType]} · '
                      '${_pricingMode == 'hourly' ? '$_hours h' : CleaningLabels.sizes[_homeSize]}'),
              if (_equipa > 1)
                _summaryRow('Equipa'.tr,
                    '{0} profissionais × {1} h'.trArgs([_equipa, _hours])),
              if (_scheduledAt != null)
                _summaryRow('Quando'.tr, _fmtDateTime(_scheduledAt!)),
              _summaryRow('Onde'.tr,
                  '${_streetCtrl.text.trim()}, ${_cityCtrl.text.trim()}'),
              _summaryRow(
                  'Recorrência'.tr, CleaningLabels.recurrences[_recurrence]!),
              if (quote != null && quote.teamSize > 1) ...[
                const Divider(height: Spacing.lg),
                _summaryRow(
                    'Trabalho'.tr,
                    '{0} × {1}'.trArgs([
                      quote.teamSize,
                      CleaningLabels.euro(quote.perProWorkCents)
                    ])),
                if (quote.productsFeeCents > 0)
                  _summaryRow('Produtos'.tr,
                      '+ ${CleaningLabels.euro(quote.productsFeeCents)}'),
                if (quote.travelFeeCents > 0)
                  _summaryRow(
                      CleaningLabels.travelFeeLabel(quote.travelDistanceKm),
                      '+ {0} × {1}'.trArgs([
                        quote.teamSize,
                        CleaningLabels.euro(quote.travelFeeCents)
                      ])),
                if (_descontoPremio > 0)
                  _summaryRow('Prémio do check-in'.tr, '- ${CleaningLabels.euro(_descontoPremio)}'),
                const Divider(height: Spacing.lg),
                _summaryRow(_descontoPremio > 0 ? 'A pagar'.tr : 'Total'.tr, CleaningLabels.euro(_aPagarCents),
                    bold: true),
                if (_paymentMethod == 'cash' && _descontoPremio == 0 && quote.shares.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: Spacing.xs),
                    child: Text(
                      {for (final x in quote.shares) x.shareCents}.length == 1
                          ? 'Em dinheiro: entregas {0} a cada profissional.'
                              .trArgs([CleaningLabels.euro(quote.shares.first.shareCents)])
                          : 'Em dinheiro: {0}.'.trArgs([
                              quote.shares
                                  .map((x) => 'vaga ${x.slot} ${CleaningLabels.euro(x.shareCents)}')
                                  .join(' · ')
                            ]),
                      key: const Key('limpeza_equipa_dinheiro_resumo'),
                      style: TextStyle(
                          color: context.tema.textoSecundario, fontSize: 12),
                    ),
                  ),
              ] else if (quote != null) ...[
                const Divider(height: Spacing.lg),
                _summaryRow('Base'.tr, CleaningLabels.euro(quote.baseCents)),
                if (quote.typeSurchargeCents > 0)
                  _summaryRow('Suplemento tipo'.tr,
                      '+ ${CleaningLabels.euro(quote.typeSurchargeCents)}'),
                if (quote.recurringDiscountCents > 0)
                  _summaryRow('Desconto recorrência'.tr,
                      '- ${CleaningLabels.euro(quote.recurringDiscountCents)}'),
                if (quote.productsFeeCents > 0)
                  _summaryRow('Produtos'.tr,
                      '+ ${CleaningLabels.euro(quote.productsFeeCents)}'),
                // Taxa de deslocação (19/11/2026): só a partir dos 10 km de
                // estrada; os km são os que o servidor devolve.
                if (quote.travelFeeCents > 0)
                  _summaryRow(
                      CleaningLabels.travelFeeLabel(quote.travelDistanceKm),
                      '+ ${CleaningLabels.euro(quote.travelFeeCents)}'),
                // Prémio do check-in (28/11/2026): o servidor desconta o mesmo valor.
                if (_descontoPremio > 0)
                  _summaryRow('Prémio do check-in'.tr, '- ${CleaningLabels.euro(_descontoPremio)}'),
                const Divider(height: Spacing.lg),
                _summaryRow(_descontoPremio > 0 ? 'A pagar'.tr : 'Total'.tr, CleaningLabels.euro(_aPagarCents),
                    bold: true),
              ],
            ],
          ),
        ),
        if (quote != null && quote.outOfArea)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.md),
            child: _TravelInfo(quote: quote),
          ),
        const SizedBox(height: Spacing.md),
        FaturaNifDoServico(controller: _faturaNif),
        const SizedBox(height: Spacing.md),
        Text(
          'Cancelamento grátis enquanto a profissional não estiver a caminho. Se já estiver a caminho, pagas só a deslocação dela (a partir de {0}).'
              .trArgs([CleaningLabels.euro(_cancelDeslocacaoMinCents)]),
          key: const Key('limpeza_politica_cancelamento'),
          style: TextStyle(color: context.tema.textoSuave, fontSize: 12),
        ),
      ],
    );
  }

  // ── helpers de UI ─────────────────────────────────────────────────────────

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Text(text,
            style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: context.tema.texto)),
      );

  Widget _choiceRow(List<Widget> children) => Wrap(
        spacing: Spacing.sm,
        runSpacing: Spacing.sm,
        children: children,
      );

  Widget _choice(String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: context.tema.marcaLavada,
      labelStyle: TextStyle(
        color: selected ? context.tema.marcaTexto : context.tema.textoSecundario,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(color: context.tema.textoSecundario)),
          ),
          Text(
            value,
            style: TextStyle(
              color: context.tema.texto,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontSize: bold ? 16 : 14,
            ),
          ),
        ],
      ),
    );
  }

  /// Dia e hora em Lisboa de um instante (nunca a hora do telemóvel).
  static String _fmtDateTime(DateTime instante) {
    final d = paredeLisboa(instante);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} às '
        '${two(d.hour)}:${two(d.minute)}';
  }
}

// ─── widgets internos ────────────────────────────────────────────────────────

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step, required this.titles});
  final int step;
  final List<String> titles;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          Spacing.lg, Spacing.md, Spacing.lg, 0),
      child: Row(
        children: [
          for (var i = 0; i < titles.length; i++) ...[
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: i <= step ? context.tema.marca : context.tema.divisor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            if (i < titles.length - 1) const SizedBox(width: Spacing.xs),
          ],
        ],
      ),
    );
  }
}

/// A frase de quando não há preço da limpeza (erros-visitante-2026-12-15).
/// Só a falta de rede fala na ligação; a recusa por permissão diz o que
/// fazer (entrar na conta) e o resto pede para tentar de novo.
String mensagemSemOrcamentoLimpeza(FalhaServidor? falha) {
  switch (falha) {
    case FalhaServidor.semRede:
      return 'Sem orçamento — verifica a ligação e tenta de novo.'.tr;
    case FalhaServidor.semPermissao:
      return 'Para ver o preço, entra ou cria conta.'.tr;
    case FalhaServidor.outra:
    case null:
      return 'Não foi possível calcular o preço. Tenta de novo.'.tr;
  }
}

class _QuoteCard extends StatelessWidget {
  const _QuoteCard({
    required this.quote,
    required this.loading,
    this.falha,
    this.onRetry,
  });
  final CleaningQuote? quote;
  final bool loading;

  /// Porque falhou o preço; com isto e sem preço o cartão deixa de rodar para
  /// sempre e diz o que se passa (erros-visitante-2026-12-15).
  final FalhaServidor? falha;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final q = quote;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
      ),
      child: !loading && q == null && falha != null
          ? Column(
              key: const Key('limpeza-sem-preco'),
              children: [
                Text(
                  mensagemSemOrcamentoLimpeza(falha),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: context.tema.texto),
                ),
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    child: Text('Tentar de novo'.tr),
                  ),
              ],
            )
          : loading || q == null
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : Row(
              children: [
                Icon(Icons.cleaning_services,
                    color: context.tema.marcaTexto, size: 28),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        CleaningLabels.euro(q.totalCents),
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: context.tema.texto),
                      ),
                      Text(
                        '≈ {0} h de serviço'.trArgs([(q.durationMin / 60).toStringAsFixed(q.durationMin % 60 == 0 ? 0 : 1)]),
                        style: TextStyle(
                            color: context.tema.textoSecundario, fontSize: 13),
                      ),
                      if (q.teamSize > 1)
                        Text(
                          '{0} profissionais'.trArgs([q.teamSize]),
                          style: TextStyle(
                              color: context.tema.textoSecundario, fontSize: 13),
                        ),
                      if (q.travelFeeCents > 0)
                        Text(
                          'inclui {0} de deslocação'.trArgs(
                              [CleaningLabels.euro(q.teamTravelFeeCents)]),
                          style: TextStyle(
                              color: context.tema.textoSecundario, fontSize: 13),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// Aviso por baixo da morada: a taxa de deslocação (com os km de estrada que
/// o servidor devolveu) ou, fora da área, que ainda não se faz lá a limpeza.
/// A menos de 10 km (taxa 0) não mostra nada.
class _TravelInfo extends StatelessWidget {
  const _TravelInfo({required this.quote});
  final CleaningQuote quote;

  @override
  Widget build(BuildContext context) {
    final fora = quote.outOfArea;
    if (!fora && quote.travelFeeCents <= 0) return const SizedBox.shrink();
    final texto = fora
        ? CleaningLabels.outOfAreaMessage(quote.maxDistanceKm)
        : '${CleaningLabels.travelFeeLabel(quote.travelDistanceKm)}: '
            '+ ${CleaningLabels.euro(quote.travelFeeCents)}';
    final cor = fora ? context.tema.erro : context.tema.textoSecundario;
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(fora ? Icons.block : Icons.directions_car_outlined,
              size: 18, color: cor),
          const SizedBox(width: Spacing.xs),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                color: cor,
                fontSize: 13,
                fontWeight: fora ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CleanerOption extends StatelessWidget {
  const _CleanerOption({
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(Spacing.md),
          decoration: BoxDecoration(
            color: context.tema.superficie,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            border: Border.all(
              color: selected ? context.tema.marca : context.tema.divisor,
              width: selected ? 2 : 1,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _PaymentOption extends StatelessWidget {
  const _PaymentOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? (selected ? context.tema.marcaTexto : context.tema.textoSecundario)
        : context.tema.textoSuave;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.all(Spacing.md),
          decoration: BoxDecoration(
            color: context.tema.superficie,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            border: Border.all(
              color: selected && enabled
                  ? context.tema.marca
                  : context.tema.divisor,
              width: selected && enabled ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: enabled
                            ? context.tema.texto
                            : context.tema.textoSuave,
                        fontWeight: FontWeight.w600)),
              ),
              if (selected && enabled)
                Icon(Icons.check_circle, color: context.tema.marcaTexto),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Tens 2 h de limpeza grátis (prémio do check-in)" — ligado por defeito (28/11/2026).
class _PremioCartao extends StatelessWidget {
  const _PremioCartao({required this.premio, required this.usar, required this.diferenca, required this.onMudar});
  final PremioServico premio;
  final bool usar;
  final bool diferenca;
  final ValueChanged<bool> onMudar;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('limpeza_premio_checkin'),
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: context.tema.marcaLavada,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(color: context.tema.marca.withValues(alpha: 0.35)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.card_giftcard, color: context.tema.marcaTexto),
            const SizedBox(width: Spacing.sm),
            Expanded(
              child: Text(
                'Tens {0} h de limpeza grátis (prémio do check-in)'.trArgs([premio.horas ?? 2]),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: context.tema.texto),
              ),
            ),
            Switch(
              key: const Key('limpeza_premio_usar'),
              value: usar,
              activeThumbColor: context.tema.marca,
              onChanged: onMudar,
            ),
          ]),
          Text(
            usar ? 'Usar o meu prémio: menos {0}.'.trArgs([CleaningLabels.euro(premio.valorCents)]) : 'Guardas o prémio para outra vez.'.tr,
            style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
          ),
          if (diferenca)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.xs),
              child: Text('O prémio paga {0} h de limpeza Standard. Pagas a diferença.'.trArgs([premio.horas ?? 2]),
                  key: const Key('limpeza_premio_diferenca'),
                  style: TextStyle(fontSize: 14, color: context.tema.textoSecundario)),
            ),
        ]),
      );
}
