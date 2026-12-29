import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vibration/vibration.dart';

import '../auth/auth_store.dart';
import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../widgets/order_edit/partner_order_edit_section.dart';
import '../widgets/bora_support_fab.dart';
import '../models/chat_message.dart';
import '../models/equipa_loja.dart';
import '../models/order_model.dart';
import '../models/restaurant_model.dart';
import '../widgets/chat_bubble_button.dart';
import 'chat_screen.dart';
import '../stores/order_store.dart';
import '../stores/partner_product_store.dart';
import '../stores/restaurant_store.dart';
import '../services/entrega_propria.dart';
import '../services/entrega_propria_localizacao.dart';
import '../services/entrega_semanal.dart';
import '../services/notification_service.dart';
import '../services/opcoes_legiveis.dart';
import '../services/partner_fatura_service.dart';
import '../widgets/notification_bell.dart';
import '../widgets/partner_fatura_linha.dart';
import '../services/sound_service.dart';
import '../services/incoming_job_alert.dart';
import '../stores/session_store.dart';
import '../utils/euros.dart' as euros;
import '../utils/hora_lisboa.dart';
import '../widgets/address_text.dart';
import '../widgets/origem_whatsapp_chip.dart';
import '../services/pedido_origem_service.dart';
import '../widgets/web_push_card.dart';
import '../widgets/partner/painel_avaliacoes_e_funil.dart';
import 'partner/partner_saude_loja_screen.dart';
import '../widgets/partner/partner_entregas_semanais_atalho.dart';
import '../widgets/partner/partner_agendados_atalho.dart';
import '../widgets/partner/cartao_modo_ocupado.dart';
import '../widgets/partner/mais_tempo_chips.dart';
import '../widgets/partner/quando_chamar_estafeta.dart';
import '../utils/fica_pronto.dart';
import '../services/quando_chamar_service.dart';
import '../services/interruptores_app.dart';
import '../widgets/partner/aviso_pagamento_estafeta.dart';
import '../services/modo_ocupado_service.dart';
import '../utils/nota_do_pedido.dart';
import 'partner/partner_destaque_bora_screen.dart';
import '../widgets/biometric_login_tile.dart';
import '../widgets/partner_weekly_closeout_card.dart';
import '../widgets/profile_switcher_button.dart';
import 'partner/moeda_guarda_balcao_screen.dart';
import '../widgets/partner/trocar_loja_topo.dart';
import 'partner/equipa/partner_equipa_screen.dart';
import 'partner/depois_entrega/partner_depois_entrega_screen.dart';
import 'partner/assistente_parceiro_screen.dart';
import 'partner/reservations/partner_reservations_home_screen.dart';
import 'connect/connect_payments_screen.dart';
import 'connect/connect_statement_screen.dart';
import 'partner/services/partner_services_hub_screen.dart';
import 'partner_call_driver_screen.dart';
import 'partner_dados_fiscais_screen.dart';
import 'partner_earnings_screen.dart';
import 'partner_hours_screen.dart';
import 'partner_products_screen.dart';
import 'profile_screen.dart';
import '../widgets/aviso_dados_fiscais_em_falta.dart';
import '../widgets/bora/bora_barra_separadores.dart';
import 'partner/farmacia/parceiro_prescricoes_screen.dart';
import 'partner/impressao/parceiro_impressoes_screen.dart' show ImpressaoPedidosCartao;
import '../widgets/partner/farmacia_painel.dart';

import '../widgets/partner/partner_lang_sync.dart';
import '../utils/pedido_agendado_pronto.dart';
import '../widgets/horas_pedido_agendado.dart';
import '../widgets/partner/agendados_contagem.dart';
import '../widgets/viagem_parceiro_letras.dart';
import '../l10n/tr.dart';
import '../widgets/cartao_fidelidade.dart';
import '../services/talao_cozinha_service.dart';
import 'partner/talao_cozinha_screen.dart';
class PartnerDashboardScreen extends StatefulWidget {
  const PartnerDashboardScreen({super.key, required this.restaurant});

  final RestaurantModel restaurant;

  /// Bloco F (10/11/2026, pedido do Danilo: "igual ao padrão Uber/Glovo"):
  /// a página única comprida passou a 4 separadores na barra de baixo.
  /// Pedidos (o de todos os dias), Menu (os produtos), Ganhos e Loja (o
  /// resto, em lista simples com ícone e texto). Lidos também pelos testes.
  static List<BoraSeparador> get separadores => [
    BoraSeparador(
      rotulo: 'Pedidos'.tr,
      icone: Icons.receipt_long_outlined,
      iconeAtivo: Icons.receipt_long,
    ),
    BoraSeparador(
      rotulo: 'Menu'.tr,
      icone: Icons.restaurant_menu_outlined,
      iconeAtivo: Icons.restaurant_menu,
    ),
    BoraSeparador(
      rotulo: 'Ganhos'.tr,
      icone: Icons.bar_chart_outlined,
      iconeAtivo: Icons.bar_chart,
    ),
    BoraSeparador(
      rotulo: 'Loja'.tr,
      icone: Icons.storefront_outlined,
      iconeAtivo: Icons.storefront,
    ),
  ];

  static const int pedidos = 0;
  static const int menu = 1;
  static const int ganhos = 2;
  static const int loja = 3;

  @override
  State<PartnerDashboardScreen> createState() => _PartnerDashboardScreenState();
}

/// As linhas do separador "Ganhos" do parceiro (eram botões soltos na
/// página única).
List<BoraLigacao> ligacoesDosGanhosParceiro({
  required VoidCallback aoVerDetalhe,
  required VoidCallback aoReceberPagamentos,
  required VoidCallback aoVerExtrato,
  required VoidCallback aoDadosFiscais,
}) =>
    [
      BoraLigacao(
        chave: 'detalhe_ganhos',
        icone: Icons.bar_chart,
        titulo: 'Ver detalhe de ganhos'.tr,
        subtitulo: 'Já transferido, por transferir e a entregar à Bora'.tr,
        aoTocar: aoVerDetalhe,
      ),
      BoraLigacao(
        chave: 'receber_pagamentos',
        icone: Icons.account_balance_outlined,
        titulo: 'Receber pagamentos'.tr,
        subtitulo: 'Configura como recebes pelo Bora'.tr,
        aoTocar: aoReceberPagamentos,
      ),
      BoraLigacao(
        chave: 'extrato',
        icone: Icons.receipt_long_outlined,
        titulo: 'Extrato'.tr,
        subtitulo: 'Movimentos, comissões e pagamentos'.tr,
        aoTocar: aoVerExtrato,
      ),
      BoraLigacao(
        chave: 'dados_fiscais',
        icone: Icons.verified_user_outlined,
        titulo: 'Dados fiscais'.tr,
        subtitulo: 'O que falta para a loja abrir ao público'.tr,
        aoTocar: aoDadosFiscais,
      ),
    ];

/// As linhas do separador "Loja" do parceiro. Aqui vive o que antes estava
/// em ícones sem texto no topo ("Mudar modo", "A minha conta") e os botões
/// soltos da página única que não são pedidos, menu nem ganhos.
List<BoraLigacao> ligacoesDaLojaParceiro({
  required bool reservasPro,
  required bool agendaMarcacoes,
  required VoidCallback aoAbrirHorarios,
  required VoidCallback aoAbrirReservasPro,
  required VoidCallback aoAbrirAgenda,
  required VoidCallback aoAbrirConta,
  required VoidCallback aoMudarModo,
  // nota-90 B20 (06/12/2026): "Equipa" só com feature_equipa_lojas ligado.
  bool equipa = false,
  VoidCallback? aoAbrirEquipa,
  // nota-90 B22 (06/12/2026): "Depois da entrega" só com
  // feature_agradecer_cliente ou feature_cupoes_loja ligado.
  bool depoisEntrega = false,
  VoidCallback? aoAbrirDepoisEntrega,
}) =>
    [
      BoraLigacao(
        chave: 'horarios',
        icone: Icons.schedule,
        titulo: 'Horários de funcionamento'.tr,
        subtitulo: 'Quando a loja abre e fecha'.tr,
        aoTocar: aoAbrirHorarios,
      ),
      if (reservasPro)
        BoraLigacao(
          chave: 'reservas_pro',
          icone: Icons.event_seat,
          titulo: 'Reservas Pro'.tr,
          subtitulo: 'Mesas e reservas dos clientes'.tr,
          aoTocar: aoAbrirReservasPro,
        ),
      if (agendaMarcacoes)
        BoraLigacao(
          chave: 'agenda_marcacoes',
          icone: Icons.calendar_month,
          titulo: 'Agenda de Marcações'.tr,
          subtitulo: 'Marcações, serviços, profissionais e financeiro'.tr,
          aoTocar: aoAbrirAgenda,
        ),
      if (equipa && aoAbrirEquipa != null)
        BoraLigacao(
          chave: 'equipa',
          icone: Icons.groups_outlined,
          titulo: 'Equipa'.tr,
          subtitulo: 'Convidar funcionários e escolher o que podem fazer'.tr,
          aoTocar: aoAbrirEquipa,
        ),
      if (depoisEntrega && aoAbrirDepoisEntrega != null)
        BoraLigacao(
          chave: 'depois_entrega',
          icone: Icons.volunteer_activism_outlined,
          titulo: 'Depois da entrega'.tr,
          subtitulo: 'Agradecer aos clientes e cupões da loja'.tr,
          aoTocar: aoAbrirDepoisEntrega,
        ),
      BoraLigacao(
        chave: 'minha_conta',
        icone: Icons.account_circle_outlined,
        titulo: 'A minha conta'.tr,
        subtitulo: 'Perfil, dados da conta e terminar sessão'.tr,
        aoTocar: aoAbrirConta,
      ),
      BoraLigacao(
        chave: 'mudar_modo',
        icone: Icons.swap_horiz,
        titulo: 'Mudar modo'.tr,
        subtitulo: 'Voltar a escolher: cliente, estafeta ou parceiro'.tr,
        aoTocar: aoMudarModo,
      ),
    ];

class _PartnerDashboardScreenState extends State<PartnerDashboardScreen> {
  // Bloco F (10/11/2026): separador da barra de baixo. O Menu só se monta na
  // 1.ª visita e volta a ler os produtos de cada vez que se abre — como
  // quando "Gerir produtos" empurrava o ecrã por cima.
  int _separador = PartnerDashboardScreen.pedidos;
  bool _menuAberto = false;
  int _aberturasMenu = 0;

  void _mudarSeparador(int i) {
    if (i == _separador) return;
    setState(() {
      _separador = i;
      if (i == PartnerDashboardScreen.menu) {
        _menuAberto = true;
        _aberturasMenu++;
      }
    });
  }

  final Set<String> _knownCreatedOrderIds = <String>{};
  final SoundService _soundService = SoundService();
  Timer? _vibrationTimer;

  /// 27/12/2026: acorda o ecrã quando um pedido agendado guardado chega à hora
  /// de tocar (sem isto só tocava na mudança seguinte da lista).
  Timer? _guardadosTimer;
  int _pendingReservationsCount = 0;
  final Set<String> _seenPendingReservationIds = <String>{};
  RealtimeChannel? _reservationsChannel;

  // Vertical Serviços / Barbearias — só mostra o atalho "Agenda de Marcações"
  // quando esta conta tem um service_provider associado (user_id = auth.uid()).
  bool _hasServiceProvider = false;
  // nota-90 B20 (06/12/2026): linha "Equipa" no separador Loja.
  bool _equipaLigada = false;
  // nota-90 B22 (06/12/2026): linha "Depois da entrega" no separador Loja.
  bool _agradecerLigado = false;
  bool _cupoesLigado = false;

  // REGRA 5 — modal "Continuar +10 min / Cancelar" aparece quando
  // dispatch_online_attempt_seconds >= dispatch_max_total_seconds_with_drivers_online
  // (1200s = 20 min de tentativas reais com drivers online, conta apenas
  // tempo COM drivers online — REGRA 4). Anti-spam: cada order_id só dispara
  // o modal UMA vez por sessão da app (após decisão, backend reseta o gate
  // via dispatch_partner_decision_at + dispatch_extended_until; nova janela
  // dispara nova entrada no Set quando o ID volta a ficar elegível — mas
  // dentro da mesma sessão guardamos para evitar re-mostrar).
  RealtimeChannel? _dispatchDecisionChannel;
  final Set<String> _shownDispatchModalForOrderIds = <String>{};

  // C3 (04/10/2026): os cartões "Ganhos hoje/semana/totais" vêm do servidor
  // (partner_ganhos_resumo) — a MESMA conta do "Ver detalhe de ganhos"
  // (order_financials / partner_store_share), só pedidos entregues.
  Map<String, dynamic>? _ganhos;
  int _entreguesVistos = -1;

  // A4: o que a loja recebe por pedido (partner_loja_recebe), em cêntimos.
  final Map<String, int> _lojaRecebeCents = <String, int>{};
  final Set<String> _lojaRecebePedidos = <String>{};

  // Origem do pedido (order_origem): 'whatsapp' = feito pelo robô de WhatsApp.
  // Só leitura; se falhar, o ecrã fica igual (sem etiqueta, sem erro).
  final Map<String, PedidoOrigem> _origemPorPedido = <String, PedidoOrigem>{};
  // pedido -> última vez que perguntámos e NÃO havia linha (o robô grava a
  // origem logo a seguir ao pedido; pedido recente volta a ser perguntado).
  final Map<String, DateTime> _origemSemLinha = <String, DateTime>{};
  final Set<String> _origemEmCurso = <String>{};
  DateTime? _origemFalhouEm;

  // Fatura ao cliente (28/10/2026): valor ao preço de balcão + NIF do pedido,
  // ao dia por tempo real (order_invoice_requests).
  final PartnerFaturaService _fatura = PartnerFaturaService();

