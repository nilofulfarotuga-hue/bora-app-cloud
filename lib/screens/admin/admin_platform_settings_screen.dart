import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/auth_store.dart' show AuthStore;
import '../../services/entrada_social_cliente.dart'
    show kChaveLoginApple, kChaveLoginGoogle;
import '../../services/remote_fees_service.dart';
import '../../services/small_order_fee.dart';
import '../../config/app_colors.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../services/tvde_visibilidade.dart';
import 'admin_gorjetas_screen.dart'
    show kChaveGorjetaJunto, kExplicacaoGorjetaJunto;

/// 26/11/2026 (arquivo-tvde-total): definições do Bora Motorista (TVDE) que
/// saem da tela com o interruptor fechado. As duas da posição do cliente ao
/// vivo vivem na categoria 'tvde' mas não são só do TVDE: ficam.
const Set<String> kDefinicoesLegaisDoBoraMotorista = {
  'plataforma_licenca_imt',
  'motorista_docs_aviso_dias',
  'motorista_bloqueio_doc_expirado',
  'fiscalizacao_token_horas',
  'fiscalizacao_verificar_base_url',
  'sentinela_min_tvde_sem_motorista',
};

bool eDefinicaoDoBoraMotorista(String key, String? category) {
  if (key.startsWith('client_live_location_')) return false;
  if (category == 'tvde' || category == 'tvde_conformidade') return true;
  return key.startsWith('tvde') || kDefinicoesLegaisDoBoraMotorista.contains(key);
}

/// Admin Platform Settings — edit configurable parameters in `platform_settings`.
/// HIGH-RISK: changes propagate live; use with care. All changes audited.
///
/// 17/10/2026 (cancelamento tardio, "autorizo" do Danilo): a compensação ao
/// motorista (`tvde_cancel_driver_fee_cents`) passa a editar-se aqui, com
/// motivo e auditoria (`admin_update_cancel_setting` já a aceita), e as 4
/// chaves da regra mostram etiquetas PT-BR locais — as descrições guardadas
/// na base estão desatualizadas e não se mexem a partir da app.
class AdminPlatformSettingsScreen extends StatefulWidget {
  const AdminPlatformSettingsScreen({super.key});
  @override
  State<AdminPlatformSettingsScreen> createState() => _AdminPlatformSettingsScreenState();
}

