import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../utils/search_text.dart' show normalizarPesquisa;

import 'admin_apple_pay_screen.dart';
import 'admin_casos_screen.dart';
import 'admin_ficha_screen.dart' show AdminFichasEscolherScreen;
import 'admin_painel_novo_screen.dart';
import 'admin_leads_negocios_screen.dart';
import 'admin_levantar_ja_screen.dart';
import 'admin_horarios_especiais_screen.dart';
import 'admin_order_edits_screen.dart';
import 'admin_pesquisas_sem_resultado_screen.dart';
import 'admin_lupa_sugestoes_screen.dart';
import 'admin_ajustes_peso_screen.dart';
import 'admin_trocas_tamanho_screen.dart';
import 'admin_filas_estafetas_screen.dart';
import 'admin_viagens_estafetas_screen.dart';
import 'admin_favor_diferencas_screen.dart';
import 'admin_farmacias_screen.dart';
import 'admin_impressao_screen.dart';
import 'admin_robo_glovo_screen.dart';
import 'admin_robo_glovo_restaurantes_screen.dart';
import 'admin_robos_precos_screen.dart';
import 'admin_porteiro_screen.dart';
import 'admin_caixa_guardados_screen.dart';
import 'admin_entregas_semanais_screen.dart';
import 'admin_pedidos_agendados_screen.dart';
import 'admin_entregas_proprias_screen.dart';
import 'admin_acerto_unificado_screen.dart';
import 'admin_menu_sub_screen.dart';
import 'admin_acertos_semana_screen.dart';
import 'admin_advanced_kpis_screen.dart';
import 'admin_ai_assistant_screen.dart';
import 'admin_ai_models_screen.dart';
import 'admin_appointments_metrics_screen.dart';
import 'admin_appointments_screen.dart';
import 'admin_audit_log_screen.dart';
import 'admin_businesses_screen.dart';
import 'admin_cancellation_requests_screen.dart';
import 'admin_autorizacao_promocoes_screen.dart';
import 'admin_avaliacoes_lojas_screen.dart';
import 'admin_avaliacoes_servicos_screen.dart';
import 'admin_inicio_vivo_screen.dart';
import 'admin_saude_lojas_screen.dart';
import 'admin_notificacoes_preferencias_screen.dart';
import 'admin_pedidos_grupo_screen.dart';
import 'admin_portas_certas_screen.dart';
import 'admin_cartoes_presente_screen.dart';
import 'admin_moeda_guarda_screen.dart';
import 'admin_carrinhos_abandonados_screen.dart';
import 'admin_cancellations_screen.dart';
import 'admin_carwash_screen.dart';
import 'admin_casa_screen.dart';
import 'admin_cashbacks_screen.dart';
import 'admin_catalog_screen.dart';
import 'admin_volta_screen.dart';
import 'admin_category_mapping_screen.dart';
import 'admin_cleaning_bookings_screen.dart';
import 'admin_cleaning_cleaners_screen.dart';
import 'admin_cleaning_plans_screen.dart';
import 'admin_cleaning_qualidade_screen.dart';
import 'admin_clients_screen.dart';
import 'admin_clientes_contacto_screen.dart';
import 'admin_complaints_screen.dart';
import 'admin_bloqueios_screen.dart';
import 'admin_folgas_screen.dart';
import 'admin_mesas_screen.dart';
import 'admin_opcoes_produto_screen.dart';
import 'admin_maiores_18_screen.dart';
import 'admin_reativacao_screen.dart';
import 'admin_checkin_premios_screen.dart';
import 'admin_checkin_regras_screen.dart';
import 'admin_checkin_screen.dart';
import 'admin_receitas_screen.dart';
import 'admin_restaurante_do_dia_screen.dart';
import 'admin_support_escalations_screen.dart';
import 'admin_suporte_conversas_screen.dart';
import 'admin_conversas_ao_vivo_screen.dart';
import 'admin_chamadas_voz_screen.dart';
import 'admin_professora_screen.dart';
import 'admin_wa_consultas_agente_screen.dart';
import 'admin_ferramentas_screen.dart';
import 'admin_prato_cidade_screen.dart';
import 'admin_plano_casa_screen.dart';
import 'admin_pedidos_telefone_screen.dart';
import 'admin_vendas_whatsapp_screen.dart';
import 'admin_tvde_chats_screen.dart';
import 'admin_bora_motorista_fechado_screen.dart';
import 'admin_connect_payments_screen.dart';
import 'admin_continente_prices_screen.dart';
import 'admin_correcoes_preco_screen.dart';
import 'admin_crosstalk_screen.dart';
import 'admin_encomendas_telefone_screen.dart';
import 'admin_gorjetas_screen.dart';
import 'admin_secretario_screen.dart';
import 'admin_deleted_accounts_screen.dart';
import 'admin_depois_entrega_screen.dart';
import 'admin_descobrir_screen.dart';
import 'admin_lista_barata_screen.dart';
import 'admin_menu_ia_screen.dart';
import 'admin_equipa_lojas_screen.dart';
import 'admin_discovery_filters_screen.dart';
import 'admin_dispatch_settings_screen.dart';
import 'admin_driver_approval_screen.dart';
import 'admin_drivers_screen.dart';
import 'admin_edge_functions_screen.dart';
import 'admin_embaixadores_screen.dart';
import 'admin_errand_catalog_screen.dart';
import 'admin_extrato_dono_screen.dart';
import 'admin_extratos_pessoas_screen.dart';
import 'admin_vigia_dinheiro_screen.dart';
import 'admin_ganho_do_dia_screen.dart';
import 'admin_gdpr_screen.dart';
import 'admin_knowledge_screen.dart';
import 'admin_lembretes_screen.dart';
import 'admin_live_orders_map_screen.dart';
import 'admin_marcacoes_confirmacao_screen.dart';
import 'admin_decisoes_screen.dart';
import 'admin_radar_videos_screen.dart';
import 'admin_avencas_screen.dart';
import 'admin_caca_clientes_screen.dart';
import 'admin_assistentes_screen.dart';
import 'admin_assistente_screen.dart';
import 'admin_motores_screen.dart';
import 'admin_predio_screen.dart';
import 'admin_autorizacoes_screen.dart';
import 'admin_sentinela_screen.dart';
import 'admin_licoes_robos_screen.dart';
import 'admin_crash_logs_screen.dart';
import 'admin_espelho_fotos_screen.dart';
import 'admin_pagamentos_presos_screen.dart';
import 'admin_mbway_falhas_screen.dart';
import 'admin_tempos_justos_screen.dart';
import 'admin_stripe_contas_screen.dart';
import 'admin_notification_failures_screen.dart';
import 'admin_ofertas_log_screen.dart';
import 'admin_orders_screen.dart';
import 'admin_stuck_orders_screen.dart';
import 'admin_orphan_payments_screen.dart';
import 'admin_papeis_screen.dart';
import 'admin_parceiros_termos_screen.dart';
import 'admin_partners_pending_screen.dart';
import 'admin_partners_screen.dart';
import 'admin_area_parceiro_screen.dart';
import 'admin_talao_cozinha_screen.dart';
import 'admin_loja_online_screen.dart';
import 'admin_payments_cards_screen.dart';
import 'admin_pending_actions_screen.dart';
import 'admin_platform_settings_screen.dart';
import 'admin_promo_codes_screen.dart';
import 'admin_home_banners_screen.dart';
import 'admin_ratings_screen.dart';
import 'admin_receipts_screen.dart';
import 'admin_taloes_screen.dart';
import 'admin_nif_compras_screen.dart';
import 'admin_dados_fiscais_screen.dart';
import 'admin_referrals_screen.dart';
import 'admin_reservations_config_screen.dart';
import 'admin_reservations_metrics_screen.dart';
import 'admin_reservations_screen.dart';
import 'admin_robot_suggestions_screen.dart';
import 'admin_search_kpi_screen.dart';
import 'admin_send_notification_screen.dart';
import 'admin_service_providers_screen.dart';
import 'admin_skill_suggestions_screen.dart';
import 'admin_sons_app_screen.dart';
import 'admin_stuck_reservations_screen.dart';
import 'admin_suporte_central_screen.dart';
import 'admin_support_stats_screen.dart';
import 'admin_support_tickets_screen.dart';
import 'admin_tvde_access_requests_screen.dart';
import 'admin_tokens_screen.dart';
import 'admin_tvde_balcao_agenda_screen.dart';
import 'admin_tvde_fila_screen.dart';
import 'admin_tvde_balcao_screen.dart';
import 'admin_tvde_cancellations_screen.dart';
import 'admin_tvde_conformidade_screen.dart';
import 'admin_tvde_docs_review_screen.dart';
import 'admin_tvde_recibos_screen.dart';
import 'admin_motoristas_documentos_screen.dart';
import 'admin_tvde_driver_debts_screen.dart';
import 'admin_tvde_drivers_screen.dart';
import 'admin_tvde_noshows_screen.dart';
import 'admin_tvde_plan_requests_screen.dart';
import 'admin_tvde_reservas_screen.dart';
import 'admin_tvde_rides_screen.dart';
import 'admin_tvde_pagamentos_screen.dart';
import 'admin_tvde_pagos_sem_corrida_screen.dart';
import 'admin_tvde_roundtrips_screen.dart';
import 'admin_tvde_stuck_payments_screen.dart';
import 'admin_tvde_subscriptions_screen.dart';
import 'admin_wallets_screen.dart';
import 'admin_web_health_screen.dart';
import 'admin_saude_chaves_screen.dart';
import 'admin_vigia_servidor_screen.dart';
import 'admin_whatsapp_screen.dart';
import 'admin_agentes_email_screen.dart';
import 'admin_pendencias_operacao_screen.dart';
import 'admin_conformidade_legal_screen.dart';
import 'admin_revisoes_screen.dart';
import 'admin_avisos_prestadores_screen.dart';
import 'admin_livro_reclamacoes_screen.dart';
import 'admin_comprovativo_atividade_screen.dart';
import 'admin_codigos_atividade_screen.dart';
import 'admin_robo_documentos_screen.dart';
import 'admin_estafetas_fila_screen.dart';
import 'admin_ajuda_estafeta_screen.dart';
import 'admin_promocoes_screen.dart';
import 'admin_modo_ocupado_screen.dart';
import 'admin_fecho_mensal_screen.dart';
import 'admin_metas_semana_screen.dart';
import 'admin_entrega_vizinhos_screen.dart';
import 'admin_alergenos_screen.dart';
import 'admin_relatorio_semanal_screen.dart';
import 'admin_assistente_parceiro_screen.dart';
import 'admin_cartao_fidelidade_screen.dart';
import 'admin_caminho_casa_screen.dart';
import 'admin_pedidos_a_espera_screen.dart';
// nota-90 B27 (06/12/2026): agenda dos estafetas e cobertura de amanhã.
import 'admin_agenda_estafetas_screen.dart';
import 'admin_bora_mais_screen.dart';
import 'admin_destaque_bora_screen.dart';
import 'admin_contabilidade_screen.dart';

/// Registo ÚNICO do menu do painel admin (PT-BR).
///
/// 2026-09-14 (missão painel-admin-limpo). Antes, o dashboard tinha ~90
/// cartões numa lista plana de 1700 linhas e sete ecrãs de dinheiro a dizer
/// quase o mesmo. Agora cada ecrã vive aqui uma vez, numa secção, com uma
/// linha em português simples a dizer o que faz. O dashboard só desenha:
/// secções fechadas (accordion), busca por nome, favoritos e a secção
/// "Arquivado" no fim (escondida por defeito).
///
/// Regras:
///  · um ecrã, uma entrada — quem duplicar outro vai para "Arquivado" com o
///    motivo escrito, e continua a abrir (nada se apaga);
///  · os ecrãs antigos de dinheiro abrem o hub "Dinheiro e acertos" já no
///    separador certo (filtroInicial);
///  · `id` é estável: é o que os favoritos guardam.
class AdminMenuItem {
  const AdminMenuItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.builder,
    this.keywords = const [],
    this.badge,
    this.archivedReason,
    this.filhos = const [],
  });

  /// Entradas que vivem DENTRO deste item (sub-ecrã "Mais ..."). Contam para a
  /// busca e para os favoritos, mas não ocupam linha na secção (ronda 04/10:
  /// "Dinheiro e acertos" com no máximo 5 entradas).
  final List<AdminMenuItem> filhos;

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final Widget Function() builder;
  final List<String> keywords;

  /// Chave do contador dinâmico ('acertos' | 'skills'), se houver.
  /// 'novo' não é contador: o acordeão desenha uma etiqueta "novo".
  final String? badge;

  /// Preenchido só nos itens da secção Arquivado.
  final String? archivedReason;

  /// Busca por nome, descrição e palavra-chave, sem ligar a acentos nem a
  /// maiúsculas dos dois lados (app-15-11, auditoria S5): "farmacias" acha
  /// "Farmácias", "edicoes" acha "Edições de pedidos", "diferencas" acha
  /// "Diferenças de Favor". Antes só "farmácias" (com acento) achava.
  bool matches(String q) {
    final n = normalizarPesquisa(q);
    if (n.isEmpty) return true;
    return normalizarPesquisa(title).contains(n) ||
        normalizarPesquisa(subtitle).contains(n) ||
        keywords.any((k) => normalizarPesquisa(k).contains(n));
  }
}