  void _aoMudarFatura() {
    if (mounted) setState(() {});
  }

  // A5: pausa da loja (restaurants.pausa_ate). Valor local depois de mudar.
  DateTime? _pausaAteLocal;
  bool _pausaLocalDefinida = false;
  bool _aMudarPausa = false;
  bool _isShowingDispatchModal = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PartnerProductStore>().selectRestaurant(widget.restaurant);
      context.read<OrderStore>().loadOrders();
      unawaited(_loadPendingReservationsCount());
      _subscribeReservationsRealtime();
      _subscribeDispatchDecisionRealtime();
      // Verificar imediatamente se já há pedidos elegíveis (load inicial
      // pode trazer rows que já passaram o limite enquanto a app estava
      // fechada).
      unawaited(_checkPendingDispatchDecisions());
      // Defensive FCM token re-register on every dashboard boot.
      // Garante registo mesmo se partner_login_screen.saveTokenForPartner
      // falhou (token ainda não disponível na altura do login).
      NotificationService.instance
          .saveTokenForPartner(widget.restaurant.id)
          .ignore();
      unawaited(_checkServiceProvider());
      unawaited(_lerEquipaLigada());
      unawaited(_lerDepoisEntrega());
      unawaited(_carregarGanhos());
      _fatura.addListener(_aoMudarFatura);
      _fatura.ouvir(widget.restaurant.id);
    });
  }

  Future<void> _lerEquipaLigada() async {
    final ligada =
        await InterruptoresApp.instance.ligado(InterruptoresApp.equipaLojas);
    if (mounted && ligada != _equipaLigada) {
      setState(() => _equipaLigada = ligada);
    }
  }

  Future<void> _lerDepoisEntrega() async {
    final agradecer = await InterruptoresApp.instance
        .ligado(InterruptoresApp.agradecerCliente);
    final cupoes =
        await InterruptoresApp.instance.ligado(InterruptoresApp.cupoesLoja);
    if (mounted &&
        (agradecer != _agradecerLigado || cupoes != _cupoesLigado)) {
      setState(() {
        _agradecerLigado = agradecer;
        _cupoesLigado = cupoes;
      });
    }
  }

  Future<void> _carregarGanhos() async {
    try {
      final r = await Supabase.instance.client.rpc(
        'partner_ganhos_resumo',
        params: {'p_restaurant_id': widget.restaurant.id},
      );
      if (!mounted) return;
      if (r is Map && r['ok'] == true) {
        setState(() => _ganhos = Map<String, dynamic>.from(r));
      }
    } catch (e) {
      debugPrint('[PartnerDashboard] partner_ganhos_resumo: $e');
    }
  }

  /// Pede ao servidor o que a loja recebe dos pedidos que ainda não sabemos.
  void _pedirLojaRecebe(Iterable<OrderModel> orders) {
    final faltam = orders
        .map((o) => o.id)
        .where((id) => !_lojaRecebePedidos.contains(id))
        .toList();
    if (faltam.isEmpty) return;
    _lojaRecebePedidos.addAll(faltam);
    Supabase.instance.client.rpc(
      'partner_loja_recebe',
      params: {'p_order_ids': faltam},
    ).then((r) {
      if (!mounted || r is! Map) return;
      setState(() {
        r.forEach((k, v) {
          if (v is num) _lojaRecebeCents[k.toString()] = v.toInt();
        });
      });
    }).catchError((Object e) {
      debugPrint('[PartnerDashboard] partner_loja_recebe: $e');
      _lojaRecebePedidos.removeAll(faltam);
    });
  }

  /// Pede em lote a origem (app/whatsapp) dos pedidos que ainda não sabemos.
  /// Falhar (tabela sem existir, sem permissão) não mostra nada: só debugPrint.
  void _pedirOrigens(Iterable<OrderModel> orders) {
    final agora = DateTime.now();
    final falhou = _origemFalhouEm;
    if (falhou != null && agora.difference(falhou) < const Duration(minutes: 1)) {
      return;
    }
    final faltam = <String>[];
    for (final o in orders) {
      if (_origemPorPedido.containsKey(o.id)) continue;
      if (_origemEmCurso.contains(o.id)) continue;
      final tentou = _origemSemLinha[o.id];
      if (tentou != null) {
        final recente = agora.difference(o.createdAt) < const Duration(minutes: 15);
        if (!recente || agora.difference(tentou) < const Duration(seconds: 30)) {
          continue;
        }
      }
      faltam.add(o.id);
    }
    if (faltam.isEmpty) return;
    _origemEmCurso.addAll(faltam);
    carregarOrigensPedidos(faltam).then((r) {
      _origemEmCurso.removeAll(faltam);
      if (r == null) {
        _origemFalhouEm = DateTime.now();
        return;
      }
      final quando = DateTime.now();
      for (final id in faltam) {
        if (!r.containsKey(id)) _origemSemLinha[id] = quando;
      }
      if (!mounted || r.isEmpty) return;
      setState(() => _origemPorPedido.addAll(r));
    });
  }

  static String _hhmmLisboa(DateTime d) {
    final l = horaLisboa(d);
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dd(l.hour)}:${dd(l.minute)}';
  }

  double? _recebe(OrderModel o) {
    final c = _lojaRecebeCents[o.id];
    return c == null ? null : c / 100.0;
  }

  /// A loja mexeu no pedido ("marcar em falta"/acrescentar): o que fatura e o
  /// que recebe mudam, por isso voltam a ser pedidos ao servidor.
  void _refrescarPedido(OrderModel o) {
    _lojaRecebePedidos.remove(o.id);
    _pedirLojaRecebe([o]);
    unawaited(_fatura.atualizar([o.id]));
  }

  DateTime? _pausaAte(RestaurantModel r) =>
      _pausaLocalDefinida ? _pausaAteLocal : r.pausaAte;

  Future<void> _mudarPausa(int minutos) async {
    if (_aMudarPausa) return;
    setState(() => _aMudarPausa = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await Supabase.instance.client.rpc(
        'partner_pausar_loja',
        params: {'p_restaurant_id': widget.restaurant.id, 'p_minutos': minutos},
      );
      if (!mounted) return;
      if (r is Map && r['ok'] == true) {
        final ate = r['pausa_ate'] == null
            ? null
            : DateTime.tryParse(r['pausa_ate'].toString());
        setState(() {
          _pausaLocalDefinida = true;
          _pausaAteLocal = ate;
        });
        messenger.showSnackBar(SnackBar(
          content: Text(ate == null
              ? 'Loja a receber pedidos outra vez.'.tr
              : 'Loja em pausa até às {0}. Volta sozinha.'.trArgs([r['volta_as']])),
        ));
      } else {
        messenger.showSnackBar(SnackBar(
            content: Text('Não foi possível mudar a pausa. Tenta de novo.'.tr)));
      }
    } catch (e) {
      debugPrint('[PartnerDashboard] partner_pausar_loja: $e');
      messenger.showSnackBar(SnackBar(
          content: Text('Não foi possível mudar a pausa. Tenta de novo.'.tr)));
    } finally {
      if (mounted) setState(() => _aMudarPausa = false);
    }
  }

  Future<void> _escolherPausa() async {
    final minutos = await showModalBottomSheet<int>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('Pausar a loja'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                  'Os clientes veem "Fechada temporariamente" e não fazem pedidos. A loja volta sozinha.'.tr),
            ),
            for (final m in const [15, 30, 60])
              ListTile(
                leading: const Icon(Icons.pause_circle_outline),
                title: Text('{0} minutos'.trArgs([m])),
                onTap: () => Navigator.of(sheetCtx).pop(m),
              ),
            ListTile(
              leading: const Icon(Icons.nightlight_outlined),
              title: Text('Até fechar hoje'.tr),
              onTap: () => Navigator.of(sheetCtx).pop(-1),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (minutos == null || !mounted) return;
    await _mudarPausa(minutos);
  }

  /// Vertical Serviços — descobre se esta conta também é dona de um
  /// service_provider (barbearia/serviços). Só nesse caso o atalho aparece.
  /// Mudança aditiva e reversível — não afecta o fluxo do restaurante.
  Future<void> _checkServiceProvider() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null) return;
      final rows = await Supabase.instance.client
          .from('service_providers')
          .select('id')
          .eq('user_id', uid)
          .limit(1);
      if (!mounted) return;
      final has = (rows as List).isNotEmpty;
      if (has != _hasServiceProvider) {
        setState(() => _hasServiceProvider = has);
      }
    } catch (e) {
      debugPrint('[PartnerDashboard] _checkServiceProvider error: $e');
    }
  }

  Future<void> _loadPendingReservationsCount() async {
    try {
      final rows = await Supabase.instance.client
          .from('reservations')
          .select('id')
          .eq('restaurant_id', widget.restaurant.id)
          .eq('status', 'pending');
      if (!mounted) return;
      final list = (rows as List).cast<Map<String, dynamic>>();
      _seenPendingReservationIds
        ..clear()
        ..addAll(list.map((r) => r['id'].toString()));
      final count = list.length;
      if (count != _pendingReservationsCount) {
        setState(() => _pendingReservationsCount = count);
      }
    } catch (e) {
      debugPrint(
          '[PartnerDashboard] _loadPendingReservationsCount error: $e');
    }
  }

  void _subscribeReservationsRealtime() {
    if (_reservationsChannel != null) return;
    final channelName = 'partner_reservations_${widget.restaurant.id}';
    _reservationsChannel = Supabase.instance.client
        .channel(channelName)
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'reservations',
          callback: (payload) {
            if (!mounted) return;
            final rec = payload.newRecord;
            if (rec.isEmpty) return;
            if (rec['restaurant_id'] != widget.restaurant.id) return;
            if (rec['status'] != 'pending') return;
            final id = rec['id']?.toString();
            if (id == null || _seenPendingReservationIds.contains(id)) return;
            _seenPendingReservationIds.add(id);
            setState(() => _pendingReservationsCount += 1);
            // BUG 5 (2026-05-15) — som persistente para nova reserva pendente.
            // Mesmo padrão usado para pedidos novos (created). Idempotente.
            unawaited(_startSoundAndVibration());
            final clientName =
                (rec['client_name'] as String?)?.trim().isNotEmpty == true
                    ? rec['client_name'] as String
                    : 'cliente';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Nova reserva de {0}'.trArgs([clientName])),
                backgroundColor: context.tema.aviso,
                duration: const Duration(seconds: 4),
              ),
            );
            debugPrint(
                '[PartnerDashboard] realtime new pending reservation $id');
          },
        )
        .onPostgresChanges(
          // BUG A — escutar UPDATE para decrementar quando status sai de
          // 'pending' (aceitar/rejeitar/sentar/etc) e re-incrementar se
          // voltar para pending.
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'reservations',
          callback: (payload) {
            if (!mounted) return;
            final rec = payload.newRecord;
            if (rec.isEmpty) return;
            if (rec['restaurant_id'] != widget.restaurant.id) return;
            final id = rec['id']?.toString();
            if (id == null) return;
            final newStatus = rec['status'];
            final wasInSet = _seenPendingReservationIds.contains(id);
            if (newStatus != 'pending' && wasInSet) {
              _seenPendingReservationIds.remove(id);
              if (_pendingReservationsCount > 0) {
                setState(() => _pendingReservationsCount -= 1);
              }
              // BUG 5 (2026-05-15) — parar som quando deixar de haver
              // reservas pendentes. _stopSoundAndVibration() é idempotente.
              if (_pendingReservationsCount == 0) {
                _stopSoundAndVibration();
              }
              debugPrint(
                  '[PartnerDashboard] realtime pending→$newStatus reservation $id');
            } else if (newStatus == 'pending' && !wasInSet) {
              _seenPendingReservationIds.add(id);
              setState(() => _pendingReservationsCount += 1);
              debugPrint(
                  '[PartnerDashboard] realtime →pending reservation $id');
            }
          },
        )
      ..subscribe();
  }

  @override
  void dispose() {
    _fatura.removeListener(_aoMudarFatura);
    _fatura.dispose();
    _reservationsChannel?.unsubscribe();
    _reservationsChannel = null;
    _dispatchDecisionChannel?.unsubscribe();
    _dispatchDecisionChannel = null;
    _vibrationTimer?.cancel();
    _guardadosTimer?.cancel();
    _soundService.dispose();
    super.dispose();
  }

  // ── REGRA 5: Dispatch decision modal ─────────────────────────────────────
  // Quando o pedido está em callingDriver há ≥20 min de tentativas reais
  // (com drivers online — REGRA 4 já cuidou da contabilização no backend),
  // o parceiro precisa de decidir: continuar +10 min ou cancelar.
  void _subscribeDispatchDecisionRealtime() {
    if (_dispatchDecisionChannel != null) return;
    final channelName =
        'partner_dispatch_decision_${widget.restaurant.id}';
    _dispatchDecisionChannel = Supabase.instance.client
        .channel(channelName)
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'orders',
          callback: (payload) {
            if (!mounted) return;
            final rec = payload.newRecord;
            if (rec.isEmpty) return;
            if (rec['restaurant_id'] != widget.restaurant.id) return;
            _maybeShowDispatchModalFromRow(rec);
          },
        )
      ..subscribe();
  }

  Future<void> _checkPendingDispatchDecisions() async {
    try {
      final rows = await Supabase.instance.client
          .from('orders')
          .select(
            'id, status, dispatch_online_attempt_seconds, '
            'dispatch_partner_decision_at, dispatch_extended_until, '
            'vendor_name, estimated_total, price',
          )
          .eq('restaurant_id', widget.restaurant.id)
          .eq('status', OrderStatus.callingDriver.name)
          .filter('dispatch_partner_decision_at', 'is', null);
      if (!mounted) return;
      for (final row in (rows as List).cast<Map<String, dynamic>>()) {
        _maybeShowDispatchModalFromRow(row);
      }
    } catch (e) {
      debugPrint(
          '[PartnerDashboard] _checkPendingDispatchDecisions error: $e');
    }
  }

  void _maybeShowDispatchModalFromRow(Map<String, dynamic> rec) {
    if (!mounted) return;
    if (_isShowingDispatchModal) return;
    final id = rec['id']?.toString();
    if (id == null) return;
    if (_shownDispatchModalForOrderIds.contains(id)) return;
    if (rec['status'] != OrderStatus.callingDriver.name) return;
    if (rec['dispatch_partner_decision_at'] != null) return;
    final attemptRaw = rec['dispatch_online_attempt_seconds'];
    final attempts = attemptRaw is num ? attemptRaw.toInt() : 0;
    // Hardcoded threshold = default da setting dispatch_max_total_seconds_with_drivers_online.
    // Backend é a fonte de verdade; aqui só decidimos quando mostrar o modal.
    // Se admin reduzir a setting para 600s, o backend ainda dispara via realtime
    // quando attempts ≥ 600 — vamos mostrar nesse caso também (>= 600).
    // Para evitar mostrar prematuramente em ambientes onde a setting é maior,
    // usamos 1200s como gate mínimo aqui (≈20 min).
    if (attempts < 1200) return;
    _shownDispatchModalForOrderIds.add(id);
    final vendorName = rec['vendor_name'] as String? ?? 'Pedido'.tr;
    final totalRaw = rec['estimated_total'] ?? rec['price'];
    final total = totalRaw is num ? totalRaw.toDouble() : 0.0;
    unawaited(_showDispatchDecisionModal(
      orderId: id,
      vendorName: vendorName,
      total: total,
      attemptSeconds: attempts,
    ));
  }

  Future<void> _showDispatchDecisionModal({
    required String orderId,
    required String vendorName,
    required double total,
    required int attemptSeconds,
  }) async {
    if (!mounted) return;
    _isShowingDispatchModal = true;
    final minutes = (attemptSeconds / 60).floor();
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.local_shipping_outlined,
            size: 36, color: context.tema.aviso),
        title: Text('Sem estafetas disponíveis'.tr),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Já tentámos atribuir um estafeta ao pedido de "{0}" durante {1} minutos sem sucesso.'.trArgs([vendorName, minutes]),
              style: const TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 12),
            Text(
              'O que pretende fazer?'.tr,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Total: {0}'.trArgs([euros.eur(total)]),
              style: TextStyle(
                  fontSize: 13, color: context.tema.tintaMedia),
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: context.tema.erro),
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: Text('Cancelar pedido'.tr),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, 'continue_10min'),
            icon: const Icon(Icons.timer_outlined),
            label: Text('Continuar +10 min'.tr),
          ),
        ],
      ),
    );

    _isShowingDispatchModal = false;
    if (action == null || !mounted) return;

    try {
      await Supabase.instance.client.rpc(
        'partner_dispatch_decision',
        params: {'p_order_id': orderId, 'p_action': action},
      );
      if (!mounted) return;
      final msg = action == 'continue_10min'
          ? 'Continuamos a procurar estafeta…'.tr
          : 'Pedido cancelado.'.tr;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: action == 'continue_10min'
              ? context.tema.sucesso
              : context.tema.erro,
          duration: const Duration(seconds: 3),
        ),
      );
      debugPrint(
          '[PartnerDashboard] dispatch decision $action OK order=$orderId');
    } catch (e) {
      debugPrint(
          '[PartnerDashboard] partner_dispatch_decision error: $e');
      if (!mounted) return;
      // Permite re-tentar se RPC falhou.
      _shownDispatchModalForOrderIds.remove(orderId);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_semDetalhe(e, 'Não foi possível registar a decisão. Tente outra vez.'.tr)),
          backgroundColor: context.tema.erro,
        ),
      );
    }
  }

  Future<void> _startVibrationLoop() async {
    if (_vibrationTimer != null) return;
    if (!(await Vibration.hasVibrator())) return;
    Vibration.vibrate(duration: 400);
    _vibrationTimer =
        Timer.periodic(const Duration(milliseconds: 2500), (_) {
      Vibration.vibrate(duration: 400);
    });
  }

  void _stopVibrationLoop() {
    _vibrationTimer?.cancel();
    _vibrationTimer = null;
  }

  // BUG-PT-006 (2026-05-14) — helpers centralizados que combinam som +
  // vibração + timeout de segurança. Tudo passa por aqui para garantir
  // que os 3 ciclos param em sincronia.
  Future<void> _startSoundAndVibration() async {
    unawaited(_soundService.playLoop(som: SomBora.chamadaParceiro));
    unawaited(_startVibrationLoop());
    // 04/10/2026: o som repete até alguém aceitar ou recusar o pedido (como o
    // tablet da Glovo). Antes parava sozinho aos 60 s e o pedido ficava
    // esquecido. Pára quando já não há pedidos por aceitar
    // (`_handleNewOrders` → `_stopSoundAndVibration`).
  }

  void _stopSoundAndVibration() {
    unawaited(_soundService.stop());
    _stopVibrationLoop();
  }

  /// A5 (04/10/2026) — "Fica pronto em quanto tempo?" ao aceitar um pedido
  /// normal (entrega). Devolve os minutos escolhidos ou null se fechar.
  static const List<int> _kTempoPreparacao = [5, 10, 15, 20, 25, 30, 40, 45, 50, 60, 75, 90, 120];

  Future<int?> _escolherTempoPreparacao(int padrao) {
    return showModalBottomSheet<int>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(
                  'Aceitar pedido — fica pronto em quanto tempo?'.tr,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Chamamos o estafeta a tempo de chegar quando estiver pronto.'.tr,
                  style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in _kTempoPreparacao)
                      ChoiceChip(
                        label: Text('{0} min'.trArgs([m])),
                        selected: m == padrao,
                        onSelected: (_) => Navigator.of(sheetCtx).pop(m),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleTestMode() async {
    final authStore = context.read<AuthStore>();
    final sessionStore = context.read<SessionStore>();
    // TROCA DE MODO NAO E SAIR (2026-08-29). Aqui fazia-se `logout()` antes
    // de ir ao ecra de escolha — e por isso a escolha seguinte pedia sempre a
    // palavra-passe outra vez, mesmo a quem so queria mudar de perfil na
    // mesma conta. A sessao FICA; e o ecra de escolha que decide: com sessao
    // aberta troca por dentro, sem sessao e que manda entrar.
    //
    // `authStore` continua a ser lido acima porque limpamos as contas locais
    // em memoria — o que sai e a conta ACTIVA, nao a sessao.
    authStore.clearActiveAccountsKeepingSession();
    await sessionStore.clearRole();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  /// Pedido agendado ainda guardado (não toca): regra em [agendadoGuardado].
  bool _guardado(OrderModel o, RestaurantModel loja) => agendadoGuardado(
        o,
        DateTime.now(),
        lojaComFluxoProprio: loja.lojaNaoComida ||
            loja.entregaPropria ||
            EntregaSemanalEstado.instance.eSemanal(loja.id),
      );

  void _acordarNaHoraDoGuardado(
      List<OrderModel> orders, RestaurantModel loja) {
    _guardadosTimer?.cancel();
    _guardadosTimer = null;
    final horas = [
      for (final o in orders)
        if (_guardado(o, loja)) tocaNaLojaEm(o.scheduledFor!)
    ]..sort();
    if (horas.isEmpty) return;
    final falta = horas.first.difference(DateTime.now());
    _guardadosTimer = Timer(falta + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  void _handleNewOrders(List<OrderModel> todos, RestaurantModel loja) async {
    _acordarNaHoraDoGuardado(todos, loja);
    final orders = todos.where((o) => !_guardado(o, loja)).toList();
    final createdIds = orders
        .where((order) =>
            order.status == OrderStatus.created &&
            order.lojaPodeVer) // 18/12: toque/alerta só depois de pago (dinheiro toca logo)
        .map((order) => order.id)
        .toSet();

    if (createdIds.isNotEmpty) {
      // Só (re)inicia se houver pedidos created que ainda não tinham
      // sido vistos — evita recomeçar o som a cada rebuild.
      final hasNewOrders =
          createdIds.any((id) => !_knownCreatedOrderIds.contains(id));
      if (hasNewOrders) {
        // Bloco F (10/11/2026): pedido novo com a loja noutro separador →
        // volta a "Pedidos", onde estão os botões Aceitar/Recusar.
        if (mounted && _separador != PartnerDashboardScreen.pedidos) {
          setState(() => _separador = PartnerDashboardScreen.pedidos);
        }
        unawaited(_startSoundAndVibration());
        // Parte 1 (rodada 2) — alerta insistente full-screen (canal urgente) por
        // cada pedido NOVO; tocar abre a app (type 'new_order' já roteado pelo
        // handler de tap). Complementa o som in-app com heads-up do sistema.
        for (final order in orders) {
          if (order.status != OrderStatus.created) continue;
          if (_knownCreatedOrderIds.contains(order.id)) continue;
          IncomingJobAlert.show(
            id: order.id,
            type: 'new_order',
            title: '🔔 Novo pedido!'.tr,
            body: 'Toca para abrir e aceitar o pedido.'.tr,
            extraPayload: {'orderId': order.id},
          );
        }
      }
    } else {
      _stopSoundAndVibration();
    }

    // Pedidos que saíram de 'created' (aceites/expirados) → dispensa o alerta.
    for (final id in _knownCreatedOrderIds) {
      if (!createdIds.contains(id)) IncomingJobAlert.dismiss(id);
    }
    _knownCreatedOrderIds
      ..clear()
      ..addAll(createdIds);
  }

  String _ordersLabel(int count) {
    return count == 1 ? '1 pedido entregue'.tr : '{0} pedidos entregues'.trArgs([count]);
  }

  // ── Lojas que não são de comida (17/11/2026) — "Quando chamamos o estafeta?"

  /// Aceita um pedido de entrega de uma loja que não é de comida: a loja diz
  /// quando fica pronto (10 min a 14 dias) e o servidor chama o estafeta 8 min
  /// antes dessa hora (`partner_aceitar_pedido` com `p_prep_minutes` ou
  /// `p_pronto_em`). Fechar a folha sem escolher não aceita o pedido.
  Future<void> _aceitarLojaNaoComida(
      OrderModel order, RestaurantModel loja) async {
    final orderStore = context.read<OrderStore>();
    // 13/12/2026 (Danilo): nas lojas de entrega semanal/diária (ovos, Guarda
    // FC) a hora já é a janela que o cliente escolheu — aceita-se para essa
    // hora, sem perguntar "Quando chamamos o estafeta?".
    final semanal = EntregaSemanalEstado.instance;
    await semanal.verificarLoja(loja.id);
    if (!mounted) return;
    final janela = order.scheduledFor;
    final escolha = janela != null && semanal.horaDoCliente(loja.id, janela)
        ? EscolhaChamada.instante(
            janela.isBefore(DateTime.now()) ? DateTime.now() : janela)
        : await escolherQuandoChamarEstafeta(
            context,
            loja: loja,
            pedidoPara: order.scheduledFor,
          );
    if (escolha == null || !mounted) return;
    final instante = escolha.instante;
    var accepted = false;
    String? erro;
    if (instante == null) {
      accepted = await orderStore.restaurantAcceptOrder(order,
          prepMinutes: escolha.minutos);
    } else {
      final r = await aceitarPedidoProntoEm(order.id, instante);
      accepted = r.ok;
      erro = r.erro;
      if (accepted) {
        // Como o OrderStore faz depois de aceitar: o cartão deixa logo de
        // mostrar "Aceitar" (e de tocar); a hora chega pelo tempo real.
        order.status = OrderStatus.preparing;
        orderStore.refresh();
      }
    }
    cancelPartnerOrderNotification(order.id);
    // nota-90 B19: talão de cozinha sozinho ao aceitar (interruptor + escolha do aparelho).
    if (accepted) {
      unawaited(TalaoCozinhaService.instance.aoAceitar(order,
          loja: loja.name,
          restaurantId: loja.id,
          prontoEm: instante ??
              (escolha.minutos == null
                  ? null
                  : DateTime.now().add(Duration(minutes: escolha.minutos!)))));
    }
    if (!mounted) return;
    final shortId = order.id.length >= 6
        ? order.id.substring(0, 6).toUpperCase()
        : order.id.toUpperCase();
    final agora = DateTime.now();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(accepted
          ? 'Pedido aceite — #{0}. {1}.'.trArgs([shortId, textoFicaPronto(escolha.prontoEm(agora), agora)])
          : 'Não foi possível aceitar o pedido — #{0}.{1}'.trArgs([shortId, motivoAceitarComHora(erro)])),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final partnerStore = context.watch<PartnerProductStore>();
    final orderStore = context.watch<OrderStore>();
    final restaurantStore = context.watch<RestaurantStore>();
    final currentRestaurant = restaurantStore.restaurants.firstWhere(
      (r) => r.id == widget.restaurant.id,
      orElse: () => widget.restaurant,
    );
    final products = partnerStore.productsForRestaurant(widget.restaurant.id);
    final availableProducts =
        products.where((product) => product.isAvailable).length;

    // 18/12/2026: pedido novo com MB WAY/cartão por pagar não aparece à loja (nem o botão Aceitar).
    final partnerOrders = orderStore
        .partnerOrdersForRestaurant(widget.restaurant.name)
        .where((o) => !o.aguardaPagamentoParaLoja)
        .toList();

    // BUG-UI-04 (2026-05-20) — split active vs. history so the dashboard
    // doesn't accumulate every delivered/cancelled/rejected order forever.
    //
    // Decisão Danilo (2026-05-20): `rejected` é estado terminal (parceiro
    // recusou) e DEVE aparecer no histórico junto com delivered/cancelled —
    // NÃO ficar preso na lista activa. Os 3 estados terminais (delivered,
    // cancelled, rejected) saem do active e entram no historical bottom sheet.
    final activePartnerOrders = partnerOrders
        .where((o) =>
            o.status != OrderStatus.delivered &&
            o.status != OrderStatus.cancelled &&
            o.status != OrderStatus.rejected)
        .toList();
    // Festas: fila ordenada pela data agendada — "na hora" (sem data)
    // primeiro por chegada, depois as encomendas por proximidade da data.
    if (currentRestaurant.belongsTo(BusinessCategory.festas)) {
      activePartnerOrders.sort((a, b) {
        final sa = a.scheduledFor;
        final sb = b.scheduledFor;
        if (sa == null && sb == null) return a.createdAt.compareTo(b.createdAt);
        if (sa == null) return -1;
        if (sb == null) return 1;
        return sa.compareTo(sb);
      });
    }
    final historicalPartnerOrders = partnerOrders
        .where((o) =>
            o.status == OrderStatus.delivered ||
            o.status == OrderStatus.cancelled ||
            o.status == OrderStatus.rejected)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _handleNewOrders(activePartnerOrders, currentRestaurant);
    });

    // C3: ganhos do servidor; recarrega quando muda o nº de entregues.
    final entregues = partnerOrders
        .where((o) => o.status == OrderStatus.delivered)
        .length;
    if (entregues != _entreguesVistos) {
      _entreguesVistos = entregues;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_carregarGanhos());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _pedirLojaRecebe(partnerOrders);
        unawaited(_fatura.carregar(partnerOrders.map((o) => o.id)));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pedirOrigens(partnerOrders);
    });
    double cents(String k) => ((_ganhos?[k] as num?) ?? 0) / 100.0;
    int n(String k) => (_ganhos?[k] as num?)?.toInt() ?? 0;
    final todayEarnings = cents('hoje_cents');
    final weekEarnings = cents('semana_cents');
    final totalEarnings = cents('total_cents');
    final todayCount = n('hoje_pedidos');
    final weekCount = n('semana_pedidos');
    final totalCount = n('total_pedidos');
    final pausaAte = _pausaAte(currentRestaurant);
    final emPausa = pausaAte != null && pausaAte.isAfter(DateTime.now());

    final appBarForeground =
        theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary;
    final subtitleColor = appBarForeground.withValues(alpha: 0.7);

    NotificationService.setupBroadcastDeepLink(context);
    // Bloco F (10/11/2026): no separador Menu o ecrã dos produtos traz a sua
    // barra de título e o seu botão "+" — sem duas barras nem dois botões.
    final noMenu = _separador == PartnerDashboardScreen.menu;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: noMenu ? null : const BoraSupportFab(),
      appBar: noMenu
          ? null
          : AppBar(
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        elevation: 0,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.restaurant.name,
              overflow: TextOverflow.ellipsis,
            ),
            // M7 (08/11/2026): o dono de uma loja entende "aberta/fechada",
            // não "online/offline" (comparativo-concorrencia-2026-11, melhoria 5).
            // M10 (09/11/2026): o botão "Aberta/Fechada" saiu dos ícones da
            // barra para esta segunda linha — lá apertava o nome da loja até
            // "Loja D…" (achado da M8 e visto de novo no emulador da M10).
            Row(
              children: [
                InkWell(
                  key: const Key('estado_loja_barra'),
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await restaurantStore.toggleRestaurantOnline(
                          widget.restaurant.id, !currentRestaurant.isOnline);
                    } catch (_) {
                      // 2026-10-03: a falha deixou de ser muda (o store já repôs
                      // o estado real no ecrã).
                      messenger.showSnackBar(SnackBar(
                          content: Text(
                              'Não foi possível mudar o estado da loja. Verifica a ligação e tenta de novo.'.tr)));
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          currentRestaurant.isOnline
                              ? Icons.circle
                              : Icons.circle_outlined,
                          size: 12,
                          color: currentRestaurant.isOnline
                              ? Colors.greenAccent
                              : Colors.redAccent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          currentRestaurant.isOnline ? 'Aberta'.tr : 'Fechada'.tr,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: currentRestaurant.isOnline
                                ? Colors.greenAccent
                                : Colors.redAccent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    // Sem tipo de cozinha (loja demo no emulador) não fica um "·" solto.
                    widget.restaurant.cuisineType.trim().isEmpty
                        ? ''
                        : ' · ${widget.restaurant.cuisineType}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: subtitleColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
        // A forma `actions: [` fica assim de propósito: o teste
        // m10_consertos_m8 procura-a depois do Aberta/Fechada do título.
        // ignore: prefer_const_literals_to_create_immutables
        actions: [
          // nota-90 B20 (06/12/2026): trocar de loja (só com 2+ lojas e o
          // interruptor feature_equipa_lojas ligado; senão não ocupa espaço).
          TrocarLojaTopo(restaurantIdAtual: widget.restaurant.id),
          // [02/12/2026] PT/EN do painel, gravado na conta do parceiro.
          const PartnerLanguageToggle(),
          const NotificationBell(),
          // MULTI-PAPEL (2026-08-06) — só aparece com 2+ papéis; troca para
          // Cliente sem sair da sessão (ver `ProfileSwitcherButton`).
          const ProfileSwitcherButton(),
          // Bloco F (10/11/2026): "Mudar modo" e "A minha conta" (só ícones)
          // passaram para linhas com texto no separador Loja. "A minha conta"
          // (2026-09-07, App Store 5.1.1(v) e RGPD: apagar a conta dentro da
          // app) continua a abrir o ProfileScreen, agora com o nome à vista.
        ],
      ),
      body: IndexedStack(
        index: _separador,
        children: [
          // ── Separador "Pedidos" ────────────────────────────────────────
          _paginaDoSeparador([
                // [Web 07/10/2026] Só no navegador e só até a permissão
                // estar dada: regista o token em partner_push_tokens.
                const WebPushCard(role: 'partner'),
                // 11/11/2026 (farmácias): o cartão das receitas e pedidos especiais
                // passou a 18/11 para o topo fixo (topoFixo, no fim desta lista).
                // 17/11/2026 (A3 Guarda): impressões e personalizados, com toque persistente
                // enquanto houver algum por responder. Só lojas com o serviço ligado.
                ImpressaoPedidosCartao(restaurant: currentRestaurant),
                // 14/11/2026 (farmácias, bloco 2.1): botão grande "Abrir/Fechar a
                // loja agora" e atalho para o horário. Só farmácias.
                FarmaciaAbrirFecharCartao(
                  restaurant: currentRestaurant,
                  aoMudar: (abrir) async {
                    try {
                      await restaurantStore.toggleRestaurantOnline(
                          currentRestaurant.id, abrir);
                      return true;
                    } catch (_) {
                      return false;
                    }
                  },
                  aoAbrirHorario: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          PartnerHoursScreen(restaurant: currentRestaurant),
                    ),
                  ),
                ),
                // 10/11/2026 (missão fecho-contabilista, C3): barra vermelha
                // quando faltam dados para as Finanças (DAC7); toque abre o
                // ecrã "Dados fiscais". Bloco F: no 1.º separador, à vista.
                AvisoDadosFiscaisEmFalta(
                  papel: 'loja_parceira',
                  aoCompletar: (ctx) => Navigator.of(ctx).push(
                    MaterialPageRoute(
                      builder: (_) => PartnerDadosFiscaisScreen(
                        restaurantId: widget.restaurant.id,
                      ),
                    ),
                  ),
                ),
                if (currentRestaurant.reservationsEnabled &&
                    _pendingReservationsCount > 0) ...[
                  _PendingReservationsBadge(
                    count: _pendingReservationsCount,
                    onTap: () => Navigator.of(context)
                        .push(
                          MaterialPageRoute(
                            builder: (_) => PartnerReservationsHomeScreen(
                              restaurantId: currentRestaurant.id,
                              restaurantName: currentRestaurant.name,
                            ),
                          ),
                        )
                        // BUG A — refresh ao voltar de Reservas Pro.
                        .then((_) {
                      if (mounted) _loadPendingReservationsCount();
                    }),
                  ),
                  const SizedBox(height: 16),
                ],
                // 29/10 (auditoria 7.3): a pausa só faz sentido com a loja
                // ONLINE; offline o cartão era ruído.
                if (currentRestaurant.isOnline || emPausa)
                _PausaLojaCard(
                  emPausa: emPausa,
                  voltaAs: emPausa ? _hhmmLisboa(pausaAte) : null,
                  aMudar: _aMudarPausa,
                  onPausar: _escolherPausa,
                  onRetomar: () => _mudarPausa(0),
                ),
                // C6 (29/10/2026): modo ocupado +10/+20/+30 min. Só se desenha com o
                // interruptor partner_busy_mode_enabled ligado e a loja online.
                if (currentRestaurant.isOnline && !emPausa)
                  CartaoModoOcupado(
                    restaurantId: currentRestaurant.id,
                    inicial: EstadoOcupado(
                      extraMinutos: currentRestaurant.busyExtraMinutes,
                      ate: currentRestaurant.busyUntil,
                    ),
                  ),
                // Bloco F (10/11/2026): os ganhos, os botões de dinheiro, os
                // horários, os produtos e as definições da loja saíram daqui
                // para os separadores Ganhos, Menu e Loja (mais abaixo).
                const SizedBox(height: 16),
                if (historicalPartnerOrders.isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _showHistorySheet(
                          context, historicalPartnerOrders),
                      icon: const Icon(Icons.history, size: 18),
                      label: Text(
                          'Ver Histórico ({0})'.trArgs([historicalPartnerOrders.length])),
                    ),
                  ),
                _OrdersSection(
                  orders: activePartnerOrders,
                  loja: currentRestaurant,
                  farmacia: eFarmacia(currentRestaurant),
                  recebe: _recebe,
                  fatura: (o) => _fatura.de(o.id),
                  onPedidoEditado: _refrescarPedido,
                  origem: (o) => _origemPorPedido[o.id],
                  onAccept: (order) async {
                    // 17/11/2026: lojas que não são de comida (A3, festas,
                    // farmácias, supermercados, beleza) escolhem "Quando
                    // chamamos o estafeta?" — de 10 min a 14 dias. Substitui
                    // o aceitar das festas (festas_accept exigia a categoria
                    // PRINCIPAL festas e falhava na A3, que é loja + festas).
                    // Interruptor do painel admin "parceiro_quando_chamar_ligado"
                    // (desligado: estas lojas usam os minutos dos restaurantes).
                    if (currentRestaurant.lojaNaoComida &&
                        await InterruptoresApp.instance
                            .ligado(InterruptoresApp.quandoChamarParceiro)) {
                      if (!context.mounted) return;
                      await _aceitarLojaNaoComida(order, currentRestaurant);
                      return;
                    }
                    // A5 (04/10/2026): ao aceitar, a loja diz quanto tempo
                    // demora; o servidor chama o estafeta a tempo
                    // (aceite + preparação − 8 min). Sem escolha → não aceita.
                    final prep = await _escolherTempoPreparacao(
                        currentRestaurant.takeawayDefaultPrepMinutes);
                    if (prep == null || !context.mounted) return;
                    final accepted = await orderStore.restaurantAcceptOrder(
                      order,
                      prepMinutes: prep,
                    );
                    cancelPartnerOrderNotification(order.id);
                    // nota-90 B19: talão de cozinha sozinho ao aceitar.
                    if (accepted) {
                      unawaited(TalaoCozinhaService.instance.aoAceitar(order,
                          loja: currentRestaurant.name,
                          restaurantId: currentRestaurant.id,
                          prontoEm:
                              DateTime.now().add(Duration(minutes: prep))));
                    }
                    if (!context.mounted) return;
                    // BUG F (2026-05-13) — incluir o código do pedido
                    // para o parceiro identificar QUAL pedido em situacoes
                    // com varios pedidos simultaneos.
                    // app-15-11: o mesmo código dos cartões (6 primeiros).
                    final shortId = order.id.length >= 6
                        ? order.id.substring(0, 6).toUpperCase()
                        : order.id.toUpperCase();
                    final message = accepted
                        ? 'Pedido aceite — #{0}. Pronto em {1} min.'.trArgs([shortId, prep])
                        : 'Não foi possível aceitar o pedido — #{0}.'.trArgs([shortId]);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(message)),
                    );
                  },
                  onReject: (order) async {
                    final rejected =
                        await orderStore.restaurantRejectOrder(order);
                    cancelPartnerOrderNotification(order.id);
                    if (!context.mounted) return;
                    final shortId = order.id.length >= 6
                        ? order.id.substring(0, 6).toUpperCase()
                        : order.id.toUpperCase();
                    final message = rejected
                        ? 'Pedido rejeitado — #{0}.'.trArgs([shortId])
                        : 'Não foi possível rejeitar o pedido — #{0}.'.trArgs([shortId]);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(message)),
                    );
                  },
                  onCallDriver: (order) async {
                    final ready = await orderStore.restaurantMarkReady(order);
                    if (!context.mounted) return;
                    final shortId = order.id.length >= 6
                        ? order.id.substring(0, 6).toUpperCase()
                        : order.id.toUpperCase();
                    final message = ready
                        ? 'Estafeta a caminho — #{0}'.trArgs([shortId])
                        : orderStore.lastUpdateError == 'pedido_agendado' &&
                                order.scheduledFor != null
                            ? textoPedidoAgendadoAindaNao(order)
                            : 'Não foi possível chamar o estafeta — #{0}.'.trArgs([shortId]);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(message)),
                    );
                  },
                ),
                const SizedBox(height: 24),
                Text(
                  'Ações rápidas'.tr,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                // Bloco F: "Gerir produtos" deixou de ser botão — é o
                // separador "Menu" da barra de baixo.
                // 16/12/2026: a loja de entrega própria nunca chama estafeta.
                if (!widget.restaurant.entregaPropria)
                _ActionButton(
                  icon: Icons.local_shipping_outlined,
                  label: 'Chamar estafeta'.tr,
                  description:
                      'Cliente pediu ao balcão ou por telefone? Chama um estafeta para lhe levar a encomenda.'.tr,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PartnerCallDriverScreen(
                          restaurant: widget.restaurant,
                        ),
                      ),
                    );
                  },
                ),
                // Agendar pedidos (C5, 29/10/2026): só aparece com o interruptor ligado.
                PartnerAgendadosAtalho(restaurant: widget.restaurant),
                // Loja semanal (13/12/2026): encomendas da terça, por janela.
                PartnerEntregasSemanaisAtalho(restaurant: widget.restaurant),
          ],
              // 18/11/2026 (adendo 2, Farmácia da Sé): receitas e pedidos especiais
              // presos no topo do separador Pedidos — sempre à vista, sem puxar o ecrã.
              topoFixo: FarmaciaReceitasCartao(restaurant: currentRestaurant)),
          // ── Separador "Menu" ───────────────────────────────────────────
          // O antigo "Gerir produtos": o ecrã dos produtos inteiro, com a sua
          // barra de título e o seu botão "+". Só se monta na 1.ª visita.
          _menuAberto
              ? PartnerProductsScreen(
                  key: ValueKey('menu_$_aberturasMenu'),
                  restaurant: widget.restaurant,
                )
              : const SizedBox.shrink(),
          // ── Separador "Ganhos" ─────────────────────────────────────────
          _paginaDoSeparador([
            // 14/11/2026 (farmácias, bloco 2.5): condições à vista. Só farmácias.
            FarmaciaCondicoesCartao(
              restaurant: currentRestaurant,
              aoVerExtrato: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PartnerEarningsScreen(
                    restaurant: widget.restaurant,
                  ),
                ),
              ),
            ),
            _EarningsSummary(
              todayAmount: todayEarnings,
              weekAmount: weekEarnings,
              totalAmount: totalEarnings,
              todayLabel: _ordersLabel(todayCount),
              weekLabel: _ordersLabel(weekCount),
              totalLabel: _ordersLabel(totalCount),
            ),
            const SizedBox(height: 12),
            BoraListaLigacoes(
              ligacoes: ligacoesDosGanhosParceiro(
                aoVerDetalhe: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PartnerEarningsScreen(
                      restaurant: widget.restaurant,
                    ),
                  ),
                ),
                // Stripe Connect Fase 1 (2026-08-06) — para o parceiro isto é
                // "receber pelo Bora"; o onboarding abre no browser externo.
                aoReceberPagamentos: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        const ConnectPaymentsScreen(connectRole: 'partner'),
                  ),
                ),
                aoVerExtrato: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ConnectStatementScreen(),
                  ),
                ),
                // DAC7 (missão boom-burger 27/10): o que falta para a loja
                // abrir ao público e o formulário para o completar.
                aoDadosFiscais: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PartnerDadosFiscaisScreen(
                      restaurantId: widget.restaurant.id,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // M2 (2026-06-12) — fecho semanal read-only (transparência).
            PartnerWeeklyCloseoutCard(restaurantId: widget.restaurant.id),
            // nota-90 B23 (06/12/2026): assistente da loja (interruptor
            // feature_assistente_parceiro_ia; desligado não desenha nada).
            AssistenteParceiroCartao(restaurantId: widget.restaurant.id),
          ]),
          // ── Separador "Loja" ───────────────────────────────────────────
          _paginaDoSeparador([
            // [29/10/2026 · adendo 4, item 8] resumo das avaliações e funil dos
            // pratos (interruptores feature_resumo_avaliacoes_ia / feature_funil_pratos).
            // 05/12/2026: cartão de fidelidade (opcional, selo "Novidade").
            ParceiroCartaoFidelidadeCard(restaurantId: currentRestaurant.id),
            // nota-90 B36 (06/12/2026): Moeda da Guarda (só com o interruptor ligado).
            ParceiroMoedaGuardaCard(restaurantId: currentRestaurant.id),
            // nota-90 B19: talão de cozinha (some com feature_talao_cozinha desligado).
            TalaoCozinhaCartao(
              restaurantId: currentRestaurant.id,
              loja: currentRestaurant.name,
            ),
            // nota-90 B18 (06/12/2026): Destaque Bora (anúncios). Só com o
            // interruptor feature_destaque_bora ligado.
            ParceiroDestaqueBoraCard(restaurantId: currentRestaurant.id),
            ResumoAvaliacoesCard(restaurantId: currentRestaurant.id),
            FunilPratosCard(restaurantId: currentRestaurant.id),
            // nota-90 B16 (06/12/2026): Saúde da loja (interruptor
            // feature_saude_loja; desligado não desenha nada).
            SaudeLojaEntradaCard(restaurantId: currentRestaurant.id),
            _OverviewCard(
              totalProducts: products.length,
              availableProducts: availableProducts,
            ),
            const SizedBox(height: 16),
            BoraListaLigacoes(
              ligacoes: ligacoesDaLojaParceiro(
                reservasPro: currentRestaurant.reservationsEnabled,
                // Vertical Serviços / Barbearias — só com um
                // service_provider associado a esta conta.
                agendaMarcacoes: _hasServiceProvider,
                aoAbrirHorarios: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PartnerHoursScreen(
                      restaurant: currentRestaurant,
                    ),
                  ),
                ),
                aoAbrirReservasPro: () => Navigator.of(context)
                    .push(
                      MaterialPageRoute(
                        builder: (_) => PartnerReservationsHomeScreen(
                          restaurantId: currentRestaurant.id,
                          restaurantName: currentRestaurant.name,
                        ),
                      ),
                    )
                    // BUG A — refresh ao voltar de Reservas Pro.
                    .then((_) {
                  if (mounted) _loadPendingReservationsCount();
                }),
                aoAbrirAgenda: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const PartnerServicesHubScreen(),
                  ),
                ),
                // A conta do parceiro (2026-09-07): perfil e apagar a conta
                // dentro da app (App Store 5.1.1(v), RGPD).
                aoAbrirConta: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ProfileScreen()),
                ),
                aoMudarModo: _handleTestMode,
                equipa: _equipaLigada,
                aoAbrirEquipa: () {
                  final dono = ehDonoDaLoja(currentRestaurant.ownerId,
                      context.read<AuthStore>().userId);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PartnerEquipaScreen(
                        restaurantId: currentRestaurant.id,
                        restaurantName: currentRestaurant.name,
                        dono: dono,
                      ),
                    ),
                  );
                },
                depoisEntrega: _agradecerLigado || _cupoesLigado,
                aoAbrirDepoisEntrega: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PartnerDepoisEntregaScreen(
                      restaurantId: currentRestaurant.id,
                      restaurantName: currentRestaurant.name,
                      agradecer: _agradecerLigado,
                      cupoes: _cupoesLigado,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _ReservationsToggleCard(
              enabled: currentRestaurant.reservationsEnabled,
              onChanged: (value) => restaurantStore
                  .toggleReservationsEnabled(currentRestaurant.id, value),
            ),
            const SizedBox(height: 8),
            _TakeawayToggleCard(
              restaurant: currentRestaurant,
              onToggleTakeaway: (value) => restaurantStore
                  .toggleTakeawayEnabled(currentRestaurant.id, value),
              onToggleCurbside: (value) => restaurantStore
                  .toggleCurbsideEnabled(currentRestaurant.id, value),
              onPrepMinutesChanged: (minutes) =>
                  restaurantStore.setTakeawayDefaultPrepMinutes(
                      currentRestaurant.id, minutes),
            ),
            const SizedBox(height: 8),
            // L3 — login com biometria (esconde-se sem biometria).
            const BiometricLoginTile(
              role: 'partner',
              margin: EdgeInsets.zero,
            ),
          ]),
        ],
      ),
      bottomNavigationBar: BoraBarraSeparadores(
        separadores: PartnerDashboardScreen.separadores,
        atual: _separador,
        aoMudar: _mudarSeparador,
      ),
    );
  }

  /// Bloco F (10/11/2026): a moldura de cada separador — a mesma da página
  /// única de antes (margem de 16 e a rolar).
  /// [topoFixo] (18/11/2026) fica preso por cima da parte que rola.
  Widget _paginaDoSeparador(List<Widget> filhos, {Widget? topoFixo}) {
    final rola = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: filhos,
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: topoFixo == null
            ? rola
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [topoFixo, Expanded(child: rola)],
              ),
      ),
    );
  }

  /// BUG-UI-04 (2026-05-20) — Bottom sheet com pedidos finalizados
  /// (delivered / cancelled / rejected). Lista vem já ordenada
  /// desc por createdAt do `build()`.
  Future<void> _showHistorySheet(
    BuildContext context,
    List<OrderModel> history,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(context.tema.raioXl)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          builder: (_, scrollCtrl) {
            return Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: context.tema.divisor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      const Icon(Icons.history),
                      const SizedBox(width: 8),
                      Text(
                        'Histórico ({0})'.trArgs([history.length]),
                        style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.all(16),
                    itemCount: history.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final o = history[i];
                      final shortId = o.id.length >= 6
                          ? o.id.substring(0, 6).toUpperCase()
                          : o.id.toUpperCase();
                      final statusColor = o.status == OrderStatus.delivered
                          ? context.tema.sucessoTexto
                          : context.tema.erroTexto;
                      final statusLabel = o.status == OrderStatus.delivered
                          ? 'Entregue'.tr
                          : o.status == OrderStatus.cancelled
                              ? 'Cancelado'.tr
                              : 'Rejeitado'.tr;
                      final when = _formatHistoryDate(o.createdAt);
                      return Card(
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(context.tema.raioMd),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '#$shortId',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                      if (origemEhWhatsApp(
                                          _origemPorPedido[o.id]?.origem)) ...[
                                        const SizedBox(width: 8),
                                        OrigemWhatsAppChip(
                                            origem:
                                                _origemPorPedido[o.id]?.origem),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    _recebe(o) == null
                                        ? ''
                                        : 'Recebes {0}'.trArgs([euros.eur(_recebe(o)!)]),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              // Fatura ao cliente + NIF (28/10/2026).
                              ListenableBuilder(
                                listenable: _fatura,
                                builder: (_, __) =>
                                    PartnerFaturaLinha(fatura: _fatura.de(o.id)),
                              ),
                              const SizedBox(height: 4),
                              Builder(
                                builder: (_) {
                                  final name =
                                      (o.customerName ?? '').trim();
                                  final phone = (o.clientPhone ?? '').trim();
                                  final label = name.isNotEmpty
                                      ? (phone.isNotEmpty
                                          ? '$name · $phone'
                                          : name)
                                      : (phone.isNotEmpty
                                          ? 'Cliente · $phone'
                                          : 'Cliente');
                                  return Text(
                                    label,
                                    style: TextStyle(
                                        color: context.tema.pedra700),
                                  );
                                },
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    statusLabel,
                                    style: TextStyle(
                                      color: statusColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    when,
                                    style: TextStyle(
                                      color: context.tema.pedra600,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // app-15-11: dia e hora de Lisboa (o createdAt vem em UTC do servidor).
  String _formatHistoryDate(DateTime instante) {
    final dt = horaLisboa(instante);
    final now = horaLisboa(DateTime.now());
    final sameDay = dt.year == now.year &&
        dt.month == now.month &&
        dt.day == now.day;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (sameDay) return 'Hoje · {0}:{1}'.trArgs([hh, mm]);
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$dd/$mo · $hh:$mm';
  }
}

class _OrdersSection extends StatelessWidget {
  const _OrdersSection({
    required this.orders,
    this.loja,
    this.farmacia = false,
    required this.recebe,
    required this.fatura,
    required this.onPedidoEditado,
    required this.origem,
    required this.onAccept,
    required this.onReject,
    required this.onCallDriver,
  });

  final List<OrderModel> orders;

  /// 17/11/2026: a loja (lojas que não são de comida mudam a hora até 14 dias).
  final RestaurantModel? loja;

  /// 14/11/2026: a loja é uma farmácia (WhatsApp do cliente e "chega mais tarde").
  final bool farmacia;
  final double? Function(OrderModel) recebe;
  final FaturaDoPedido? Function(OrderModel) fatura;
  final void Function(OrderModel) onPedidoEditado;
  final PedidoOrigem? Function(OrderModel) origem;
  final Future<void> Function(OrderModel) onAccept;
  final Future<void> Function(OrderModel) onReject;
  final Future<void> Function(OrderModel) onCallDriver;

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) {
      return Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.tema.raioLg)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(Icons.event_available,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Nenhum pedido pendente no momento.'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 03/12/2026 (pedido-agendado-pronto, adendo do Danilo): os agendados já
    // aceites vão para a secção "Agendados", pela hora de ter PRONTO, com a
    // contagem. Lojas que não são de comida ficam como estavam.
    // 27/12/2026: os guardados (por aceitar, ainda longe da hora) também.
    bool guardado(OrderModel o) => agendadoGuardado(
          o,
          DateTime.now(),
          lojaComFluxoProprio: loja == null ||
              loja!.lojaNaoComida ||
              loja!.entregaPropria ||
              EntregaSemanalEstado.instance.eSemanal(loja!.id),
        );
    final grupos =
        separarAgendados(orders,
            lojaNaoComida: loja?.lojaNaoComida ?? false,
            guardado: guardado);
    Widget cartao(OrderModel order) => _PartnerOrderCard(
          order: order,
          loja: loja,
          farmacia: farmacia,
          recebe: recebe(order),
          fatura: fatura(order),
          onPedidoEditado: onPedidoEditado,
          origem: origem(order)?.origem,
          origemTelefone: origem(order)?.clientPhone,
          onAccept: onAccept,
          onReject: onReject,
          onCallDriver: onCallDriver,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final order in grupos.agora)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: cartao(order),
          ),
        if (grupos.agendados.isNotEmpty)
          CabecalhoAgendados(quantos: grupos.agendados.length),
        for (final order in grupos.agendados)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (guardado(order))
                  AvisoPedidoGuardado(pedido: order)
                else
                  ContagemProntoAgendado(pedido: order),
                cartao(order),
              ],
            ),
          ),
      ],
    );
  }
}