class _AdminPlatformSettingsScreenState extends State<AdminPlatformSettingsScreen> {
  Map<String, List<_Setting>> _byCategory = const {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Supabase.instance.client.rpc('admin_list_settings',
          params: {'p_category': null});
      final list = (res as List)
          .map((e) => _Setting.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      final by = <String, List<_Setting>>{};
      for (final s in list) {
        if (_obsoleteDepositKeys.contains(s.key)) continue;
        // 26/11/2026 (arquivo-tvde-total): com o Bora Motorista fechado as
        // definições dele saem desta tela (ficam no servidor, intactas, e
        // voltam quando o interruptor do Arquivo abrir).
        if (!TvdeVisibilidade.aberto && eDefinicaoDoBoraMotorista(s.key, s.category)) {
          continue;
        }
        final rotulo = rotulosCancelamento[s.key] ??
            rotulosVitrineCliente[s.key] ??
            rotulosGorjetas[s.key] ??
            rotulosPesoVariavel[s.key] ??
            rotulosFarmacias[s.key] ??
            kRotulosLimpezaLonge[s.key] ??
            rotulosFavoresRecibos[s.key] ??
            rotulosRecibosVerdes[s.key] ??
            kRotulosDepositoVolta[s.key] ??
            kRotulosEntregaLonge[s.key] ??
            kRotulosReservaCartao[s.key] ??
            kRotulosVisualV2[s.key];
        // As chaves da limpeza de 23-24/11/2026 foram gravadas com a categoria
        // 'limpeza' (as outras são 'cleaning'): mostram-se no mesmo grupo.
        final categoria =
            s.category == 'limpeza' ? 'cleaning' : (s.category ?? 'other');
        by.putIfAbsent(categoria, () => []).add(rotulo == null
            ? s
            : _Setting(
                key: s.key,
                value: s.value,
                description: rotulo,
                category: s.category));
      }
      if (mounted) setState(() => _byCategory = by);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Bloco 4 — as 5 chaves de cancelamento são editáveis COM auditoria + motivo
  /// obrigatório (via RPC admin_update_cancel_setting). As restantes chaves
  /// financeiras continuam protegidas.
  static const _cancelKeys = <String>{
    'cancel_grace_seconds',
    'cancel_fee_before_dispatch_cents',
    'cancel_fee_after_accept_cents',
    'cancel_fee_after_accept_driver_cents',
    'cancel_fee_after_pickup_ratio',
    // 17/10/2026 — compensação ao motorista no cancelamento tardio do
    // cliente (375 = 3,75 €). O servidor já a aceita na mesma RPC auditada.
    'tvde_cancel_driver_fee_cents',
  };
  bool _isCancelKey(String key) => _cancelKeys.contains(key);

  /// 17/10/2026 — etiquetas PT-BR da regra do cancelamento TVDE. Substituem a
  /// descrição da base só no ecrã (as da base estão desatualizadas).
  static const rotulosCancelamento = <String, String>{
    // 25/10/2026 — decisão do Danilo: loja não-parceira SEM margem. A descrição
    // da base ainda fala em "o que sobra é devolvido"; no ecrã fica a regra certa.
    'non_partner_payment_buffer_multiplier':
        'Margem de pré-autorização das lojas NÃO-parceiras (cartão/MB Way). 1,0 = SEM margem: o cliente paga '
            'exatamente o preço que vê no app (decisão do Danilo, 25/10/2026). Compra mais barata no balcão = lucro '
            'da Bora; mais cara = prejuízo da Bora. Só produto em falta sai do total. Não aumentar sem ordem dele.',
    'cancel_grace_seconds':
        'Janela grátis de cancelamento (segundos) — conta desde que o motorista aceita a corrida',
    'tvde_cancel_full_after_grace':
        'Cobrar a corrida inteira se o cliente cancelar depois da janela (ligado/desligado)',
    'tvde_cancel_driver_fee_cents':
        'Compensação ao motorista no cancelamento tardio (cêntimos; 375 = 3,75 €)',
    // O pedido dizia "(blindada: só leitura)", mas desde 06/09 (autoridade
    // total) as chaves de dinheiro editam-se aqui pelo caminho com motivo e
    // auditoria — escrever "só leitura" seria mentir ao Danilo.
    'tvde_cancel_fee_cents':
        'Taxa fixa antiga de cancelamento (cêntimos) — hoje só vale em corridas de plano, pacote, marcadas, balcão, em fila ou com preço combinado (muda-se com motivo e fica auditada)',
  };

  /// [melhorias-paridade 26/10] Interruptores da vitrine do cliente, com
  /// etiqueta PT-BR. Estar aqui torna a chave editável (não são dinheiro).
  static const rotulosVitrineCliente = <String, String>{
    'visitantes_sem_conta':
        'Visitantes podem ver o app sem conta (lojas, produtos e carrinho). A conta só é pedida ao finalizar o pedido.',
    'sessao_convidado_ativa': AuthStore.edgeSessaoConvidadoPublicada
        ? 'Sessão de convidado (conta partilhada só de leitura). Ligar só depois de aplicada a proteção de pedidos (create_order) na publicação.'
        : kNotaSessaoConvidadoDesligada,
    // 09/11/2026 — entrar com Google / Apple (só no app do cliente).
    kChaveLoginGoogle:
        'Botão "Continuar com Google" no login e no cadastro do cliente (Android e web). '
            'No iPhone só aparece junto com o da Apple (regra 4.8 da Apple).',
    kChaveLoginApple:
        'Botão "Continuar com a Apple" no iPhone (e libera o do Google no iPhone). '
            'Ligar só depois de colocar o segredo OAuth da Apple no Supabase Auth — sem ele o login da Apple dá erro.',
  };

  /// [G3 · 01/11/2026] Chaves trancadas porque a função do servidor de que
  /// dependem ainda não está publicada (ligar só dava erro em cada arranque).
  /// Destrancam sozinhas quando o app passar a chamar a função.
  static const chavesSemFuncaoNoServidor = <String>{
    if (!AuthStore.edgeSessaoConvidadoPublicada) 'sessao_convidado_ativa',
  };

  /// [gorjetas-taxa 30/10/2026] Gorjeta do carrinho cobrada junto com a compra
  /// (um pagamento só) ou à parte. É um interruptor: não muda o valor de nada,
  /// só se a gorjeta vai no mesmo pagamento. Também está no ecrã Gorjetas.
  static const rotulosGorjetas = <String, String>{
    kChaveGorjetaJunto: kExplicacaoGorjetaJunto,
  };

  /// [fecho-pendentes 31/10/2026] Peso variável dos mercados NÃO-parceiros
  /// (categoria 'storeshopping'). Só a explicação em PT-BR: estar aqui NÃO
  /// torna a chave editável (o _isEditable decide isso à parte).
  static const rotulosPesoVariavel = <String, String>{
    'weight_adjust_enabled':
        'Peso variável (mercados não-parceiros): o estafeta escreve o valor da etiqueta da balança '
            'nos produtos ao quilo e o cliente paga o valor final, com a mesma margem do produto '
            '(ligado/desligado). Lista em Operação do dia → Ajustes de peso.',
    'weight_adjust_max_pct':
        'Peso variável: diferença máxima aceite por produto, para cima ou para baixo (0.40 = 40%). '
            'Fora disto a app do estafeta não aceita: pesa outra vez ou marca "Não há".',
    'weight_adjust_card_charge_enabled':
        'Cobrar a diferença no cartão guardado (DESLIGADO de propósito — ligar só com ordem do Danilo). '
            'Desligado = a Bora assume a diferença a mais nos pedidos pagos com cartão.',
  };

  /// [m1-dinheiro-favores 08/11/2026] Favor com teto (categoria 'favores') e
  /// recibo por e-mail (categoria 'recibos'), com etiqueta PT-BR. Estar aqui
  /// TORNA a chave editável; o caminho decide-o o _isMoneyKey: a taxa (cents)
  /// e o multiplicador do teto vão pelo diálogo com motivo e auditoria; o
  /// tempo e o interruptor do recibo pelo diálogo comum (auditado no servidor).
  /// Farmácias (missão farmacias-2026-11-11, PT-BR). Categoria 'farmacias'.
  static const rotulosFarmacias = <String, String>{
    'pharmacy_prescription_response_minutes':
        'Receita: minutos sem resposta até lembrar a farmácia (no dobro do tempo o pedido expira e o cliente é avisado).',
    'pharmacy_prescription_retention_days':
        'Receita: dias até apagar a foto, a assinatura e os códigos (dados de saúde) depois de terminar o pedido.',
    'errand_pharmacy_driver_cents':
        'Receita: quanto o entregador ganha num levantamento de receita (centavos; 500 = 5,00 €).',
    'pharmacy_prescription_commission_pct':
        'Receita: comissão sobre remédios com receita depois da data de início da loja (0.10 = 10%).',
    'pharmacy_extra_commission_months':
        'Farmácias: meses sem comissão depois de abrir a loja ao público.',
    'pharmacy_prescription_consent_version':
        'Receita: versão do texto de autorização (mude sempre que mudar o texto).',
    'pharmacy_prescription_consent_text':
        'Receita: texto da autorização que o cliente assina ({farmacia} = nome da farmácia).',
    'pharmacy_prescription_real_orders_enabled':
        'Receita: criar pedido real (entregador + cobrança) nas farmácias abertas ao público. Desligado até ser testado.',
  };

  static const rotulosFavoresRecibos = <String, String>{
    'errand_cash_ceiling_multiplier':
        'Teto do Favor em dinheiro (estimativa × este valor; 1.15 = até 15% acima). '
            'Acima do teto o entregador só compra com o "Aprovo" do cliente no app.',
    'errand_approval_timeout_seconds':
        'Tempo para o cliente aprovar (segundos; 180 = 3 minutos). Depois disso o entregador '
            'pode comprar só até o teto ou cancelar o Favor.',
    'errand_cancel_no_answer_fee_cents':
        'Taxa de deslocamento sem resposta (centavos; 300 = 3,00 €). Vai no pedido de cancelamento '
            'quando o cliente não responde à aprovação.',
    'recibo_cliente_email_enabled':
        'Recibo por e-mail ao cliente (true liga / false desliga). Vale para todo pedido entregue: '
            'entrega, mercado e Favor. Desligar não apaga nada.',
  };

  /// Missão 12 recibos-verdes-15-11 (categoria 'fecho'): os 2 interruptores
  /// do recibo verde. Não mudam nenhum valor: só quem fica com o pagamento
  /// semanal guardado (retido) até anexar o recibo.
  static const rotulosRecibosVerdes = <String, String>{
    'fecho_dono_passa_recibo':
        'Recibo verde: a conta de entregador do dono também passa recibo (true) a partir de '
            'novembro/2026 — entra no e-mail, no aviso e na retenção como qualquer prestador. '
            'false = fica de fora.',
    'recibos_trava_ativa':
        'Recibo verde: reter o pagamento semanal de quem não anexou o recibo do mês até o dia 10 '
            '(true liga / false desliga para todos, emergência). Desligar não paga nada sozinho.',
  };

  /// Validação das chaves do Favor com teto e do recibo. O servidor lê-as com
  /// `::int`, `::numeric` e `::boolean`: um valor do tipo errado partia a
  /// aprovação do Favor. Devolve a mensagem de erro (PT-BR) ou `null`.
  String? _validaFavoresRecibos(String key, Object? valor) {
    switch (key) {
      case 'errand_cash_ceiling_multiplier':
        if (valor is! num || valor < 1 || valor > 2) {
          return 'Use um número entre 1 e 2 (1.15 = até 15% acima da estimativa).';
        }
        return null;
      case 'errand_approval_timeout_seconds':
        if (valor is! num || valor != valor.roundToDouble() || valor < 30 || valor > 900) {
          return 'Use segundos INTEIROS entre 30 e 900 (180 = 3 minutos).';
        }
        return null;
      case 'errand_cancel_no_answer_fee_cents':
        if (valor is! num || valor != valor.roundToDouble() || valor < 0 || valor > 2000) {
          return 'Use centavos INTEIROS entre 0 e 2000 (300 = 3,00 €).';
        }
        return null;
      case 'recibo_cliente_email_enabled':
      case 'fecho_dono_passa_recibo':
      case 'recibos_trava_ativa':
        return valor is bool ? null : 'Use true (liga) ou false (desliga).';
      default:
        return null;
    }
  }

  /// Whitelist operacional: só chaves de dispatch e operação de reservas são
  /// editáveis aqui. Tudo o resto (fees, comissões, markup, tokens, wallet,
  /// valores em cêntimos, Stripe) é READ-ONLY — alterar requer sessão dedicada.
  /// Fail-safe: chave nova/desconhecida nasce protegida.
  bool _isEditable(String key) {
    // [G3 · 01/11/2026] Primeiro: sem a função no servidor, não se liga.
    if (chavesSemFuncaoNoServidor.contains(key)) return false;
    if (_isCancelKey(key)) return true; // Bloco 4 — editável com auditoria
    if (kInterruptoresApp.contains(key)) return true; // adendo 4 (29/10/2026)
    if (kChavesAlertaMbway.contains(key)) return true; // achado-9 (05/12/2026)
    if (kChavesEspelhoFotos.contains(key)) return true; // nota-90 B2 (05/12/2026)
    // [melhorias-paridade 26/10] Interruptores da vitrine do cliente (ver sem
    // conta, sessão de convidado, faixas da loja…). Nenhum mexe em valor
    // cobrado ou pago.
    if (rotulosVitrineCliente.containsKey(key)) return true;
    if (rotulosGorjetas.containsKey(key)) return true; // gorjetas-taxa 30/10
    // m1-dinheiro-favores 08/11: Favor com teto + recibo por e-mail (paridade
    // admin). As de dinheiro seguem pelo caminho auditado (_isMoneyKey).
    if (rotulosFavoresRecibos.containsKey(key)) return true;
    // Recibos verdes (missão 12, 15/11/2026): 2 interruptores, sem valores.
    if (rotulosRecibosVerdes.containsKey(key)) return true;
    // Farmácias (11/11/2026): receita, prazos, comissão extra e texto da autorização.
    if (rotulosFarmacias.containsKey(key)) return true;
    // Limpeza longe e em equipa (19/11/2026): taxa de deslocação, distância
    // máxima e nº de profissionais. As que mudam o preço vão pelo caminho com
    // motivo e auditoria (_isMoneyKey: "cents" e kChavesDinheiroSemMarca).
    if (kRotulosLimpezaLonge.containsKey(key)) return true;
    // Depósito Volta (09/11/2026): valor e interruptor. Os dois vão pelo
    // caminho com motivo e auditoria (_isMoneyKey: "cents" e a lista
    // kChavesDinheiroSemMarca) — mudam o que o cliente paga.
    if (kRotulosDepositoVolta.containsKey(key)) return true;
    // Entrega longe (27/12/2026): preço por km acima do limite. As três vão
    // pelo caminho com motivo e auditoria — mudam o que se cobra e se paga.
    if (kRotulosEntregaLonge.containsKey(key)) return true;
    // Reserva no cartão e alerta de cancelamento por aprovar (30/11/2026).
    // O interruptor vai pelo caminho com motivo e auditoria
    // (kChavesDinheiroSemMarca); os outros são afinações, não são preço.
    if (kRotulosReservaCartao.containsKey(key)) return true;
    if (key.startsWith('robot_b_')) return true; // kill switches Robot B v4
    if (key.startsWith('dispatch_')) return true;
    // [fable-13-09] Minutos que o pedido de parceiro espera em 'preparing'
    // antes de o cron partner-auto-dispatch chamar estafeta sozinho. É tempo
    // de operação (não é preço nem comissão): editável aqui, como as dispatch_*.
    if (key == 'partner_auto_dispatch_after_minutes') return true;
    // [ronda 04/10] Foto de entrega obrigatória em TODAS as entregas (false =
    // só quando o cliente pede "deixar à porta") e a reativação de clientes
    // parados (interruptor, dias, texto). Operacionais: nenhuma mexe em valor
    // cobrado ou pago. As 4 dispatch_* novas já entram pelo prefixo acima.
    if (key == 'foto_entrega_obrigatoria') return true;
    // GUIA DA LIMPEZA (15/10/2026) — textos que a profissional vê: o que
    // fazer em cada tipo e o que levar. Só texto, não mexem em dinheiro.
    if (key.startsWith('limpeza_guia_')) return true;
    if (key.startsWith('reativacao_')) return true;
    // [botoes-navbar-eta 31/08] As 3 chaves eta_* (velocidade média do
    // fallback + intervalo de compra não-parceiro) são OPERACIONAIS — afinam
    // o tempo MOSTRADO ao cliente, nunca um valor cobrado ou pago. Autoridade
    // total do Danilo: ver e editar aqui, sem deploy.
    if (key.startsWith('eta_')) return true;
    if (key.startsWith('reservation_')) {
      const financialMarkers = ['cents', 'payout', 'prepayment', 'bora_service', 'credit'];
      return !financialMarkers.any(key.contains);
    }
    // TVDE parada adicional (CAMPO-02): só as chaves OPERACIONAIS são editáveis
    // aqui. As de dinheiro (tvde_stop_fee_cents = taxa do cliente,
    // tvde_stop_driver_cents = ganho do motorista) ficam blindadas — alterá-las
    // é ação 🔴 que escala a pagamentos-wallet.
    // `tvde_roundtrip_discount_pct` (a % de desconto do pacote ida+volta) É
    // editável aqui por decisão explícita do Danilo (2026-08-01): o painel admin
    // é a superfície onde o DONO mexe no preço do próprio produto — é a regra da
    // autoridade total, não um agente a alterar dinheiro sozinho. As chaves em
    // cêntimos (tvde_stop_fee_cents, tvde_stop_driver_cents) continuam blindadas.
    const tvdeOperational = {
      'tvde_max_stops',
      'tvde_stop_timer_seconds',
      'tvde_roundtrip_discount_pct',
      // 2026-08-13 — o interruptor "passada a graça, cancelar custa a corrida
      // toda". Foi ele que, combinado com o webhook cego (BUG 1), cobrou €5 ao
      // Danilo por uma corrida que nunca teve motorista. É booleano e não é um
      // valor em cêntimos: o dono tem de o poder desligar sem deploy.
      // A janela em si é `cancel_grace_seconds`, já editável acima (_cancelKeys).
      'tvde_cancel_full_after_grace',
      // Tecto do desconto por Bora Tokens (% do valor). Mesma regra de
      // autoridade total do `tvde_roundtrip_discount_pct`: é o preço do produto
      // da própria Bora. NOTA: até à migration 20260813200000 o TVDE tinha os
      // 50% CRAVADOS no SQL e ignorava esta chave — mexer aqui só afeta o TVDE
      // depois dessa migration estar aplicada.
      'token_payment_max_pct',
      // 14/10/2026 (regra do Danilo): % do SALDO de tokens que o cliente pode
      // usar num pedido/corrida (50 = metade). Lido pelo create_order,
      // quote_order_pricing, tvde_request_ride e pelos ecrãs de pagamento.
      'token_balance_max_use_pct',
    };
    if (tvdeOperational.contains(key)) return true;
    // BLOCO E (2026-07-28) — reagendamento de marcações. São chaves
    // OPERACIONAIS (horas de antecedência, nº de reagendamentos, janela de
    // dias): não mexem em nenhum valor cobrado, por isso são editáveis aqui.
    const appointmentRescheduleOperational = {
      'appointment_reschedule_min_hours',
      'appointment_reschedule_max_count',
      'appointment_reschedule_max_days',
    };
    if (appointmentRescheduleOperational.contains(key)) return true;
    // FIM DO SINAL (2026-08-03) — a taxa por marcação e a taxa de walk-in são
    // o preço do PRÓPRIO produto da Bora. Editáveis aqui por decisão explícita
    // do Danilo (mesma regra do `tvde_roundtrip_discount_pct`): o painel admin
    // é a superfície onde o DONO mexe no preço do seu produto. Um agente
    // continua sem poder alterar estes valores sozinho.
    const appointmentFees = {
      'appointment_booking_fee_cents',
      'appointment_walkin_fee_cents',
    };
    if (appointmentFees.contains(key)) return true;
    // RESERVA AGENDADA (2026-08-19) — as 15 chaves `tvde_reservation_*`.
    // São todas OPERACIONAIS (janelas de tempo, contagens, interruptores):
    // regulam QUANDO se procura motorista, QUANDO se avisa e QUANDO se prende
    // a reserva. Nenhuma delas altera um valor cobrado ao cliente nem pago ao
    // motorista, por isso são editáveis aqui — ao lado do
    // `tvde_roundtrip_discount_pct`, pela mesma regra de autoridade total.
    //
    // Duas exceções que MEXEM EM DINHEIRO e por isso ficam de fora:
    //   - `tvde_reservation_driver_tokens` (tokens que o motorista ganha)
    //   - `tvde_reservation_late_cancel_fee_cents` (taxa cobrada ao cliente)
    // Alterá-las é ação 🔴 que escala a pagamentos-wallet.
    const reservationOperational = {
      'tvde_reservation_enabled',
      'tvde_reservation_min_advance_minutes',
      'tvde_reservation_max_advance_days',
      'tvde_reservation_offer_ttl_seconds',
      'tvde_reservation_retry_minutes',
      'tvde_reservation_stop_search_minutes',
      'tvde_reservation_lock_minutes',
      'tvde_reservation_activate_minutes',
      'tvde_reservation_force_redispatch_minutes',
      'tvde_reservation_reminder_minutes',
      'tvde_reservation_client_ask_hours',
      'tvde_reservation_free_cancel_hours',
      'tvde_reservation_payment_timeout_minutes',
    };
    if (reservationOperational.contains(key)) return true;
    // OFERTA NA HORA + IDA-E-VOLTA MARCADA (2026-09-23) — OPERACIONAIS:
    //   - `tvde_heartbeat_window_seconds`: quanto tempo sem batimento o
    //     motorista continua elegível para a oferta (subiu 90→600 a 23/09).
    //   - `tvde_roundtrip_reservation_enabled`: interruptor do "Marcar para
    //     depois" no ida-e-volta (desligar = kill switch; o preço e o ganho
    //     do pacote NÃO passam por aqui, continuam blindados).
    //   - `tvde_roundtrip_return_min_gap_minutes`: folga mínima ida→volta.
    const tvdeOfertaNaHoraOperational = {
      'tvde_heartbeat_window_seconds',
      'tvde_roundtrip_reservation_enabled',
      'tvde_roundtrip_return_min_gap_minutes',
    };
    if (tvdeOfertaNaHoraOperational.contains(key)) return true;
    // MUDAR DESTINO (2026-09-30): o interruptor é OPERACIONAL (liga/desliga o
    // botão e o servidor recusa com ele desligado). Os dois mínimos
    // `tvde_dest_change_min_cents` / `tvde_dest_change_min_driver_cents` são
    // cêntimos: já caem no caminho auditado de dinheiro (_isMoneyKey), com
    // motivo obrigatório — é o dono a mexer no preço do seu produto.
    if (key == 'tvde_dest_change_enabled') return true;
    // ENCOMENDAS NO MOTOR DO BORA MOTORISTA (21/10/2026 · A1): interruptor
    // OPERACIONAL (o ladrilho "Enviar Encomenda" passa ao fluxo novo e o
    // servidor aceita encomendas). Não mexe em preço: é o mesmo do TVDE.
    // `tvde_passageiros_enabled` fica SÓ de leitura de propósito — nenhum
    // código o lê ainda e a ordem é nunca fechar o Bora Motorista a clientes.
    if (key == 'tvde_encomendas_enabled') return true;
    // TAXA DE PEDIDO PEQUENO (2026-08-27). Mesma regra do
    // `appointment_booking_fee_cents` e do `tvde_roundtrip_discount_pct`: e o
    // preco do PROPRIO produto da Bora (a taxa fica toda para a plataforma,
    // nao e repassada a parceiro nem a estafeta), e o painel admin e a
    // superficie onde o DONO mexe no preco do seu produto. Um agente continua
    // sem poder alterar estes valores sozinho.
    //
    // `small_order_fee_enabled` e o interruptor que acende a taxa nos dois
    // lados ao mesmo tempo (cliente e servidor leem o mesmo valor).
    const smallOrderFeeKeys = {
      'min_order_cents',
      'small_order_fee_cents',
      'small_order_fee_enabled',
    };
    if (smallOrderFeeKeys.contains(key)) return true;
    // CORRIDA DE BALCÃO (2026-09-18) — só o interruptor de fila justa é
    // OPERACIONAL (decide QUEM se chama primeiro, não quanto se cobra/paga).
    // `tvde_balcao_default_fare_cents`/`_driver_cents` ficam de fora por
    // enquanto: mexem no preço combinado por omissão de um produto novo — a
    // mesma categoria de `appointment_booking_fee_cents`/
    // `tvde_roundtrip_discount_pct`, mas essas só foram desbloqueadas com uma
    // decisão explícita do Danilo já registada aqui perto; esta ainda não
    // tem. Continuam visíveis (a lista mostra tudo), só não têm o lápis.
    if (key == 'tvde_fila_justa_balcao_enabled') return true;
    // BLOCO 4E (2026-09-05) — mapa/navegação do TVDE. Corrigimos o cliente
    // sem ver o carro no mapa e o mapa do motorista a travar; todo o
    // comportamento novo ficou afinável por platform_settings para o Danilo
    // mexer sem esperar por build. São OPERACIONAIS: afinam o zoom/inclinação
    // da câmara, a sensibilidade de desvio de rota, a suavidade da animação
    // da câmara e a frequência de polling do cartão do motorista no ecrã do
    // cliente. NENHUMA altera um valor cobrado a cliente nem pago a
    // motorista — não são 🔴 zona vermelha.
    const tvdeNavOperational = {
      'tvde_nav_zoom',
      'tvde_nav_tilt',
      'tvde_nav_offroute_meters',
      'tvde_nav_offroute_fixes',
      'tvde_nav_reroute_min_seconds',
      'tvde_nav_camera_follow_ms',
      'tvde_driver_card_poll_seconds',
      // [Parte 2 · 05/09] Quando é que a posição do motorista deixa de ser de
      // confiança no mapa do cliente. Passados os `stale`, o carro pára de
      // animar e fica esbatido, com "última posição há X min"; passados os
      // `lost`, aparece "A ligar-se ao motorista". Antes disto, um motorista
      // com GPS morto parecia um motorista parado e o cliente não percebia
      // porquê. São segundos de ecrã — não são dinheiro.
      'tvde_driver_stale_seconds',
      'tvde_driver_lost_seconds',
      // [Rastreio em tempo real · 07/10] Cadência da posição do motorista
      // para o servidor em corrida/entrega (o que o cliente vê a mexer) e o
      // "pontinho azul" do cliente (interruptor + cadência). São segundos
      // de ecrã e um interruptor — não são dinheiro.
      'tvde_ride_gps_interval_seconds',
      'client_live_location_enabled',
      'client_live_location_interval_seconds',
    };
    if (tvdeNavOperational.contains(key)) return true;
    // SOBREPOSIÇÃO DE CORRIDAS (14/09 → 20/09) — o interruptor e os limites
    // do back-to-back (chamar um motorista ocupado para a corrida seguinte).
    // Criadas na migration 20260914150204 com categoria e descrição, mas
    // nunca tinham entrado nesta lista: apareciam com cadeado. São
    // OPERACIONAIS — ligar/desligar, quantas em fila, a partir de que fase,
    // raio em km — nenhuma altera um valor cobrado ou pago.
    const tvdeBackToBackOperational = {
      'tvde_backtoback_enabled',
      'tvde_backtoback_max_queue',
      'tvde_backtoback_min_stage',
      'tvde_queue_pickup_radius_km',
    };
    if (tvdeBackToBackOperational.contains(key)) return true;
    // MISSÃO 03/10 — três chaves OPERACIONAIS (tempo e espessura de linha,
    // nenhuma mexe em valor cobrado ou pago):
    //   - `tvde_reject_cooldown_seconds`: quem recusou uma corrida não a volta
    //     a receber durante este tempo (corrida 540b738a voltou em 43 s).
    //   - `errand_duplicate_window_seconds`: o servidor recusa um Favor igual
    //     (mesmo cliente, morada e total) dentro desta janela.
    //   - `map_route_line_width`: grossura da linha da rota nos mapas do
    //     estafeta e do motorista TVDE.
    const missao0310Operational = {
      'tvde_reject_cooldown_seconds',
      'errand_duplicate_window_seconds',
      'map_route_line_width',
    };
    if (missao0310Operational.contains(key)) return true;
    // FECHAR-PENDÊNCIAS (20/10/2026) — máximo de sacos de pellets num Favor
    // (o estafeta vai de mota). OPERACIONAL: um limite de quantidade que a app
    // impõe ao cliente, não um valor cobrado nem pago. Edita-se com a mesma
    // auditoria das outras (admin_update_setting → log_admin_action).
    if (key == 'favor_pellets_max_sacos') return true;
    // BLOCO 4E (2026-09-05) — ETA do TVDE mostrado ao cliente. Mesma regra
    // do `eta_*` genérico (linha ~75): afinam só o TEMPO MOSTRADO no ecrã,
    // nunca um valor cobrado ou pago. Usam o prefixo `tvde_eta_`, não
    // `eta_`, por isso precisam de entrada própria aqui — o
    // `startsWith('eta_')` de cima não as apanha.
    const tvdeEtaClientOperational = {
      'tvde_eta_client_discount_pct',
      'tvde_eta_client_discount_max_min',
      'tvde_eta_client_floor_min',
      'tvde_eta_arriving_push_min',
    };
    if (tvdeEtaClientOperational.contains(key)) return true;
    // CHAVES INVISÍVEIS (2026-09-05) — das 49 chaves que não tinham categoria
    // nenhuma (e por isso não apareciam sequer neste painel), 36 são
    // operacionais. A maioria já era apanhada pelos blocos acima (dispatch_,
    // reservation_, appointment_reschedule_, robot_b_). Faltavam estas 13, que
    // não batem em nenhum prefixo existente. São todas janelas de tempo,
    // distâncias, contagens ou filtros de ecrã: NENHUMA altera um valor
    // cobrado ao cliente nem pago a estafeta, parceiro ou profissional.
    //
    // As 13 chaves de DINHEIRO do mesmo lote (carteira, taxas de cancelamento,
    // tokens) ganharam categoria — passaram a ser VISÍVEIS e auditáveis — mas
    // NÃO entram aqui: ficam com o cadeado. Ver o relatório desta missão.
    const operacionaisSemPrefixo = {
      'carwash_retry_lead_hours',
      'carwash_retry_window_hours',
      'carwash_stuck_after_hours',
      'delivery_max_distance_km',
      'discovery_filters',
      'oferta_sem_aparelho_min',
      'robot_consumer_cutoff_at',
      'tvde_reservation_eta_kmh',
      'tvde_reservation_lock_margin_minutes',
      'tvde_reservation_lock_max_minutes',
      'tvde_reservation_lock_min_minutes',
      'tvde_reservation_position_max_age_min',
      'tvde_reservation_road_factor_x100',
    };
    if (operacionaisSemPrefixo.contains(key)) return true;
    // AVISO DE ACTUALIZAÇÃO (paridade 3 plataformas, 2026-09-21) — as chaves
    // `app_update` (número de build mais recente / mínimo suportado, Android e
    // iPhone, e a frase do aviso) são OPERACIONAIS: dizem QUE VERSÃO avisar
    // ou bloquear, nunca um valor cobrado ou pago. O Danilo tem de as poder
    // pôr à mão — a `app_latest_version_code_ios` passou a ser escrita pelo
    // CI a 07/10/2026 (build_ios.yml, logo a seguir ao envio), mas um build
    // iOS enviado ainda não está na loja até a Apple aprovar; por isso tem de
    // continuar editável aqui (pôr a 0 ou ao número anterior se incomodar).
    if (key.startsWith('app_latest_version_code') ||
        key.startsWith('app_min_supported_version_code') ||
        key == 'app_update_notes_pt') {
      return true;
    }
    // AUTORIDADE TOTAL (2026-09-06) — ordem explícita do Danilo: as chaves de
    // DINHEIRO passam a ser editáveis aqui, "com autoridade total: ver, editar,
    // auditar".
    //
    // É a mesma regra que já valia para o `tvde_roundtrip_discount_pct` e para
    // as taxas de marcação, agora estendida: o painel admin é a superfície onde
    // o DONO mexe no preço do seu próprio produto. O que muda em relação ao
    // resto é o CAMINHO: uma chave de dinheiro nunca passa pelo diálogo comum.
    // Vai pelo `_editMoneySetting`, que exige MOTIVO e escreve no
    // `admin_audit_log` quem mudou, de quanto para quanto e porquê — o mesmo
    // tratamento que as taxas de cancelamento já tinham desde o Bloco 4.
    //
    // Isto continua a NÃO dar a um agente o direito de mexer nestes valores: a
    // Trava e a Lista Vermelha mantêm-se do lado de cá. É o dono, ao vivo, no
    // painel dele.
    if (_isMoneyKey(key)) return true;
    return false;
  }

  /// A chave mexe em dinheiro? Decide o CAMINHO de edição (auditado, com
  /// motivo), não o direito de a editar.
  ///
  /// Deliberadamente generosa: uma chave de dinheiro classificada como comum
  /// perde a auditoria; uma comum classificada como dinheiro só ganha um
  /// diálogo mais exigente. O erro barato é o segundo.
  bool _isMoneyKey(String key) {
    // Interruptores de ecrã não são dinheiro: `ask_cutlery` tem "_cut" no meio
    // e caía no diálogo de motivo obrigatório (29/10/2026).
    if (kInterruptoresApp.contains(key)) return false;
    // Alerta do MB WAY: percentagem de FALHAS, não de dinheiro (achado-9).
    if (kChavesAlertaMbway.contains(key)) return false;
    // m1-dinheiro-favores 08/11: chaves de dinheiro sem marca no nome (ex.: o
    // teto do Favor em dinheiro) — vão pelo caminho com motivo e auditoria.
    if (kChavesDinheiroSemMarca.contains(key)) return true;
    // `_ratio` e não `ratio`: a palavra "duration" contém "ratio" lá dentro
    // (du-RATIO-n), e sem o underscore o `carwash_duration_min` passava a
    // exigir motivo escrito para se afinar a duração de uma lavagem.
    const marcas = [
      'cents', '_ratio', '_pct', 'pct_', 'price', 'fee_', '_fee',
      'wallet', 'token', 'payout', 'reward', 'markup', 'commission',
      'cut_', '_cut', 'share', 'stripe_',
    ];
    return marcas.any(key.contains);
  }

  /// Validação das três chaves da taxa de pedido pequeno.
  /// Devolve a mensagem de erro (PT-BR) ou `null` quando o valor serve.
  String? _validaTaxaPedidoPequeno(String key, dynamic valor) {
    switch (key) {
      case 'small_order_fee_enabled':
        return valor is bool
            ? null
            : 'Use true ou false (liga/desliga a taxa nos dois lados: app e servidor).';
      case 'min_order_cents':
        if (valor is! num || valor != valor.roundToDouble()) {
          return 'Use centavos INTEIROS. Exemplo: 1200 = 12,00 €.';
        }
        if (valor < 0 || valor > 100000) {
          return 'Fora da faixa permitida (0 a 100000 centavos = 1.000,00 €).';
        }
        return null;
      case 'small_order_fee_cents':
        if (valor is! num || valor != valor.roundToDouble()) {
          return 'Use centavos INTEIROS. Exemplo: 139 = 1,39 €.';
        }
        if (valor < 0 || valor > 2000) {
          return 'Fora da faixa permitida (0 a 2000 centavos = 20,00 €).';
        }
        return null;
      default:
        return null;
    }
  }

  /// TAXA DE SERVIÇO DO NÃO-PARCEIRO (2026-09-08) — as duas chaves que a app
  /// do cliente lê para mostrar "2,50 € riscado · 0,99 €".
  ///
  /// * `non_partner_service_fee_cents` — o que se cobra HOJE em toda loja sem
  ///   contrato (mercados, lojas, farmácias, restaurantes não-parceiros).
  ///   Mudar aqui muda o que TODO cliente paga e o que o servidor cobra.
  /// * `non_partner_service_fee_strikethrough_cents` — só apresentação: o
  ///   valor ANTIGO, mostrado riscado ao lado do atual. **Ninguém é cobrado
  ///   por este número.** Coloque 0 para tirar o riscado da tela.
  ///
  /// Devolve a mensagem de erro (PT-BR) ou `null` quando o valor serve.
  String? _validaTaxaServicoNaoParceiro(String key, Object valor) {
    const chaves = {
      'non_partner_service_fee_cents',
      'non_partner_service_fee_strikethrough_cents',
      // 31/12/2026: taxa própria dos mercados sem contrato.
      'market_service_fee_cents',
    };
    if (!chaves.contains(key)) return null;
    if (valor is! num || valor != valor.roundToDouble()) {
      return 'Use centavos INTEIROS. Exemplo: 99 = 0,99 € · 250 = 2,50 €.';
    }
    if (valor < 0 || valor > 2000) {
      return 'Fora da faixa permitida (0 a 2000 centavos = 20,00 €).';
    }
    return null;
  }

  /// FIM DO SINAL (2026-08-03) — chaves do sinal de €3 que a regra de negócio
  /// já não usa. `client_book_appointment` deixou de as ler e
  /// `compute_provider_weekly_payout` deixou de as somar. Ficam na tabela por
  /// histórico, mas não têm de poluir o painel.
  static const _obsoleteDepositKeys = <String>{
    'appointment_deposit_cents',
    'appointment_deposit_partner_cut_cents',
    'appointment_deposit_bora_cut_cents',
  };

  /// Nota do cadeado. As duas chaves de dinheiro da RESERVA AGENDADA ficam
  /// VISÍVEIS aqui (decisão Danilo 2026-08-20) — antes o risco era ninguém
  /// saber que existiam. Continuam em leitura: mexer nelas é decisão do dono,
  /// não de um agente.
  String _protectedNote(String key) {
    if (chavesSemFuncaoNoServidor.contains(key)) {
      return '🔒 Trancado até a função "sessao-convidado" ser publicada no '
          'servidor. O visitante já vê o app sem conta (visitantes_sem_conta).';
    }
    switch (key) {
      case 'tvde_reservation_driver_tokens':
        return '🔒 Somente leitura — mexe em DINHEIRO.\n'
            'São os Bora Tokens que o motorista ganha por cumprir uma reserva. '
            'Subir isto aumenta o custo de cada reserva para a Bora.\n'
            'Muda-se por decisão do Danilo.';
      case 'tvde_reservation_late_cancel_fee_cents':
        return '🔒 Somente leitura — mexe em DINHEIRO.\n'
            'É a taxa cobrada ao CLIENTE quando cancela a reserva fora da '
            'janela grátis (tvde_reservation_free_cancel_hours). Está a 0, ou '
            'seja, hoje não se cobra nada.\n'
            'Muda-se por decisão do Danilo.';
      default:
        return '🔒 Chave financeira/protegida — somente leitura.\n'
            'Alterar requer sessão dedicada com validação de impacto.';
    }
  }

  void _showProtectedInfo(_Setting s) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Row(children: [
          const Icon(Icons.lock, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(s.key, style: const TextStyle(fontSize: 15))),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (s.description != null)
              Text(s.description!, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Text('Valor atual: ${s.value}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            Text(
              _protectedNote(s.key),
              style: const TextStyle(color: AppColors.error, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
        ],
      ),
    );
  }

  Future<void> _editSetting(_Setting s) async {
    final ctrl = TextEditingController(text: s.value.toString());
    // Interruptor (verdadeiro/falso): um botão de ligar em vez de escrever
    // "true" à mão (29/10/2026).
    final ehInterruptor = s.value is bool;
    var ligado = s.value == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.key),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s.description != null) Text(s.description!, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              if (ehInterruptor)
                SwitchListTile(
                  key: const Key('interruptor_definicao'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(ligado ? 'Ligado' : 'Desligado'),
                  value: ligado,
                  onChanged: (v) => setD(() {
                    ligado = v;
                    ctrl.text = v ? 'true' : 'false';
                  }),
                )
              else
                TextField(
                  controller: ctrl,
                  // Textos longos (ex.: guia da limpeza, uma linha por item)
                  // precisam de várias linhas para se editarem.
                  minLines: s.value is String && (s.value as String).length > 60 ? 6 : 1,
                  maxLines: s.value is String && (s.value as String).length > 60 ? 14 : 1,
                  decoration: const InputDecoration(
                    labelText: 'Valor (JSON)',
                    border: OutlineInputBorder(),
                    hintText: 'ex: 250 ou 0.80 ou "abc"',
                  ),
                ),
              const SizedBox(height: 8),
              const Text(
                '⚠️ Esta alteração propaga-se live. Tens a certeza?',
                style: TextStyle(color: AppColors.error, fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Atualizar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      // Try parse as number first, then as raw JSON, fallback to quoted string.
      final txt = ctrl.text.trim();
      dynamic parsed;
      final asNum = num.tryParse(txt);
      if (asNum != null) {
        parsed = asNum;
      } else if (txt == 'true' || txt == 'false') {
        parsed = txt == 'true';
      } else {
        parsed = txt;
      }
      // TAXA DE PEDIDO PEQUENO — validação antes de gravar. Um valor absurdo
      // aqui muda o que TODO cliente paga, por isso não passa sem verificação.
      final erro = _validaTaxaPedidoPequeno(s.key, parsed) ??
          _validaFavoresRecibos(s.key, parsed) ??
          erroDepositoVolta(s.key, parsed) ??
          erroEntregaLonge(s.key, parsed) ??
          erroPedirAvaliacaoLoja(s.key, parsed) ??
          erroAlertaMbway(s.key, parsed);
      if (erro != null) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(erro)));
        }
        return;
      }
      await Supabase.instance.client.rpc('admin_update_setting',
          params: {'p_key': s.key, 'p_value': parsed});
      // O app do cliente tem estes valores em cache: força a releitura para o
      // carrinho não continuar a mostrar o valor antigo.
      SmallOrderFeeService.esquecerCache();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Atualizado')));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    }
  }

  /// Bloco 4 — edição auditada de uma taxa de cancelamento (motivo obrigatório).
  /// [Autoridade total · 06/09] Edição de uma chave de DINHEIRO, com motivo
  /// obrigatório e rasto no `admin_audit_log`.
  ///
  /// Espelha o `_editCancelSetting` (que já fazia isto para as 5 taxas de
  /// cancelamento) e estende-o a todas as chaves de dinheiro, por ordem do
  /// Danilo. O servidor exige o motivo também — a validação daqui é
  /// conveniência, não é a trava.
  ///
  /// O TIPO é preservado: um número continua número, um booleano continua
  /// booleano. Trocar o tipo partia quem lê a chave em runtime, e o erro só
  /// apareceria no próximo checkout — longe daqui.
  Future<void> _editMoneySetting(_Setting s) async {
    final ehBool = s.value is bool;
    final ctrl = TextEditingController(text: s.value.toString());
    final reasonCtrl = TextEditingController();
    var boolVal = s.value is bool ? s.value as bool : false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.key),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (s.description != null)
                  Text(s.description!, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                if (ehBool)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(boolVal ? 'Ligado' : 'Desligado'),
                    value: boolVal,
                    onChanged: (v) => setD(() => boolVal = v),
                  )
                else
                  TextField(
                    controller: ctrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(
                      labelText: 'Novo valor (número)',
                      border: OutlineInputBorder(),
                      hintText: 'ex: 250 (centavos) · 0.5 (proporção) · -2000 (limite negativo)',
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Motivo (obrigatório)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setD(() {}),
                ),
                const SizedBox(height: 8),
                const Text(
                  '⚠️ ISTO MEXE EM DINHEIRO. A mudança entra em vigor na hora, '
                  'em produção, e fica registrada com seu nome, o valor antigo, '
                  'o novo e este motivo.',
                  style: TextStyle(color: AppColors.error, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: reasonCtrl.text.trim().length < 3
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Atualizar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final Object novo;
    if (ehBool) {
      novo = boolVal;
    } else {
      final n = num.tryParse(ctrl.text.trim());
      if (n == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Valor inválido — use um número.')));
        }
        return;
      }
      novo = n;
    }

    // TAXA DE SERVIÇO DO NÃO-PARCEIRO — validação antes de gravar.
    final erroTaxa = _validaTaxaServicoNaoParceiro(s.key, novo) ??
        _validaFavoresRecibos(s.key, novo) ??
        erroDepositoVolta(s.key, novo) ??
        erroEntregaLonge(s.key, novo);
    if (erroTaxa != null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(erroTaxa)));
      }
      return;
    }