class AdminMenuSection {
  const AdminMenuSection({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.items,
    this.archived = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final List<AdminMenuItem> items;
  final bool archived;

  /// Quantas telas a secção abre: cada linha conta uma, e uma linha que é um
  /// sub-menu ("Mais dinheiro") conta as telas que tem dentro.
  int get telas => items.fold<int>(
      0, (n, i) => n + (i.filhos.isEmpty ? 1 : i.filhos.length));
}

/// Legenda do número ao lado de cada secção (app-15-11, S5): antes era só
/// "22", sem dizer 22 de quê.
String legendaTelas(int n) => n == 1 ? '1 tela' : '$n telas';

/// Um resultado da busca do menu: a tela e a secção onde ela mora.
class AdminMenuResultado {
  const AdminMenuResultado(this.item, this.secao, {this.dentroDe});

  final AdminMenuItem item;
  final AdminMenuSection secao;

  /// Título do sub-menu onde a tela mora ("Mais dinheiro"), se for o caso.
  final String? dentroDe;

  /// Onde fica, como se mostra por baixo do resultado:
  /// "Dinheiro e acertos › Mais dinheiro".
  String get onde => dentroDe == null ? secao.title : '${secao.title} › $dentroDe';
}

/// Busca do menu (app-15-11, auditoria S5): cada resultado diz em que secção
/// mora, e os do "Arquivado" vêm sempre depois dos outros. As secções vivas
/// vêm pela ordem do menu, por isso o arquivo do Bora Motorista (a última
/// antes do "Arquivado") também fica atrás das secções em uso.
List<AdminMenuResultado> adminMenuBuscar(
    List<AdminMenuSection> sections, String q) {
  final vivos = <AdminMenuResultado>[];
  final arquivados = <AdminMenuResultado>[];
  for (final s in sections) {
    final destino = s.archived ? arquivados : vivos;
    for (final i in s.items) {
      if (i.matches(q)) destino.add(AdminMenuResultado(i, s));
      for (final f in i.filhos) {
        if (f.matches(q)) {
          destino.add(AdminMenuResultado(f, s, dentroDe: i.title));
        }
      }
    }
  }
  return [...vivos, ...arquivados];
}

/// Todas as secções, pela ordem em que aparecem no painel.
List<AdminMenuSection> adminMenuSections() => [

  AdminMenuSection(
    id: 'operacao',
    title: 'Operação do dia',
    subtitle: 'Acompanhar o que está acontecendo agora: pedidos, entregadores, cancelamentos, falhas e avisos.',
    icon: Icons.bolt,
    color: AppColors.accent,
    items: [
    AdminMenuItem(
      id: 'operacao_pedidos_ao_vivo',
      title: 'Pedidos ao Vivo',
      subtitle: 'Mapa ao vivo: onde estão os pedidos, os entregadores e os profissionais de casa, limpeza e lavagem agora',
      icon: Icons.map,
      color: Colors.teal,
      builder: () => const AdminLiveOrdersMapScreen(),
      keywords: const ['agora', 'casa', 'entregadores', 'estao', 'lavagem', 'limpeza', 'localização', 'mapa', 'onde', 'pedidos', 'profissional', 'serviços', 'vivo'],
    ),
    AdminMenuItem(
      id: 'operacao_pedidos',
      title: 'Pedidos',
      subtitle: 'Ver, filtrar e cancelar pedidos de entrega',
      icon: Icons.receipt_long,
      color: AppColors.accent,
      builder: () => const AdminOrdersScreen(),
      keywords: const ['cancelar', 'entrega', 'filtrar', 'pedidos'],
    ),
    AdminMenuItem(
      id: 'operacao_encomendas_telefone',
      title: 'Encomendas por telefone',
      subtitle: 'Lojas sem app: ligar para a loja, marcar "Encomendado à loja", histórico e ajustes por loja',
      icon: Icons.phone_in_talk_outlined,
      color: AppColors.accent,
      builder: () => const AdminEncomendasTelefoneScreen(),
      badge: 'encomendas_telefone',
      keywords: const ['telefone', 'ligar', 'encomenda', 'encomendado', 'loja', 'por do sol', 'balcao', 'nao parceira'],
    ),
    AdminMenuItem(
      id: 'operacao_pedidos_parados',
      title: 'Pedidos parados',
      subtitle: 'Resolver pedidos chamando entregador há mais de 3 minutos, mesmo com um já atribuído: escolher um entregador ou mandar para todos',
      icon: Icons.hourglass_bottom,
      color: Colors.red,
      builder: () => const AdminStuckOrdersScreen(),
      keywords: const ['parados', 'presos', 'chamar', 'entregador', 'escolher', 'estafeta', 'atribuir', 'reatribuir', 'mandar', 'todos'],
    ),
    AdminMenuItem(
      id: 'operacao_pendencias',
      title: 'Pendências de operação',
      subtitle: 'Ver o que precisa de você hoje: talões por reembolsar, pagamentos falhados, reservas, GPS parado e entregadores que não recebem avisos',
      icon: Icons.pending_actions,
      color: Colors.red,
      builder: () => const AdminPendenciasOperacaoScreen(),
      keywords: const ['pendencias', 'pendências', 'talao', 'taloes', 'reembolso', 'pagamento', 'falhado', 'volta', 'retida', 'vale', 'reserva', 'gps', 'push', 'notificacoes', 'sem sinal', 'voltas retidas', 'estafeta'],
    ),
    // [14/10, tvde-pedir-nunca-trava] Saiu do Arquivado: passa a mostrar quem
    // tocou em "pedir" e não conseguiu, com nome e telefone para ligar.
    AdminMenuItem(
      id: 'operacao_saude_da_web',
      title: 'Saúde da Web',
      subtitle: 'Clientes que tentaram pedir e não conseguiram (nome e telefone para ligar) e falhas do campo de endereço',
      icon: Icons.travel_explore_outlined,
      color: Colors.teal,
      builder: () => const AdminWebHealthScreen(),
      keywords: const ['campo', 'falhas', 'morada', 'endereco', 'saude', 'travado', 'pedido', 'ligar', 'cliente', 'corrida'],
    ),
    // [02/11, chaves-varredura] O vigia diário das chaves (07:00): cada função do
    // servidor testada com a chave antiga e a nova; vermelho = recusou a chave.
    AdminMenuItem(
      id: 'operacao_saude_das_chaves',
      title: 'Saúde das chaves',
      subtitle: 'Ver o teste diário das chaves de acesso do servidor (avisos, pagamentos, envio de pedidos) e repetir o teste agora',
      icon: Icons.vpn_key_outlined,
      color: Colors.teal,
      builder: () => const AdminSaudeChavesScreen(),
      keywords: const ['chave', 'chaves', 'saude', 'vigia', 'funcao', 'edge', 'servidor', '401', 'recusada', 'despacho'],
    ),
    // [16/11, servidor-nao-travar] Vigia do servidor (5 em 5 min): quanto do
    // servidor cada consulta gastou e quem tem canais de tempo real a mais.
    AdminMenuItem(
      id: 'operacao_vigia_servidor',
      title: 'Vigia do servidor',
      subtitle: 'Ver de 5 em 5 minutos quanto do servidor está ocupado, a consulta que mais pesou e as contas com canais de tempo real a mais',
      icon: Icons.speed,
      color: Colors.teal,
      builder: () => const AdminVigiaServidorScreen(),
      keywords: const ['servidor', 'lento', 'travou', 'travar', 'carga', 'cpu', '504', 'vigia', 'realtime', 'canais', 'consulta'],
    ),
    AdminMenuItem(
      id: 'operacao_edicoes_pedidos',
      title: 'Edições de pedidos (parceiros)',
      subtitle: 'Ver o que as lojas parceiras acrescentaram ou tiraram dos pedidos e a diferença em dinheiro; aprovar, cancelar, estornar e exportar',
      icon: Icons.edit_note,
      color: Colors.teal,
      builder: () => const AdminOrderEditsScreen(),
      keywords: const ['editar', 'edicao', 'acrescentar', 'falta', 'em falta', 'produto', 'parceiro', 'loja', 'estorno', 'reembolso', 'diferenca'],
    ),
    // [fecho-pendentes 31/10] Peso variável dos mercados não-parceiros: o
    // gémeo das "Edições de pedidos" para as lojas sem contrato.
    AdminMenuItem(
      id: 'operacao_ajustes_peso',
      title: 'Ajustes de peso',
      subtitle: 'Ver o peso real anotado pelo entregador nos produtos ao quilo dos mercados não parceiros, a diferença para o cliente e o acerto; exportar',
      icon: Icons.scale_outlined,
      color: Colors.teal,
      builder: () => const AdminAjustesPesoScreen(),
      keywords: const ['peso', 'peso variavel', 'balanca', 'quilo', 'kg', 'ajuste', 'etiqueta', 'diferenca', 'mercado', 'nao parceiro', 'continente', 'auchan', 'estafeta', 'csv'],
    ),
    // 14/12/2026 (estafeta-nao-se-engana, B4): talão com outro tamanho do que o
    // cliente pediu (pediu 225 ml, veio 500 ml) e o que o estafeta escolheu.
    AdminMenuItem(
      id: 'operacao_trocas_tamanho',
      title: 'Trocas de tamanho',
      subtitle: 'Ver os pedidos em que o talão veio com outro tamanho do que o cliente pediu (ex.: 225 ml e veio 500 ml), se o estafeta trocou ou deixou ficar, e a diferença de preço; exportar',
      icon: Icons.straighten,
      color: Colors.teal,
      builder: () => const AdminTrocasTamanhoScreen(),
      keywords: const ['tamanho', 'troca', 'trocar', 'ml', 'litro', 'talao', 'errado', 'produto errado', 'estafeta', 'mercado', 'nao parceiro', 'intermarche', 'csv'],
    ),
    // 03/12/2026 (missão viagem-varios-pedidos): a viagem de cada entregador
    // com 2–3 pedidos — paragens por ordem, letras, reordenar, sem código.
    AdminMenuItem(
      id: 'operacao_viagens_estafetas',
      title: 'Viagens dos estafetas (pedidos agrupados)',
      subtitle: 'Ver as paragens de cada entregador por ordem (recolha, compra, entrega) com a letra de cada pedido, quem escolheu a ordem, reordenar, marcar entregue sem código, alertas de talão trocado e as definições da viagem',
      icon: Icons.alt_route,
      color: Colors.teal,
      builder: () => const AdminViagensEstafetasScreen(),
      keywords: const ['viagem', 'viagens', 'paragem', 'paragens', 'parada', 'agrupado', 'agrupados', 'lote', 'batch', 'rota', 'ordem', 'letra', 'estafeta', 'entregador', 'talao', 'sem codigo'],
    ),
    // 14/11/2026 (compra-guardada + adenda 1): fila de cada entregador e o
    // rascunho da compra (o que ele já marcou) de cada pedido em andamento.
    AdminMenuItem(
      id: 'operacao_filas_entregadores',
      title: 'Filas dos entregadores',
      subtitle: 'Ver o pedido atual e os que esperam na fila de cada entregador, e a lista de compras com o que já foi marcado e a que horas',
      icon: Icons.queue,
      color: Colors.teal,
      builder: () => const AdminFilasEstafetasScreen(),
      keywords: const ['fila', 'filas', 'espera', 'stand-by', 'standby', 'entregador', 'estafeta', 'rascunho', 'compra', 'marcado', 'favor', 'urgente', 'talao', 'cupom'],
    ),
    // app-15-11 (auditoria S5): Farmácias, Extrato das farmácias e Pedidos de
    // receita passaram para a secção Parceiros (são lojas parceiras). Os ids
    // ficam iguais: são o que os favoritos guardam.
    // 04/11/2026: Favores pagos por MB Way com compra acima do orçado.
    // 08/11/2026: no topo, Favores à espera de aprovação do cliente (teto).
    AdminMenuItem(
      id: 'operacao_favor_diferencas',
      title: 'Diferenças de Favor',
      subtitle: 'Ver Favores que passaram do valor combinado, aprovar pelo cliente, ver quanto falta pagar por MB Way e reenviar o pedido de pagamento',
      icon: Icons.send_to_mobile,
      color: Colors.teal,
      builder: () => const AdminFavorDiferencasScreen(),
      keywords: const ['favor', 'diferenca', 'mbway', 'mb way', 'orcamento', 'compra', 'reenviar', 'expirou', 'pagar', 'aprovacao', 'aprovar', 'teto', 'tecto', 'preco maior', 'orcado'],
    ),
    AdminMenuItem(
      id: 'operacao_pedidos_de_cancelamento',
      title: 'Pedidos de Cancelamento',
      subtitle: 'Pedidos de cancelamento feitos por entregadores e parceiros: aprovar ou recusar',
      icon: Icons.cancel_schedule_send,
      color: Colors.deepOrange,
      builder: () => const AdminCancellationRequestsScreen(),
      keywords: const ['aprovar', 'cancelamento', 'entregadores', 'feitos', 'parceiros', 'pedidos', 'recusar'],
    ),
    AdminMenuItem(
      id: 'operacao_cancelamentos',
      title: 'Cancelamentos',
      subtitle: 'Ver o histórico de cancelamentos, taxas e reembolsos e tentar de novo os reembolsos que falharam',
      icon: Icons.cancel_schedule_send_outlined,
      color: AppColors.error,
      builder: () => const AdminCancellationsScreen(),
      keywords: const ['cancelamentos', 'falharam', 'historico', 'reembolsos', 'reprocessar', 'taxas'],
    ),
    AdminMenuItem(
      id: 'operacao_ofertas_de_prestadores',
      title: 'Ofertas e chamadas',
      subtitle: 'Ver quem foi chamado em cada entrega, Favor, corrida, limpeza ou lavagem, se o aviso chegou, quanto tempo teve e como acabou',
      icon: Icons.record_voice_over,
      color: Colors.teal,
      builder: () => const AdminOfertasLogScreen(),
      keywords: const ['acabou', 'cada', 'chamadas', 'chamado', 'como', 'entregas', 'enviada', 'favores', 'oferta', 'ofertas', 'para', 'prestador', 'prestadores', 'quanto', 'quem', 'reforco', 'registro', 'toque', 'tvde'],
    ),
    AdminMenuItem(
      id: 'operacao_avisos_que_falharam',
      title: 'Avisos que falharam',
      subtitle: 'Ver os avisos no celular que não chegaram nas últimas 24 horas e o motivo',
      icon: Icons.notifications_off_outlined,
      color: AppColors.error,
      builder: () => const AdminNotificationFailuresScreen(),
      keywords: const ['avisos', 'chegaram', 'falharam', 'motivo', 'telemovel', 'ultimas'],
    ),
    AdminMenuItem(
      id: 'operacao_erros_da_app',
      title: 'Erros da app (crashes)',
      subtitle: 'Erros que a app registrou, por plataforma (Android, iPhone, Web), com versão e aparelho',
      icon: Icons.bug_report_outlined,
      color: Colors.red.shade700,
      builder: () => const AdminCrashLogsScreen(),
      keywords: const ['crash', 'crashes', 'erros', 'android', 'iphone', 'ios', 'web', 'versao', 'aparelho', 'modelo'],
    ),
    // app-15-11 (auditoria S5): "Stripe — duas contas" passou para "Mais
    // dinheiro" (secção Dinheiro e acertos), com o mesmo id.
    AdminMenuItem(
      id: 'operacao_pagamentos_presos',
      title: 'Pagamentos presos',
      subtitle: 'Ver pagamentos com cartão que não terminaram (iPhone, Android, Web) e o erro exato que a app registrou',
      icon: Icons.credit_card_off_outlined,
      color: Colors.red.shade700,
      builder: () => const AdminPagamentosPresosScreen(),
      keywords: const ['pagamento', 'preso', 'cartao', 'stripe', 'falhou', 'iphone', 'requires_payment_method', 'rodar', 'cartoes'],
    ),
    // nota-90 (achado-9, 05/12/2026): o aviso "MB WAY com falhas" abre este ecrã.
    AdminMenuItem(
      id: 'operacao_mbway_falhas',
      title: 'MB WAY: falhas por dia',
      subtitle: 'Quantos pagamentos MB WAY entraram e quantos falharam em cada dia, e quantos clientes ficaram sem conseguir pagar',
      icon: Icons.phonelink_erase_outlined,
      color: Colors.red.shade700,
      builder: () => const AdminMbwayFalhasScreen(),
      keywords: const ['mbway', 'mb way', 'falha', 'falhas', 'falhou', 'recusado', 'pagamento', 'alerta', 'taxa'],
    ),
    // nota-90 B15 (05/12/2026): tempos justos por loja e garantia de pontualidade.
    AdminMenuItem(
      id: 'operacao_tempos_justos',
      title: 'Tempos justos e garantia',
      subtitle: 'Quanto cada loja demora de verdade (por dia e faixa), a promessa mostrada ao cliente, as referências, a % no horário e a garantia de pontualidade (tokens por atraso, custo do mês e teto)',
      icon: Icons.timer_outlined,
      color: Colors.teal.shade700,
      builder: () => const AdminTemposJustosScreen(),
      keywords: const ['tempo', 'tempos', 'justos', 'promessa', 'entrega', 'atraso', 'atrasado', 'pontualidade', 'garantia', 'tokens', 'mediana', 'p80', 'glovo', 'referência', 'referencia', 'teto'],
    ),
    // nota-90 B2 (05/12/2026): fotos dos produtos copiadas para o nosso servidor.
    AdminMenuItem(
      id: 'operacao_fotos_nosso_servidor',
      title: 'Fotos no nosso servidor',
      subtitle: 'Quantas fotos de produtos já foram copiadas das lojas de origem para o nosso servidor, o que falhou e por quê',
      icon: Icons.cloud_done_outlined,
      color: Colors.green.shade700,
      builder: () => const AdminEspelhoFotosScreen(),
      keywords: const ['foto', 'fotos', 'imagem', 'imagens', 'espelho', 'copiar', 'servidor', 'glovo', 'uber', 'auchan', 'produto', 'sem foto'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'operacao_lembretes',
      title: 'Lembretes',
      subtitle: 'O que o robô lembra ao dono pelo WhatsApp todo dia às 9h30: criar, editar e marcar como feito',
      icon: Icons.notifications_active_outlined,
      color: Colors.teal,
      builder: () => const AdminLembretesScreen(),
      keywords: const ['lembrete', 'lembretes', 'whatsapp', 'aviso', 'tarefas', 'pendentes', 'diario'],
    ),
    ],
  ),
  AdminMenuSection(
    id: 'dinheiro',
    title: 'Dinheiro e acertos',
    subtitle: 'Quem recebe, quem paga, cartões, carteiras e códigos.',
    icon: Icons.account_balance_wallet_outlined,
    color: AppColors.primary,
    items: [
    AdminMenuItem(
      id: 'dinheiro_dinheiro_e_acertos',
      title: 'Dinheiro e acertos',
      subtitle: 'Ver num só lugar quem a Bora tem de pagar e quem deve à Bora, marcar como pago num toque e baixar recibos e planilha',
      icon: Icons.account_balance_wallet,
      color: AppColors.primary,
      builder: () => const AdminAcertosSemanaScreen(),
      keywords: const ['acertos', 'bora', 'deve', 'dinheiro', 'lugar', 'marcar', 'paga', 'pago', 'quem', 'recibos', 'toque', 'csv'],
      badge: 'acertos',
    ),
    AdminMenuItem(
      id: 'dinheiro_contas_claras',
      title: 'Contas claras (a folha do dono)',
      subtitle: 'Quanto entrou e por que meio, quanto saiu, retido, a quem a Bora deve e quem deve à Bora — com botão de marcar pago',
      icon: Icons.fact_check_outlined,
      color: AppColors.primary,
      builder: () => const AdminExtratoDonoScreen(),
      keywords: const ['contas', 'claras', 'dono', 'entrou', 'saiu', 'retido', 'deve', 'extrato', 'folha', 'vigia'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'dinheiro_fecho_mensal',
      title: 'Fecho do mês',
      subtitle: 'Ver o fechamento do mês: receita da Bora, parceiros, entregadores, pedidos com prejuízo e o que vai para as Finanças; baixar planilha e PDF',
      icon: Icons.calendar_month_outlined,
      color: AppColors.primary,
      builder: () => const AdminFechoMensalScreen(),
      keywords: const ['fecho', 'mensal', 'mes', 'financas', 'recibo', 'verde', 'fatura', 'dac7', 'extrato', 'prejuizo', 'estafetas', 'csv'],
    ),
    AdminMenuItem(
      id: 'dinheiro_vigia',
      title: 'Vigia do dinheiro',
      subtitle: 'Achados diários: onde o histórico e o saldo não batem, com quem e quanto; só aponta, você decide',
      icon: Icons.shield_outlined,
      color: AppColors.warning,
      builder: () => const AdminVigiaDinheiroScreen(),
      keywords: const ['vigia', 'achados', 'desacerto', 'saldo', 'historico', 'arcas', 'telegram'],
    ),
    // Ronda 04/10: a secção mostra no máximo 5 entradas; o resto vive aqui.
    AdminMenuItem(
      id: 'dinheiro_mais',
      title: 'Mais dinheiro',
      subtitle: 'Abrir as outras telas de dinheiro: extratos, cartões, contas Stripe, gorjetas, reembolsos, talões, carteiras, tokens e códigos',
      icon: Icons.more_horiz,
      color: AppColors.primary,
      builder: () => AdminMenuSubScreen(
        titulo: 'Mais dinheiro',
        itens: adminMenuSections()
            .firstWhere((s) => s.id == 'dinheiro')
            .items
            .firstWhere((i) => i.id == 'dinheiro_mais')
            .filhos,
      ),
      keywords: const ['mais', 'dinheiro', 'outros'],
      filhos: [
    // 17/12/2026 (missão equipa-reforco, bloco 7): o caderno do agente financeiro (robô da contabilidade).
    // Fica em "Mais dinheiro": a secção de dinheiro tem no máximo 5 entradas (ronda 04/10).
    AdminMenuItem(
      id: 'dinheiro_contabilidade',
      title: 'Contabilidade',
      subtitle: 'Caderno do contabilista: decisões, pedidos do Hugo em aberto, faturas de compra do mês e o rascunho do próximo fecho mensal (nada é enviado daqui)',
      icon: Icons.menu_book_outlined,
      color: AppColors.primary,
      builder: () => const AdminContabilidadeScreen(),
      keywords: const ['contabilidade', 'contabilista', 'hugo', 'fecho', 'mensal', 'faturas', 'compra', 'iva', 'fiscal', 'financeiro', 'caderno', 'ovos'],
    ),
    // nota-90 B30 (06/12/2026): "Levantar já" dos entregadores (fila de 24 h).
    AdminMenuItem(
      id: 'dinheiro_levantar_ja',
      title: 'Levantar já (entregadores)',
      subtitle: 'Entregadores que pediram o que já ganharam: pagar por MB Way ou transferência em até 24 h com comprovante, recusar, baixar planilha e ligar/desligar',
      icon: Icons.bolt,
      color: AppColors.primary,
      builder: () => const AdminLevantarJaScreen(),
      keywords: const ['levantar', 'levantamento', 'saque', 'sacar', 'adiantamento', 'payout', 'pagar', 'entregador', 'estafeta', 'mbway', 'fila', 'stripe', 'connect', 'csv'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'dinheiro_extratos_pessoas',
      title: 'Extratos por pessoa',
      subtitle: 'Abrir o extrato que cada entregador, motorista e parceiro vê na app e baixar em planilha',
      icon: Icons.person_search_outlined,
      color: AppColors.primary,
      builder: () => const AdminExtratosPessoasScreen(),
      keywords: const ['extrato', 'estafeta', 'motorista', 'parceiro', 'pessoa', 'csv', 'ganhos'],
    ),
    AdminMenuItem(
      id: 'dinheiro_pagamentos_cartoes',
      title: 'Pagamentos/Cartões',
      subtitle: 'Ver todas as cobranças por cartão e MB Way de todas as áreas e fazer estornos (devolver o dinheiro)',
      icon: Icons.credit_card,
      color: const Color(0xFF1565C0),
      builder: () => const AdminPaymentsCardsScreen(),
      keywords: const ['areas', 'cartao', 'cartoes', 'cobrancas', 'estornos', 'pagamentos', 'todas'],
    ),
    // app-15-11 (auditoria S5): veio da "Operação do dia". O id fica o antigo
    // (é o que os favoritos guardam).
    AdminMenuItem(
      id: 'operacao_stripe_contas',
      title: 'Stripe — duas contas',
      subtitle: 'Ver qual conta Stripe (Empresa ou Pessoal) recebe cada tipo de pagamento, trocar a conta e conferir as chaves e os avisos automáticos',
      icon: Icons.account_balance_outlined,
      color: AppColors.primary,
      builder: () => const AdminStripeContasScreen(),
      keywords: const ['stripe', 'conta', 'empresa', 'pessoal', 'unipessoal', 'webhook', 'chave', 'interruptor', 'tvde'],
    ),
    // nota-90 b1 (06/12/2026): Apple Pay na folha do cartão do iPhone.
    AdminMenuItem(
      id: 'dinheiro_apple_pay',
      title: 'Apple Pay',
      subtitle: 'Ligar ou desligar o botão Apple Pay no pagamento com cartão do iPhone e ver o estado de cada peça (Merchant ID, certificado, interruptor)',
      icon: Icons.phone_iphone,
      color: AppColors.primary,
      builder: () => const AdminApplePayScreen(),
      keywords: const ['apple', 'apple pay', 'applepay', 'iphone', 'carteira', 'wallet', 'cartao', 'merchant', 'interruptor'],
    ),
    // 06/12/2026 (nota-90 B32): Bora+, a assinatura com entrega grátis. DINHEIRO.
    AdminMenuItem(
      id: 'dinheiro_bora_mais',
      title: 'Bora+ (assinatura)',
      subtitle: 'Assinatura do cliente com entrega grátis (4,99 €/mês ou 49,99 €/ano): assinantes, receita, custo das entregas grátis, ligar e desligar, mudar valores, exportar CSV',
      icon: Icons.verified_outlined,
      color: AppColors.primary,
      builder: () => const AdminBoraMaisScreen(),
      keywords: const ['bora+', 'bora mais', 'boramais', 'assinatura', 'subscricao', 'subscrição', 'prime', 'uber one', 'entrega gratis', 'entrega grátis', 'plano', 'mensal', 'anual'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'dinheiro_gorjetas',
      title: 'Gorjetas',
      subtitle: 'Quem deu, a quem, quanto e quando; ligar/desligar, exportar e reembolsar',
      icon: Icons.volunteer_activism_outlined,
      color: AppColors.primary,
      builder: () => const AdminGorjetasScreen(),
      keywords: const ['gorjeta', 'gorjetas', 'gratificacao', 'tip', 'tips', 'estafeta', 'motorista', 'reembolso'],
    ),
    // 06/12/2026 (nota-90 B31): metas da semana do entregador (bônus no acerto). DINHEIRO.
    AdminMenuItem(
      id: 'dinheiro_metas_semana',
      title: 'Metas da semana (entregador)',
      subtitle: 'Bônus por número de entregas na semana (15 = 5 €, 30 = mais 7 €) com teto semanal para todos: ver quem chegou, ligar e desligar, mudar valores, exportar CSV',
      icon: Icons.flag_outlined,
      color: AppColors.primary,
      builder: () => const AdminMetasSemanaScreen(),
      keywords: const ['metas', 'meta', 'bonus', 'bónus', 'bônus', 'semana', 'entregador', 'estafeta', 'incentivo', 'teto', 'acerto', 'degrau'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B35): entrega de vizinhos (metade da taxa cada). DINHEIRO.
    AdminMenuItem(
      id: 'dinheiro_entrega_vizinhos',
      title: 'Entrega de vizinhos',
      subtitle: 'Dois pedidos da mesma loja a menos de 400 m pela estrada em 10 min: cada cliente paga metade da taxa de entrega. Ver os pares, ligar e desligar, mudar valores, exportar CSV',
      icon: Icons.people_alt_outlined,
      color: AppColors.primary,
      builder: () => const AdminEntregaVizinhosScreen(),
      keywords: const ['vizinhos', 'vizinho', 'juntar', 'agrupar', 'par', 'pares', 'taxa de entrega', 'metade', 'desconto', 'carteira', 'mesmo estafeta'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'dinheiro_pagamentos_orfaos',
      title: 'Pagamentos órfãos',
      subtitle: 'Ver pagamentos que entraram sem pedido e, em cada um, criar o pedido agora ou excluir o rascunho de pagamento',
      icon: Icons.warning_amber_rounded,
      color: const Color(0xFFD32F2F),
      builder: () => const AdminOrphanPaymentsScreen(),
      keywords: const ['eles', 'ligado', 'orfaos', 'pagamentos', 'pedido', 'recebidos'],
    ),
    AdminMenuItem(
      id: 'dinheiro_reembolsos_estafetas',
      title: 'Reembolsos estafetas',
      subtitle: 'Ver os talões das compras no mercado e reembolsar o entregador: creditar na carteira, marcar pago por fora, corrigir ou rejeitar',
      icon: Icons.receipt,
      color: AppColors.accent,
      builder: () => const AdminReceiptsScreen(),
      keywords: const ['compras', 'entregador', 'estafetas', 'mercado', 'reembolso', 'reembolsos', 'taloes'],
    ),
    // 08/11/2026 (m1, adendo 1): toda foto de talão guardada 10 anos (papel
    // fiscal); filtro por mês, loja e entregador, ZIP do mês e pedidos sem talão.
    AdminMenuItem(
      id: 'dinheiro_taloes_guardados',
      title: 'Talões (fotos guardadas 10 anos)',
      subtitle: 'Ver as fotos dos talões por mês, loja e entregador, com valor e NIF, baixar o mês para o contabilista e achar entregas sem talão',
      icon: Icons.photo_library_outlined,
      color: AppColors.primary,
      builder: () => const AdminTaloesScreen(),
      keywords: const [
        'talão', 'talao', 'talões', 'taloes', 'recibo', 'recibos', 'zip', 'contabilista',
        'fatura', 'factura', 'nif', 'foto', 'fotos', 'drive', 'papel fiscal', 'sem talao', 'sem talão',
      ],
    ),
    // 10/11/2026 (missão fecho-contabilista, bloco C): DAC7 — o que falta a
    // cada prestador e loja para o contabilista comunicar.
    AdminMenuItem(
      id: 'dinheiro_dados_fiscais_dac7',
      title: 'Dados fiscais (DAC7)',
      subtitle: 'Ver os dados fiscais que a Bora tem de mandar às Finanças sobre prestadores e lojas (NIF, IBAN, endereço), o que falta, e exportar',
      icon: Icons.assignment_ind_outlined,
      color: AppColors.primary,
      builder: () => const AdminDadosFiscaisScreen(),
      keywords: const [
        'dac7', 'fiscal', 'fiscais', 'nif', 'iban', 'morada', 'data de nascimento', 'contabilista',
        'prestadores', 'estafetas', 'limpeza', 'casa', 'lojas', 'em falta', 'documentos',
        'comprovativo', 'nome legal', 'entregadores', 'lavagem', 'csv',
      ],
    ),
    // M10 09/11/2026 (b2-nif): o NIF que o entregador dá no caixa nas compras
    // de loja não parceira e Favores — desde 10/11 só o do cliente — e se deu.
    AdminMenuItem(
      id: 'dinheiro_nif_nas_compras',
      title: 'NIF nas compras',
      subtitle: 'Ver se o entregador deu no caixa o NIF do cliente que pediu fatura (sem NIF é consumidor final), nas lojas não parceiras e Favores',
      icon: Icons.badge_outlined,
      color: AppColors.primary,
      builder: () => const AdminNifComprasScreen(),
      keywords: const [
        'nif', 'nif na caixa', 'nif no caixa', 'contribuinte', 'fatura', 'factura',
        'compras', 'nao parceiro', 'não parceiro', 'favor', 'favores', 'consumidor final', 'talao', 'talão',
        'csv',
      ],
    ),
    AdminMenuItem(
      id: 'dinheiro_precos_por_talao',
      title: 'Preços por talão',
      subtitle: 'Aprovar, rejeitar ou reverter as correções de preço lidas nos talões dos mercados e ver de onde vem cada preço',
      icon: Icons.price_change_outlined,
      color: AppColors.primary,
      builder: () => const AdminCorrecoesPrecoScreen(),
      keywords: const ['correcoes', 'detectadas', 'mercados', 'preco', 'precos', 'talao', 'taloes'],
    ),
    AdminMenuItem(
      id: 'dinheiro_wallets',
      title: 'Wallets',
      subtitle: 'Ver a carteira de cada cliente (saldo e tokens), dar ou tirar saldo, perdoar dívida e ver os movimentos',
      icon: Icons.wallet,
      color: Colors.green,
      builder: () => const AdminWalletsScreen(),
      keywords: const ['cada', 'cliente', 'livre', 'saldo', 'tokens', 'wallets'],
    ),
    AdminMenuItem(
      id: 'dinheiro_tokens',
      title: 'Tokens',
      subtitle: 'Ver o saldo de tokens de clientes e entregadores e dar ou tirar tokens',
      icon: Icons.account_balance_wallet,
      color: Colors.deepPurple,
      builder: () => const AdminTokensScreen(),
      keywords: const ['clientes', 'entregadores', 'saldo', 'tirar', 'tokens'],
    ),
    AdminMenuItem(
      id: 'dinheiro_promo_codes',
      title: 'Promo Codes',
      subtitle: 'Criar e desligar códigos promocionais',
      icon: Icons.local_offer,
      color: Colors.pinkAccent,
      builder: () => const AdminPromoCodesScreen(),
      keywords: const ['codes', 'codigos', 'criar', 'desligar', 'promo', 'promocionais'],
    ),
    AdminMenuItem(
      id: 'dinheiro_embaixadores',
      title: 'Embaixadores',
      subtitle: 'Ver e editar os embaixadores do Politécnico (IPG): códigos, clientes trazidos e quanto pagar a cada um por semana',
      icon: Icons.school,
      color: Colors.teal,
      builder: () => const AdminEmbaixadoresScreen(),
      keywords: const ['embaixador', 'embaixadores', 'estudantes', 'ipg', 'politecnico'],
    ),
      ],
    ),
    ],
  ),
  AdminMenuSection(
    id: 'entregas',
    title: 'Entregas',
    subtitle: 'Entregadores e candidaturas, lojas e catálogo dos Favores, preços do Continente e regras de envio dos pedidos.',
    icon: Icons.delivery_dining,
    color: Colors.blue,
    items: [
    AdminMenuItem(
      id: 'entregas_entregadores',
      title: 'Entregadores',
      subtitle: 'Ver todos os entregadores e o estado de cada um, procurar por nome ou telefone, abrir a ficha e exportar',
      icon: Icons.delivery_dining,
      color: Colors.blue,
      builder: () => const AdminDriversScreen(),
      keywords: const ['entregadores', 'estado', 'lista', 'todos'],
    ),
    // 15/11/2026 (painel-admin-15-11): a Área do estafeta abre-se na ficha de
    // cada entregador (botão "Área do entregador (agir por ele)").
    AdminMenuItem(
      id: 'entregas_area_estafeta',
      title: 'Área do entregador (agir por ele)',
      subtitle: 'Abrir a ficha de um entregador e agir por ele: ver o que ele vê na app, pedidos, ganhos, conta e documentos, com registro de cada ação',
      icon: Icons.badge_outlined,
      color: Colors.blue,
      builder: () => const AdminDriversScreen(),
      keywords: const ['area do entregador', 'area do estafeta', 'agir por ele', 'estafeta', 'entregador', 'fazer por ele', 'auditoria'],
    ),
    // 06/12/2026 (nota-90 B27): agenda dos estafetas ("vou estar online amanhã
    // das 12 às 15") e cobertura do dia seguinte.
    AdminMenuItem(
      id: 'entregas_agenda_estafetas',
      // topo-estafeta-uber (08/12/2026): no app o ecrã chama-se "Melhores horas"
      // (separadores "Melhores horas" e "O meu horário").
      title: 'Agenda dos estafetas · Melhores horas (cobertura de amanhã)',
      subtitle: 'No app: "Melhores horas" → "O meu horário". Quem marcou que vai estar online amanhã e a que horas, ao lado da procura média de cada hora; horas sem ninguém; ligar e desligar, dias à frente, exportar CSV',
      icon: Icons.event_note_outlined,
      color: Colors.blue,
      builder: () => const AdminAgendaEstafetasScreen(),
      keywords: const ['agenda', 'agendar', 'cobertura', 'amanha', 'turno', 'horario', 'escala', 'estafeta', 'entregador', 'online', 'melhores horas'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B29): Porta certa (pino e foto da entrada).
    AdminMenuItem(
      id: 'entregas_porta_certa',
      title: 'Porta certa',
      subtitle: 'Pinos e fotos da entrada que os entregadores salvaram para a próxima entrega no mesmo endereço: ver, procurar, editar a nota, desativar, exportar e ligar/desligar',
      icon: Icons.door_front_door_outlined,
      color: Colors.blue,
      builder: () => const AdminPortasCertasScreen(),
      keywords: const ['porta certa', 'porta', 'pino', 'foto da entrada', 'entrada', 'endereco', 'endereço', 'morada', 'entregador', 'estafeta', 'ligar', 'desligar', 'exportar'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'entregas_aprovacoes',
      title: 'Aprovações',
      subtitle: 'Aprovar ou recusar quem se candidatou a entregador, ver os documentos e o que falta',
      icon: Icons.how_to_reg,
      color: Colors.teal,
      builder: () => const AdminDriverApprovalScreen(),
      keywords: const ['aprovacoes', 'aprovadas', 'candidaturas', 'entregador', 'pendentes', 'recusadas'],
    ),
    AdminMenuItem(
      id: 'entregas_comercios_da_guarda',
      title: 'Comércios da Guarda',
      subtitle: 'Lojas e comércios da Guarda usados nos Favores: importar, editar, esconder',
      icon: Icons.storefront,
      color: const Color(0xFF14B8A6),
      builder: () => const AdminBusinessesScreen(),
      keywords: const ['comercios', 'editar', 'esconder', 'favores', 'guarda', 'importar', 'lojas', 'usados'],
    ),
    AdminMenuItem(
      id: 'entregas_catalogo_de_favores',
      title: 'Catálogo de Favores',
      subtitle: 'Aprovar produtos lidos automaticamente dos talões',
      icon: Icons.task_alt_outlined,
      color: const Color(0xFF14B8A6),
      builder: () => const AdminErrandCatalogScreen(),
      keywords: const ['aprovar', 'automaticamente', 'catalogo', 'favores', 'lidos', 'produtos', 'taloes'],
    ),
    AdminMenuItem(
      id: 'entregas_precos_continente_pvpr',
      title: 'Preços Continente (PVPR)',
      subtitle: 'Revisar e aplicar os preços oficiais do site do Continente (PVPR: preço de venda ao público recomendado)',
      icon: Icons.price_change,
      color: Colors.green,
      builder: () => const AdminContinentePricesScreen(),
      keywords: const ['aplicar', 'continente', 'oficiais', 'precos', 'pvpr', 'rever', 'site'],
    ),
    AdminMenuItem(
      id: 'entregas_configuracoes_de_despacho',
      title: 'Configurações de Despacho',
      subtitle: 'Regras de como os pedidos chegam aos entregadores (tempos, distâncias, chamada de reforço)',
      icon: Icons.local_shipping_outlined,
      color: Colors.orange,
      builder: () => const AdminDispatchSettingsScreen(),
      keywords: const ['chamada', 'chegam', 'como', 'configuracoes', 'desligados', 'despacho', 'distancias', 'entregadores', 'pedidos', 'reforco', 'regras', 'tempos'],
    ),
    // 06/12/2026 (nota-90 B25): "A caminho de casa" do estafeta.
    AdminMenuItem(
      id: 'entregas_caminho_casa',
      title: 'A caminho de casa (estafeta)',
      subtitle: 'O entregador marca o destino (casa) e recebe primeiro os pedidos nesse sentido: ver quem usou, ligar e desligar, vezes por dia, duração, km de avanço e desvio, exportar CSV',
      icon: Icons.home_outlined,
      color: Colors.green,
      builder: () => const AdminCaminhoCasaScreen(),
      keywords: const ['caminho', 'casa', 'destino', 'estafeta', 'entregador', 'despacho', 'sentido', 'preferencia', 'voltar'],
      badge: 'novo',
    ),
    // 13/12/2026 (loja-semanal-terca): lojas com entrega à terça por janela + entrega rápida.
    AdminMenuItem(
      id: 'entregas_semanais',
      title: 'Entregas semanais (terça)',
      subtitle: 'Lojas com entrega num dia fixo por janela (Guarda FC, ovos): pedidos por terça e janela, atribuir a rota, marcar entregue, mudar janelas, corte, taxas e tabela do entregador, ligar e desligar, exportar CSV',
      icon: Icons.event_repeat,
      color: Colors.green,
      builder: () => const AdminEntregasSemanaisScreen(),
      keywords: const ['entrega semanal', 'semanal', 'terca', 'terça', 'janela', 'rota', 'guarda fc', 'camisola', 'ovos', 'corte', 'entrega rapida', 'exportar'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B26): pedidos à espera do estafeta ("Fico com este").
    AdminMenuItem(
      id: 'entregas_pedidos_a_espera',
      // topo-estafeta-uber (08/12/2026): no app o nome passou a "Pedidos livres perto".
      title: 'Pedidos livres perto (estafeta)',
      subtitle: 'Antes "Pedidos à espera". Lista de pedidos procurando entregador que o estafeta vê e pega ("Fico com este"): ver quem pegou e quem chegou tarde, ligar e desligar, raio em km, exportar CSV',
      icon: Icons.pending_actions_outlined,
      color: Colors.green,
      builder: () => const AdminPedidosAEsperaScreen(),
      keywords: const ['pedidos', 'livres', 'perto', 'espera', 'fico', 'estafeta', 'entregador', 'pegar', 'despacho', 'raio', 'trinco', 'lista'],
      badge: 'novo',
    ),
    ],
  ),
  AdminMenuSection(
    id: 'servicos',
    title: 'Serviços e Barbearias',
    subtitle: 'Barbearias e beleza: agenda, confirmações, faltas.',
    icon: Icons.content_cut,
    color: const Color(0xFF8B5CF6),
    items: [
    AdminMenuItem(
      id: 'servicos_barbearias_beleza',
      title: 'Barbearias & Beleza',
      subtitle: 'Barbearias e salões: aprovar, recusar, ligar e desligar',
      icon: Icons.content_cut,
      color: Colors.indigo,
      builder: () => const AdminServiceProvidersScreen(),
      keywords: const ['aprovar', 'barbearias', 'beleza', 'desligar', 'ligar', 'recusar', 'saloes'],
    ),
    AdminMenuItem(
      id: 'servicos_agenda_de_marcacoes',
      title: 'Agenda de marcações',
      subtitle: 'Marcações de todas as barbearias; cancelar em nome do cliente',
      icon: Icons.event_available,
      color: Colors.teal,
      builder: () => const AdminAppointmentsScreen(),
      keywords: const ['agenda', 'barbearias', 'cancelar', 'cliente', 'marcacoes', 'nome', 'todas'],
    ),
    AdminMenuItem(
      id: 'servicos_folgas_da_equipa',
      title: 'Folgas da equipa',
      subtitle: 'Dias de folga de cada profissional das barbearias e salões: ver, marcar e tirar',
      icon: Icons.event_busy,
      color: Colors.deepPurple,
      builder: () => const AdminFolgasScreen(),
      keywords: const ['folgas', 'folga', 'ferias', 'equipa', 'profissional', 'barbeiro', 'ausencia'],
    ),
    AdminMenuItem(
      id: 'servicos_marcacoes_por_confirmar_e_faltas',
      title: 'Marcações por confirmar e faltas',
      subtitle: 'Serviços que acabaram sem o parceiro dizer se foram feitos, e dinheiro retido por falta — reverter num toque',
      icon: Icons.rule,
      color: AppColors.warning,
      builder: () => const AdminMarcacoesConfirmacaoScreen(),
      keywords: const ['acabaram', 'confirmar', 'dinheiro', 'dizer', 'falta', 'faltas', 'feitos', 'foram', 'marcacoes', 'parceiro', 'retido', 'reverter'],
    ),
    AdminMenuItem(
      id: 'servicos_metricas_barbearias',
      title: 'Métricas Barbearias',
      subtitle: 'Ver os números das barbearias por período: marcações, faltas, cancelamentos, clientes sem marcação e receita',
      icon: Icons.bar_chart,
      color: Colors.deepPurple,
      builder: () => const AdminAppointmentsMetricsScreen(),
      keywords: const ['barbearias', 'faltas', 'marcacao', 'marcacoes', 'metricas', 'numeros'],
    ),
    ],
  ),
  AdminMenuSection(
    // 31/10/2026: a Casa (faz-tudo) entra nesta secção. O id 'limpeza' fica
    // igual (favoritos e test/painel_admin_limpo_test.dart dependem dele).
    id: 'limpeza',
    title: 'Limpeza, Lavagem e Casa',
    subtitle: 'Limpeza doméstica, lavagem de carros e Casa e manutenção (faz-tudo).',
    icon: Icons.cleaning_services_outlined,
    color: const Color(0xFF14B8A6),
    items: [
    AdminMenuItem(
      id: 'limpeza_limpezas',
      title: 'Limpezas',
      subtitle: 'Acompanhar as limpezas marcadas, em andamento e feitas: reagendar, cancelar, avançar o estado, conversar e pedir pagamento por MB Way',
      icon: Icons.cleaning_services,
      color: const Color(0xFF0284C7),
      builder: () => const AdminCleaningBookingsScreen(),
      keywords: const ['curso', 'feitas', 'limpezas', 'marcadas'],
    ),
    AdminMenuItem(
      id: 'limpeza_planos',
      title: 'Planos de limpeza e Bora Empresas',
      subtitle: 'Planos com cartão (casas e empresas): ver, pausar, retomar e cancelar; cobranças pagas, falhadas e devolvidas; tabela de preços por frequência; código de atividade das profissionais',
      icon: Icons.event_repeat,
      color: const Color(0xFF0D9488),
      builder: () => const AdminCleaningPlansScreen(),
      keywords: const ['planos', 'assinatura', 'empresas', 'cobrancas', 'cartao', 'precos', 'cae', 'atividade'],
    ),
    AdminMenuItem(
      id: 'limpeza_qualidade_extras',
      title: 'Qualidade e extras da limpeza',
      subtitle: 'Fotos antes e depois, garantia de 48 h, extras por tempo (janelas, forno, frigorífico, engomar, varanda) e «Precisa de mais tempo?»: ligar/desligar, minutos, pedidos e auditoria',
      icon: Icons.verified,
      color: const Color(0xFF16A34A),
      builder: () => const AdminCleaningQualidadeScreen(),
      keywords: const ['fotos', 'garantia', 'extras', 'tempo extra', 'mais tempo', 'forno', 'janelas', 'engomar'],
    ),
    AdminMenuItem(
      id: 'limpeza_profissionais_de_limpeza',
      title: 'Profissionais de limpeza',
      subtitle: 'Aprovar, recusar, editar, suspender e reativar profissionais de limpeza e acertar o dinheiro que receberam em mão',
      icon: Icons.badge,
      color: const Color(0xFF38BDF8),
      builder: () => const AdminCleaningCleanersScreen(),
      keywords: const ['aprovar', 'gerir', 'limpeza', 'profissionais'],
    ),
    AdminMenuItem(
      id: 'limpeza_lavagem_auto',
      title: 'Lavagem Auto',
      subtitle: 'Gerenciar as lavagens de carro: pedidos, lavadores, idas agrupadas, acertos e configurações',
      icon: Icons.local_car_wash,
      color: const Color(0xFF0891B2),
      builder: () => const AdminCarwashScreen(),
      keywords: const ['acerto', 'auto', 'carro', 'lavadores', 'lavagem', 'lavagens', 'pedidos'],
    ),
    AdminMenuItem(
      id: 'limpeza_casa',
      title: 'Casa e manutenção',
      subtitle: 'Faz-tudo: profissionais, pedidos, orçamentos, catálogo, configurações e acertos',
      icon: Icons.handyman,
      color: const Color(0xFF0F766E),
      builder: () => const AdminCasaScreen(),
      keywords: const ['casa', 'faz-tudo', 'faz tudo', 'handyman', 'manutencao', 'montagem', 'moveis', 'reparacoes', 'jardinagem', 'mudancas', 'orcamentos', 'oficios'],
    ),
    ],
  ),
  AdminMenuSection(
    id: 'reservas',
    title: 'Reservas de mesa',
    subtitle: 'Mesas nos restaurantes e configuração das reservas.',
    icon: Icons.table_restaurant_outlined,
    color: Colors.deepOrange,
    items: [
    AdminMenuItem(
      id: 'reservas_reservas',
      title: 'Reservas',
      subtitle: 'Ver as reservas de mesa de todos os restaurantes, criar uma reserva, sentar quem chega sem reserva e cancelar em nome do cliente',
      icon: Icons.event_seat,
      color: Colors.teal,
      builder: () => const AdminReservationsScreen(),
      keywords: const ['mesa', 'reservas', 'restaurantes', 'todos'],
    ),
    AdminMenuItem(
      id: 'reservas_mesas',
      title: 'Mesas',
      subtitle: 'Ver e editar as mesas de cada restaurante com reservas: número, lugares, zona e se está ativa',
      icon: Icons.table_restaurant,
      color: Colors.brown,
      builder: () => const AdminMesasScreen(),
      keywords: const ['mesas', 'mesa', 'lugares', 'zona', 'reservas', 'sala'],
    ),
    AdminMenuItem(
      id: 'reservas_metricas_reservas_pro',
      title: 'Métricas Reservas Pro',
      subtitle: 'Ver os números das reservas de cada restaurante nos últimos 7, 30 e 90 dias',
      icon: Icons.bar_chart,
      color: Colors.deepPurple,
      builder: () => const AdminReservationsMetricsScreen(),
      keywords: const ['dias', 'metricas', 'numeros', 'reservas'],
    ),
    AdminMenuItem(
      id: 'reservas_marcacoes_presas',
      title: 'Marcações presas',
      subtitle: 'Ver as reservas que ficaram presas no meio do processo (há 15 minutos, 1 hora ou mais) e liberar cada uma',
      icon: Icons.lock_clock,
      color: AppColors.error,
      builder: () => const AdminStuckReservationsScreen(),
      keywords: const ['ficaram', 'marcacoes', 'meio', 'presas', 'reservas'],
    ),
    AdminMenuItem(
      id: 'reservas_reservas_pro_config',
      title: 'Reservas Pro — Config',
      subtitle: 'Ligar ou desligar o limite de reservas por horário de cada restaurante e ver a fila de espera de hoje',
      icon: Icons.event_seat_outlined,
      color: const Color(0xFF10B981),
      builder: () => const AdminReservationsConfigScreen(),
      keywords: const ['config', 'espera', 'fila', 'regras', 'reservas', 'restaurante', 'ritmo'],
    ),
    ],
  ),
  AdminMenuSection(
    id: 'clientes',
    title: 'Clientes',
    subtitle: 'Quem compra: contas, avaliações, suporte, avisos.',
    icon: Icons.people_outline,
    color: Colors.teal,
    items: [
    AdminMenuItem(
      id: 'clientes_clientes',
      title: 'Clientes',
      subtitle: 'Clientes: listar, banir, suspender, ver histórico',
      icon: Icons.people_outline,
      color: Colors.indigo,
      builder: () => const AdminClientsScreen(),
      keywords: const ['banir', 'clientes', 'historico', 'listar', 'suspender'],
    ),
    AdminMenuItem(
      id: 'clientes_sem_contacto',
      title: 'Clientes sem telefone ou morada',
      subtitle: 'Quem não consegue pedir por falta de telefone ou morada (SEM_TELEFONE / SEM_MORADA): quem parou no "Falta só isto", ligar ou WhatsApp, pôr o telefone',
      icon: Icons.contact_phone_outlined,
      color: Colors.teal,
      builder: () => const AdminClientesContactoScreen(),
      keywords: const ['telefone', 'morada', 'sem_telefone', 'sem_morada', 'falta so isto', 'contacto', 'whatsapp', 'estrangeiro'],
    ),
    AdminMenuItem(
      id: 'clientes_avaliacoes',
      title: 'Avaliações',
      subtitle: 'Ver as avaliações, achar quem tem nota baixa e sinalizar avaliações com problema ou denúncia',
      icon: Icons.star_outline,
      color: Colors.amber,
      builder: () => const AdminRatingsScreen(),
      keywords: const ['avaliacoes', 'baixas', 'casos', 'denuncias', 'problematicos'],
    ),
    AdminMenuItem(
      id: 'clientes_avaliacoes_servicos',
      title: 'Avaliações dos serviços',
      subtitle: 'Ver as notas, comentários e gorjetas de lavagem, limpeza, casa e marcações, e mudar as horas do lembrete e do fechamento automático',
      icon: Icons.reviews_outlined,
      color: Colors.amber,
      builder: () => const AdminAvaliacoesServicosScreen(),
      keywords: const ['avaliacoes', 'servicos', 'lavagem', 'limpeza', 'casa', 'marcacoes', 'estrelas', 'nota', 'comentarios', 'gorjeta', 'lembrete', 'fechar', 'horas'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'clientes_suporte_tickets',
      title: 'Suporte — Tickets',
      subtitle: 'Ver os pedidos de ajuda (tickets) dos usuários, abertos e antigos, e marcar como resolvidos',
      icon: Icons.support_agent,
      color: Colors.indigo,
      builder: () => const AdminSupportTicketsScreen(),
      keywords: const ['abertos', 'ajuda', 'antigos', 'pedidos', 'suporte', 'tickets', 'utilizadores'],
    ),
    AdminMenuItem(
      id: 'clientes_suporte_falar_com_danilo',
      title: 'Suporte — falar com o Danilo',
      subtitle: 'Quem pediu ao assistente para falar com uma pessoa: ver a conversa e responder (vai para a conversa e para o sininho)',
      icon: Icons.mark_chat_unread,
      color: Colors.deepOrange,
      builder: () => const AdminSupportEscalationsScreen(),
      keywords: const ['suporte', 'escalamento', 'falar', 'danilo', 'humano', 'responder', 'conversa'],
    ),
    // Adendo 1 m4 (08/11/2026): TODAS as conversas do chat do suporte, não só as escaladas.
    AdminMenuItem(
      id: 'clientes_suporte_conversas',
      title: 'Conversas do suporte',
      subtitle: 'Todas as conversas do chat de ajuda da app, as novas primeiro: ler, responder como Equipa Bora e devolver ao robô',
      icon: Icons.forum_outlined,
      color: Colors.teal,
      builder: () => const AdminSuporteConversasScreen(),
      keywords: const ['suporte', 'conversas', 'chat', 'ajuda', 'responder', 'robô', 'não lidas', 'cliente'],
    ),
    // 15/11/2026 (conversas ao vivo, app-15-11): os 3 robôs que falam com clientes numa lista só.
    AdminMenuItem(
      id: 'clientes_conversas_ao_vivo',
      title: 'Conversas ao vivo (robôs)',
      subtitle: 'Ver ao vivo, numa lista só, as conversas do suporte, do Amigo Bora, das lojas no WhatsApp e do Facebook e Instagram da página; assumir, responder e devolver ao robô; ligar/desligar o robô do Facebook',
      icon: Icons.forum,
      color: Colors.green,
      builder: () => const AdminConversasAoVivoScreen(),
      keywords: const ['conversas', 'ao vivo', 'robôs', 'robo', 'amigo', 'whatsapp', 'lojas', 'suporte', 'assumir', 'responder', 'equipa', 'não lidas', 'facebook', 'instagram', 'messenger', 'comentários', 'grupos'],
    ),
    // 25/11/2026 (atendente-voz-2026-11-25): quem liga para a Bora é atendido por um assistente virtual.
    AdminMenuItem(
      id: 'clientes_chamadas_voz',
      title: 'Chamadas (atendente de voz)',
      subtitle: 'Cada chamada ao telefone da Bora atendida pelo assistente virtual: resumo, transcrição, áudio, custo da IA, marcar resolvida; ligar/desligar o atendente, saudação, voz e tetos de gasto',
      icon: Icons.phone_in_talk,
      color: Colors.green,
      builder: () => const AdminChamadasVozScreen(),
      keywords: const ['chamadas', 'telefone', 'voz', 'atendente', 'ligação', 'ligacao', 'assistente virtual', 'transcrição', 'áudio', 'gravação'],
    ),
    // 08/12/2026 (ferramentas-bora-2026-12-08): Professora Bora + Tradutor Bora + Em Dia numa só página
    // (a página da Professora v1 abre-se lá dentro, por um botão).
    AdminMenuItem(
      id: 'clientes_ferramentas',
      title: 'Ferramentas (Professora, Tradutor, Em Dia)',
      subtitle: 'Ligar/desligar cada ferramenta, minutos grátis por dia, convite, pagamentos (tokens e pacote de 1 hora), uso, minutos e custo do Gemini por dia, bloquear pessoa',
      icon: Icons.handyman_rounded,
      color: Colors.green,
      builder: () => const AdminFerramentasScreen(),
      keywords: const ['ferramentas', 'professora', 'tradutor', 'em dia', 'línguas', 'linguas', 'inglês', 'aulas', 'gemini', 'voz', 'custo', 'minutos', 'tokens', 'pacote'],
    ),
    // 08/12/2026 (robos-sabem-tudo, adendo 1, escada c): o que o robô do WhatsApp não sabe vai ao agente do PC.
    AdminMenuItem(
      id: 'clientes_wa_consultas_agente',
      title: 'Perguntas ao agente (WhatsApp)',
      subtitle: 'O que o robô do WhatsApp não soube e perguntou ao agente do PC: ver pergunta e resposta, responder como Equipe Bora, devolver a conversa ao robô e ligar/desligar',
      icon: Icons.contact_support_outlined,
      color: Colors.green,
      builder: () => const AdminWaConsultasAgenteScreen(),
      keywords: const ['whatsapp', 'robô', 'robo', 'agente', 'perguntas', 'não sei', 'confirmar', 'escada', 'consultas'],
    ),
    // 06/12/2026 (nota-90 B34): prato que nenhuma loja do Bora tem → restaurante da cidade + Favor.
    AdminMenuItem(
      id: 'clientes_prato_cidade',
      title: 'Qualquer prato da Guarda',
      subtitle: 'O Amigo Bora acha na cidade o restaurante de um prato que nenhuma loja do Bora tem e abre um Favor: ligar/desligar, preços de referência, preço por nível do Google, pesquisas feitas e exportar CSV',
      icon: Icons.restaurant_menu,
      color: Colors.green,
      builder: () => const AdminPratoCidadeScreen(),
      keywords: const ['prato', 'cozido', 'restaurante', 'cidade', 'guarda', 'amigo', 'favor', 'google', 'preço aproximado', 'referência', 'pesquisas'],
    ),
    // 06/12/2026 (nota-90 B37): calendário da casa (limpeza, cabaz semanal, farmácia).
    AdminMenuItem(
      id: 'clientes_plano_casa',
      title: 'Casa no automático',
      subtitle: 'Calendário da casa do cliente (limpezas dos planos, cabaz semanal com confirmação na véspera, lembretes da farmácia) e resumo de domingo: ligar/desligar, horários, números, cabazes e exportar CSV',
      icon: Icons.event_repeat,
      color: Colors.green,
      builder: () => const AdminPlanoCasaScreen(),
      keywords: const ['casa', 'automático', 'automatico', 'calendário', 'calendario', 'cabaz', 'semanal', 'mercado', 'limpeza', 'farmácia', 'farmacia', 'lembrete', 'domingo', 'resumo', 'véspera'],
    ),
    // nota-90 B38 (06/12/2026): pedido feito por telefone e pago por link (quem liga ou um familiar).
    AdminMenuItem(
      id: 'clientes_pedidos_telefone',
      title: 'Pedidos por telefone',
      subtitle: 'Pedidos feitos com a atendente de voz e pagos por link (por quem ligou ou por um familiar): ver, copiar o link, marcar a mensagem enviada à mão, cancelar, exportar e ligar/desligar',
      icon: Icons.phone_forwarded,
      color: Colors.green,
      builder: () => const AdminPedidosTelefoneScreen(),
      keywords: const ['pedido por telefone', 'telefone', 'ligação', 'link de pagamento', 'familiar', 'filho', 'sem app', 'idoso', 'voz', 'atendente'],
    ),
    // 16/12/2026 (vendas-whatsapp): o robô do WhatsApp vende pela conversa.
    AdminMenuItem(
      id: 'clientes_vendas_whatsapp',
      title: 'Vendas pelo WhatsApp',
      subtitle: 'Compras feitas na conversa do WhatsApp da loja (lojas, carrinho, conta nova, dinheiro ou link de cartão/MB Way): ligar/desligar, compras, conversas em curso, contas criadas, estrelas e exportar CSV',
      icon: Icons.chat,
      color: Colors.green,
      builder: () => const AdminVendasWhatsappScreen(),
      keywords: const ['whatsapp', 'vendas', 'robô', 'robo', 'conversa', 'comprar pelo whatsapp', 'sem app', 'idoso', 'conta criada', 'origem'],
    ),
    AdminMenuItem(
      id: 'clientes_reclamacoes',
      title: 'Reclamações',
      subtitle: 'Queixas de clientes, entregadores e parceiros (com foto e pedido): ver tudo, mudar o estado e exportar',
      icon: Icons.report_problem_outlined,
      color: Colors.redAccent,
      builder: () => const AdminComplaintsScreen(),
      keywords: const ['reclamacoes', 'queixas', 'problema', 'pedido', 'foto', 'reportar'],
    ),
    // [10/11/2026 · fechar-tudo E2e] DL 156/2005: resposta em 15 dias úteis.
    AdminMenuItem(
      id: 'clientes_livro_reclamacoes',
      title: 'Livro de Reclamações',
      subtitle: 'Registrar as reclamações oficiais do Livro de Reclamações, contar o prazo de 15 dias úteis, marcar como respondida e exportar',
      icon: Icons.menu_book,
      color: Colors.red,
      builder: () => const AdminLivroReclamacoesScreen(),
      keywords: const ['livro', 'reclamacoes', 'livro de reclamacoes', 'lre', 'dgc', 'asae', 'consumidor', 'prazo', '15 dias', 'dias uteis', 'responder', 'csv'],
    ),
    AdminMenuItem(
      id: 'clientes_bloqueios',
      title: 'Utilizadores bloqueados',
      subtitle: 'Quem bloqueou quem (exigência da Apple): ver, motivo e desbloquear',
      icon: Icons.block,
      color: Colors.blueGrey,
      builder: () => const AdminBloqueiosScreen(),
      keywords: const ['bloqueio', 'bloqueados', 'bloquear', 'desbloquear', 'apple', 'denuncia'],
    ),
    AdminMenuItem(
      id: 'clientes_contas_encerradas',
      title: 'Contas encerradas',
      subtitle: 'Ver as contas que foram encerradas, com o tipo de conta e o motivo, procurar e exportar a lista',
      icon: Icons.person_off_outlined,
      color: Colors.brown,
      builder: () => const AdminDeletedAccountsScreen(),
      keywords: const ['contas', 'encerradas', 'foram'],
    ),
    AdminMenuItem(
      id: 'clientes_privacidade_rgpd',
      title: 'Privacidade (RGPD)',
      subtitle: 'Exportar ou apagar os dados de um cliente (proteção de dados)',
      icon: Icons.privacy_tip_outlined,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminGdprScreen(),
      keywords: const ['apagar', 'cliente', 'dados', 'exportar', 'privacidade', 'protecao', 'rgpd'],
    ),
    AdminMenuItem(
      id: 'clientes_referrals',
      title: 'Referrals',
      subtitle: 'Ver os convites entre amigos (quem convidou e quem entrou), dar um código de convite a alguém e exportar. Convite por link: ligar ou desligar, prêmios e tetos, funil de cliques por pessoa',
      icon: Icons.card_giftcard,
      color: Colors.purple,
      builder: () => const AdminReferralsScreen(),
      keywords: const ['amigos', 'cliques', 'convidou', 'convite', 'convites', 'entre', 'entrou', 'funil', 'link', 'premios', 'quem', 'referrals', 'tetos'],
    ),
    AdminMenuItem(
      id: 'clientes_enviar_notificacao',
      title: 'Enviar notificação',
      subtitle: 'Mandar um aviso a um cliente ou a todos',
      icon: Icons.campaign,
      color: Colors.amber,
      builder: () => const AdminSendNotificationScreen(),
      keywords: const ['aviso', 'cliente', 'enviar', 'mandar', 'notificacao', 'todos'],
    ),
    AdminMenuItem(
      id: 'clientes_carrinho_abandonado',
      title: 'Carrinho abandonado',
      subtitle: 'Configurar o aviso automático a quem largou o carrinho: ligar ou desligar, depois de quantos minutos, o texto e os resultados',
      icon: Icons.remove_shopping_cart_outlined,
      color: AppColors.primary,
      builder: () => const AdminCarrinhosAbandonadosScreen(),
      keywords: const ['carrinho', 'abandonado', 'largou', 'lembrete', 'push', 'recuperar'],
    ),
    AdminMenuItem(
      id: 'clientes_autorizacao_promocoes',
      title: 'Autorização de promoções',
      subtitle: 'Ver quantos clientes aceitaram receber promoções, quem foi e quando (exigência da lei de proteção de dados)',
      icon: Icons.mark_email_read_outlined,
      color: AppColors.primary,
      builder: () => const AdminAutorizacaoPromocoesScreen(),
      keywords: const ['promocoes', 'marketing', 'opt-in', 'rgpd', 'autorizacao', 'novidades'],
    ),
    AdminMenuItem(
      id: 'clientes_reativacao',
      title: 'Clientes parados (reativação)',
      subtitle: 'Mandar um aviso por dia a quem não pede há alguns dias: ligar, escolher os dias e o texto e ver quantos voltaram a pedir',
      icon: Icons.replay_circle_filled,
      color: Colors.green,
      builder: () => const AdminReativacaoScreen(),
      keywords: const ['reativacao', 'parados', 'inativos', 'voltar', 'push', 'clientes', 'saudades'],
    ),
    AdminMenuItem(
      id: 'clientes_checkin_diario',
      title: 'Check-in diário',
      subtitle: 'Configurar o check-in diário (7 dias seguidos com tokens): valores, lembretes das 11h e 20h, custo e dar ou tirar tokens',
      icon: Icons.event_available,
      color: AppColors.primary,
      builder: () => const AdminCheckinScreen(),
      keywords: const ['checkin', 'check-in', 'diario', 'sequencia', 'streak', 'tokens', 'todo dia', 'lembrete'],
    ),
    AdminMenuItem(
      id: 'clientes_checkin_premios',
      title: 'Prêmios do check-in (marcos)',
      subtitle: 'Configurar os prêmios de 10, 15 e 30 dias seguidos de check-in: valores, limite do mês, vales e quanto pagar às lojas',
      icon: Icons.emoji_events_outlined,
      color: AppColors.primary,
      builder: () => const AdminCheckinPremiosScreen(),
      keywords: const ['premio', 'premios', 'marco', 'marcos', 'vale', 'vales', 'checkin', 'keli', 'goola', 'salgados', 'acai', 'limpeza', 'lavagem', 'teto', 'custo'],
    ),
    AdminMenuItem(
      id: 'clientes_checkin_regras',
      title: 'Regras do check-in (R2 a R8)',
      subtitle: 'Ajustar as regras do check-in: limite de custo do mês (aviso aos 80%), pedido pago, perdão, sugestão, lembrete e escada de prêmios',
      icon: Icons.rule_rounded,
      color: AppColors.primary,
      builder: () => const AdminCheckinRegrasScreen(),
      keywords: const ['checkin', 'check-in', 'regras', 'teto', 'custo', 'perdao', 'lembrete', 'escada', 'sugestao', 'pedido pago', 'premios'],
    ),
    AdminMenuItem(
      id: 'clientes_receita_do_dia',
      title: 'Receita do dia',
      subtitle: 'Bora Todo Dia: criar, editar e agendar receitas, ligar/desligar, hora do aviso diário e quem pediu o aviso',
      icon: Icons.restaurant_menu,
      color: AppColors.primary,
      builder: () => const AdminReceitasScreen(),
      keywords: const ['receita', 'receitas', 'cozinha', 'todo dia', 'aviso', 'ingredientes', 'carrinho'],
    ),
    AdminMenuItem(
      id: 'clientes_restaurante_do_dia',
      title: 'Restaurante do dia',
      subtitle: 'Aviso diário com um restaurante e um prato: ligar/desligar, hora (17:30), rotação e últimos envios',
      icon: Icons.storefront_outlined,
      color: AppColors.primary,
      builder: () => const AdminRestauranteDoDiaScreen(),
      keywords: const ['restaurante', 'do dia', 'notificacao', 'push', 'aviso', 'rotacao', 'jantar', '17:30'],
    ),
    AdminMenuItem(
      id: 'clientes_personalizacao',
      title: 'Personalização',
      subtitle: 'O que as pessoas mais procuram e os parceiros mais guardados',
      icon: Icons.search,
      color: Colors.indigo,
      builder: () => const AdminSearchKpiScreen(),
      keywords: const ['guardados', 'mais', 'parceiros', 'personalizacao', 'pessoas', 'procuram'],
    ),
    // m11 (09/11/2026): o que os clientes procuraram e não acharam + sinônimos.
    AdminMenuItem(
      id: 'clientes_pesquisas_sem_resultado',
      title: 'Pesquisas sem resultado',
      subtitle: 'O que os clientes procuraram e não acharam, por loja; criar e desligar sinônimos da pesquisa',
      icon: Icons.search_off,
      color: Colors.indigo,
      builder: () => const AdminPesquisasSemResultadoScreen(),
      keywords: const ['pesquisa', 'busca', 'sinonimo', 'sinonimos', 'sem resultado', 'nao achou', 'procuram', 'lupa'],
    ),
    // [17/11, lupa-sugestoes] O que a lupa sugere com 1-2 letras (tabela
    // lupa_sugestoes): ver, recalcular, esconder e ligar/desligar.
    AdminMenuItem(
      id: 'clientes_lupa_sugestoes',
      title: 'Sugestões da lupa',
      subtitle: 'O que a lupa mostra com 1 ou 2 letras (palavras, produtos, seções e lojas); ver o peso, recalcular agora, esconder uma sugestão e ligar/desligar',
      icon: Icons.manage_search,
      color: Colors.indigo,
      builder: () => const AdminLupaSugestoesScreen(),
      keywords: const ['lupa', 'sugestao', 'sugestoes', 'pesquisa', 'busca', 'autocompletar', 'letra', 'prefixo'],
    ),
    AdminMenuItem(
      id: 'clientes_filtros_de_descoberta',
      title: 'Filtros de Descoberta',
      subtitle: 'Ligar ou desligar os filtros que o cliente vê nas listas de lojas (aberto agora, ir buscar, entrega grátis, dieta) e escolher a ordem padrão das listas (mais perto, mais rápido, mais barato, melhor nota, mais pedidos)',
      icon: Icons.tune,
      color: const Color(0xFF8B5CF6),
      builder: () => const AdminDiscoveryFiltersScreen(),
      keywords: const ['aberto', 'agora', 'cliente', 'descoberta', 'dieta', 'filtros', 'inicial', 'pagina', 'ordenar', 'ordem', 'ordenacao', 'listas', 'lojas', 'perto', 'rapido', 'barato', 'nota'],
    ),
    AdminMenuItem(
      id: 'clientes_descobrir',
      title: 'Descobrir',
      subtitle: 'Seção Descobrir da página inicial do cliente: ver as lojas que cada coleção mostra agora (a bombar hoje, bem avaliados, os da terra, baratos e bons, novos no Bora, para o frio), ligar ou desligar cada uma, marcar as lojas da terra e editar as listas prontas de mercado',
      icon: Icons.explore_outlined,
      color: AppColors.primary,
      builder: () => const AdminDescobrirScreen(),
      keywords: const ['descobrir', 'colecao', 'colecoes', 'bombar', 'avaliados', 'terra', 'baratos', 'novos', 'frio', 'listas', 'prontas', 'mercado', 'cabaz', 'pequeno-almoco', 'churrasco', 'jantar', 'cliente', 'inicial', 'pagina'],
      badge: 'novo',
    ),
    // nota-90 B33 (06/12/2026): Lista mais barata da Guarda.
    AdminMenuItem(
      id: 'clientes_lista_mais_barata',
      title: 'Lista mais barata',
      subtitle: 'O cliente escreve ou fotografa a lista de compras e o app compara Continente, Pingo Doce, Auchan e Mercadona: ver comparações e economia, ligar/desligar, editar lojas, taxa por loja a mais (dinheiro), distância e cotas do dia, baixar planilha',
      icon: Icons.receipt_long_outlined,
      color: AppColors.primary,
      builder: () => const AdminListaBarataScreen(),
      keywords: const ['lista', 'barata', 'mais barata', 'comparar', 'comparacao', 'supermercado', 'mercado', 'continente', 'pingo', 'auchan', 'mercadona', 'economia', 'poupanca', 'foto', 'taxa', 'csv', 'planilha'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'clientes_faixas_da_home',
      title: 'Faixas da home',
      subtitle: 'Faixas coloridas do topo da página inicial: criar, ordenar, ligar/desligar, destino, patrocínio e cliques',
      icon: Icons.view_carousel_outlined,
      color: AppColors.primary,
      builder: () => const AdminHomeBannersScreen(),
      keywords: const ['faixas', 'banners', 'home', 'inicial', 'pagina', 'marketing', 'promocoes', 'campanha', 'destaque', 'patrocinado', 'ctr', 'cliques'],
    ),
    // nota-90 · B6 (05/12/2026): moderação das avaliações que os clientes leem.
    AdminMenuItem(
      id: 'clientes_avaliacoes_lojas_moderacao',
      title: 'Avaliações das lojas (moderação)',
      subtitle: 'Ver as avaliações que os clientes leem, as denúncias, esconder ou repor, ligar/desligar a página e escolher os votos do "Mais gostado"',
      icon: Icons.rate_review_outlined,
      color: Colors.amber,
      builder: () => const AdminAvaliacoesLojasScreen(),
      keywords: const ['avaliacoes', 'lojas', 'moderacao', 'denuncias', 'denunciar', 'esconder', 'repor', 'mais gostado', 'polegar', 'estrelas', 'comentarios'],
      badge: 'novo',
    ),
    // 05/12/2026 (nota-90 B12): notificações à escolha do cliente.
    AdminMenuItem(
      id: 'clientes_notificacoes_preferencias',
      title: 'Preferências de notificações',
      subtitle: 'Quais avisos o cliente escolheu receber: quantos têm cada tipo desligado, a escolha de um cliente e ligar/desligar a tela no app',
      icon: Icons.notifications_active_outlined,
      color: AppColors.primary,
      builder: () => const AdminNotificacoesPreferenciasScreen(),
      keywords: const ['notificacoes', 'notificações', 'preferencias', 'avisos', 'push', 'promocoes', 'check-in', 'checkin', 'restaurante do dia', 'favoritas', 'desligar'],
      badge: 'novo',
    ),
    // 05/12/2026 (nota-90 B13): pedido em grupo.
    AdminMenuItem(
      id: 'clientes_pedidos_grupo',
      title: 'Pedidos em grupo',
      subtitle: 'Grupos abertos pelos clientes: loja, quem abriu, quantas pessoas, estado e o pedido que saiu dali; cancelar um grupo preso e ligar/desligar a função no app',
      icon: Icons.groups_outlined,
      color: AppColors.primary,
      builder: () => const AdminPedidosGrupoScreen(),
      keywords: const ['pedido em grupo', 'pedidos em grupo', 'grupo', 'grupos', 'link', 'convite', 'anfitriao', 'anfitrião', 'convidados', 'dividir', 'juntos', 'ligar', 'desligar'],
      badge: 'novo',
    ),
    // 05/12/2026 (nota-90 B14): pedido enviado como presente e cartão-presente.
    AdminMenuItem(
      id: 'clientes_presentes_cartoes_presente',
      title: 'Presentes e cartões-presente',
      subtitle: 'Cartões-presente vendidos, resgatados, por resgatar e expirados por mês; ver um cartão, anular e pedir devolução; pedidos enviados como presente (apagar os dados de quem recebe); ligar/desligar e mudar valores e limites',
      icon: Icons.card_giftcard,
      color: AppColors.primary,
      builder: () => const AdminCartoesPresenteScreen(),
      keywords: const ['presente', 'presentes', 'cartao', 'cartão', 'cartao-presente', 'gift', 'gift card', 'vale', 'oferta', 'oferecer', 'resgatar', 'resgate', 'devolucao', 'reembolso', 'passivo', 'validade'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B36): Moeda da Guarda — tokens no balcão das lojas parceiras.
    AdminMenuItem(
      id: 'clientes_moeda_guarda',
      title: 'Moeda da Guarda (tokens no balcão)',
      subtitle: 'Lojas parceiras que aderiram, compras registradas no balcão, quanto o Bora devolve às lojas e quanto as lojas pagam pelos tokens; anular uma compra, limites, recusas, exportar CSV e ligar/desligar',
      icon: Icons.qr_code_2,
      color: AppColors.primary,
      builder: () => const AdminMoedaGuardaScreen(),
      keywords: const ['moeda', 'moeda da guarda', 'balcao', 'balcão', 'tokens', 'qr', 'codigo', 'código', 'loja', 'lojas', 'aderir', 'adesao', 'adesão', 'desconto', 'acerto', 'anular', 'limites', 'cidade'],
      badge: 'novo',
    ),
    // 05/12/2026 (nota-90 B10): página inicial viva e pessoal.
    AdminMenuItem(
      id: 'clientes_inicio_vivo',
      title: 'Página inicial viva',
      subtitle: 'A página inicial do cliente muda com a hora, o tempo na Guarda e os eventos: ver o que mostra em cada horário, editar eventos e ligar/desligar tempo, eventos e "Para ti"',
      icon: Icons.wb_twilight_outlined,
      color: AppColors.primary,
      builder: () => const AdminInicioVivoScreen(),
      keywords: const ['pagina inicial', 'página inicial', 'home', 'inicio', 'início', 'viva', 'tempo', 'clima', 'chuva', 'frio', 'calor', 'eventos', 'feriados', 'feriado', 'dia especial', 'para ti', 'saudacao', 'bom dia', 'horario'],
      badge: 'novo',
    ),
    ],
  ),
  AdminMenuSection(
    id: 'parceiros',
    title: 'Parceiros',
    subtitle: 'Restaurantes, lojas e farmácias: aprovar, editar, catálogo, WhatsApp.',
    icon: Icons.storefront,
    color: Colors.purple,
    items: [
    AdminMenuItem(
      id: 'parceiros_parceiros',
      title: 'Parceiros',
      subtitle: 'Ligar e desligar restaurantes e lojas; editar dados',
      icon: Icons.storefront,
      color: Colors.purple,
      builder: () => const AdminPartnersScreen(),
      keywords: const ['dados', 'desligar', 'editar', 'ligar', 'lojas', 'parceiros', 'restaurantes'],
    ),
    // nota-90 B16 (06/12/2026): saúde das lojas, pior primeiro.
    AdminMenuItem(
      id: 'parceiros_saude_lojas',
      title: 'Saúde das lojas',
      subtitle: 'As lojas pior primeiro (nota 0-100: cancelamentos, tempo de aceitação, avaliação, queda de pedidos), detalhe de cada uma, período 7 ou 30 dias, exportar CSV e ligar/desligar a página "Saúde da loja" no app do parceiro',
      icon: Icons.monitor_heart_outlined,
      color: AppColors.primary,
      builder: () => const AdminSaudeLojasScreen(),
      keywords: const ['saude', 'saúde', 'lojas', 'relatorio', 'relatórios', 'pior', 'nota', 'cancelamentos', 'faturacao', 'ticket', 'aceitacao', 'preparacao', 'csv', 'parceiro'],
      badge: 'novo',
    ),
    // 05/12/2026 (parceiros-fidelidade-relatorio): relatório de segunda e cartão de fidelidade.
    AdminMenuItem(
      id: 'parceiros_relatorio_semanal',
      title: 'Relatório semanal ao parceiro',
      subtitle: 'Resumo de segunda às 9h (pedidos, vendas, acerto, prato mais vendido, dica): ver a última mensagem de cada loja, pré-visualizar, reenviar, ligar e desligar',
      icon: Icons.mark_email_read_outlined,
      color: Colors.purple,
      builder: () => const AdminRelatorioSemanalScreen(),
      keywords: const ['relatorio', 'relatório', 'semanal', 'segunda', 'resumo', 'email', 'whatsapp', 'parceiro', 'dica', 'reenviar'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B17): IA de menu — descrições e etiquetas por IA que o parceiro aprova.
    AdminMenuItem(
      id: 'parceiros_menu_ia',
      title: 'IA de menu',
      subtitle: 'Descrições e etiquetas (vegetariano, picante, sem glúten) sugeridas por IA (Claude Haiku) que o parceiro corrige e aprova antes do cliente ver: ver as sugestões, ligar e desligar, ração diária por loja e exportar CSV (planilha)',
      icon: Icons.auto_awesome,
      color: Colors.purple,
      builder: () => const AdminMenuIaScreen(),
      keywords: const ['ia', 'menu', 'descricao', 'descrição', 'etiquetas', 'vegetariano', 'picante', 'gluten', 'glúten', 'haiku', 'claude', 'aprovar', 'sugestao', 'prato', 'parceiro'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B20): equipa da loja (funcionários com permissões) e várias lojas.
    AdminMenuItem(
      id: 'parceiros_equipa_lojas',
      title: 'Equipa e várias lojas',
      subtitle: 'Funcionários convidados pelo dono com permissões (aceitar pedidos, mexer no menu, ver dinheiro) e troca de loja no topo para quem tem várias: ver todas as equipas, ligar e desligar, máximo por loja, retirar alguém e exportar CSV (planilha)',
      icon: Icons.groups_outlined,
      color: Colors.teal,
      builder: () => const AdminEquipaLojasScreen(),
      keywords: const ['equipa', 'funcionario', 'funcionário', 'staff', 'membros', 'convite', 'permissoes', 'permissões', 'varias lojas', 'várias lojas', 'trocar loja', 'gerente', 'parceiro', 'dono'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B22): depois da entrega — agradecer ao cliente e cupões pagos pela loja.
    AdminMenuItem(
      id: 'parceiros_depois_entrega',
      title: 'Depois da entrega (agradecer e cupons da loja)',
      subtitle: 'Mensagem de agradecimento do parceiro ao cliente e cupons pagos pela loja para quem já comprou (descontados no acerto semanal): ver todos, ligar e desligar, limites, desligar um cupom e exportar CSV (planilha)',
      icon: Icons.volunteer_activism_outlined,
      color: Colors.deepOrange,
      builder: () => const AdminDepoisEntregaScreen(),
      keywords: const ['cupao', 'cupão', 'cupom', 'cupoes', 'cupões', 'agradecer', 'agradecimento', 'obrigado', 'depois da entrega', 'desconto', 'loja', 'parceiro', 'acerto', 'fidelizar'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B23): assistente do parceiro (IA, só leitura).
    AdminMenuItem(
      id: 'parceiros_assistente_ia',
      title: 'Assistente do parceiro (IA)',
      subtitle: 'Perguntas dos parceiros sobre os números da loja (Claude Haiku): ver perguntas e custo, ligar e desligar, ração diária, exportar CSV',
      icon: Icons.auto_awesome_outlined,
      color: Colors.purple,
      builder: () => const AdminAssistenteParceiroScreen(),
      keywords: const ['assistente', 'ia', 'claude', 'haiku', 'pergunta', 'parceiro', 'semana', 'promoção', 'promocao', 'racao', 'ração'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'parceiros_cartao_fidelidade',
      title: 'Cartão de fidelidade',
      subtitle: 'Lojas que ligaram o cartão, regra de cada uma, carimbos (selos) e prêmios; ligar e desligar por loja',
      icon: Icons.loyalty_outlined,
      color: Colors.purple,
      builder: () => const AdminCartaoFidelidadeScreen(),
      keywords: const ['fidelidade', 'cartao', 'cartão', 'carimbo', 'selo', 'premio', 'prêmio', 'stamp', 'loyalty', 'parceiro'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B19): talão de cozinha (impressão automática) dos parceiros.
    AdminMenuItem(
      id: 'parceiros_talao_cozinha',
      title: 'Talão de cozinha (impressão)',
      subtitle: 'Impressão do talão de cozinha pelos parceiros (navegador, Android e arquivo ESC/POS para impressora térmica): ligar e desligar, rodapé, pré-visualizar o talão de teste, impressões por loja e exportar',
      icon: Icons.receipt_long_outlined,
      color: Colors.purple,
      builder: () => const AdminTalaoCozinhaScreen(),
      keywords: const ['talao', 'talão', 'cozinha', 'imprimir', 'impressao', 'impressão', 'impressora', 'termica', 'térmica', 'bluetooth', 'escpos', 'esc/pos', 'cupom', 'automatico', 'aceitar'],
      badge: 'novo',
    ),
    // 06/12/2026 (nota-90 B21): horários especiais e feriados das lojas.
    AdminMenuItem(
      id: 'parceiros_horarios_especiais',
      title: 'Horários especiais e feriados',
      subtitle: 'Dias fechados ou com outro horário (Natal, passagem de ano, 27/11 da Guarda): ligar/desligar, ver todas as lojas, marcar, apagar e exportar',
      icon: Icons.event_busy,
      color: Colors.purple,
      builder: () => const AdminHorariosEspeciaisScreen(),
      keywords: const ['horario', 'horário', 'feriado', 'feriados', 'natal', 'passagem de ano', 'fechado', 'dia especial', 'guarda', 'parceiro', 'interruptor'],
      badge: 'novo',
    ),
    // nota-90 B18 (06/12/2026): Destaque Bora — anúncios pagos das lojas.
    AdminMenuItem(
      id: 'parceiros_destaque_bora',
      title: 'Destaque Bora (anúncios)',
      subtitle: 'Lojas que pagam para aparecer no topo da categoria, na página inicial ou na pesquisa: aprovar, recusar, suspender, preços por semana, vistas, cliques e pedidos, exportar (CSV)',
      icon: Icons.campaign_outlined,
      color: Colors.purple,
      builder: () => const AdminDestaqueBoraScreen(),
      keywords: const ['destaque', 'anuncio', 'anúncio', 'patrocinado', 'publicidade', 'ads', 'topo', 'parceiro', 'promover', 'vistas', 'cliques'],
      badge: 'novo',
    ),
    // 15/11/2026 (painel-admin-15-11): o admin faz pela loja o que o parceiro faz na app.
    AdminMenuItem(
      id: 'parceiros_area_parceiro',
      title: 'Área do parceiro (agir pela loja)',
      subtitle: 'Agir por uma loja como o parceiro faz na app: abrir ou fechar, pausar, modo ocupado, pedidos, produtos esgotados e dinheiro da semana',
      icon: Icons.store_mall_directory_outlined,
      color: Colors.purple,
      builder: () => const AdminAreaParceiroScreen(),
      keywords: const ['area do parceiro', 'agir pela loja', 'loja', 'parceiro', 'pausa', 'ocupado', 'esgotado', 'auditoria', 'menu'],
    ),
    // 11/11/2026 (farmácias): visibilidade por lista de permissão, receita e comissão extra.
    // app-15-11 (auditoria S5): as três entradas das farmácias vieram da
    // "Operação do dia" para aqui, com os mesmos ids.
    AdminMenuItem(
      id: 'farmacias',
      title: 'Farmácias',
      subtitle: 'Gerenciar as farmácias da Sé e Teixeira: acesso (e-mail e senha), dados da empresa, horário, preços, receitas, comissão e abrir ao público',
      icon: Icons.local_pharmacy,
      color: Colors.green,
      builder: () => const AdminFarmaciasScreen(),
      keywords: const ['farmacia', 'farmácia', 'receita', 'prescricao', 'prescrição', 'se', 'sé', 'teixeira', 'lista de permissao', 'escondida', 'comissao extra', 'email', 'e-mail', 'login', 'senha', 'nif', 'iban', 'certidao', 'certidão', 'horario', 'horário', 'extrato', 'receitas reais'],
    ),
    // 17/11/2026 (a3-guarda parte 2): impressão e personalizados por loja + robô do catálogo da A3.
    AdminMenuItem(
      id: 'impressao',
      title: 'Impressão e personalizados',
      subtitle: 'Ver os pedidos de impressão e personalizados com os arquivos, ligar o serviço por loja, editar a tabela de preços e o robô do catálogo da A3',
      icon: Icons.print,
      color: Colors.green,
      builder: () => const AdminImpressaoScreen(),
      keywords: const ['impressao', 'impressão', 'imprimir', 'copias', 'cópias', 'pdf', 'personalizado', 'caneca', 'a3', 'a3 guarda', 'papelaria', 'tabela de precos', 'robo', 'robô', 'catalogo', 'catálogo'],
    ),
    AdminMenuItem(
      id: 'robo-a3',
      title: 'Robô do catálogo da A3',
      subtitle: 'Atualização diária às 07:00 de preço e esgotado a partir da loja online da A3: ligar, desligar e atualizar agora',
      icon: Icons.sync,
      color: Colors.green,
      builder: () => const AdminImpressaoScreen(abaInicial: 3),
      keywords: const ['robo', 'robô', 'a3', 'catalogo', 'catálogo', 'loja online', 'atualizar agora', 'prestashop'],
    ),
    // 14/11/2026 (farmacias-loja): extrato semanal só de leitura das farmácias, com CSV.
    AdminMenuItem(
      id: 'farmacias_extrato',
      title: 'Extrato das farmácias',
      subtitle: 'Ver por semana e por farmácia as vendas na app, a comissão, a parte da farmácia, o dinheiro em mão e o saldo, e exportar',
      icon: Icons.receipt,
      color: Colors.green,
      builder: () => const AdminFarmaciasScreen(abaInicial: 2),
      keywords: const ['extrato', 'farmacia', 'farmácia', 'acerto', 'semana', 'csv', 'comissao extra'],
    ),
    // 17/11/2026 (noite-farmacia-17-11, 1.1): robô que copia preço e esgotado da Glovo.
    AdminMenuItem(
      id: 'farmacias_robo_glovo',
      title: 'Robô Glovo das farmácias',
      subtitle: 'Ligar ou desligar a cópia de preço e esgotado da Glovo (07:30 e 14:00), ver a última leitura e atualizar agora',
      icon: Icons.sync,
      color: Colors.green,
      builder: () => const AdminRoboGlovoScreen(),
      keywords: const ['robo', 'robô', 'glovo', 'farmacia', 'farmácia', 'preco', 'preço', 'esgotado', 'stock', 'atualizar', 'sé', 'teixeira'],
    ),
    // 01/12/2026 (robo-glovo-mcdonalds-2026-12-01): catálogo do McDonald's igual ao Glovo, toda segunda.
    AdminMenuItem(
      id: 'parceiros_robo_glovo_restaurantes',
      title: 'Robô Glovo — Restaurantes',
      subtitle: 'McDonald\'s e Burger King iguais ao Glovo toda segunda à tarde: preços (só sobem), produtos que saíram, novos por confirmar (Aprovar/Ignorar) e atualizar agora',
      icon: Icons.fastfood,
      color: Colors.green,
      builder: () => const AdminRoboGlovoRestaurantesScreen(),
      keywords: const ['robo', 'robô', 'glovo', 'mcdonalds', 'mcdonald', 'restaurante', 'catalogo', 'catálogo', 'preco', 'preço', 'por confirmar', 'burger king', 'kfc'],
    ),
    // 21/12/2026 (robo-precos-2026-12-21): um quadro para todos os robôs que leem preços nas plataformas.
    AdminMenuItem(
      id: 'parceiros_robos_precos',
      title: 'Robôs de preços',
      subtitle: 'Continente, Auchan, Intermarché, McDonald\'s, Burger King e farmácias: última leitura boa, lidos, subidos, por confirmar, erro; ligar/desligar, ensaio e atualizar agora',
      icon: Icons.price_change,
      color: Colors.green,
      builder: () => const AdminRobosPrecosScreen(),
      keywords: const ['robo', 'robô', 'preco', 'preço', 'glovo', 'uber', 'continente', 'auchan', 'intermarche', 'intermarché', 'burger king', 'mcdonalds', 'ensaio', 'alarme'],
    ),
    AdminMenuItem(
      id: 'pedidos_receita',
      title: 'Pedidos de receita',
      subtitle: 'Ver as receitas e pedidos especiais às farmácias, quem aceitou ou recusou e quando; forçar, cancelar e exportar',
      icon: Icons.receipt_long,
      color: Colors.green,
      builder: () => const AdminFarmaciasScreen(abaInicial: 1),
      keywords: const ['receita', 'prescricao', 'prescrição', 'farmacia', 'farmácia', 'medicamento', 'tenho receita', 'pedido especial', 'csv'],
    ),
    // 18/11/2026 (farmacia-peca-aqui): o que os clientes pediram às farmácias fora do catálogo.
    AdminMenuItem(
      id: 'farmacias_pedidos_especiais',
      title: 'Pedidos especiais das farmácias',
      subtitle: 'Ver o que os clientes pediram fora do catálogo ("Não encontra o produto? Peça aqui"), o estado, a resposta da farmácia e quanto tempo demorou a responder',
      icon: Icons.manage_search,
      color: Colors.green,
      builder: () => const AdminFarmaciasScreen(abaInicial: 3),
      keywords: const ['pedido livre', 'pedido especial', 'peça aqui', 'peca aqui', 'farmacia', 'farmácia', 'nao encontra', 'não encontra', 'tempo de resposta'],
    ),
    AdminMenuItem(
      id: 'parceiros_alergenos',
      title: 'Alergênicos',
      subtitle: 'Os 14 alergênicos obrigatórios de cada produto: ver e corrigir',
      icon: Icons.health_and_safety_outlined,
      color: Colors.purple,
      builder: () => const AdminAlergenosScreen(),
      keywords: const ['alergenos', 'alergenicos', 'alergias', 'gluten', 'lei', 'produtos', 'ue'],
    ),
    AdminMenuItem(
      id: 'parceiros_aprovacao_de_parceiros',
      title: 'Aprovação de parceiros',
      subtitle: 'Aprovar ou recusar as candidaturas de novos parceiros, ver os documentos e falar com eles',
      icon: Icons.how_to_reg,
      color: Colors.deepPurple,
      builder: () => const AdminPartnersPendingScreen(),
      keywords: const ['aprovacao', 'aprovadas', 'candidaturas', 'parceiros', 'pendentes', 'recusadas'],
    ),
    // [27/10/2026 · missão boom-burger F4] Regulamento UE 2019/1150.
    AdminMenuItem(
      id: 'parceiros_termos',
      title: 'Termos dos parceiros',
      subtitle: 'Quem aceitou os termos do parceiro (versão e data) e quem está pendente; registrar aceite recebido por WhatsApp ou email',
      icon: Icons.description_outlined,
      color: Colors.deepPurple,
      builder: () => const AdminParceirosTermosScreen(),
      keywords: const ['termos', 'condicoes', 'contrato', 'aceite', 'aceitou', 'parceiro', 'loja', 'whatsapp', 'email', '2019/1150', 'regulamento'],
    ),
    AdminMenuItem(
      id: 'parceiros_papeis_e_candidaturas',
      title: 'Papeis e candidaturas',
      subtitle: 'Ver os papéis de cada pessoa (entregador, lavador, limpador...), dar ou tirar um papel e aprovar ou recusar candidaturas',
      icon: Icons.badge,
      color: Colors.deepPurple,
      builder: () => const AdminPapeisScreen(),
      keywords: const ['cada', 'candidaturas', 'entregador', 'lavador', 'limpador', 'papeis', 'pessoa'],
    ),
    AdminMenuItem(
      id: 'parceiros_catalogo',
      title: 'Catálogo',
      subtitle: 'Produtos de cada parceiro: ligar, desligar, preço',
      icon: Icons.inventory_2_outlined,
      color: Colors.brown,
      builder: () => const AdminCatalogScreen(),
      keywords: const ['cada', 'catalogo', 'desligar', 'ligar', 'parceiro', 'preco', 'produtos'],
    ),
    AdminMenuItem(
      id: 'parceiros_deposito_volta',
      title: 'Depósito Volta',
      subtitle: 'Marcar em cada loja as latas e garrafas de plástico com depósito de 0,10 € e ver o relatório do mês',
      icon: Icons.recycling,
      color: Colors.teal,
      builder: () => const AdminVoltaScreen(),
      keywords: const ['volta', 'deposito', 'latas', 'garrafas', 'plastico', 'embalagens', 'tara', 'reciclagem', 'retorno'],
    ),
    // 15/11/2026 (fechar-tudo-15-11, ponto E): Loja Online dentro do app.
    AdminMenuItem(
      id: 'parceiros_loja_online',
      title: 'Loja Online',
      subtitle: 'Produtos da loja Shopify da Bora dentro do app: ligar a categoria, '
          'ativar produtos, destaque e nicho da semana (pagamentos ainda desligados)',
      icon: Icons.storefront_outlined,
      color: const Color(0xFF7C3AED),
      builder: () => const AdminLojaOnlineScreen(),
      keywords: const ['loja', 'online', 'shopify', 'dropshipping', 'pets', 'nicho', 'semana', 'correio', 'produtos', 'destaque'],
    ),
    AdminMenuItem(
      id: 'parceiros_maiores_18',
      title: 'Maiores de 18',
      subtitle: 'Tabaco e álcool: marcar produtos +18 e ver as verificações de idade na entrega',
      icon: Icons.no_adult_content,
      color: Colors.black87,
      builder: () => const AdminMaiores18Screen(),
      keywords: const ['18', 'alcool', 'bebidas', 'cerveja', 'cigarros', 'idade', 'maiores', 'tabaco', 'vinho', 'documento'],
    ),
    AdminMenuItem(
      id: 'parceiros_opcoes_produto',
      title: 'Opções de produto',
      subtitle: 'Tamanhos, extras e molhos de cada produto por loja: ver, ligar/desligar e mudar o acréscimo',
      icon: Icons.tune,
      color: Colors.orange,
      builder: () => const AdminOpcoesProdutoScreen(),
      keywords: const ['opcoes', 'variantes', 'extras', 'tamanho', 'molhos', 'complementos', 'acrescimo'],
    ),
    AdminMenuItem(
      id: 'parceiros_whatsapp_da_loja',
      title: 'WhatsApp da loja',
      subtitle: 'Conversas do robô do WhatsApp: pausar, assumir, lista de espera',
      icon: Icons.chat_bubble_outline,
      color: Colors.green,
      builder: () => const AdminWhatsappScreen(),
      keywords: const ['assumir', 'conversas', 'espera', 'lista', 'loja', 'pausar', 'robo', 'whatsapp'],
    ),
    // [29/10/2026 · C6 · adendo 5] Modo ocupado dos parceiros (busy mode): +10/+20/+30 min.
    AdminMenuItem(
      id: 'parceiros_modo_ocupado',
      title: 'Modo ocupado',
      subtitle: 'Ver as lojas em modo ocupado (muitos pedidos), quantos minutos a mais e até quando; ligar ou desligar para todas ou desligar uma loja',
      icon: Icons.hourglass_top,
      color: Colors.amber,
      builder: () => const AdminModoOcupadoScreen(),
      keywords: const ['ocupado', 'ocupada', 'busy', 'muitos', 'pedidos', 'tempo', 'demora', 'parceiro', 'loja', 'minutos', 'desligar'],
    ),
    ],
  ),
  AdminMenuSection(
    id: 'sistema',
    title: 'Sistema e Configurações',
    subtitle: 'Regras da plataforma, obrigações legais, documentos dos prestadores, promoções, histórico do painel e servidor.',
    icon: Icons.settings_outlined,
    color: Colors.blueGrey,
    items: [
    AdminMenuItem(
      id: 'sistema_configuracoes',
      title: 'Configurações',
      subtitle: 'Ver e mudar as regras da plataforma: preços, taxas, carteira e modo de demonstração (as mudanças ficam registradas)',
      icon: Icons.settings,
      color: Colors.grey,
      builder: () => const AdminPlatformSettingsScreen(),
      // nota-90 B0.1 (05/12/2026): é aqui que se liga o visual novo e o modo escuro.
      keywords: const ['aparencia', 'cara nova', 'carteira', 'configuracoes', 'demo', 'escuro', 'letra', 'letra grande', 'modo escuro', 'plataforma', 'precos', 'regras', 'taxas', 'tema', 'visual'],
    ),
    AdminMenuItem(
      id: 'sistema_conformidade_legal',
      title: 'Conformidade legal',
      subtitle: 'Ver os dados que a lei exige de cada prestador, quem aceitou marketing, lojas sem NIF ou endereço, e exportar o relatório anual às Finanças',
      icon: Icons.gavel,
      color: Colors.blueGrey,
      builder: () => const AdminConformidadeLegalScreen(),
      keywords: const ['conformidade', 'legal', 'dac7', 'dsa', 'nif', 'iban', 'morada', 'autocertificacao', 'opt-in', 'marketing', 'csv', 'financas', 'at', 'prestadores', 'anual'],
    ),
    // [01/11/2026 · B8] Diretiva (UE) 2024/2831, art. 11.º: revisão humana das
    // suspensões, resposta por escrito em 7 dias.
    AdminMenuItem(
      id: 'sistema_revisoes_suspensao',
      title: 'Revisões de suspensão',
      subtitle: 'Responder a quem pediu revisão de uma suspensão (prazo de 7 dias): decidir, registrar um pedido feito pelo WhatsApp e reativar',
      icon: Icons.rate_review_outlined,
      color: Colors.deepPurple,
      builder: () => const AdminRevisoesScreen(),
      keywords: const ['revisao', 'revisoes', 'suspensao', 'suspenso', 'suspender', 'banido', 'banir', 'recurso', 'contestar', 'diretiva', 'gestao algoritmica', 'prestador', 'estafeta', 'limpeza', 'lavagem', 'casa', 'parceiro', 'whatsapp', 'prazo', 'prestadores'],
    ),
    // [10/11/2026 · fechar-tudo E4] Diretiva (UE) 2024/2831, art. 9.º (prazo
    // 02/12/2026): quem já leu "Como o Bora decide" e quem falta, por papel.
    AdminMenuItem(
      id: 'sistema_como_o_bora_decide_leituras',
      title: 'Como o Bora decide — leituras',
      subtitle: 'Ver quem já tocou em "Li e percebi" na versão atual do aviso "Como o Bora decide" e quem falta, por tipo de prestador; exportar',
      icon: Icons.policy_outlined,
      color: Colors.deepPurple,
      builder: () => const AdminAvisosPrestadoresScreen(),
      keywords: const ['como o bora decide', 'diretiva', 'gestao algoritmica', 'aviso', 'leu', 'lido', 'li e percebi', 'prestador', 'estafeta', 'entregador', 'limpeza', 'lavagem', 'casa', 'versao', 'csv', 'transparencia'],
    ),
    // [20/10/2026 · Bloco C] Comprovativo de atividade nas Finanças dos prestadores.
    AdminMenuItem(
      id: 'sistema_comprovativo_atividade',
      title: 'Comprovativo de atividade',
      subtitle: 'Atividade aberta nas Finanças de cada prestador: ver documento, aprovar, recusar, pedir de novo, lembrar e exportar',
      icon: Icons.assignment_ind_outlined,
      color: Colors.blueGrey,
      builder: () => const AdminComprovativoAtividadeScreen(),
      keywords: const ['atividade', 'comprovativo', 'financas', 'nif', 'prestador', 'estafeta', 'limpeza', 'lavagem', 'tvde', 'cae', 'lembrete', 'documento'],
    ),
    // [08/12/2026 · missão cae-cadastro] Códigos de atividade (CAE) por categoria + aprovados fora da regra.
    AdminMenuItem(
      id: 'sistema_codigos_atividade',
      title: 'Códigos de atividade (CAE)',
      subtitle: 'Códigos das Finanças certos por categoria (ver, criar, desligar, auditar), seguro de acidentes de trabalho, aprovados fora da regra com o prazo de cada um, exportar CSV',
      icon: Icons.rule_folder_outlined,
      color: Colors.blueGrey,
      builder: () => const AdminCodigosAtividadeScreen(),
      keywords: const ['cae', 'codigo', 'atividade', 'financas', '1519', '53202', '81210', 'seguro', 'acidentes', 'trabalho', 'carta', 'mochila', 'direito a trabalhar', 'prazo', 'fora da regra', 'parceiro', 'infarmed', 'csv'],
    ),
    // [08/11/2026 · missão m2] Estafetas: fila de espera e semáforo da conta (mesmo da app).
    AdminMenuItem(
      id: 'sistema_estafetas_fila',
      title: 'Estafetas — fila e documentos',
      subtitle: 'Ver o que falta a cada entregador, quem está na fila de espera, aprovar, reenviar a mensagem do que falta e confirmar a atividade',
      icon: Icons.fact_check_outlined,
      color: Colors.blueGrey,
      builder: () => const AdminEstafetasFilaScreen(),
      keywords: const ['estafetas', 'fila', 'espera', 'candidatos', 'documentos', 'falta', 'iban', 'nif', 'selfie', 'aprovar', 'valdemir', 'conta', 'semaforo'],
    ),
    // [29/10/2026 · Adendo 3] Robô fiscal de documentos dos candidatos (modo sombra por defeito).
    AdminMenuItem(
      id: 'sistema_robo_documentos',
      title: 'Robô de documentos',
      subtitle: 'Ligar ou desligar o robô que confere os documentos dos candidatos e avisa o que está errado; ver quem está pronto e os avisos enviados',
      icon: Icons.smart_toy_outlined,
      color: Colors.blueGrey,
      builder: () => const AdminRoboDocumentosScreen(),
      keywords: const ['robo', 'documentos', 'candidatos', 'comprovativo', 'fiscal', 'ia', 'sombra', 'aprovar', 'lembrar', 'avisos', 'email', 'emails automaticos'],
    ),
    // [29/10/2026 · Adendo 5, item 4] Promoções com preço riscado (Diretiva Omnibus). Desligado por defeito.
    AdminMenuItem(
      id: 'sistema_promocoes',
      title: 'Promoções',
      subtitle: 'Preço riscado nos produtos: interruptor geral, lista de ativas e agendadas, ligar/desligar cada uma e auditoria',
      icon: Icons.local_offer_outlined,
      color: Colors.blueGrey,
      builder: () => const AdminPromocoesScreen(),
      keywords: const ['promocoes', 'promoção', 'preco', 'riscado', 'desconto', 'omnibus', 'oferta', 'parceiro', 'agendada'],
    ),
    // [29/10/2026 · Adendo 5, item 5] Pedidos agendados: o cliente marca dia e janela, mesmo com a loja fechada (desligado por defeito).
    AdminMenuItem(
      id: 'sistema_pedidos_agendados',
      title: 'Pedidos agendados',
      subtitle: 'Liga/desliga o agendamento, define dias e antecedência, e vê os pedidos marcados para mais tarde',
      icon: Icons.event_available,
      color: Colors.blueGrey,
      builder: () => const AdminPedidosAgendadosScreen(),
      keywords: const ['agendar', 'agendado', 'agendados', 'pedidos', 'janela', 'loja fechada', 'horario', 'interruptor', 'estafeta'],
    ),
    // [16/12/2026 · Ovos Fulfaro] Entregas próprias: lojas que entregam elas mesmas, por horário, sem entregador.
    AdminMenuItem(
      id: 'sistema_entregas_proprias',
      title: 'Entregas próprias',
      subtitle: 'Lojas que entregam elas mesmas (Ovos Fulfaro): hoje e amanhã por horário, rota no Google Maps, "A caminho" e "Entregue"',
      icon: Icons.local_shipping_outlined,
      color: Colors.blueGrey,
      builder: () => const AdminEntregasPropriasScreen(),
      keywords: const ['entrega propria', 'entregas proprias', 'ovos', 'fulfaro', 'horario', 'sem estafeta', 'sem entregador', 'rota', 'a caminho', 'entregue'],
    ),
    AdminMenuItem(
      id: 'sistema_historico_de_accoes',
      title: 'Histórico de Acções',
      subtitle: 'Tudo o que foi feito no painel, por quem e quando',
      icon: Icons.history,
      color: Colors.blueGrey,
      builder: () => const AdminAuditLogScreen(),
      keywords: const ['accoes', 'feito', 'historico', 'painel', 'quando', 'quem', 'tudo'],
    ),
    AdminMenuItem(
      id: 'sistema_edge_functions',
      title: 'Edge Functions',
      subtitle: 'Ver as funções automáticas do servidor e os erros dos últimos 7 dias, incluindo os pagamentos MB Way',
      icon: Icons.cloud_outlined,
      color: Colors.cyan,
      builder: () => const AdminEdgeFunctionsScreen(),
      keywords: const ['edge', 'erros', 'funcoes', 'functions', 'recentes', 'servidor'],
    ),
    AdminMenuItem(
      id: 'sistema_kpis_avancado',
      title: 'KPIs Avançado',
      subtitle: 'Ver os números do negócio: zonas com mais pedidos, valor médio por pedido e quantos pedidos criados chegam a ser entregues',
      icon: Icons.insights,
      color: Colors.cyan,
      builder: () => const AdminAdvancedKpisScreen(),
      keywords: const ['avancado', 'conversao', 'kpis', 'mais', 'medio', 'pedidos', 'valor', 'zonas'],
    ),
    // 05/12/2026 (sons-bora): cada aviso com o seu som, nas 3 plataformas.
    AdminMenuItem(
      id: 'sistema_sons_do_app',
      title: 'Sons do app',
      subtitle: 'Ver que som toca em cada aviso, ouvir cada um, mandar um teste para o celular de alguém e ver o alerta crítico do iPhone',
      icon: Icons.music_note,
      color: AppColors.primary,
      builder: () => const AdminSonsAppScreen(),
      keywords: const ['som', 'sons', 'toque', 'notificacao', 'aviso', 'chamada', 'gorjeta', 'testar', 'iphone', 'critico', 'alerta'],
    ),
    ],
  ),
  AdminMenuSection(
    id: 'robos',
    title: 'Robôs e Autonomia',
    subtitle: 'O que os robôs propõem, assistentes automáticos, e-mails, vendas e os motores de inteligência artificial.',
    icon: Icons.smart_toy_outlined,
    color: Colors.indigo,
    items: [
    AdminMenuItem(
      id: 'robos_central_de_autonomia',
      title: 'Central de Autonomia',
      subtitle: 'Aprovar ou recusar o que o robô propõe; travar tudo se preciso',
      icon: Icons.hub_outlined,
      color: AppColors.primary,
      builder: () => const AdminRobotSuggestionsScreen(),
      keywords: const ['aprovar', 'autonomia', 'central', 'preciso', 'propoe', 'recusar', 'robo', 'travar', 'tudo'],
    ),
    AdminMenuItem(
      id: 'robos_propostas_ia',
      title: 'Propostas IA',
      subtitle: 'Ações que o robô quer fazer e esperam a sua aprovação',
      icon: Icons.fact_check_outlined,
      color: AppColors.accent,
      builder: () => const AdminPendingActionsScreen(),
      keywords: const ['acoes', 'aprovacao', 'esperam', 'fazer', 'propostas', 'quer', 'robo'],
    ),
    AdminMenuItem(
      id: 'robos_sugestoes_skills_ia',
      title: 'Sugestões Skills IA',
      subtitle: 'Aprovar, recusar ou desfazer as novas habilidades (skills) que o robô semanal propõe',
      icon: Icons.auto_awesome,
      color: const Color(0xFFFF8F00),
      builder: () => const AdminSkillSuggestionsScreen(),
      keywords: const ['habilidades', 'novas', 'pelo', 'propostas', 'robo', 'semanal', 'skills', 'sugestoes'],
      badge: 'skills',
    ),
    // [vigias-painel · 23/12] casos do vigia (avisos juntos por assinatura, P0-P3, chefe, fecho automático) e o painel
    // de empresa grande (6 áreas, Hoje, fichas), que o interruptor feature_admin_painel_novo põe à frente.
    AdminMenuItem(
      id: 'robos_casos_do_vigia',
      title: 'Casos do vigia',
      subtitle: 'Os avisos do vigia juntos por caso: área, prioridade P0 a P3, chefe, tarefa, história; manda consertar, ignorar com motivo, reabrir',
      icon: Icons.report_gmailerrorred_outlined,
      color: AppColors.error,
      builder: () => const AdminCasosScreen(),
      keywords: const ['casos', 'vigia', 'sentinela', 'erros', 'avisos', 'p0', 'p1', 'prioridade', 'consertar', 'ignorar'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'robos_painel_novo',
      title: 'Painel de empresa grande',
      subtitle: 'Hoje, Pedidos, Pessoas e Lojas, Dinheiro, Robôs, Definições: até 8 entradas por área, o resto na pesquisa; fichas de estafeta e loja',
      icon: Icons.dashboard_customize_outlined,
      color: AppColors.primary,
      builder: () => const AdminPainelNovoScreen(),
      keywords: const ['painel', 'novo', 'areas', 'hoje', 'fichas', 'empresa grande', 'menu'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'pessoas_fichas',
      title: 'Fichas de estafeta e de loja',
      subtitle: 'Num ecrã só: entregas por semana, tempo médio, recusas, cancelamentos com motivo, avaliação, acertos (só leitura), documentos e casos',
      icon: Icons.badge_outlined,
      color: AppColors.info,
      builder: () => const AdminFichasEscolherScreen(),
      keywords: const ['ficha', 'estafeta', 'loja', 'parceiro', 'entregas por semana', 'graficos', 'acertos', 'documentos'],
      badge: 'novo',
    ),
    // [Prédio da Bora · 23/12] a empresa vista como um prédio: andares, salas acesas, RH (predio-bora-2026-12-23).
    AdminMenuItem(
      id: 'robos_predio_da_bora',
      title: 'Prédio da Bora',
      subtitle: 'A empresa de lado: um andar por departamento, quem está a trabalhar agora, chefes, substitutos, RH e o caminho de cada tarefa',
      icon: Icons.apartment_outlined,
      color: AppColors.primary,
      builder: () => const AdminPredioScreen(),
      keywords: const ['predio', 'prédio', 'andares', 'agentes', 'organograma', 'quem trabalha', 'rh', 'contratador', 'elevador', 'salas'],
    ),
    AdminMenuItem(
      id: 'robos_motores_e_agentes',
      title: 'Motores e Agentes',
      subtitle: 'Ver os motores de inteligência artificial (IA), o crédito e a velocidade, e ligar ou desligar cada robô',
      icon: Icons.bolt,
      color: Colors.deepOrange,
      builder: () => const AdminMotoresScreen(),
      keywords: const ['agentes', 'cada', 'desligar', 'ligar', 'motores', 'quota', 'robo', 'velocidade'],
    ),
    // [Agentes e-mail · 21/10] caixa de cada agente @boraguarda.com (Cloudflare → Edge → agentes_email).
    AdminMenuItem(
      id: 'robos_agentes_email',
      title: 'E-mail dos agentes',
      subtitle: 'Caixa de entrada e enviados de emerson@, suporte@, vendas@ e os outros; anexos, responder, ligar/desligar',
      icon: Icons.alternate_email_rounded,
      color: AppColors.primary,
      builder: () => const AdminAgentesEmailScreen(),
      keywords: const ['email', 'e-mail', 'agentes', 'caixa', 'emerson', 'suporte', 'vendas', 'parceiros', 'radar', 'responder', 'boraguarda'],
    ),
    // [fecho-pendentes 31/10] Fila porteiro_entrada (RPCs admin_porteiro_*).
    AdminMenuItem(
      id: 'robos_porteiro_telegram',
      title: 'Porteiro do Telegram',
      subtitle: 'Ver os avisos que o porteiro manda ao Telegram do Danilo (texto e voz), o nível de cada um e se já foi tratado, e reenviar',
      icon: Icons.mark_chat_unread_outlined,
      color: AppColors.primary,
      builder: () => const AdminPorteiroScreen(),
      keywords: const ['porteiro', 'telegram', 'avisos', 'fila', 'voz', 'vps', 'reenviar', 'urgente', 'resultado', 'notificacao', 'alerta'],
    ),
    // [sistema-conteudo 14/11 · blocos 5.3 e 5.5] public.caixa_guardados + Quadro Sim/Não
    // (caixa, radar, Córtex) + "Correr agora" (despacho agente-segunda).
    AdminMenuItem(
      id: 'robos_caixa_guardados',
      title: 'Caixa de guardados',
      subtitle: 'Decidir Sim ou Não no que espera por você (caixa, radar, propostas do Córtex), ler e editar a caixa e rodar o agente de segunda-feira',
      icon: Icons.inventory_2_outlined,
      color: AppColors.primary,
      builder: () => const AdminCaixaGuardadosScreen(),
      keywords: const ['caixa', 'guardados', 'guardado', 'missao', 'tarefa', 'video', 'ideia', 'agente', 'segunda', 'correr', 'despacho', 'conteudo', 'sim', 'nao', 'quadro', 'decidir', 'radar', 'cortex', 'propostas', 'esperando'],
    ),
    AdminMenuItem(
      id: 'robos_decisoes_jev',
      title: 'Decisões (Jev)',
      subtitle: 'Ver o que o decisor rápido (Jev) decidiu, com que certeza, quanto custou hoje e se está em teste ou ligado de verdade',
      icon: Icons.rule,
      color: AppColors.primary,
      builder: () => const AdminDecisoesScreen(),
      keywords: const ['decisoes', 'decisor', 'jev', 'typesafe', 'sombra', 'custo', 'noshow', 'suporte', 'despacho'],
    ),
    // [hermes-diretor-2026-11-20 · B10] o Danilo vê e manda no Hermes (o robô diretor).
    AdminMenuItem(
      id: 'robos_hermes_autorizacoes',
      title: 'Autorizações do Hermes',
      subtitle: 'Dizer Autorizo ou Recusar quando o Hermes quer mexer em valores ou apagar algo; ver quem decidiu e por onde',
      icon: Icons.verified_user_outlined,
      color: AppColors.primary,
      builder: () => const AdminAutorizacoesScreen(),
      keywords: const ['hermes', 'autorizo', 'autorizar', 'recusar', 'autorizacao', 'autorizacoes', 'aprovar', 'pedido', 'valor', 'apagar', 'dinheiro', 'travado'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'robos_sentinela',
      title: 'Sentinela (vigia do Hermes)',
      subtitle: 'Avisos do vigia por gravidade (pedido parado, pagamento estranho, erro repetido) e o que o Hermes fez em cada um',
      icon: Icons.visibility_outlined,
      color: AppColors.primary,
      builder: () => const AdminSentinelaScreen(),
      keywords: const ['sentinela', 'vigia', 'hermes', 'avisos', 'urgente', 'pedido', 'parado', 'pagamento', 'erro', 'robo', 'apuros', 'carrinho', 'visto'],
      badge: 'novo',
    ),
    AdminMenuItem(
      id: 'robos_licoes',
      title: 'Lições dos robôs',
      subtitle: 'O que cada robô errou e a regra certa (ligar, desligar, editar), com os testes que repetem as perguntas e o último resultado',
      icon: Icons.menu_book_outlined,
      color: AppColors.primary,
      builder: () => const AdminLicoesRobosScreen(),
      keywords: const ['licoes', 'licao', 'robos', 'regra', 'errou', 'aprender', 'testes', 'regressao', 'casos', 'suporte', 'amigo', 'whatsapp', 'hermes'],
      badge: 'novo',
    ),
    // [Radar de vídeos · 24/09] o que o PC recolhe do YouTube todos os dias + o playbook das redes.
    AdminMenuItem(
      id: 'robos_radar_videos',
      title: 'Radar de vídeos',
      subtitle: 'Ver os cerca de 20 vídeos do dia sobre crescer nas redes e ganhar dinheiro online, com resumo, ideias e nota, e o guia que os robôs seguem',
      icon: Icons.ondemand_video_rounded,
      color: const Color(0xFFDC2626),
      builder: () => const AdminRadarVideosScreen(),
      keywords: const ['radar', 'videos', 'youtube', 'playbook', 'redes', 'reels', 'instagram', 'tiktok', 'crescer', 'viral'],
    ),
    // [Avencas 24/09] Presenca Digital Bora: vender aos negocios da Guarda o que os robos ja fazem.
    AdminMenuItem(
      id: 'robos_avencas',
      title: 'Avenças',
      subtitle: 'Negócios da Guarda com presença digital fraca, as amostras que já se fizeram e os rascunhos das propostas (nada é enviado daqui)',
      icon: Icons.handshake_rounded,
      color: const Color(0xFF7C3AED),
      builder: () => const AdminAvencasScreen(),
      keywords: const ['avenca', 'avencas', 'presenca', 'digital', 'negocios', 'prospect', 'proposta', 'amostra', 'guarda', 'clientes'],
    ),
    // [Caca-clientes 03/10] o circuito inteiro: contato verificado, peça, email em nome da Bora, seguimento e respostas.
    AdminMenuItem(
      id: 'robos_caca_clientes',
      title: 'Caça-clientes',
      subtitle: 'Ver os negócios que o robô de vendas achou e o e-mail de cada um; enviar agora, editar, marcar como cliente ou recusa e ligar o envio',
      icon: Icons.travel_explore_rounded,
      color: const Color(0xFF0E7490),
      builder: () => const AdminCacaClientesScreen(),
      keywords: const ['caca', 'caça', 'clientes', 'prospect', 'carteiro', 'email', 'seguimento', 'vendedor', 'proposta', 'enviar', 'csv', 'interruptor'],
    ),
    // [Leads de negócios · 15/12] negócios da Guarda por nicho (Google Maps), separados do carteiro: nada é enviado.
    AdminMenuItem(
      id: 'robos_leads_negocios',
      title: 'Leads de negócios',
      subtitle: 'Negócios da Guarda por nicho, com telefone, nota e quem não tem site; anotar, mudar o estado e exportar (nada é enviado daqui)',
      icon: Icons.storefront_rounded,
      color: AppColors.primary,
      builder: () => const AdminLeadsNegociosScreen(),
      keywords: const ['leads', 'negocios', 'negócios', 'apify', 'google maps', 'sem site', 'nicho', 'prospect', 'csv'],
    ),
    // [Secretário Virtual · 04/10] venda do assistente de WhatsApp a negócios de Portugal.
    AdminMenuItem(
      id: 'robos_secretario_virtual',
      title: 'Secretário Virtual',
      subtitle: 'Ver os possíveis clientes em Portugal com WhatsApp, quem testou a demonstração de 7 dias e as conversas, e ligar ou desligar o envio',
      icon: Icons.support_agent_rounded,
      color: AppColors.primary,
      builder: () => const AdminSecretarioScreen(),
      keywords: const ['secretario', 'secretário', 'virtual', 'whatsapp', 'demo', 'teste', 'prospect', 'assistente', 'vender', 'interruptor'],
    ),
    // [Assistentes · 01/10] o funcionário digital de WhatsApp dos negócios (assistant_tenants).
    AdminMenuItem(
      id: 'robos_assistentes_funcionario_digital',
      title: 'Assistentes (funcionário digital)',
      subtitle: 'O assistente de WhatsApp de cada negócio: modo, números, ficha, conversas e custo do mês',
      icon: Icons.support_agent_rounded,
      color: AppColors.primary,
      builder: () => const AdminAssistentesScreen(),
      keywords: const ['assistente', 'assistentes', 'funcionario', 'digital', 'whatsapp', 'barbearia', 'ficha', 'conversas', 'allowlist', 'marcacoes'],
    ),
    // [Bora Assistente · 07/10] o assistente de compras do cliente (chat, propostas, custo).
    AdminMenuItem(
      id: 'robos_bora_assistente_cliente',
      title: 'Bora Assistente (cliente)',
      subtitle: 'O assistente de compras do app: ligar/desligar, conversas, propostas, custo, conhecimento, lacunas e o que ele aprendeu',
      icon: Icons.auto_awesome,
      color: AppColors.primary,
      builder: () => const AdminAssistenteScreen(),
      keywords: const ['assistente', 'bora assistente', 'compras', 'cliente', 'chat', 'propostas', 'carrinho', 'poupanca', 'conhecimento', 'lacunas', 'gaps', 'custo', 'gemini', 'aprendidas', 'licoes'],
    ),
    AdminMenuItem(
      id: 'robos_assistente_ia_admin',
      title: 'Assistente IA — Admin',
      subtitle: 'Conversar com o assistente: consultar dados e configurações',
      icon: Icons.auto_awesome,
      color: const Color(0xFF7E57C2),
      builder: () => const AdminAiAssistantScreen(),
      keywords: const ['admin', 'assistente', 'configuracoes', 'consultar', 'conversar', 'dados'],
    ),
    AdminMenuItem(
      id: 'robos_modelos_de_ia',
      title: 'Modelos de IA',
      subtitle: 'Escolher qual modelo de inteligência artificial (IA) cada robô usa; vale na próxima vez que o robô rodar',
      icon: Icons.memory_outlined,
      color: Colors.deepPurple,
      builder: () => const AdminAiModelsScreen(),
      keywords: const ['cada', 'modelo', 'modelos', 'qual', 'robo'],
    ),
    AdminMenuItem(
      id: 'robos_knowledge_base',
      title: 'Knowledge Base',
      subtitle: 'Ver a base de conhecimento que os robôs consultam, quantos textos estão prontos para a busca, e preparar os que faltam',
      icon: Icons.menu_book_outlined,
      color: Colors.indigo,
      builder: () => const AdminKnowledgeScreen(),
      keywords: const ['base', 'conhecimento', 'knowledge', 'leem', 'robos'],
    ),
    // 05/11/2026: autoridade total sobre o robô do suporte.
    AdminMenuItem(
      id: 'robos_central_suporte',
      title: 'Central do robô do suporte',
      subtitle: 'Ver cada conversa do robô do suporte e as ferramentas que usou, perguntas sem resposta, ligar ou desligar ferramentas e trocar o modelo',
      icon: Icons.support_agent,
      color: Colors.deepPurple,
      builder: () => const AdminSuporteCentralScreen(),
      keywords: const ['robo', 'suporte', 'conversas', 'ferramentas', 'skills', 'modelo', 'sem resposta', 'chatbot'],
    ),
    AdminMenuItem(
      id: 'robos_estatisticas_suporte_ia',
      title: 'Estatísticas Suporte IA',
      subtitle: 'Ver os números do suporte automático por período: conversas, quantas o robô resolveu, quantas passaram a uma pessoa e o custo',
      icon: Icons.smart_toy_outlined,
      color: Colors.deepPurple,
      builder: () => const AdminSupportStatsScreen(),
      keywords: const ['automatico', 'custo', 'estatisticas', 'numeros', 'resolvidos', 'sessoes', 'suporte'],
    ),
    // 06/12/2026 (nota-90 B28): ajuda por IA do entregador (Claude Haiku).
    AdminMenuItem(
      id: 'robos_ajuda_ia_entregador',
      title: 'Ajuda por IA (entregador)',
      subtitle: 'Perguntas do entregador por texto ou voz ("onde deixo o saco?") respondidas com as regras do Bora e o pedido em curso: ver perguntas e respostas, quais foram para pessoa, editar as regras, ligar e desligar, limite por dia, exportar CSV',
      icon: Icons.support_agent,
      color: Colors.deepPurple,
      builder: () => const AdminAjudaEstafetaScreen(),
      keywords: const ['ajuda', 'ia', 'estafeta', 'entregador', 'duvida', 'perguntas', 'regras', 'saco', 'cliente nao atende', 'haiku', 'claude', 'robo', 'voz'],
      badge: 'novo',
    ),
    ],
  ),
  // 04/11/2026 (fechar-bora-motorista): o Bora Motorista fechou nas apps
  // (sem licença do IMT). A secção passa a ser o ARQUIVO: tudo continua a
  // abrir para consulta (o contabilista precisa), e o primeiro item é o
  // interruptor `tvde_app_visivel` para reabrir quando a licença sair.
  // O id 'tvde' fica igual (é o que os favoritos guardam).
  // app-15-11 (auditoria S5): com o serviço fechado, a secção desceu para o
  // fim do menu, logo antes do "Arquivado" (estava em 4.º lugar, no meio do
  // que se usa todos os dias). Na busca, os resultados dela vêm depois dos
  // das secções em uso.
  AdminMenuSection(
    id: 'tvde',
    title: 'Arquivo — Bora Motorista (fechado)',
    subtitle: 'Fechado nas apps desde 04/11/2026. Só consulta: corridas, pagamentos, recibos, acertos, motoristas, pedidos de acesso.',
    icon: Icons.inventory_2_outlined,
    color: const Color(0xFF64748B),
    items: [
    AdminMenuItem(
      id: 'tvde_interruptor_app',
      title: 'Interruptor do Bora Motorista',
      subtitle: 'Ver se o Bora Motorista está fechado ou aberto nas apps, reabrir quando sair a licença do IMT e ver quantas corridas estão guardadas',
      icon: Icons.toggle_on_outlined,
      color: const Color(0xFF64748B),
      builder: () => const AdminBoraMotoristaFechadoScreen(),
      keywords: const ['tvde', 'motorista', 'fechado', 'arquivo', 'interruptor', 'reabrir', 'licenca', 'imt', 'tvde_app_visivel', 'visivel'],
    ),
    AdminMenuItem(
      id: 'tvde_corridas',
      title: 'Corridas',
      subtitle: 'Todas as corridas: em curso, feitas, canceladas',
      icon: Icons.local_taxi,
      color: Colors.teal,
      builder: () => const AdminTvdeRidesScreen(),
      keywords: const ['canceladas', 'corridas', 'curso', 'feitas', 'todas'],
    ),
    // [A2 · 21/10/2026] Fila inteligente + carro a deslizar (paridade admin).
    AdminMenuItem(
      id: 'tvde_fila_inteligente',
      title: 'Fila inteligente',
      subtitle: 'Quem recebe cada corrida e por que ordem, ao vivo; ligar/desligar; tempo da oferta; histórico de recusas',
      icon: Icons.format_list_numbered,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminTvdeFilaScreen(),
      keywords: const ['fila', 'ordem', 'oferta', 'recusou', 'expirou', 'despacho', 'motoristas', 'aceitacao', 'carro', 'mapa'],
    ),
    AdminMenuItem(
      id: 'tvde_pedidos_de_acesso',
      title: 'Pedidos de acesso TVDE',
      subtitle: 'Clientes que pediram para usar o Bora Motorista: aprovar ou recusar',
      icon: Icons.how_to_reg,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminTvdeAccessRequestsScreen(),
      keywords: const ['acesso', 'pedidos', 'tvde', 'motorista', 'aprovar', 'recusar'],
    ),
    AdminMenuItem(
      id: 'tvde_chat_das_corridas',
      title: 'Chat das corridas',
      subtitle: 'Conversas entre cliente e motorista, por corrida, em hora de Lisboa',
      icon: Icons.forum_outlined,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminTvdeChatsScreen(),
      keywords: const ['chat', 'conversa', 'mensagens', 'corridas', 'cliente', 'motorista'],
    ),
    AdminMenuItem(
      id: 'tvde_pagamentos',
      title: 'Pagamentos das corridas',
      subtitle: 'Ver quem pagou a corrida e quem não conseguiu pagar, e estornar (devolver o dinheiro)',
      icon: Icons.payments,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminTvdePagamentosScreen(),
      keywords: const [
        'cartao', 'cobranca', 'estorno', 'falhou', 'mbway', 'pagamento',
        'pagou', 'reembolso', 'stripe',
      ],
    ),
    AdminMenuItem(
      id: 'tvde_corridas_de_balcao',
      title: 'Corridas de Balcão',
      subtitle: 'Criar corrida por telefone para cliente sem app',
      icon: Icons.phone_in_talk,
      color: const Color(0xFF2563EB),
      builder: () => const AdminTvdeBalcaoScreen(),
      keywords: const ['balcao', 'cliente', 'ligou', 'sem app', 'telefone'],
    ),
    AdminMenuItem(
      id: 'tvde_agenda_de_clientes_de_balcao',
      title: 'Agenda de Clientes de Balcão',
      subtitle: 'Cadastrar os clientes sem app que pedem corrida por telefone e guardar ou apagar os endereços de cada um',
      icon: Icons.contacts,
      color: const Color(0xFF2563EB),
      builder: () => const AdminTvdeBalcaoAgendaScreen(),
      keywords: const ['agenda', 'balcao', 'clientes', 'contactos', 'moradas'],
    ),
    AdminMenuItem(
      id: 'tvde_cancelamentos_de_corridas',
      title: 'Cancelamentos de corridas',
      // [17/10/2026] cancelamento tardio: o ecrã mostra e dá compensações.
      subtitle: 'Corridas canceladas, taxas cobradas e compensação ao motorista',
      icon: Icons.cancel_schedule_send,
      color: Colors.redAccent,
      builder: () => const AdminTvdeCancellationsScreen(),
      keywords: const ['canceladas', 'cancelamentos', 'cobradas', 'compensacao', 'corridas', 'motorista', 'taxas'],
    ),
    AdminMenuItem(
      id: 'tvde_motoristas_de_passageiros',
      title: 'Motoristas de passageiros',
      subtitle: 'Ver os motoristas com saldo e avaliações, banir ou reativar e escolher se fazem só corridas ou também entregas',
      icon: Icons.directions_car,
      color: Colors.indigo,
      builder: () => const AdminTvdeDriversScreen(),
      keywords: const ['avaliacoes', 'banir', 'gerir', 'motoristas', 'passageiros', 'saldo'],
    ),
    // [Ficha legal · 23/09] O id fica o mesmo (é o que os favoritos
    // guardam): quem tinha "Documentos TVDE" nos favoritos cai no hub novo.
    AdminMenuItem(
      id: 'tvde_documentos_tvde',
      title: 'Documentos dos motoristas',
      subtitle: 'Ver a validade dos documentos de cada motorista (certificado, carta, seguro, inspeção, dístico), editar a ficha e impedir de ficar online',
      icon: Icons.badge_outlined,
      color: const Color(0xFF6366F1),
      builder: () => const AdminMotoristasDocumentosScreen(),
      keywords: const ['aprovar', 'carta', 'distico', 'documentos', 'fiscalizacao', 'imt', 'inspecao', 'motoristas', 'seguro', 'tvde', 'validade', 'semaforo', 'bloqueio'],
    ),
    // 22/10 (documentos de todos os papéis): saiu do arquivo — o ecrã
    // "Conformidade" da app do motorista regista aqui o contrato, o
    // certificado e o seguro. Era o único sítio onde se viam os ficheiros.
    AdminMenuItem(
      id: 'arquivado_documentos_tvde_ficheiros',
      title: 'Documentos TVDE (ficheiros)',
      subtitle: 'Fotos enviadas pelos motoristas (contrato, certificado, seguro): ver em grande, aprovar ou recusar',
      icon: Icons.fact_check_outlined,
      color: const Color(0xFF6366F1),
      builder: () => const AdminTvdeDocsReviewScreen(),
      keywords: const ['aprovar', 'contrato', 'certificado', 'ficheiros', 'documentos', 'seguro', 'tvde'],
    ),
    // [Recibos · 24/09] paridade admin do recibo automático por viagem (23/09).
    AdminMenuItem(
      id: 'tvde_recibos_viagem',
      title: 'Recibos por viagem',
      subtitle: 'O recibo que o passageiro recebe por email no fim da viagem: ver, reenviar, ligar/desligar o automático',
      icon: Icons.receipt_long_outlined,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminTvdeRecibosScreen(),
      keywords: const ['recibo', 'recibos', 'email', 'passageiro', 'viagem', 'reenviar', 'taxa', 'intermediacao', 'tvde'],
    ),
    AdminMenuItem(
      id: 'tvde_assinaturas',
      title: 'Assinaturas',
      subtitle: 'Dar assinatura a um cliente e ver as que estão ativas',
      icon: Icons.card_membership,
      color: Colors.deepPurple,
      builder: () => const AdminTvdeSubscriptionsScreen(),
      keywords: const ['assinatura', 'assinaturas', 'ativas', 'cliente', 'estao'],
    ),
    AdminMenuItem(
      id: 'tvde_pedidos_de_plano',
      title: 'Pedidos de plano',
      subtitle: 'Pedidos de plano feitos pelos clientes: aprovar e ativar',
      icon: Icons.assignment_turned_in,
      color: Colors.purple,
      builder: () => const AdminTvdePlanRequestsScreen(),
      keywords: const ['aprovar', 'ativar', 'clientes', 'feitos', 'pedidos', 'pelos', 'plano'],
    ),
    AdminMenuItem(
      id: 'tvde_reservas_corridas_agendadas',
      title: 'Reservas (corridas agendadas)',
      subtitle: 'Ver as corridas marcadas com antecedência, criar uma reserva, trocar motorista, hora ou destino, forçar a chamada ou cancelar',
      icon: Icons.event,
      color: Colors.indigo,
      builder: () => const AdminTvdeReservasScreen(),
      keywords: const ['agendadas', 'antecedencia', 'corridas', 'marcadas', 'reservas'],
    ),
    AdminMenuItem(
      id: 'tvde_ida_e_volta',
      title: 'Ida e volta',
      subtitle: 'Pacotes de ida e volta: por usar, usados, expirados',
      icon: Icons.sync_alt,
      color: Colors.teal,
      builder: () => const AdminTvdeRoundtripsScreen(),
      keywords: const ['expirados', 'pacotes', 'usados', 'usar', 'volta'],
    ),
    AdminMenuItem(
      id: 'tvde_pagos_sem_corrida',
      title: 'Pagos sem corrida criada',
      subtitle: 'Ver clientes que pagaram e a corrida não foi criada, para ligar ao cliente ou resolver o caso',
      icon: Icons.report_problem,
      color: Colors.red,
      builder: () => const AdminTvdePagosSemCorridaScreen(),
      keywords: const ['corrida', 'criada', 'ida', 'pagos', 'pagou', 'sem', 'volta'],
    ),
    AdminMenuItem(
      id: 'tvde_corridas_presas_no_pagamento',
      title: 'Corridas presas no pagamento',
      subtitle: 'Ver corridas com o pagamento preso, conferir de novo na Stripe, reembolsar ou cancelar',
      icon: Icons.hourglass_bottom,
      color: Colors.redAccent,
      builder: () => const AdminTvdeStuckPaymentsScreen(),
      keywords: const ['corridas', 'cujo', 'ficou', 'pagamento', 'presas', 'preso'],
    ),
    AdminMenuItem(
      id: 'tvde_dividas_em_dinheiro',
      title: 'Dívidas em dinheiro',
      subtitle: 'O que cada motorista deve à Bora das corridas pagas em dinheiro',
      icon: Icons.account_balance_wallet,
      color: Colors.brown,
      builder: () => const AdminTvdeDriverDebtsScreen(),
      keywords: const ['bora', 'cada', 'corridas', 'deve', 'dinheiro', 'dividas', 'motorista', 'pagas'],
    ),
    AdminMenuItem(
      id: 'tvde_no_shows_tvde',
      title: 'No-shows TVDE',
      subtitle: 'Faltas de clientes nas corridas: ver e reverter',
      icon: Icons.person_off,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminTvdeNoShowsScreen(),
      keywords: const ['clientes', 'corridas', 'faltas', 'reverter', 'shows', 'tvde'],
    ),
    // [tvde-conformidade-lei-59-2026 · 30/09] Lei 45/2018 revista pela Lei 59/2026.
    AdminMenuItem(
      id: 'tvde_conformidade_imt_amt',
      title: 'Conformidade TVDE (IMT/AMT)',
      subtitle: 'Cumprir a lei do transporte de passageiros: licenças, carros, motoristas, documentos a vencer, horas, queixas, relatórios e checklist',
      icon: Icons.verified_user_outlined,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminTvdeConformidadeScreen(),
      keywords: const ['conformidade', 'tvde', 'imt', 'amt', 'lei', 'licenca', 'licenciamento', 'operador', 'veiculo', 'cmtvde', 'fiscalizacao', 'queixas', 'reclamacoes', 'horas', 'teto', 'intermediacao', 'checklist', 'distico', 'seguro', 'operadores', 'veiculos', 'impedimentos', 'caducar', 'interruptor'],
    ),
    ],
  ),
  AdminMenuSection(
    id: 'arquivado',
    title: 'Arquivado',
    subtitle: 'Telas que você não usa ou que repetem outras; continuam abrindo, só saíram da frente.',
    icon: Icons.inventory_2_outlined,
    color: Colors.grey,
    archived: true,
    items: [
    AdminMenuItem(
      id: 'arquivado_pagamentos',
      title: 'Pagamentos',
      subtitle: 'Ver os saques e ganhos semanais dos entregadores (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.payments,
      color: AppColors.primary,
      builder: () => const AdminAcertosSemanaScreen(filtroInicial: 'driver'),
      keywords: const ['agora', 'dentro', 'entregadores', 'ganhos', 'pagamentos', 'saques', 'semanais'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_acerto_semanal_por_pessoa',
      title: 'Acerto semanal por pessoa',
      subtitle: 'Ver o acerto semanal de cada pessoa (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.groups_2,
      color: AppColors.primary,
      builder: () => const AdminAcertoUnificadoScreen(),
      keywords: const ['acerto', 'agora', 'dentro', 'pessoa', 'semanal'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_ganho_do_dia_por_pessoa',
      title: 'Ganho do dia por pessoa',
      subtitle: 'Ver o ganho do dia de cada pessoa (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.today,
      color: AppColors.primary,
      builder: () => const AdminGanhoDoDiaScreen(),
      keywords: const ['agora', 'dentro', 'ganho', 'pessoa'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_fechamento_semanal_estafetas',
      title: 'Fechamento Semanal — Estafetas',
      subtitle: 'Ver o fechamento semanal dos entregadores (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.account_balance,
      color: Colors.indigo,
      builder: () => const AdminAcertosSemanaScreen(filtroInicial: 'driver'),
      keywords: const ['agora', 'antigo', 'dentro', 'entregadores', 'estafetas', 'fechamento', 'fecho', 'semanal'],
      archivedReason: 'ecrã antigo do fecho, duplica o hub',
    ),
    AdminMenuItem(
      id: 'arquivado_pagamentos_connect',
      title: 'Pagamentos Connect',
      subtitle: 'Ver os pagamentos pela Stripe Connect (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.account_balance_wallet,
      color: Colors.deepPurple,
      builder: () => const AdminConnectPaymentsScreen(),
      keywords: const ['agora', 'connect', 'dentro', 'pagamentos', 'stripe'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_acerto_reservas_parceiros',
      title: 'Acerto reservas parceiros',
      subtitle: 'Ver o acerto das reservas de mesa (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.event_seat,
      color: Colors.teal,
      builder: () => const AdminAcertosSemanaScreen(filtroInicial: 'partner'),
      keywords: const ['acerto', 'agora', 'dentro', 'mesa', 'parceiros', 'reservas'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_repasses_a_parceiros',
      title: 'Repasses a Parceiros',
      subtitle: 'Ver os repasses aos parceiros (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.payments_outlined,
      color: Colors.indigo,
      builder: () => const AdminAcertosSemanaScreen(filtroInicial: 'partner'),
      keywords: const ['agora', 'dentro', 'parceiros', 'repasses'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_fechamento_semanal_barbearias',
      title: 'Fechamento Semanal — Barbearias',
      subtitle: 'Ver o fechamento semanal das barbearias (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.payments_outlined,
      color: Colors.indigo,
      builder: () => const AdminAcertosSemanaScreen(filtroInicial: 'provider'),
      keywords: const ['agora', 'barbearias', 'dentro', 'fechamento', 'fecho', 'semanal'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_fechamento_semanal_limpeza',
      title: 'Fechamento Semanal — Limpeza',
      subtitle: 'Ver o fechamento semanal da limpeza (tela antiga, agora dentro de Dinheiro e acertos)',
      icon: Icons.payments_outlined,
      color: const Color(0xFF0EA5E9),
      builder: () => const AdminAcertosSemanaScreen(filtroInicial: 'cleaner'),
      keywords: const ['agora', 'dentro', 'fechamento', 'fecho', 'limpeza', 'semanal'],
      archivedReason: 'duplica o hub Dinheiro e acertos',
    ),
    AdminMenuItem(
      id: 'arquivado_cashbacks',
      title: 'Cashbacks',
      subtitle: 'Ver o histórico de dinheiro de volta nas compras (cashback); ainda não há dados',
      icon: Icons.celebration,
      color: Colors.green,
      builder: () => const AdminCashbacksScreen(),
      keywords: const ['cashback', 'cashbacks', 'dados', 'historico'],
      archivedReason: 'sem dados: não existe tabela de cashback',
    ),
    AdminMenuItem(
      id: 'arquivado_mapeamento_de_categorias',
      title: 'Mapeamento de categorias',
      subtitle: 'Mapa das categorias dos mercados (ferramenta pontual)',
      icon: Icons.account_tree,
      color: Colors.brown,
      builder: () => const AdminCategoryMappingScreen(),
      keywords: const ['categorias', 'ferramenta', 'mapa', 'mapeamento', 'mercados', 'pontual'],
      archivedReason: 'ferramenta pontual, sem uso nos últimos 30 dias',
    ),
    AdminMenuItem(
      id: 'arquivado_comunicacao_ab',
      title: 'Comunicação A↔B',
      subtitle: 'Perguntas do robô de suporte ao robô técnico',
      icon: Icons.forum_outlined,
      color: AppColors.primary,
      builder: () => const AdminCrosstalkScreen(),
      keywords: const ['comunicacao', 'perguntas', 'robo', 'suporte', 'tecnico'],
      archivedReason: 'sem uso: 1 mensagem nos últimos 30 dias',
    ),
    ],
  ),
];

/// Todos os itens (activos e arquivados), para a busca e os favoritos.
List<AdminMenuItem> adminMenuAllItems() =>
    adminMenuSections().expand((s) => s.items).expand((i) => [i, ...i.filhos]).toList();