class _PartnerOrderCard extends StatefulWidget {
  const _PartnerOrderCard({
    required this.order,
    this.loja,
    this.farmacia = false,
    required this.recebe,
    required this.fatura,
    required this.onPedidoEditado,
    this.origem,
    this.origemTelefone,
    required this.onAccept,
    required this.onReject,
    required this.onCallDriver,
  });

  final OrderModel order;

  /// 17/11/2026: a loja do pedido ("Mudar quando fica pronto" até 14 dias).
  final RestaurantModel? loja;

  /// 14/11/2026: pedido de uma farmácia (WhatsApp do cliente e "chega mais tarde").
  final bool farmacia;
  /// A4: o que a loja recebe deste pedido (servidor). null = a carregar.
  final double? recebe;

  /// Fatura ao cliente deste pedido (valor de balcão + NIF). null = a carregar.
  final FaturaDoPedido? fatura;
  final void Function(OrderModel) onPedidoEditado;
  /// Origem do pedido (order_origem): 'whatsapp' mostra a etiqueta e o
  /// telefone do cliente. null/'app' = cartão como sempre.
  final String? origem;
  /// Telefone guardado em order_origem (usado se o pedido não trouxer um).
  final String? origemTelefone;
  final Future<void> Function(OrderModel) onAccept;
  final Future<void> Function(OrderModel) onReject;
  final Future<void> Function(OrderModel) onCallDriver;

