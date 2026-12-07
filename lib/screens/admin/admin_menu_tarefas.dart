import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import 'admin_hoje_screen.dart';
import 'admin_menu_registry.dart';

/// nota-90 B41 (06/12/2026) — "Painel admin limpo": o menu por TAREFAS.
///
/// O Danilo disse que o painel está confuso: as secções antigas seguem o
/// código (Operação do dia, Entregas, Serviços, Limpeza, Reservas, Clientes,
/// Parceiros, Sistema…), não o que ele quer fazer. Aqui as MESMAS entradas do
/// registo (`admin_menu_registry.dart`) arrumam-se em 8 grupos de tarefa:
/// Hoje, Pedidos, Pessoas, Lojas, Dinheiro, Marketing, Robôs, Definições.
///
/// Regras:
///  · nenhuma entrada se perde: cada item do registo cai num grupo, pela secção
///    de onde vem ([_grupoDaSecao]) ou por uma troca escrita à mão
///    ([kGrupoDoItemTarefas]); secção nova sem grupo vai para "Definições";
///  · os `id` dos itens não mudam, por isso os favoritos guardados no aparelho
///    continuam a valer nos dois menus;
///  · as secções arquivadas (e o arquivo do Bora Motorista, fechado) ficam no
///    "Arquivado", escondido por defeito mas achado pela pesquisa;
///  · tudo isto só aparece com o interruptor `feature_admin_menu_tarefas`
///    ligado; desligado, o painel fica com o menu de sempre.
const String kGrupoHoje = 'hoje';
const String kGrupoPedidos = 'pedidos';
const String kGrupoPessoas = 'pessoas';
const String kGrupoLojas = 'lojas';
const String kGrupoDinheiro = 'dinheiro';
const String kGrupoMarketing = 'marketing';
const String kGrupoRobos = 'robos';
const String kGrupoDefinicoes = 'definicoes';

/// id do item "Hoje — os 5 números do dia" (só existe no menu por tarefas).
const String kItemHojeNumeros = 'hoje_numeros_do_dia';

/// Ordem dos grupos no painel.
const List<String> kGruposTarefas = [
  kGrupoHoje,
  kGrupoPedidos,
  kGrupoPessoas,
  kGrupoLojas,
  kGrupoDinheiro,
  kGrupoMarketing,
  kGrupoRobos,
  kGrupoDefinicoes,
];

/// Secção do registo → grupo de tarefa (o grupo de quase todos os seus itens).
const Map<String, String> _grupoDaSecao = {
  'operacao': kGrupoPedidos,
  'dinheiro': kGrupoDinheiro,
  'entregas': kGrupoPessoas,
  'servicos': kGrupoPedidos,
  'limpeza': kGrupoPedidos,
  'reservas': kGrupoPedidos,
  'clientes': kGrupoPessoas,
  'parceiros': kGrupoLojas,
  'sistema': kGrupoDefinicoes,
  'robos': kGrupoRobos,
};

/// Trocas item a item: o que, dentro de uma secção, é de outra tarefa.
const Map<String, String> kGrupoDoItemTarefas = {
  // Hoje: o que se olha primeiro de manhã.
  'operacao_pedidos_ao_vivo': kGrupoHoje,
  'operacao_pedidos_parados': kGrupoHoje,
  'operacao_pendencias': kGrupoHoje,
  'operacao_lembretes': kGrupoHoje,
  'sistema_kpis_avancado': kGrupoHoje,
  // Operação → Definições (saúde do sistema).
  'operacao_saude_da_web': kGrupoDefinicoes,
  'operacao_saude_das_chaves': kGrupoDefinicoes,
  'operacao_vigia_servidor': kGrupoDefinicoes,
  'operacao_erros_da_app': kGrupoDefinicoes,
  'operacao_avisos_que_falharam': kGrupoDefinicoes,
  'operacao_fotos_nosso_servidor': kGrupoDefinicoes,
  // Operação → Dinheiro.
  'operacao_pagamentos_presos': kGrupoDinheiro,
  'operacao_mbway_falhas': kGrupoDinheiro,
  // Operação → Pessoas (estafetas).
  'operacao_filas_entregadores': kGrupoPessoas,
  // (Códigos promocionais e embaixadores ficam em Dinheiro › Mais dinheiro:
  // são filhos de 'dinheiro_mais' e os filhos seguem sempre o pai.)
  // Entregas → Lojas e Definições.
  'entregas_comercios_da_guarda': kGrupoLojas,
  'entregas_catalogo_de_favores': kGrupoLojas,
  'entregas_precos_continente_pvpr': kGrupoLojas,
  'entregas_configuracoes_de_despacho': kGrupoDefinicoes,
  // Serviços → Lojas (as barbearias são lojas).
  'servicos_barbearias_beleza': kGrupoLojas,
  'servicos_folgas_da_equipa': kGrupoLojas,
  'servicos_metricas_barbearias': kGrupoLojas,
  // Limpeza → Pessoas.
  'limpeza_profissionais_de_limpeza': kGrupoPessoas,
  // Reservas → Lojas.
  'reservas_mesas': kGrupoLojas,
  'reservas_metricas_reservas_pro': kGrupoLojas,
  'reservas_reservas_pro_config': kGrupoLojas,
  // Clientes → Marketing.
  'clientes_referrals': kGrupoMarketing,
  'clientes_enviar_notificacao': kGrupoMarketing,
  'clientes_carrinho_abandonado': kGrupoMarketing,
  'clientes_autorizacao_promocoes': kGrupoMarketing,
  'clientes_reativacao': kGrupoMarketing,
  'clientes_checkin_diario': kGrupoMarketing,
  'clientes_checkin_premios': kGrupoMarketing,
  'clientes_checkin_regras': kGrupoMarketing,
  'clientes_receita_do_dia': kGrupoMarketing,
  'clientes_restaurante_do_dia': kGrupoMarketing,
  'clientes_personalizacao': kGrupoMarketing,
  'clientes_pesquisas_sem_resultado': kGrupoMarketing,
  'clientes_lupa_sugestoes': kGrupoMarketing,
  'clientes_filtros_de_descoberta': kGrupoMarketing,
  'clientes_descobrir': kGrupoMarketing,
  'clientes_faixas_da_home': kGrupoMarketing,
  'clientes_notificacoes_preferencias': kGrupoMarketing,
  'clientes_presentes_cartoes_presente': kGrupoMarketing,
  'clientes_inicio_vivo': kGrupoMarketing,
  'clientes_pedidos_grupo': kGrupoPedidos,
  'clientes_avaliacoes_lojas_moderacao': kGrupoLojas,
  // Parceiros → Marketing, Pessoas e Robôs.
  'parceiros_cartao_fidelidade': kGrupoMarketing,
  'parceiros_relatorio_semanal': kGrupoMarketing,
  'parceiros_papeis_e_candidaturas': kGrupoPessoas,
  'robo-a3': kGrupoRobos,
  'farmacias_robo_glovo': kGrupoRobos,
  'parceiros_robo_glovo_restaurantes': kGrupoRobos,
  'pedidos_receita': kGrupoPedidos,
  'farmacias_pedidos_especiais': kGrupoPedidos,
  // Sistema → outras tarefas.
  'sistema_promocoes': kGrupoMarketing,
  'sistema_pedidos_agendados': kGrupoPedidos,
  'sistema_estafetas_fila': kGrupoPessoas,
  'sistema_revisoes_suspensao': kGrupoPessoas,
  'sistema_robo_documentos': kGrupoRobos,
};