    try {
      await Supabase.instance.client.rpc('admin_update_money_setting', params: {
        'p_key': s.key,
        'p_value': novo,
        'p_reason': reasonCtrl.text.trim(),
      });
      // O app do cliente guarda estes valores em memória durante a sessão:
      // força a releitura para o carrinho não continuar a mostrar o antigo.
      SmallOrderFeeService.esquecerCache();
      RemoteFeesService.esquecerCache();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Valor atualizado e auditado')));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    }
  }

  Future<void> _editCancelSetting(_Setting s) async {
    final ctrl = TextEditingController(text: s.value.toString());
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.key),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s.description != null)
                Text(s.description!, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Novo valor (número)',
                  border: const OutlineInputBorder(),
                  hintText: s.key == 'tvde_cancel_driver_fee_cents'
                      ? 'em cêntimos: 375 = 3,75 €'
                      : 'ex: 180 (seg) · 250 (cêntimos) · 1.0 (rácio)',
                  helperText: s.key == 'tvde_cancel_driver_fee_cents'
                      ? 'em cêntimos: 375 = 3,75 €'
                      : null,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Motivo (obrigatório)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setD(() {}),
              ),
              const SizedBox(height: 8),
              const Text(
                '⚠️ Taxa de cancelamento — propaga-se live e fica auditada.',
                style: TextStyle(color: AppColors.error, fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: reasonCtrl.text.trim().length < 3
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Atualizar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final value = num.tryParse(ctrl.text.trim());
    if (value == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Valor inválido — usa um número.')));
      }
      return;
    }
    // [17/10/2026] Chave em cêntimos só aceita número inteiro: "3.75" seria
    // gravado como 4 cêntimos (o servidor arredonda) e a compensação ao
    // motorista passava a 0,04 € sem ninguém dar por isso.
    final erroCents = erroValorEmCentimos(s.key, value);
    if (erroCents != null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(erroCents)));
      }
      return;
    }
    try {
      await Supabase.instance.client.rpc('admin_update_cancel_setting', params: {
        'p_key': s.key,
        'p_new_value': value,
        'p_reason': reasonCtrl.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Taxa atualizada e auditada')));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    }
  }

  /// Bloco 4 — histórico das alterações de taxas (admin_audit_log).
  Future<void> _showCancelAudit() async {
    List<dynamic> rows = const [];
    try {
      final res = await Supabase.instance.client
          .rpc('admin_list_cancel_setting_audit');
      rows = (res as List?) ?? const [];
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Auditoria de taxas de cancelamento',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            if (rows.isEmpty) const Text('Sem alterações registadas.'),
            ...rows.map((r) {
              final m = (r as Map).cast<String, dynamic>();
              final d = (m['details'] as Map?)?.cast<String, dynamic>() ?? {};
              return ListTile(
                dense: true,
                title: Text(
                    '${m['entity_id_text']}: ${d['old_value']} → ${d['new_value']}'),
                subtitle: Text(
                    '${m['admin_email'] ?? ''} · ${d['reason'] ?? ''}\n${m['created_at'] ?? ''}'),
                isThreeLine: true,
              );
            }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCancelAudit,
        icon: const Icon(Icons.history),
        label: const Text('Auditoria taxas'),
      ),
      appBar: const BoraScreenAppBar(title: 'Configurações'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: AppColors.error)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    children: _byCategory.entries.map((entry) {
                      return ExpansionTile(
                        title: Text(entry.key.toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        children: entry.value.map((s) {
                          final editable = _isEditable(s.key);
                          return ListTile(
                            leading: editable
                                ? const Icon(Icons.edit_outlined,
                                    size: 18, color: AppColors.textSecondary)
                                : const Icon(Icons.lock_outline,
                                    size: 18, color: AppColors.textSubtle),
                            title: Text(s.key, style: const TextStyle(fontFamily: 'monospace')),
                            subtitle: s.description != null ? Text(s.description!) : null,
                            trailing: Text(
                                s.value.toString().length > 40
                                    ? '${s.value.toString().substring(0, 40)}…'
                                    : s.value.toString(),
                                style: const TextStyle(fontWeight: FontWeight.w600)),
                            // Dinheiro nunca passa pelo diálogo comum: vai
                            // sempre pelo caminho com motivo obrigatório e
                            // rasto no admin_audit_log.
                            onTap: () => editable
                                ? (_isCancelKey(s.key)
                                    ? _editCancelSetting(s)
                                    : _isMoneyKey(s.key)
                                        ? _editMoneySetting(s)
                                        : _editSetting(s))
                                : _showProtectedInfo(s),
                          );
                        }).toList(),
                      );
                    }).toList(),
                  ),
                ),
    );
  }
}