  @override
  State<_PartnerOrderCard> createState() => _PartnerOrderCardState();
}

class _PartnerOrderCardState extends State<_PartnerOrderCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flashController;

  /// Anti double-tap durante a chamada `restaurantMarkReady`. Map por orderId
  /// para coexistir com o pattern usado no resto do dashboard parceiro.
  final Map<String, bool> _chamandobusy = {};

  bool get _isNew => widget.order.status == OrderStatus.created;

  @override
  void initState() {
    super.initState();
    _flashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _updateFlashing();
  }

  @override
  void didUpdateWidget(covariant _PartnerOrderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.order.status != widget.order.status) {
      _updateFlashing();
    }
  }

  void _updateFlashing() {
    if (_isNew) {
      _flashController.repeat(reverse: true);
    } else {
      _flashController.stop();
      _flashController.value = 0;
    }
  }

  @override
  void dispose() {
    _flashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _flashController,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: _buildContent(theme),
      ),
      builder: (context, child) {
        final highlight = theme.colorScheme.secondary.withValues(alpha: 0.22);
        final background = _isNew
            ? Color.lerp(context.tema.superficie, highlight, _flashController.value)!
            : context.tema.superficie;
        final elevation = _isNew ? 2.0 + (_flashController.value * 4) : 1.0;
        final borderSide = _isNew
            ? BorderSide(
                color: theme.colorScheme.secondary.withValues(alpha: 0.7),
                width: 1.2,
              )
            : BorderSide.none;
        return Card(
          color: background,
          elevation: elevation,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: borderSide,
          ),
          child: child,
        );
      },
    );
  }

  Widget _buildContent(ThemeData theme) {
    final order = widget.order;
    final isNew = _isNew;
    final shortId = order.id.length >= 6
        ? order.id.substring(0, 6).toUpperCase()
        : order.id.toUpperCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#$shortId',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: context.tema.pedra600,
                      letterSpacing: 0.5,
                    ),
                  ),
                  Text(
                    isNew ? 'Novo pedido'.tr : order.status.label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isNew ? theme.colorScheme.primary : null,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Recebes'.tr,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: context.tema.pedra600),
                ),
                Text(
                  widget.recebe == null
                      ? '…'
                      : euros.eur(widget.recebe!),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
        // Fatura ao cliente + NIF, junto ao "Recebes" (28/10/2026).
        PartnerFaturaLinha(fatura: widget.fatura),
        // 05/12/2026: prémio do cartão de fidelidade deste cliente.
        if (order.userId != null) PremioDoPedidoLinha(orderId: order.id),
        const SizedBox(height: 12),
        // ── Cliente ──────────────────────────────────────────────────────
        Row(
          children: [
            Expanded(
              child: ClienteDoPedido(
                nome: order.customerName,
                origem: widget.origem,
                telefonePedido: order.clientPhone,
                telefoneOrigem: widget.origemTelefone,
              ),
            ),
            if ((order.clientPhone ?? '').isNotEmpty)
              IconButton(
                icon: const Icon(Icons.phone, size: 20),
                tooltip: 'Ligar cliente'.tr,
                onPressed: () async {
                  final uri = Uri(scheme: 'tel', path: order.clientPhone!);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
              ),
            // 14/11/2026 (farmácias, bloco 2.4): WhatsApp do cliente.
            if (widget.farmacia)
              BotaoWhatsAppCliente(telefone: order.clientPhone),
            // Chat — sempre visível (não precisa de telefone). M11: badge.
            ChatBubbleButton(
              order: order,
              senderType: ChatSenderType.partner,
              chatTarget: ChatTarget.client,
              label: 'Chat cliente'.tr,
              compact: true,
            ),
          ],
        ),
        // ── Estafeta (aparece após aceitação) ────────────────────────────
        if (order.assignedDriverId != null) ...[
          // Viagem 03/12: o mesmo estafeta leva 2–3 pedidos desta loja.
          ViagemParceiroLetras(orderId: order.id, estado: order.status.name),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estafeta'.tr,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: context.tema.pedra600,
                      ),
                    ),
                    Text(
                      (order.driverPhone ?? '').isNotEmpty
                          ? order.driverPhone!
                          : 'Em trânsito'.tr,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if ((order.driverPhone ?? '').isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.phone, size: 20),
                  tooltip: 'Ligar estafeta'.tr,
                  onPressed: () async {
                    final uri = Uri(scheme: 'tel', path: order.driverPhone!);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    }
                  },
                ),
              // Chat — sempre visível (não precisa de telefone). M11: badge.
              ChatBubbleButton(
                order: order,
                senderType: ChatSenderType.partner,
                chatTarget: ChatTarget.driver,
                label: 'Chat estafeta'.tr,
                compact: true,
              ),
            ],
          ),
        ],
        if ((order.dropoffAddress ?? '').isNotEmpty ||
            order.destination != null)
          _InfoRow(
            label: 'Entrega'.tr,
            value: '',
            valueWidget: AddressText(
              rawAddress: order.dropoffAddress,
              coords: order.destination,
            ),
          ),
        // PROMPT C — Takeaway badges (banner discreto no topo + alerta curbside).
        if (order.isTakeaway) ...[
          const SizedBox(height: 8),
          _TakeawayBadge(order: order),
          const SizedBox(height: 6),
          _TakeawayPaymentIndicator(order: order),
        ],
        if (order.isTakeaway && order.takeawayIsCurbside) ...[
          const SizedBox(height: 8),
          _CurbsideAlert(info: order.takeawayCurbsideInfo),
        ],
        // pagar-na-loja (10/11/2026): em cada pedido com entrega, como o
        // estafeta paga (em dinheiro na recolha, ou já pago pela app).
        if (!order.isTakeaway &&
            !(widget.loja?.entregaPropria ?? false) &&
            AvisoPagamentoEstafeta.texto(order) != null) ...[
          const SizedBox(height: 8),
          AvisoPagamentoEstafeta(order: order),
        ],
        const SizedBox(height: 12),
        // Festas: a data agendada da encomenda, bem visível antes dos itens.
        if (order.scheduledFor != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFDF2F8),
              borderRadius: BorderRadius.circular(context.tema.raioSm),
              border: Border.all(color: const Color(0xFFFBCFE8)),
            ),
            // 03/12/2026: a regra da hora de PRONTO é só dos restaurantes com
            // entrega. Lojas que não são de comida (festas, farmácias, lojas)
            // e levantamentos ficam com a linha de antes (dia e hora).
            // 23/12/2026: entrega própria — o dia e o horário escolhido.
            child: (widget.loja?.entregaPropria ?? false)
                ? Text(
                    '{0}, {1}'.trArgs([
                      '${horaLisboa(order.scheduledFor!).day.toString().padLeft(2, '0')}/'
                          '${horaLisboa(order.scheduledFor!).month.toString().padLeft(2, '0')}',
                      textoEntregaEntre(janelaEntregaPropriaDe(order.scheduledFor!)),
                    ]),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: Color(0xFF9D174D),
                    ),
                  )
                : (widget.loja?.lojaNaoComida ?? false) || order.isTakeaway
                ? Text(
                    // app-15-11: dia e hora de Lisboa, não os do aparelho.
                    '📅 Encomenda para {0}/{1} às {2}:{3}{4}'.trArgs([horaLisboa(order.scheduledFor!).day.toString().padLeft(2, '0'), horaLisboa(order.scheduledFor!).month.toString().padLeft(2, '0'), horaLisboa(order.scheduledFor!).hour.toString().padLeft(2, '0'), horaLisboa(order.scheduledFor!).minute.toString().padLeft(2, '0'), order.prepTimeMinutes != null ? ' · aceite (${order.prepTimeMinutes} min)' : '']),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: Color(0xFF9D174D),
                    ),
                  )
                : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // app-15-11: dia de Lisboa, não o do aparelho.
                  '📅 Encomenda para {0}/{1}{2}'.trArgs([horaLisboa(order.scheduledFor!).day.toString().padLeft(2, '0'), horaLisboa(order.scheduledFor!).month.toString().padLeft(2, '0'), order.prepTimeMinutes != null ? ' · aceite (${order.prepTimeMinutes} min)' : '']),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: Color(0xFF9D174D),
                  ),
                ),
                const SizedBox(height: 2),
                // 03/12/2026 (pedido-agendado-pronto): a hora marcada é a
                // chegada ao cliente; a loja vê também a hora de ter PRONTO.
                HorasPedidoAgendado(
                  orderId: order.id,
                  entrega: order.scheduledFor!,
                  distanciaKm:
                      order.distanceKm > 0 ? order.distanceKm : null,
                  readyAtPromised: order.readyAtPromised,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Color(0xFF9D174D),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Text(
          'Itens'.tr,
          style:
              theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (order.items.isEmpty)
          Text(
            order.customerNotes?.isNotEmpty == true
                ? order.customerNotes!
                : 'Detalhes indisponíveis.'.tr,
          )
        else
          ...order.items.map(
            (item) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '• {0} × {1} — {2}'.trArgs([item.quantity, item.name, euros.eur(item.price * item.quantity)]),
                  ),
                  // Opções escolhidas pelo cliente (acompanhamentos, extras,
                  // toppings...) — o parceiro precisa de as ver para preparar.
                  // T1: displayOptions inclui o preço cobrado por extra.
                  if (item.displayOptions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 14, top: 1),
                      child: Text(
                        linhasDasOpcoes(item.displayOptions)
                            .map((l) => l.frase((r) => r.tr))
                            .join('\n'),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: context.tema.pedra600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        // Observações do cliente — sempre visíveis quando existem (nas
        // encomendas de festa levam sabores/dedicatórias; antes só apareciam
        // quando a lista de itens vinha vazia).
        if (order.items.isNotEmpty &&
            order.customerNotes?.isNotEmpty == true) ...[
          const SizedBox(height: 8),
          Text(
            '📝 ${order.customerNotes!}',
            style: TextStyle(
              fontSize: 12.5,
              fontStyle: FontStyle.italic,
              // [29/10/2026 · adendo 4, P1] nota a negrito quando traz a linha
              // dos talheres, para o parceiro não a perder.
              fontWeight: NotaDoPedido.temLinhaDeTalheres(order.customerNotes)
                  ? FontWeight.bold
                  : FontWeight.normal,
              color: context.tema.pedra700,
            ),
          ),
        ],
        // 2026-09-22 (parceiro-edita-pedido): acrescentar / marcar em falta,
        // com o estado de cada proposta. Esconde-se sozinho com o interruptor
        // order_edit_enabled desligado.
        PartnerOrderEditSection(
          order: order,
          onEditado: () => widget.onPedidoEditado(order),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            // PROMPT C — Takeaway: aceitar com ETA picker (8 opções) em vez de
            // accept directo. Restantes status takeaway tratam-se em
            // _buildTakeawayActionButton.
            if (order.isTakeaway &&
                order.status == OrderStatus.created) ...[
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _showTakeawayEtaPicker(order),
                  icon: const Icon(Icons.timer_outlined),
                  label: Text('Aceitar com ETA'.tr),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => widget.onReject(order),
                  icon: const Icon(Icons.close),
                  label: Text('Rejeitar'.tr),
                ),
              ),
            ] else if (order.status == OrderStatus.created) ...[
              Expanded(
                child: Semantics(
                  identifier: 'btn_aceitar_pedido',
                  child: ElevatedButton.icon(
                    onPressed: () {
                      widget.onAccept(order);
                    },
                    icon: const Icon(Icons.check),
                    label: Text('Aceitar pedido'.tr),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  identifier: 'btn_rejeitar_pedido',
                  child: OutlinedButton.icon(
                    onPressed: () {
                      widget.onReject(order);
                    },
                    icon: const Icon(Icons.close),
                    label: Text('Rejeitar'.tr),
                  ),
                ),
              ),
            ] else if (order.isTakeaway) ...[
              Expanded(child: _buildTakeawayActionButton(order)),
            ] else ...[
              Expanded(child: _buildBotaoEstafeta(order)),
            ],
          ],
        ),
        // 14/11/2026 (farmácias, bloco 3): "um produto só chega às HH:MM" — o
        // cliente escolhe esperar, tirar o produto ou cancelar sem custo.
        if (widget.farmacia)
          FarmaciaChegadaParceiro(
            key: ValueKey('chegada_${order.id}'),
            order: order,
          ),
        // C6 (29/10/2026): "Fica pronto às…" num pedido de entrega já aceite. Só se
        // desenha com o interruptor do modo ocupado ligado. 17/11/2026: nas lojas
        // que não são de comida é "Mudar quando fica pronto" (até 14 dias), sempre.
        if (order.status == OrderStatus.preparing &&
            !order.isTakeaway &&
            !(widget.loja?.entregaPropria ?? false))
          BotaoFicaProntoAs(
            orderId: order.id,
            atual: order.readyAtPromised,
            loja: widget.loja,
          ),
        // 05/12/2026 (Danilo): aceitou com X min e não chega? +2/+5/+10/+15 min.
        // O estafeta é chamado mais tarde e o cliente é avisado (partner_mais_tempo).
        if (order.status == OrderStatus.preparing &&
            !order.isTakeaway &&
            order.scheduledFor == null &&
            !(widget.loja?.lojaNaoComida ?? false))
          MaisTempoChips(
            key: ValueKey('mais_tempo_${order.id}'),
            orderId: order.id,
            prontoAs: order.readyAtPromised == null
                ? null
                : hhmmLisboa(order.readyAtPromised!),
          ),
        // nota-90 B19: reimprimir o talão de cozinha de um pedido aceite.
        if (order.status == OrderStatus.preparing && widget.loja != null)
          BotaoImprimirTalao(
            key: ValueKey('talao_${order.id}'),
            order: order,
            loja: widget.loja!.name,
            restaurantId: widget.loja!.id,
          ),
      ],
    );
  }

  Future<void> _chamarEstafeta(OrderModel order) async {
    final orderId = order.id;
    if (_chamandobusy[orderId] == true) return;

    setState(() => _chamandobusy[orderId] = true);
    try {
      await widget.onCallDriver(order);
    } finally {
      if (mounted) {
        setState(() => _chamandobusy.remove(orderId));
      }
    }
  }

  // ─── Takeaway actions (PROMPT C) ─────────────────────────────────────────

  /// Opções de ETA mostradas no bottom sheet (BR §14.9c).
  static const List<int> _kTakeawayEtaOptions = [3, 5, 10, 15, 20, 30, 45, 60];

  /// Abre bottom sheet com 8 opções de ETA. Default destacado = restaurante
  /// `takeawayDefaultPrepMinutes` (fallback 15). Ao confirmar, chama RPC
  /// `partner_takeaway_accept(p_order_id, p_prep_minutes)`.
  Future<void> _showTakeawayEtaPicker(OrderModel order) async {
    final orderId = order.id;
    if (_chamandobusy[orderId] == true) return;

    final restaurantStore = context.read<RestaurantStore>();
    int defaultMinutes = 15;
    final vendor = order.vendorName;
    if (vendor != null) {
      final matches = restaurantStore.restaurants.where((r) => r.name == vendor);
      if (matches.isNotEmpty) {
        defaultMinutes = matches.first.takeawayDefaultPrepMinutes;
      }
    }

    final chosen = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: false,
      builder: (sheetCtx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: context.tema.divisor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'Aceitar pedido — tempo de preparação'.tr,
                  style:
                      const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Text(
                  'O cliente será notificado com este tempo.'.tr,
                  style: TextStyle(fontSize: 12, color: context.tema.pedra500),
                ),
              ),
              const SizedBox(height: 8),
              ..._kTakeawayEtaOptions.map((mins) {
                final isDefault = mins == defaultMinutes;
                return ListTile(
                  leading: Icon(
                    Icons.timer_outlined,
                    color: isDefault ? context.tema.sucesso : null,
                  ),
                  title: Text(
                    '{0} minutos'.trArgs([mins]),
                    style: TextStyle(
                      fontWeight:
                          isDefault ? FontWeight.w700 : FontWeight.w500,
                      color: isDefault ? context.tema.sucesso : null,
                    ),
                  ),
                  trailing: isDefault
                      ? Text(
                          'Padrão'.tr,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.tema.sucesso,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : null,
                  onTap: () => Navigator.of(sheetCtx).pop(mins),
                );
              }),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );

    if (chosen == null || !mounted) return;

    // BUG-PT-006 (2026-05-14) — parar som/vibração IMEDIATAMENTE quando o
    // parceiro confirma a ETA, sem esperar pelo round-trip do realtime
    // a propagar status=preparing. Takeaway não passa por callingDriver,
    // logo a condição lógica de paragem chega tarde — UX inaceitável.
    //
    // O dashboard parent é onde vive o SoundService. Procurar pelo state
    // ancestor e chamar o helper centralizado.
    _PartnerDashboardScreenState? dashState =
        context.findAncestorStateOfType<_PartnerDashboardScreenState>();
    dashState?._stopSoundAndVibration();

    setState(() => _chamandobusy[orderId] = true);
    try {
      await Supabase.instance.client.rpc(
        'partner_takeaway_accept',
        params: {
          'p_order_id': orderId,
          'p_prep_minutes': chosen,
        },
      );
      // nota-90 B19: talão de cozinha sozinho ao aceitar.
      final loja = widget.loja;
      if (loja != null) {
        unawaited(TalaoCozinhaService.instance.aoAceitar(order,
            loja: loja.name,
            restaurantId: loja.id,
            prontoEm: DateTime.now().add(Duration(minutes: chosen))));
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Pedido aceite — pronto em {0} min'.trArgs([chosen])),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_semDetalhe(e, 'Não foi possível aceitar o pedido. Tente outra vez.'.tr)),
            backgroundColor: context.tema.erroTexto,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _chamandobusy.remove(orderId));
    }
  }

  /// Chama RPC `partner_takeaway_mark_ready(p_order_id)`. Servidor muda status
  /// para readyForPickup e dispara push ao cliente (notify-client).
  Future<void> _markTakeawayReady(OrderModel order) async {
    final orderId = order.id;
    if (_chamandobusy[orderId] == true) return;

    setState(() => _chamandobusy[orderId] = true);
    try {
      await Supabase.instance.client.rpc(
        'partner_takeaway_mark_ready',
        params: {'p_order_id': orderId},
      );
      if (mounted) {
        final code = order.takeawayPickupCode ?? '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(code.isEmpty
                ? 'Cliente notificado'.tr
                : 'Cliente notificado — código de levantamento: {0}'.trArgs([code])),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_semDetalhe(e, 'Não foi possível marcar como pronto. Tente outra vez.'.tr)),
            backgroundColor: context.tema.erroTexto,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _chamandobusy.remove(orderId));
    }
  }

  /// Chama RPC `partner_takeaway_mark_picked_up(p_order_id)`. Servidor muda
  /// status para delivered (takeaway não tem estafeta).
  Future<void> _markTakeawayPickedUp(OrderModel order) async {
    final orderId = order.id;
    if (_chamandobusy[orderId] == true) return;

    setState(() => _chamandobusy[orderId] = true);
    try {
      await Supabase.instance.client.rpc(
        'partner_takeaway_mark_picked_up',
        params: {'p_order_id': orderId},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Levantamento confirmado — bom dia!'.tr),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_semDetalhe(e, 'Não foi possível marcar como levantado. Tente outra vez.'.tr)),
            backgroundColor: context.tema.erroTexto,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _chamandobusy.remove(orderId));
    }
  }

  /// Botão CTA específico para pedidos takeaway, consoante o status actual.
  /// Substitui o `_buildBotaoEstafeta` (que é só para delivery).
  Widget _buildTakeawayActionButton(OrderModel order) {
    final busy = _chamandobusy[order.id] == true;
    switch (order.status) {
      case OrderStatus.preparing:
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: busy ? null : () => _markTakeawayReady(order),
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.notifications_active),
            label: Text(busy ? 'A marcar...'.tr : 'Marcar como Pronto'.tr),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.tema.destaque2,
              foregroundColor: context.tema.sobreDestaque2,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        );
      case OrderStatus.readyForPickup:
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: busy ? null : () => _markTakeawayPickedUp(order),
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline),
            label: Text(busy
                ? 'A confirmar...'.tr
                : 'Cliente apareceu — Confirmar levantamento'.tr),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.tema.acao,
              foregroundColor: context.tema.sobreAcao,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        );
      case OrderStatus.delivered:
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.check_circle),
            label: Text('Levantado ✓'.tr),
            style: ElevatedButton.styleFrom(
              disabledBackgroundColor: context.tema.marca,
              disabledForegroundColor: context.tema.sobreMarca,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        );
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.cancel_outlined),
            label: Text(order.status.label),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              foregroundColor: context.tema.pedra500,
            ),
          ),
        );
      case OrderStatus.created:
      case OrderStatus.callingDriver:
      case OrderStatus.driverAccepted:
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        // Estados não esperados em takeaway — defensivo.
        return const SizedBox.shrink();
    }
  }

  // ─── Entrega própria (16/12/2026, Ovos Fulfaro) ──────────────────────────

  /// A loja entrega ela própria: em vez de "Chamar estafeta já", o dono marca
  /// "A caminho" e depois "Entregue" (RPC `entrega_propria_marcar`). Em
  /// dinheiro, "Entregue" deixa também o pagamento como recebido (servidor).
  Future<void> _marcarEntregaPropria(OrderModel order, String acao) async {
    final orderId = order.id;
    if (_chamandobusy[orderId] == true) return;
    setState(() => _chamandobusy[orderId] = true);
    try {
      final r = await Supabase.instance.client.rpc('entrega_propria_marcar',
          params: {'p_order_id': orderId, 'p_acao': acao});
      final ok = r is Map && r['ok'] == true;
      // Posição ao vivo (adendo 16/12): só deste pedido; pára ao "Entregue".
      var semGps = false;
      if (ok && acao == 'a_caminho') {
        semGps = !await EntregaPropriaLocalizacao.instance.iniciar(orderId);
      } else if (ok) {
        EntregaPropriaLocalizacao.instance.parar(orderId);
      }
      if (!mounted) return;
      final erro = r is Map ? '${r['error'] ?? ''}' : '';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? (acao == 'entregue'
                ? 'Pedido entregue.'.tr
                : semGps
                    ? 'A caminho — o cliente foi avisado. Sem localização, não vê o mapa a mexer.'.tr
                    : 'A caminho — o cliente foi avisado e vê a tua posição no mapa.'.tr)
            : erro == 'pagamento_por_confirmar'
                ? 'O pagamento na app ainda não está confirmado.'.tr
                : 'Não foi possível marcar. Tente outra vez.'.tr),
        backgroundColor: ok ? null : context.tema.erroTexto,
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_semDetalhe(e, 'Não foi possível marcar. Tente outra vez.'.tr)),
        backgroundColor: context.tema.erroTexto,
      ));
    } finally {
      if (mounted) setState(() => _chamandobusy.remove(orderId));
    }
  }

  Widget _botaoEntregaPropria(OrderModel order, bool busy,
      {required String acao, required String texto, required IconData icone, required String idSemantico}) {
    return SizedBox(
      width: double.infinity,
      child: Semantics(
        identifier: idSemantico,
        child: ElevatedButton.icon(
          onPressed: busy ? null : () => _marcarEntregaPropria(order, acao),
          icon: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Icon(icone),
          label: Text(busy ? 'A marcar...'.tr : texto),
          style: ElevatedButton.styleFrom(
            backgroundColor: context.tema.destaque2,
            foregroundColor: context.tema.sobreDestaque2,
            minimumSize: const Size(double.infinity, 48),
          ),
        ),
      ),
    );
  }

  Widget _buildBotaoEntregaPropria(OrderModel order, bool busy) {
    switch (order.status) {
      case OrderStatus.preparing:
        return _botaoEntregaPropria(order, busy,
            acao: 'a_caminho',
            texto: 'A caminho'.tr,
            icone: Icons.local_shipping_outlined,
            idSemantico: 'btn_entrega_propria_a_caminho');
      case OrderStatus.callingDriver:
      case OrderStatus.driverAccepted:
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return _botaoEntregaPropria(order, busy,
            acao: 'entregue',
            texto: 'Entregue'.tr,
            icone: Icons.check_circle_outline,
            idSemantico: 'btn_entrega_propria_entregue');
      case OrderStatus.delivered:
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.check_circle),
            label: Text('Entregue ✓'.tr),
            style: ElevatedButton.styleFrom(
              disabledBackgroundColor: context.tema.marca,
              disabledForegroundColor: context.tema.sobreMarca,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        );
      case OrderStatus.created:
      case OrderStatus.readyForPickup:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return const SizedBox.shrink();
    }
  }

  Widget _buildBotaoEstafeta(OrderModel order) {
    final busy = _chamandobusy[order.id] == true;

    // 16/12/2026 entrega própria (Ovos Fulfaro): nunca se chama estafeta.
    if (widget.loja?.entregaPropria ?? false) {
      return _buildBotaoEntregaPropria(order, busy);
    }

    switch (order.status) {
      case OrderStatus.preparing:
        final botaoChamar = SizedBox(
          width: double.infinity,
          child: Semantics(
            identifier: 'btn_chamar_estafeta',
            child: ElevatedButton.icon(
              onPressed: busy ? null : () => _chamarEstafeta(order),
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.delivery_dining),
              label: Text(busy ? 'A chamar...'.tr : 'Chamar estafeta já'.tr),
              style: ElevatedButton.styleFrom(
                backgroundColor: context.tema.destaque2,
                foregroundColor: context.tema.sobreDestaque2,
                minimumSize: const Size(double.infinity, 48),
              ),
            ),
          ),
        );
        // 26/12/2026 (caso Mileu): agendado de comida só chama na hora.
        if (order.scheduledFor == null ||
            (widget.loja?.lojaNaoComida ?? false)) {
          return botaoChamar;
        }
        return BotaoSoNaHoraAgendado(
          key: ValueKey('chamar_${order.id}'),
          pedido: order,
          botao: botaoChamar,
        );

      case OrderStatus.callingDriver:
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: null,
            icon: const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white70,
              ),
            ),
            label: Text('À procura de estafeta...'.tr),
            style: ElevatedButton.styleFrom(
              disabledBackgroundColor: context.tema.pedra400,
              disabledForegroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        );

      case OrderStatus.driverAccepted:
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.directions_bike),
            label: Text('Estafeta a caminho'.tr),
            style: ElevatedButton.styleFrom(
              disabledBackgroundColor: context.tema.pedra400,
              disabledForegroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        );

      case OrderStatus.delivered:
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.check_circle),
            label: Text('Entregue ✓'.tr),
            style: ElevatedButton.styleFrom(
              disabledBackgroundColor: context.tema.marca,
              disabledForegroundColor: context.tema.sobreMarca,
              minimumSize: const Size(double.infinity, 48),
            ),
          ),
        );

      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.cancel_outlined),
            label: Text(order.status.label),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              foregroundColor: context.tema.pedra500,
            ),
          ),
        );

      // PROMPT C (2026-05-14) — pedidos takeaway são roteados via
      // _buildTakeawayActionButton (chamado do Row em _buildContent). Este
      // ramo cobre o caso defensivo de delivery alcançar readyForPickup
      // (não deveria acontecer; servidor é authoritative).
      case OrderStatus.readyForPickup:
        return const SizedBox.shrink();

      case OrderStatus.created:
        return const SizedBox.shrink();
    }
  }
}