/// Título, frase e ícone de cada grupo (PT-BR, para o Danilo).
const Map<String, (String, String, IconData)> _rotuloGrupo = {
  kGrupoHoje: (
    'Hoje',
    'Os 5 números do dia e o que pede atenção agora.',
    Icons.today
  ),
  kGrupoPedidos: (
    'Pedidos',
    'Entregas, marcações, limpezas, reservas e cancelamentos.',
    Icons.receipt_long
  ),
  kGrupoPessoas: (
    'Pessoas',
    'Clientes, entregadores, profissionais, suporte e reclamações.',
    Icons.people_alt_outlined
  ),
  kGrupoLojas: (
    'Lojas',
    'Parceiros, catálogo, farmácias, barbearias e mesas.',
    Icons.storefront
  ),
  kGrupoDinheiro: (
    'Dinheiro',
    'Acertos, extratos, pagamentos, tokens e carteiras.',
    Icons.account_balance_wallet_outlined
  ),
  kGrupoMarketing: (
    'Marketing',
    'Promoções, check-in, notificações, home e convites.',
    Icons.campaign_outlined
  ),
  kGrupoRobos: (
    'Robôs',
    'Hermes, assistentes, robôs da Glovo e propostas de IA.',
    Icons.smart_toy_outlined
  ),
  kGrupoDefinicoes: (
    'Definições',
    'Configurações, saúde do sistema, despacho e conformidade.',
    Icons.settings_outlined
  ),
};

/// Grupo de tarefa de [item], que mora na secção [secaoId] do registo.
String grupoTarefaDe(String secaoId, String itemId) =>
    kGrupoDoItemTarefas[itemId] ?? _grupoDaSecao[secaoId] ?? kGrupoDefinicoes;

/// O item "Hoje" com os 5 números do dia (abre [AdminHojeScreen]).
AdminMenuItem adminItemHojeNumeros() => AdminMenuItem(
      id: kItemHojeNumeros,
      title: 'Hoje — os 5 números do dia',
      subtitle:
          'Pedidos de hoje, em curso, atrasados, entregues e receita do Bora (hora de Lisboa, sem demonstração)',
      icon: Icons.today,
      color: AppColors.primary,
      builder: () => const AdminHojeScreen(),
      keywords: const ['hoje', 'numeros', 'dia', 'resumo', 'receita', 'pedidos'],
      badge: 'novo',
    );

/// As [secoes] do registo, arrumadas por tarefa: 8 grupos vivos pela ordem de
/// [kGruposTarefas] e, no fim, as secções arquivadas como estavam (o arquivo
/// do Bora Motorista, fechado, passa a arquivado). Grupo sem itens não aparece.
List<AdminMenuSection> adminMenuPorTarefas(List<AdminMenuSection> secoes) {
  final itens = <String, List<AdminMenuItem>>{
    for (final g in kGruposTarefas) g: <AdminMenuItem>[],
  };
  itens[kGrupoHoje]!.add(adminItemHojeNumeros());
  final arquivadas = <AdminMenuSection>[];
  for (final s in secoes) {
    if (s.archived || s.id == 'tvde') {
      arquivadas.add(AdminMenuSection(
        id: s.id,
        title: s.title,
        subtitle: s.subtitle,
        icon: s.icon,
        color: s.color,
        items: s.items,
        archived: true,
      ));
      continue;
    }
    for (final i in s.items) {
      itens[grupoTarefaDe(s.id, i.id)]!.add(i);
    }
  }
  return [
    for (final g in kGruposTarefas)
      if (itens[g]!.isNotEmpty)
        AdminMenuSection(
          id: 'tarefa_$g',
          title: _rotuloGrupo[g]!.$1,
          subtitle: _rotuloGrupo[g]!.$2,
          icon: _rotuloGrupo[g]!.$3,
          color: g == kGrupoHoje ? AppColors.primary : AppColors.textSecondary,
          items: itens[g]!,
        ),
    ...arquivadas,
  ];
}