class _Setting {
  final String key;
  final dynamic value;
  final String? description;
  final String? category;
  _Setting({required this.key, required this.value, this.description, this.category});
  factory _Setting.fromJson(Map<String, dynamic> j) => _Setting(
        key: j['key'] as String,
        value: j['value'],
        description: j['description'] as String?,
        category: j['category'] as String?,
      );
}

/// [G3 · 01/11/2026] Etiqueta (PT-BR) do interruptor `sessao_convidado_ativa`
/// enquanto a Edge `sessao-convidado` não estiver publicada no servidor.
const String kNotaSessaoConvidadoDesligada =
    'Desligado: a função do servidor ainda não está publicada. '
    'Sessão de convidado (conta partilhada só de leitura): ligar agora só '
    'daria erro a cada abertura do app, por isso fica trancado até a função '
    '"sessao-convidado" ir para o ar.';

/// [nota-90 · achado-9 · 05/12/2026] As 3 definições do alerta de falhas do
/// MB WAY (ligar, percentagem de falhas no dia, mínimo de pagamentos). São um
/// aviso ao admin: não mudam nenhum valor cobrado ou pago, por isso vão pelo
/// diálogo comum (a "_pct" aqui é percentagem de falhas, não de dinheiro).
const List<String> kChavesAlertaMbway = <String>[
  'mbway_alerta_falha_ativo',
  'mbway_alerta_falha_pct',
  'mbway_alerta_falha_min_tentativas',
];