/// PROMPT C — Badge discreto no card de pedido takeaway. Distingue
/// visualmente da lista de delivery e mostra ETA quando preparing.
class _TakeawayBadge extends StatelessWidget {
  const _TakeawayBadge({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    final code = order.takeawayPickupCode;
    final readyAt = order.takeawayReadyAt;
    final prep = order.takeawayPrepMinutes;

    String detail;
    if (order.status == OrderStatus.readyForPickup && code != null) {
      detail = 'Código: {0}'.trArgs([code]);
    } else if (order.status == OrderStatus.preparing && readyAt != null) {
      final pronto = horaLisboa(readyAt); // app-15-11: hora de Lisboa, não UTC
      final hh = pronto.hour.toString().padLeft(2, '0');
      final mm = pronto.minute.toString().padLeft(2, '0');
      detail = 'Pronto às {0}:{1}'.trArgs([hh, mm]);
    } else if (order.status == OrderStatus.preparing && prep != null) {
      detail = '~{0} min'.trArgs([prep]);
    } else {
      detail = 'Cliente vai levantar'.tr;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.tema.sucesso.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
            color: context.tema.sucesso.withValues(alpha: 0.3), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shopping_bag_outlined,
              size: 16, color: context.tema.sucesso),
          const SizedBox(width: 6),
          Text(
            'Takeaway · {0}'.trArgs([detail]),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.tema.sucesso,
            ),
          ),
        ],
      ),
    );
  }
}