/// [nota-90 B2 · 05/12/2026] As 3 definições do robô que copia as fotos dos
/// produtos para o nosso servidor (ligar, fotos por minuto, tentativas por
/// foto). Nenhuma mexe em dinheiro. A lista de origens (`espelho_fotos_hosts`)
/// não se edita aqui de propósito: um domínio errado punha o robô a buscar
/// fotos onde não deve.
const List<String> kChavesEspelhoFotos = <String>[
  'espelho_fotos_ativo',
  'espelho_fotos_lote',
  'espelho_fotos_max_tentativas',
];

/// [m1-dinheiro-favores · 08/11/2026] Chaves que mexem em dinheiro mas não têm
/// nenhuma marca no nome (cents, fee, pct…). O multiplicador do teto do Favor
/// em dinheiro decide quanto o cliente paga sem precisar de aprovar: vai pelo
/// diálogo com motivo obrigatório e rasto no admin_audit_log.
const Set<String> kChavesDinheiroSemMarca = <String>{
  'errand_cash_ceiling_multiplier',
  // Reserva no cartão (30/11/2026): ligar muda QUANDO o cartão do cliente é
  // cobrado — vai com motivo e fica auditado.
  'cartao_reserva_ligado',
  'cartao_reserva_cobra_no_talao',
  // Entrega longe (27/12/2026): o limite em km decide o preço da entrega.
  'delivery_long_distance_km',
  'delivery_long_counts_from_km',
  // Depósito Volta (09/11/2026): ligar/desligar cobra ou deixa de cobrar o
  // depósito a todos os clientes — vai com motivo e fica auditado.
  'volta_deposit_enabled',
  // Limpeza longe (19/11/2026): os limites em km decidem a taxa que o cliente
  // paga e se a limpeza se aceita — vão com motivo e ficam auditados.
  'cleaning_travel_free_km',
  'cleaning_travel_tier1_max_km',
  'cleaning_max_distance_km',
  'cleaning_travel_center_lat',
  'cleaning_travel_center_lng',
  'cleaning_road_fallback_factor',
  // Destaque Bora (nota-90 B18, 06/12/2026): o preço por semana que a loja paga
  // e a cobrança no acerto — vão com motivo e ficam auditados.
  'destaque_preco_semana_categoria',
  'destaque_preco_semana_pesquisa',
  'destaque_preco_semana_inicio',
  'destaque_cobrar_no_acerto',
};

/// [Limpeza longe e em equipa · 19/11/2026] Etiquetas PT-BR das chaves novas
/// da limpeza (categoria 'cleaning'). Estar aqui TORNA a chave editável.
const Map<String, String> kRotulosLimpezaLonge = <String, String>{
  'cleaning_travel_free_km':
      'Limpeza: até quantos km de ESTRADA do centro da Guarda NÃO há taxa de deslocação (hoje 10).',
  'cleaning_travel_tier1_max_km':
      'Limpeza: até quantos km de estrada se cobra a taxa fixa do 1.º escalão (hoje 15).',
  'cleaning_travel_tier1_cents':
      'Limpeza: taxa de deslocação do 1.º escalão (centavos; 800 = 8,00 €). Vai inteira para a profissional.',
  'cleaning_travel_tier2_base_cents':
      'Limpeza: taxa de deslocação acima do 1.º escalão (centavos; 1500 = 15,00 €), mais o valor por km.',
  'cleaning_travel_per_km_cents':
      'Limpeza: centavos por cada km de estrada acima do 1.º escalão (100 = 1,00 €/km).',
  'cleaning_max_distance_km':
      'Limpeza: distância máxima PELA ESTRADA ao centro da Guarda (hoje 32). Mais longe a app não deixa marcar.',
  'cleaning_travel_center_lat':
      'Limpeza: latitude do centro da Guarda (ponto de onde se mede a distância).',
  'cleaning_travel_center_lng':
      'Limpeza: longitude do centro da Guarda.',
  'cleaning_road_fallback_factor':
      'Limpeza: fator linha reta → estrada, usado só fora da grelha de estradas (1.63 = 63% a mais).',
  'cleaning_travel_distance_mode':
      'Limpeza: como se mede a distância (estrada = km de carro da Google). Só leitura na prática.',
  'cleaning_max_professionals':
      'Limpeza: máximo de profissionais na mesma limpeza (equipa, só no modo Por hora). 1 desliga a equipa.',
  // Cancelamento com a profissional a caminho (regra do Danilo de 24/11/2026).
  // Têm "cents" no nome: vão pelo diálogo com motivo e auditoria.
  'cleaning_cancel_travel_comp_cents':
      'Limpeza: taxa de deslocação MÍNIMA que o cliente paga se cancelar com a profissional já a caminho (centavos; 500 = 5,00 €), por profissional a caminho. Se a taxa de deslocação da limpeza for maior, vale essa. Sem profissional a caminho, cancelar é grátis.',
  'cleaning_cancel_bora_cut_cents':
      'Limpeza: parte da Bora em cada taxa de deslocação de cancelamento (centavos; 100 = 1,00 €). A profissional recebe o resto no acerto semanal.',
};