/// Indicador de pagamento para pedidos takeaway. Mostra ao parceiro se
/// tem de cobrar dinheiro na loja ou se o pedido já está pago online.
/// Laranja = receber cash, verde = pago online.
class _TakeawayPaymentIndicator extends StatelessWidget {
  const _TakeawayPaymentIndicator({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    final isCash = order.paymentMethod == PaymentMethod.cash;
    final isPaid = order.paymentStatus == PaymentStatus.paid;

    final Color color;
    final IconData icon;
    final String label;
    if (isCash) {
      color = context.tema.avisoTexto;
      icon = Icons.payments_outlined;
      label = 'Receber {0} na loja'.trArgs([euros.eur(order.total)]);
    } else if (isPaid) {
      color = context.tema.sucesso;
      icon = Icons.check_circle_outline;
      label = 'Pago online'.tr;
    } else {
      color = context.tema.pedra700;
      icon = Icons.hourglass_empty;
      label = 'Pagamento online pendente'.tr;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// PROMPT C — Alerta visual destacado quando o cliente escolheu curbside
/// (esperar no carro). O parceiro precisa de identificar a viatura antes
/// de levar o pedido cá fora.
class _CurbsideAlert extends StatelessWidget {
  const _CurbsideAlert({required this.info});

  final String? info;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.tema.avisoFundo,
        borderRadius: BorderRadius.circular(context.tema.raioSm),
        border: Border.all(color: Colors.orange.shade400, width: 1.2),
      ),
      child: Row(
        children: [
          Icon(Icons.directions_car, color: context.tema.avisoTexto),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CURBSIDE — cliente espera no carro'.tr,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: context.tema.avisoTextoForte,
                  ),
                ),
                if (info != null && info!.isNotEmpty)
                  Text(
                    info!,
                    style: TextStyle(
                      fontSize: 13,
                      color: context.tema.avisoTextoForte,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.valueWidget});

  final String label;
  final String value;
  final Widget? valueWidget;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Expanded(
            child: valueWidget ?? Text(value.isEmpty ? '-' : value),
          ),
        ],
      ),
    );
  }
}