/// [cancelar-escolha-reserva · 30/11/2026] Reservar no cartão e cobrar depois
/// (padrão Uber) e o alerta de cancelamento parado no suporte. Etiqueta PT-BR;
/// estar aqui TORNA a chave editável. Nenhuma é preço, comissão nem taxa.
const Map<String, String> kRotulosReservaCartao = <String, String>{
  'cartao_reserva_ligado':
      'Cartão: reservar o valor ao pagar e cobrar só quando o pedido avança (o restaurante '
          'parceiro aceita ou o entregador aceita). Se o cliente cancelar antes, a reserva é '
          'liberada e a Bora não paga taxa nenhuma. Desligado = cobra na hora, como sempre. '
          'LIGAR SÓ depois de a Claude.ai confirmar que as funções do servidor estão publicadas.',
  'cartao_reserva_cobra_no_talao':
      'Cartão: nas lojas onde o ENTREGADOR compra (mercados e restaurantes não parceiros), cobrar só '
          'depois do talão (nota da compra) e só o valor certo. Saiu mais barato = cobra menos, nada vai '
          'para o saldo. Saiu mais caro = cobra a diferença no mesmo cartão. Desligado = cobra o valor '
          'inteiro quando o entregador aceita.',
  'cartao_reserva_servicos':
      'Cartão: tipos de pedido que reservam em vez de cobrar na hora, separados por vírgula '
          '(restaurant = restaurantes, storeShopping = mercados e lojas). Os outros cobram na hora.',
  'cartao_reserva_max_dias_marcado':
      'Cartão: pedido marcado para mais dias do que isto cobra na hora (a reserva do cartão '
          'caduca: 4 a 7 dias conforme o banco). Hoje 4.',
  'cartao_reserva_margem_horas':
      'Cartão: faltando menos do que estas horas para a reserva caducar, o sistema cobra '
          'sozinho para não perder o pagamento. Hoje 12.',
  'cartao_reserva_piloto':
      'Cartão: ENSAIO da reserva. Com ids de usuário aqui (separados por vírgula), só essas '
          'contas reservam; os outros clientes são cobrados na hora. Vazio = vale para todos.',
  'suporte_cancelamento_alerta_minutos':
      'Suporte: minutos que um cancelamento pedido pelo cliente pode ficar esperando aprovação '
          'antes de você ser avisado (painel e Telegram). Hoje 10. Com 0 não avisa.',
};

/// [Depósito Volta · 09/11/2026] Latas e garrafas de plástico (até 3 L) com
/// depósito, cobrado ao cliente numa linha à parte (fora do subtotal, sem
/// margem, taxas nem tokens). Etiqueta PT-BR; estar aqui TORNA a chave
/// editável. As duas vão pelo diálogo com motivo e auditoria (_isMoneyKey).
/// Lista por produto e relatório: menu "Depósito Volta".
const Map<String, String> kRotulosDepositoVolta = <String, String>{
  'volta_deposit_cents':
      'Depósito Volta (valor por embalagem de lata/garrafa de plástico, em '
          'cêntimos; 10 = 0,10 €). Linha à parte na conta do cliente, sem '
          'margem, taxas nem tokens.',
  'volta_deposit_enabled':
      'Depósito Volta ligado (cobra o depósito ao cliente). Desligado = os '
          'pedidos novos deixam de levar a linha do depósito.',
};

/// [Entrega longe · 27/12/2026] Lojas e restaurantes: preço por km acima do
/// limite. Etiqueta PT-BR; estar aqui TORNA a chave editável, pelo diálogo com
/// motivo e auditoria (_isMoneyKey).
const Map<String, String> kRotulosEntregaLonge = <String, String>{
  'delivery_long_distance_km':
      'Entrega longe: a partir de quantos km vale o preço por km maior (hoje 7). Só lojas e restaurantes. Para desligar, use 9999.',
  'delivery_long_counts_from_km':
      'Entrega longe: quando passa do limite, a partir de que km se conta o preço maior (hoje 4). Para contar só os km acima do limite, use 7.',
  'delivery_long_per_km_cents':
      'Entrega longe: quanto o cliente paga por cada km longe (centavos; 100 = 1,00 €).',
  'driver_long_per_km_cents':
      'Entrega longe: quanto o entregador ganha por cada km longe (centavos; 70 = 0,70 €), no lugar do valor por km normal. O resto fica para a Bora.',
};

/// Validação das chaves da Entrega longe. O servidor lê-as como número: texto
/// partiria o preço de todos os pedidos. Devolve o erro (PT-BR) ou `null`.
String? erroEntregaLonge(String key, Object? valor) {
  if (!kRotulosEntregaLonge.containsKey(key)) return null;
  if (key == 'delivery_long_distance_km') {
    return valor is num && valor >= 4 && valor <= 9999
        ? null
        : 'Use um número de km entre 4 e 9999 (7 = acima de 7 km).';
  }
  if (key == 'delivery_long_counts_from_km') {
    return valor is num && valor >= 4 && valor <= 9999
        ? null
        : 'Use um número de km entre 4 e 9999 (4 = conta desde o 4.º km).';
  }
  return valor is num && valor == valor.roundToDouble() && valor >= 0 && valor <= 500
      ? null
      : 'Use centavos INTEIROS entre 0 e 500 (100 = 1,00 € por km).';
}

/// Validação das chaves do Depósito Volta. O servidor lê-as com `::int` e
/// `::boolean`. Devolve a mensagem de erro (PT-BR) ou `null`.
String? erroDepositoVolta(String key, Object? valor) {
  switch (key) {
    case 'volta_deposit_cents':
      if (valor is! num ||
          valor != valor.roundToDouble() ||
          valor < 0 ||
          valor > 100) {
        return 'Use cêntimos INTEIROS entre 0 e 100 (10 = 0,10 € por embalagem).';
      }
      return null;
    case 'volta_deposit_enabled':
      return valor is bool ? null : 'Use true (liga) ou false (desliga).';
    default:
      return null;
  }
}

/// [adendo 4 · 29/10/2026] Interruptores das funções novas das apps (talheres,
/// troco, barra do pedido ativo, foto de entrega, habituais, etiquetas do menu,
/// funil do parceiro, mapa de procura…). Ligam e desligam ecrãs: nenhum mexe em
/// valor cobrado ou pago. A descrição em português vem da base.
const Set<String> kInterruptoresApp = <String>{
  'ask_cutlery',
  'ask_cash_change',
  'ask_address_details',
  'cart_add_more_strip',
  'feature_barra_pedido_ativo',
  'feature_foto_entrega_cliente',
  'feature_esgotado_aviso_cliente',
  'feature_esgotado_minutos',
  'feature_habituais_home',
  'feature_avaliacao_com_foto',
  'feature_etiquetas_menu',
  'feature_etiquetas_menu_ia',
  'feature_resumo_avaliacoes_ia',
  'feature_funil_pratos',
  'feature_oferta_ganho_visivel',
  'feature_mapa_procura_estafeta',
  'partner_busy_mode_enabled', // C6 (29/10/2026): modo ocupado do parceiro
  'parceiro_quando_chamar_ligado', // 17/11/2026: lojas marcam até 14 dias
  'saida_app_guardar_rasto', // nota-90 B3 (05/12/2026): rastro do fecho da app
  // nota-90 B4 (05/12/2026): pedir avaliação na loja de aplicativos.
  'feature_pedir_avaliacao_loja',
  'pedir_avaliacao_loja_dias',
  'feature_ordenar_lojas', // 05/12/2026 (nota-90 B7): botão "Ordenar" nas listas
  // 05/12/2026 (nota-90 B11): pedido em andamento na tela bloqueada (Android).
  'feature_pedido_ecra_bloqueado',
  // nota-90 B0.1 (05/12/2026): visual novo (v2) e escolha claro/escuro no Perfil.
  'feature_visual_v2',
  'feature_modo_escuro',
  'feature_letra_grande', // nota-90 B0.1 (06/12/2026): Perfil > Tamanho da letra
  'feature_apple_pay', // 06/12/2026 (nota-90 b1): Apple Pay na folha do cartão (iPhone)
  // 15/12/2026 (estafeta-sem-total): mostra ou esconde do entregador quanto o
  // cliente pagou. Só apresentação; nasce desligado (escondido).
  'estafeta_ve_total_cliente',
  'feature_estafeta_ingles', // 06/12/2026 (nota-90 B24): app do estafeta em inglês
  'feature_caminho_casa', // 06/12/2026 (nota-90 B25): "A caminho de casa" do estafeta
  'feature_pedidos_a_espera', // 06/12/2026 (nota-90 B26): "Pedidos à espera" do estafeta
  'feature_agenda_estafeta', // 06/12/2026 (nota-90 B27): agendar e melhores horas (estafeta)
  'feature_ajuda_ia_estafeta', // 06/12/2026 (nota-90 B28): ajuda por IA do estafeta
  'feature_porta_certa', // 06/12/2026 (nota-90 B29): Porta certa (pino e foto da entrada, só estafetas)
  // nota-90 B30 (06/12/2026): "Levantar já" do entregador. Só liga/desliga a
  // função; os valores (mínimo, prazo, Stripe) ficam na tela "Levantar já".
  'feature_levantar_ja',
  'feature_metas_semana', // 06/12/2026 (nota-90 B31): metas da semana do estafeta (bónus no acerto)
  'feature_bora_mais', // 06/12/2026 (nota-90 B32): Bora+ (assinatura com entrega grátis). DINHEIRO
  // nota-90 B33 (06/12/2026): "Lista mais barata da Guarda". Só liga/desliga;
  // as lojas, a taxa por loja a mais e as rações ficam na tela "Lista mais barata".
  'feature_lista_mais_barata',
  'feature_prato_da_cidade', // 06/12/2026 (nota-90 B34): Amigo Bora acha o prato na cidade
  'feature_entrega_vizinhos', // 06/12/2026 (nota-90 B35): entrega de vizinhos (metade da taxa cada)
  'feature_plano_casa', // 06/12/2026 (nota-90 B37): Casa no automático (calendário da casa)
  // nota-90 B38 (06/12/2026): pedido por telefone pago por link. Os valores são
  // sempre os da cotação oficial; o interruptor só liga/desliga o caminho.
  'feature_pedido_telefone',
  // 16/12/2026 (vendas-whatsapp): o robô do WhatsApp vende pela conversa. Os
  // valores são os da app; o interruptor só liga/desliga (testes compram sempre).
  'vendas_whatsapp_ligado',
  'feature_saude_loja', // 06/12/2026 (nota-90 B16): página "Saúde da loja" do parceiro
  'feature_menu_ia_descricoes', // 06/12/2026 (nota-90 B17): IA de menu (parceiro aprova)
  'feature_talao_cozinha', // 06/12/2026 (nota-90 B19): talão de cozinha do parceiro
  'feature_equipa_lojas', // 06/12/2026 (nota-90 B20): equipa da loja e trocar de loja
  'feature_horarios_especiais', // 06/12/2026 (nota-90 B21): horários especiais e feriados
  'feature_agradecer_cliente', // 06/12/2026 (nota-90 B22): agradecer ao cliente depois da entrega
  'feature_cupoes_loja', // 06/12/2026 (nota-90 B22, DINHEIRO): cupões pagos pela loja
  'feature_assistente_parceiro_ia', // 06/12/2026 (nota-90 B23): assistente do parceiro (IA)
  'feature_destaque_bora', // 06/12/2026 (nota-90 B18): Destaque Bora (anúncios dos parceiros)
  'feature_admin_menu_tarefas', // 06/12/2026 (nota-90 B41): menu do painel por tarefas + tela "Hoje"
  'feature_admin_painel_novo', // 23/12/2026 (vigias-painel B3): painel de empresa grande (6 áreas, Hoje, fichas, casos)
  // 07/12/2026 (fecho-tudo, bloco A): cara nova do app do cliente (Início,
  // Loja, Carrinho e Acompanhar o pedido). Só o visual; nada de dinheiro.
  'feature_cara_nova_cliente',
  // 14/12/2026 (estafeta-nao-se-engana, B5): "Ler código de barras" na lista de
  // compras do estafeta. Começa desligado; não mexe em nenhum valor.
  'estafeta_codigo_barras_ativo',
  // 15/12/2026 (partilha-no-inicio): "Partilha o teu link e ganha" no topo da
  // tela inicial do cliente, no lugar da faixa "Chega a horas". Só o que
  // aparece; valores do convite e da garantia não mudam.
  'feature_convite_no_topo',
};

/// [nota-90 B0.1 · 05/12/2026] Explicação em PT-BR dos dois interruptores do
/// visual novo. Aparece no lugar da descrição da base, para o Danilo ler a
/// mesma frase simples mesmo antes de a migração gravar a descrição.
const Map<String, String> kRotulosVisualV2 = <String, String>{
  'feature_visual_v2':
      'Visual novo do app (v2): fundo e cartões em tons quentes, cantos e sombras iguais em todas as telas e as categorias da tela inicial "respirando" de leve para chamar o toque. Desligado: o app fica com o visual de sempre. Não muda nenhum valor cobrado ou pago.',
  'feature_modo_escuro':
      'Modo escuro (tela com fundo escuro, bom para a noite). Ligado, o cliente escolhe em Perfil > Aparência: Automático (segue o celular), Claro ou Escuro. Quem não escolher fica em Claro. Só funciona com o "feature_visual_v2" ligado. Deixar desligado até todas as telas estarem prontas para o escuro. Não muda nenhum valor cobrado ou pago.',
  'feature_cara_nova_cliente':
      'Cara nova do app do cliente (desenho aprovado em 07/12): verde escuro, fundo creme, títulos em letra Space Grotesk e laranja só no botão principal, nas telas Início, Loja, Carrinho e Acompanhar o pedido. O caminho do pedido e os botões ficam nos mesmos lugares; as categorias da tela inicial ficam todas, na mesma ordem e com as mesmas imagens. Só funciona com o "feature_visual_v2" ligado. Desligado: essas telas ficam como estão hoje. Não muda nenhum valor cobrado ou pago.',
  'feature_letra_grande':
      'Letra maior para quem enxerga mal. Ligado, o cliente escolhe em Perfil > Tamanho da letra: Normal, Grande ou Muito grande (aumenta por cima do tamanho que o celular já usa). Funciona com ou sem o visual novo. Desligado: a letra fica a do celular, como sempre. Não muda nenhum valor cobrado ou pago.',
};

/// [nota-90 B4 · 05/12/2026] Validação das duas chaves do pedido de avaliação
/// na loja de aplicativos (App Store / Google Play). Devolve a mensagem de
/// erro (PT-BR) ou `null`.
String? erroPedirAvaliacaoLoja(String key, Object? valor) {
  switch (key) {
    case 'pedir_avaliacao_loja_dias':
      if (valor is! num ||
          valor != valor.roundToDouble() ||
          valor < 1 ||
          valor > 365) {
        return 'Use dias INTEIROS entre 1 e 365 (90 = pedir no máximo uma vez a cada 3 meses).';
      }
      return null;
    case 'feature_pedir_avaliacao_loja':
      return valor is bool ? null : 'Use true (liga) ou false (desliga).';
    default:
      return null;
  }
}

/// [nota-90 achado-37 · 05/12/2026] Validação das três chaves do alerta de falhas
/// do MB WAY. Sem isto, "50%" ou "muitas" gravava-se como texto e o alerta do
/// servidor passava a ler o valor padrão sem ninguém saber. Devolve a mensagem
/// de erro (PT-BR) ou `null`.
String? erroAlertaMbway(String key, Object? valor) {
  switch (key) {
    case 'mbway_alerta_falha_pct':
      if (valor is! num || valor < 0 || valor > 100) {
        return 'Use um número entre 0 e 100, sem o sinal de % (30 = avisar quando 30% das tentativas falham).';
      }
      return null;
    case 'mbway_alerta_falha_min_tentativas':
      if (valor is! num || valor != valor.roundToDouble() || valor < 1) {
        return 'Use um número INTEIRO a partir de 1 (5 = só avisar em dias com pelo menos 5 tentativas).';
      }
      return null;
    case 'mbway_alerta_falha_ativo':
      return valor is bool ? null : 'Use true (liga) ou false (desliga).';
    default:
      return null;
  }
}

/// [17/10/2026 · cancelamento tardio] Validação das chaves de cancelamento em
/// cêntimos: só número inteiro (o servidor arredondaria "3.75" para 4
/// cêntimos). A compensação ao motorista abaixo de 50 cêntimos (e não zero)
/// quase de certeza foi escrita em euros. Devolve a mensagem de erro ou null.
String? erroValorEmCentimos(String key, num valor) {
  if (!key.endsWith('_cents')) return null;
  if (valor != valor.roundToDouble()) {
    return 'Em cêntimos, sem vírgula nem ponto: 375 = 3,75 €.';
  }
  if (key == 'tvde_cancel_driver_fee_cents' && valor > 0 && valor < 50) {
    return 'Parece um valor em euros. Em cêntimos: 375 = 3,75 €.';
  }
  return null;
}