class _EarningsSummary extends StatelessWidget {
  const _EarningsSummary({
    required this.todayAmount,
    required this.weekAmount,
    required this.totalAmount,
    required this.todayLabel,
    required this.weekLabel,
    required this.totalLabel,
  });

  final double todayAmount;
  final double weekAmount;
  final double totalAmount;
  final String todayLabel;
  final String weekLabel;
  final String totalLabel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final cards = <Widget>[
          _EarningCard(
            title: 'Ganhos hoje'.tr,
            subtitle: todayLabel,
            amount: todayAmount,
            icon: Icons.today_outlined,
          ),
          _EarningCard(
            title: 'Ganhos semana'.tr,
            subtitle: weekLabel,
            amount: weekAmount,
            icon: Icons.date_range_outlined,
          ),
          _EarningCard(
            title: 'Ganhos totais'.tr,
            subtitle: totalLabel,
            amount: totalAmount,
            icon: Icons.savings_outlined,
          ),
        ];

        if (isCompact) {
          return Column(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                cards[i],
                if (i < cards.length - 1) const SizedBox(height: 12),
              ],
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 12),
            Expanded(child: cards[1]),
            const SizedBox(width: 12),
            Expanded(child: cards[2]),
          ],
        );
      },
    );
  }
}

class _EarningCard extends StatelessWidget {
  const _EarningCard({
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final double amount;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    // M10 09/11/2026 (2.14): formato de Portugal (2,50 €), o mesmo do cliente.
    final formattedAmount = euros.eur(amount);

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.tema.raioLg)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: primary.withValues(alpha: 0.1),
              child: Icon(icon, color: primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formattedAmount,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall,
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

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.totalProducts,
    required this.availableProducts,
  });

  final int totalProducts;
  final int availableProducts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unavailable = totalProducts - availableProducts;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.tema.raioLg)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Resumo do catálogo'.tr,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _OverviewStat(
                  label: 'Total'.tr,
                  value: '$totalProducts',
                  icon: Icons.layers_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 16),
                _OverviewStat(
                  label: 'Disponíveis'.tr,
                  value: '$availableProducts',
                  icon: Icons.check_circle_outline,
                  color: Colors.green.shade600,
                ),
                const SizedBox(width: 16),
                _OverviewStat(
                  label: 'Indisponíveis'.tr,
                  value: '$unavailable',
                  icon: Icons.pause_circle_outline,
                  color: Colors.orange.shade600,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewStat extends StatelessWidget {
  const _OverviewStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(context.tema.raioMd),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 8),
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// BR §14.10 — opt-in do parceiro para mostrar o botão "Reservar mesa" ao cliente.
class _ReservationsToggleCard extends StatelessWidget {
  const _ReservationsToggleCard({
    required this.enabled,
    required this.onChanged,
  });

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        side: BorderSide(color: context.tema.pedra300),
      ),
      child: SwitchListTile.adaptive(
        value: enabled,
        onChanged: onChanged,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        title: Text(
          'Aceitar reservas de mesa'.tr,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          enabled
              ? 'O botão "Reservar mesa" aparece aos clientes.'.tr
              : 'Desligado — reservas ocultas aos clientes. (BR §14.10)'.tr,
          style: const TextStyle(fontSize: 12),
        ),
        activeColor: context.tema.marca,
      ),
    );
  }
}

/// PROMPT C — Cartão com 3 controlos takeaway: switch master, switch
/// curbside (disabled se master off), input de minutos default. Padrão
/// visual segue [_ReservationsToggleCard].
class _TakeawayToggleCard extends StatefulWidget {
  const _TakeawayToggleCard({
    required this.restaurant,
    required this.onToggleTakeaway,
    required this.onToggleCurbside,
    required this.onPrepMinutesChanged,
  });

  final RestaurantModel restaurant;
  final ValueChanged<bool> onToggleTakeaway;
  final ValueChanged<bool> onToggleCurbside;
  final ValueChanged<int> onPrepMinutesChanged;

  @override
  State<_TakeawayToggleCard> createState() => _TakeawayToggleCardState();
}

class _TakeawayToggleCardState extends State<_TakeawayToggleCard> {
  late TextEditingController _prepController;

  @override
  void initState() {
    super.initState();
    _prepController = TextEditingController(
      text: widget.restaurant.takeawayDefaultPrepMinutes.toString(),
    );
  }

  @override
  void didUpdateWidget(covariant _TakeawayToggleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newText =
        widget.restaurant.takeawayDefaultPrepMinutes.toString();
    if (_prepController.text != newText) {
      _prepController.text = newText;
    }
  }

  @override
  void dispose() {
    _prepController.dispose();
    super.dispose();
  }

  void _commitPrepMinutes() {
    final parsed = int.tryParse(_prepController.text.trim());
    if (parsed == null) {
      // Repor texto válido visível no input.
      _prepController.text =
          widget.restaurant.takeawayDefaultPrepMinutes.toString();
      return;
    }
    final clamped = parsed.clamp(3, 60);
    widget.onPrepMinutesChanged(clamped);
    if (clamped != parsed) {
      _prepController.text = clamped.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    final takeawayEnabled = widget.restaurant.takeawayEnabled;
    final curbsideEnabled = widget.restaurant.curbsideEnabled;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        side: BorderSide(color: context.tema.pedra300),
      ),
      child: Column(
        children: [
          SwitchListTile.adaptive(
            value: takeawayEnabled,
            onChanged: widget.onToggleTakeaway,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            title: Text(
              'Aceitar pedidos para levantamento (Takeaway)'.tr,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              takeawayEnabled
                  ? 'O botão "Ir buscar" aparece aos clientes.'.tr
                  : 'Desligado — só entrega. (BR §14.9)'.tr,
              style: const TextStyle(fontSize: 12),
            ),
            activeColor: context.tema.marca,
          ),
          if (takeawayEnabled) ...[
            const Divider(height: 1),
            SwitchListTile.adaptive(
              value: curbsideEnabled,
              onChanged: widget.onToggleCurbside,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              title: Text(
                'Permitir levantamento no carro (Curbside)'.tr,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                curbsideEnabled
                    ? 'Cliente pode informar matrícula e esperar no carro.'.tr
                    : 'Apenas levantamento ao balcão.'.tr,
                style: const TextStyle(fontSize: 12),
              ),
              activeColor: context.tema.nota,
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tempo de preparação padrão'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Em minutos (3-60). Aparece pré-seleccionado ao aceitar.'.tr,
                          style: TextStyle(fontSize: 12, color: context.tema.pedra500),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 76,
                    child: TextField(
                      controller: _prepController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      onSubmitted: (_) => _commitPrepMinutes(),
                      onEditingComplete: _commitPrepMinutes,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                            horizontal: 8, vertical: 10),
                        suffixText: 'min',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.description,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final String description;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      onTap: onPressed,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          color: theme.colorScheme.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.1),
              child: Icon(icon, color: theme.colorScheme.primary),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

class _PendingReservationsBadge extends StatelessWidget {
  const _PendingReservationsBadge({
    required this.count,
    required this.onTap,
  });

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = count == 1
        ? '1 reserva pendente'.tr
        : '{0} reservas pendentes'.trArgs([count]);
    return Material(
      color: context.tema.aviso,
      borderRadius: BorderRadius.circular(context.tema.raioMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              const Icon(Icons.event_seat, color: Colors.white, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Toca para abrir Reservas Pro'.tr,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

/// A5 (04/10/2026) — pausar a loja 15/30/60 min ou até fechar (volta sozinha).
class _PausaLojaCard extends StatelessWidget {
  const _PausaLojaCard({
    required this.emPausa,
    required this.voltaAs,
    required this.aMudar,
    required this.onPausar,
    required this.onRetomar,
  });

  final bool emPausa;
  final String? voltaAs;
  final bool aMudar;
  final VoidCallback onPausar;
  final VoidCallback onRetomar;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: emPausa ? context.tema.aviso.withValues(alpha: 0.12) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.tema.raioLg)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(emPausa ? Icons.pause_circle : Icons.storefront_outlined,
                color: emPausa ? context.tema.aviso : context.tema.marcaTexto),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                emPausa
                    ? 'Loja em pausa — volta às {0}'.trArgs([voltaAs ?? '--:--'])
                    : 'Muito trabalho? Pausa a loja uns minutos.'.tr,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            aMudar
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: emPausa ? onRetomar : onPausar,
                    child: Text(emPausa ? 'Retomar'.tr : 'Pausar'.tr),
                  ),
          ],
        ),
      ),
    );
  }
}

/// app-15-11: ao parceiro vai uma frase simples; o erro técnico
/// (PostgrestException, SocketException…) fica só no registo da app.
String _semDetalhe(Object e, String frase) {
  debugPrint('[partner_dashboard] $e');
  return frase;
}
