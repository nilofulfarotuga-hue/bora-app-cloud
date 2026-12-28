// Missão vigias-painel-2026-12-23 (bloco 3) — PAINEL DE EMPRESA GRANDE (PT-BR), atrás do interruptor
// feature_admin_painel_novo. Aproveita admin_menu_tarefas.dart (os grupos por tarefa) em vez de um terceiro menu:
//  · 6 áreas fixas: Hoje, Pedidos, Pessoas e Lojas, Dinheiro, Robôs, Ajustes (barra lateral no computador, barra em
//    baixo no telemóvel). Marketing entra em Pessoas e Lojas.
// Polimento 24/12 (painel-polir-2026-12-24): "Ajustes" cabe numa linha a 360 px; botão do robô redondo só com ícone;
// verde #16A34A, laranja #F97316 e cinzentos (sem roxos do tema por omissão); gráficos logo a seguir a "Precisa de você",
// barras empilhadas com o total por cima; sem códigos P0/P1 para quem lê; PT-BR.
//  · cada área abre com no máximo 8 entradas; o resto fica em "Ver tudo" e na pesquisa. Nenhum ecrã antigo se perde: sai da
//    frente, continua na pesquisa (teste: todas as entradas do registo continuam a abrir pela pesquisa).
//  · Hoje: 1 Precisa de você (vazio = "Nada precisa de você"), 2 gráficos (pedidos por dia 30 d, receita por semana 12,
//    tempo médio de entrega por semana), 3 pedidos ao vivo com fase e há quanto tempo, 4 entregadores ligados e lojas
//    abertas, 5 dinheiro de hoje e da semana, 6 casos abertos por área.
// Legível a 360 px sem andar para o lado. Hora de Lisboa e sem demonstração vêm do servidor (skill painel-admin-limpo).

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../models/painel_novo_model.dart';
import '../../stores/painel_novo_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/admin/admin_para_que_serve.dart';
import '../../widgets/admin/alerta_livro_reclamacoes_card.dart';
import '../../widgets/admin/encomendas_telefone_aguardar_card.dart';
import '../../widgets/admin/entrega_propria_acoes.dart';
import '../../widgets/admin/robo_conversa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';
import '_hermes_widgets.dart';
import 'admin_casos_screen.dart';
import 'admin_extrato_dono_screen.dart';
import 'admin_live_orders_map_screen.dart';
import 'admin_menu_accordion.dart';
import 'admin_menu_registry.dart';
import 'admin_menu_tarefas.dart';
import 'admin_notifications_inbox_screen.dart';

// ── as 6 áreas ─────────────────────────────────────────────────────────────────────────────────────────────────

const String kAreaHoje = 'hoje';
const String kAreaPedidos = 'pedidos';
const String kAreaPessoasLojas = 'pessoas_lojas';
const String kAreaDinheiro = 'dinheiro';
const String kAreaRobos = 'robos';
const String kAreaDefinicoes = 'definicoes';

const List<(String, String, IconData)> kAreasPainelNovo = [
  (kAreaHoje, 'Hoje', Icons.today),
  (kAreaPedidos, 'Pedidos', Icons.receipt_long),
  (kAreaPessoasLojas, 'Pessoas e Lojas', Icons.storefront),
  (kAreaDinheiro, 'Dinheiro', Icons.account_balance_wallet_outlined),
  (kAreaRobos, 'Robôs', Icons.smart_toy_outlined),
  (kAreaDefinicoes, 'Ajustes', Icons.settings_outlined),
];

/// Grupo de tarefa (admin_menu_tarefas) → área do painel novo. O grupo "hoje" do menu por tarefas vai para Pedidos
/// (o "Hoje" do painel novo é o ecrã de números, não uma lista de entradas).
String areaDoGrupo(String grupo) => switch (grupo) {
      kGrupoHoje => kAreaPedidos,
      kGrupoPedidos => kAreaPedidos,
      kGrupoPessoas || kGrupoLojas || kGrupoMarketing => kAreaPessoasLojas,
      kGrupoDinheiro => kAreaDinheiro,
      kGrupoRobos => kAreaRobos,
      _ => kAreaDefinicoes,
    };

/// Quantas entradas cada área mostra à frente.
const int kEntradasPorArea = 8;

/// As entradas que ficam à frente em cada área (pela ordem). O que não estiver aqui preenche até 8 pela ordem do registo.
const Map<String, List<String>> kDestaquesPainelNovo = {
  kAreaPedidos: ['operacao_pedidos_ao_vivo', 'operacao_pedidos', 'operacao_pedidos_parados', 'operacao_encomendas_telefone', 'operacao_pendencias', 'servicos_agenda_de_marcacoes', 'limpeza_limpezas', 'operacao_cancelamentos'],
  kAreaPessoasLojas: ['entregas_entregadores', 'clientes_clientes', 'parceiros_parceiros', 'entregas_aprovacoes', 'clientes_suporte', 'parceiros_catalogo', 'servicos_barbearias_beleza', 'clientes_enviar_notificacao'],
  kAreaDinheiro: ['dinheiro_dinheiro_e_acertos', 'dinheiro_contas_claras', 'dinheiro_vigia', 'dinheiro_fecho_mensal', 'dinheiro_extratos_pessoas', 'dinheiro_pagamentos_cartoes', 'dinheiro_tokens', 'dinheiro_mais'],
  kAreaRobos: ['robos_casos_do_vigia', 'robos_predio_da_bora', 'robos_central_de_autonomia', 'robos_motores_e_agentes', 'robos_sentinela', 'robos_licoes', 'robos_assistente_ia', 'robos_propostas_ia'],
  kAreaDefinicoes: ['sistema_configuracoes', 'operacao_saude_da_web', 'operacao_vigia_servidor', 'operacao_erros_da_app', 'sistema_auditoria', 'entregas_configuracoes_de_despacho', 'sistema_painel_de_sempre', 'operacao_saude_das_chaves'],
};

/// Todas as entradas do registo (com filhos e arquivadas), arrumadas por área. Puro: o teste prova que nenhuma se perde.
Map<String, List<AdminMenuItem>> painelNovoPorArea(List<AdminMenuSection> secoes) {
  final porArea = <String, List<AdminMenuItem>>{for (final a in kAreasPainelNovo) a.$1: <AdminMenuItem>[]};
  for (final s in secoes) {
    final grupoBase = (s.archived || s.id == 'tvde') ? kGrupoDefinicoes : null;
    for (final i in s.items) {
      final area = areaDoGrupo(grupoBase ?? grupoTarefaDe(s.id, i.id));
      porArea[area]!.add(i);
      for (final f in i.filhos) {
        porArea[area]!.add(f);
      }
    }
  }
  return porArea;
}

/// As (até 8) entradas da frente de uma área, pela ordem dos destaques; o resto vai para "Ver tudo".
List<AdminMenuItem> entradasDaFrente(String area, List<AdminMenuItem> todas) {
  final destaques = kDestaquesPainelNovo[area] ?? const [];
  final frente = <AdminMenuItem>[];
  for (final id in destaques) {
    final i = todas.where((x) => x.id == id).firstOrNull;
    if (i != null && !frente.contains(i)) frente.add(i);
  }
  for (final i in todas) {
    if (frente.length >= kEntradasPorArea) break;
    if (i.archivedReason == null && !frente.contains(i)) frente.add(i);
  }
  return frente.take(kEntradasPorArea).toList();
}

/// Todas as entradas numa lista só (para a pesquisa).
List<AdminMenuItem> painelNovoTodasAsEntradas(List<AdminMenuSection> secoes) =>
    painelNovoPorArea(secoes).values.expand((l) => l).toList();

// ── o ecrã ─────────────────────────────────────────────────────────────────────────────────────────────────────

/// 26/12/2026 (Danilo: "assim que eu abrir o painel tem que estar lá"): os cartões de ação urgente do painel de sempre,
/// que o painel novo tinha deixado de fora. Ficam no topo do Hoje, antes dos números, e somem quando não há nada.
const kCartoesUrgentesPainel = <Widget>[
  EntregasPropriasHojeCard(),
  EncomendasTelefoneAguardarCard(),
  AlertaLivroReclamacoesCard(),
];

class AdminPainelNovoScreen extends StatefulWidget {
  const AdminPainelNovoScreen({super.key, this.store, this.secoes, this.aoVoltarAoPainelDeSempre, this.avisosPorLer = 0, this.urgentes = kCartoesUrgentesPainel});

  final PainelNovoStore? store;

  /// Só para testes (o registo verdadeiro liga ao Supabase nos builders).
  final List<AdminMenuSection>? secoes;
  final VoidCallback? aoVoltarAoPainelDeSempre;
  final int avisosPorLer;

  /// Cartões no topo do Hoje (os testes trocam-nos: os verdadeiros ligam ao Supabase).
  final List<Widget> urgentes;

  @override
  State<AdminPainelNovoScreen> createState() => _AdminPainelNovoScreenState();
}

class _AdminPainelNovoScreenState extends State<AdminPainelNovoScreen> {
  late final PainelNovoStore _store = widget.store ?? PainelNovoStore();
  late final List<AdminMenuSection> _secoes = widget.secoes ?? adminMenuSections();
  late final Map<String, List<AdminMenuItem>> _porArea = painelNovoPorArea(_secoes);
  int _area = 0;

  @override
  void initState() {
    super.initState();
    _store.carregarHoje();
  }

  @override
  void dispose() {
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  void _abrirItem(AdminMenuItem item) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminTelaComProposito(proposito: item.subtitle, child: item.builder())));
  }

  void _pesquisar() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: const BoraScreenAppBar(title: 'Buscar uma tela'),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          AdminMenuAccordion(sections: adminMenuPorTarefas(_secoes), favoritos: const [], onToggleFavorito: (_) {}),
        ]),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final areaId = kAreasPainelNovo[_area].$1;
    final conteudo = areaId == kAreaHoje
        ? HojeNovoView(store: _store, urgentes: widget.urgentes, aoIrParaCasos: () => setState(() => _area = 4))
        : AreaView(
            area: areaId,
            titulo: kAreasPainelNovo[_area].$2,
            todas: _porArea[areaId] ?? const [],
            aoAbrir: _abrirItem,
            extra: areaId == kAreaRobos
                ? _casosEmbutidos()
                : (areaId == kAreaDefinicoes && widget.aoVoltarAoPainelDeSempre != null
                    ? OutlinedButton.icon(key: const Key('painel-voltar-ao-de-sempre'), style: OutlinedButton.styleFrom(foregroundColor: AppColors.textSecondary), onPressed: widget.aoVoltarAoPainelDeSempre, icon: const Icon(Icons.undo, size: 18), label: const Text('Voltar ao painel de sempre (só nesta sessão)'))
                    : null),
            extraTitulo: areaId == kAreaRobos ? 'Casos do vigia' : null,
          );
    final barra = BoraScreenAppBar(
      title: 'Painel · ${kAreasPainelNovo[_area].$2}',
      actions: [
        IconButton(icon: const Icon(Icons.search), tooltip: 'Buscar uma tela (todas as antigas continuam aqui)', onPressed: _pesquisar),
        Badge(
          isLabelVisible: widget.avisosPorLer > 0,
          label: Text('${widget.avisosPorLer}'),
          child: IconButton(icon: const Icon(Icons.notifications_outlined), tooltip: 'Avisos', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminNotificationsInboxScreen()))),
        ),
        IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: _store.carregarHoje),
      ],
    );
    // Redondo e só com o ícone: o botão largo tapava os casos por área a 360 px.
    final fab = FloatingActionButton(
      key: const Key('painel-dono-conversa'),
      tooltip: 'Falar com o painel',
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      onPressed: () => abrirConversaComRobo(context, agente: 'dono-do-painel', nome: 'Dono do Painel', store: _store),
      child: const Icon(Icons.smart_toy_outlined),
    );
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 900) {
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: barra,
          floatingActionButton: fab,
          body: Row(children: [
            NavigationRail(
              key: const Key('painel-barra-lateral'),
              backgroundColor: AppColors.surface,
              indicatorColor: AppColors.primary.withValues(alpha: 0.15),
              selectedIconTheme: const IconThemeData(color: AppColors.primary),
              selectedLabelTextStyle: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 12),
              unselectedLabelTextStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
              selectedIndex: _area,
              onDestinationSelected: (i) => setState(() => _area = i),
              labelType: NavigationRailLabelType.all,
              destinations: [for (final a in kAreasPainelNovo) NavigationRailDestination(icon: Icon(a.$3), label: Text(a.$2))],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: conteudo),
          ]),
        );
      }
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: barra,
        floatingActionButton: fab,
        body: conteudo,
        bottomNavigationBar: NavigationBar(
          key: const Key('painel-barra-baixo'),
          backgroundColor: AppColors.surface,
          indicatorColor: AppColors.primary.withValues(alpha: 0.15),
          height: 64,
          selectedIndex: _area,
          onDestinationSelected: (i) => setState(() => _area = i),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [for (final a in kAreasPainelNovo) NavigationDestination(icon: Icon(a.$3), label: a.$2 == 'Pessoas e Lojas' ? 'Pessoas' : a.$2)],
        ),
      );
    });
  }

  Widget _casosEmbutidos() => SizedBox(height: 420, child: AdminCasosScreen(store: _store, comBarra: false));
}

/// Uma área: até 8 entradas à frente, "Ver tudo" com o resto, mais um extra opcional (ex.: casos em Robôs).
class AreaView extends StatelessWidget {
  const AreaView({super.key, required this.area, required this.titulo, required this.todas, required this.aoAbrir, this.extra, this.extraTitulo});
  final String area, titulo;
  final List<AdminMenuItem> todas;
  final void Function(AdminMenuItem) aoAbrir;
  final Widget? extra;
  final String? extraTitulo;

  @override
  Widget build(BuildContext context) {
    final frente = entradasDaFrente(area, todas);
    final resto = todas.where((i) => !frente.contains(i)).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
      for (final i in frente)
        cartaoPainel(
          key: ValueKey('area-item-${i.id}'),
          child: ListTile(
            leading: CircleAvatar(backgroundColor: i.color.withValues(alpha: 0.12), child: Icon(i.icon, color: i.color, size: 20)),
            title: Text(i.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(i.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.chevron_right, size: 18, color: AppColors.textSubtle),
            onTap: () => aoAbrir(i),
          ),
        ),
      if (resto.isNotEmpty)
        OutlinedButton.icon(
          key: ValueKey('area-ver-tudo-$area'),
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary, side: const BorderSide(color: AppColors.primary)),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _VerTudoScreen(titulo: titulo, itens: todas, aoAbrir: aoAbrir))),
          icon: const Icon(Icons.list_alt_outlined, size: 18),
          label: Text('Ver tudo (${todas.length} telas)'),
        ),
      if (extra != null) ...[const SizedBox(height: 12), if (extraTitulo != null) Text(extraTitulo!, style: const TextStyle(fontWeight: FontWeight.w800)), extra!],
    ]);
  }
}

class _VerTudoScreen extends StatefulWidget {
  const _VerTudoScreen({required this.titulo, required this.itens, required this.aoAbrir});
  final String titulo;
  final List<AdminMenuItem> itens;
  final void Function(AdminMenuItem) aoAbrir;
  @override
  State<_VerTudoScreen> createState() => _VerTudoScreenState();
}

class _VerTudoScreenState extends State<_VerTudoScreen> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final vis = widget.itens.where((i) => i.matches(_q)).toList();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: '${widget.titulo} · tudo'),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        TextField(key: const Key('ver-tudo-busca'), onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(hintText: 'Buscar pelo nome', prefixIcon: Icon(Icons.search), isDense: true, border: OutlineInputBorder())),
        const SizedBox(height: 8),
        for (final i in vis)
          ListTile(
            key: ValueKey('ver-tudo-${i.id}'),
            dense: true,
            leading: Icon(i.icon, color: i.archivedReason == null ? i.color : AppColors.textSubtle, size: 20),
            title: Text(i.title),
            subtitle: Text(i.archivedReason ?? i.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
            onTap: () => widget.aoAbrir(i),
          ),
      ]),
    );
  }
}

// ── HOJE ───────────────────────────────────────────────────────────────────────────────────────────────────────

class HojeNovoView extends StatelessWidget {
  const HojeNovoView({super.key, required this.store, this.aoIrParaCasos, this.urgentes = const []});
  final PainelNovoStore store;
  final VoidCallback? aoIrParaCasos;
  final List<Widget> urgentes;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final h = store.hoje;
        // Uma lista só em todos os estados: os cartões urgentes aparecem mesmo a carregar ou com erro nos números.
        return RefreshIndicator(
          onRefresh: store.carregarHoje,
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
            ...urgentes,
            if (h == null) ...[
              if (store.carregando) const Padding(padding: EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator())),
              if (!store.carregando && store.erro != null) ErroLeitura(humanizeAdminRpcError(store.erro!)),
            ] else ...[
            Text('Hoje${h.rotuloDia.isNotEmpty ? ' · ${h.rotuloDia}' : ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const Text('Horário de Lisboa · sem dados de demonstração · somente leitura', style: TextStyle(fontSize: 12, color: AppColors.textSubtle)),
            if (h.modoReserva)
              const Padding(padding: EdgeInsets.only(top: 6), child: FaixaNaoLigado(detalhe: 'A função admin_painel_hoje ainda não está no servidor: mostro o que o painel de sempre já tem (sem casos nem gráficos de semanas).')),
            const SizedBox(height: 12),
            // 1. Precisa de você
            const _Titulo('1 · Precisa de você'),
            if (h.precisaDeTi.isEmpty)
              cartaoPainel(key: const Key('hoje-nada-precisa'), child: const ListTile(leading: Icon(Icons.check_circle_outline, color: AppColors.success), title: Text('Nada precisa de você')))
            else
              for (final p in h.precisaDeTi)
                cartaoPainel(
                  key: ValueKey('hoje-precisa-${p.chave}'),
                  child: ListTile(
                    leading: CircleAvatar(backgroundColor: AppColors.accent.withValues(alpha: 0.15), child: Text('${p.quantos}', style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w800))),
                    title: Text(p.titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: p.detalhe == null ? null : Text(p.detalhe!, style: const TextStyle(fontSize: 12)),
                    trailing: p.rota == null ? null : const Icon(Icons.chevron_right, size: 18),
                    onTap: p.rota == null ? null : () => Navigator.of(context).pushNamed(p.rota!),
                  ),
                ),
            // 2. Gráficos (logo a seguir ao que precisa de você: é o que o Danilo quer ver primeiro)
            const _Titulo('2 · Gráficos'),
            _Toque(chave: 'hoje-grafico-pedidos', onTap: () => Navigator.of(context).pushNamed('/admin/orders'), child: _GraficoDias(h.pedidosPorDia)),
            _Toque(chave: 'hoje-grafico-receita', onTap: () => _abrirReceita(context), child: _GraficoSemanasSimples(titulo: 'Receita do Bora por semana (12 semanas, €)', pontos: h.receitaPorSemana, unidade: ' €')),
            _Toque(chave: 'hoje-grafico-tempo', onTap: () => Navigator.of(context).pushNamed('/admin/orders'), child: _GraficoSemanasSimples(titulo: 'Tempo médio de entrega por semana (min)', pontos: h.tempoPorSemana, unidade: ' min', linha: true)),
            // 3. Pedidos ao vivo
            _Toque(chave: 'hoje-mapa-ao-vivo', onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminLiveOrdersMapScreen())), child: _Titulo('3 · Pedidos ao vivo (${h.pedidosAoVivo.length})')),
            if (h.pedidosAoVivo.isEmpty)
              const Text('Nenhum pedido em andamento agora.', style: TextStyle(fontSize: 13, color: AppColors.textSubtle))
            else
              for (final p in h.pedidosAoVivo)
                ListTile(
                  key: ValueKey('hoje-pedido-${p.id}'),
                  dense: true,
                  leading: const Icon(Icons.delivery_dining, color: AppColors.primary),
                  title: Text('${p.loja ?? p.tipo ?? 'Pedido'} · ${p.faseTexto}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('há ${p.minutos} min${p.estafeta != null ? ' · ${p.estafeta}' : ''} · ${p.id.length > 8 ? p.id.substring(0, 8) : p.id}', style: const TextStyle(fontSize: 12)),
                  onTap: () => Navigator.of(context).pushNamed('/admin/orders/${p.id}'),
                ),
            // 4. Entregadores ligados e lojas abertas
            const _Titulo('4 · Agora'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _Numero('Entregadores ligados', '${h.estafetasLigados}', 'sinal nos últimos 5 min', onTap: () => Navigator.of(context).pushNamed('/admin/drivers')),
              _Numero('Lojas abertas', '${h.lojasAbertas}', 'de ${h.lojasParceiras} parceiras', onTap: () => Navigator.of(context).pushNamed('/admin/parceiros')),
            ]),
            // 5. Dinheiro
            const _Titulo('5 · Dinheiro do Bora'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _Numero('Hoje', eurosDeCents(h.receitaHojeCents), 'receita do Bora', onTap: () => _abrirReceita(context)),
              _Numero('Esta semana', eurosDeCents(h.receitaSemanaCents), h.rotuloSemana.isEmpty ? 'segunda a domingo' : h.rotuloSemana, onTap: () => _abrirReceita(context)),
            ]),
            // 6. Casos por área
            _Titulo('6 · Casos abertos por área (${h.casosAbertos})'),
            if (h.casosPorArea.isEmpty)
              const Text('Nenhum caso aberto.', style: TextStyle(fontSize: 13, color: AppColors.textSubtle))
            else
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in h.casosPorArea.entries)
                  ActionChip(key: ValueKey('hoje-caso-area-${e.key}'), backgroundColor: AppColors.surface, side: const BorderSide(color: AppColors.divider), label: Text('${CasoVigia.areas[e.key] ?? e.key}: ${e.value}'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminCasosScreen(areaInicial: e.key)))),
              ]),
            if (h.lidoEm != null) Text('Lido às ${dataHoraLisboa(h.lidoEm!.toIso8601String())} (Lisboa)', style: const TextStyle(fontSize: 11, color: AppColors.textSubtle)),
            ],
          ]),
        );
      },
    );
  }
}

/// Dinheiro do Bora → "Contas claras". (AdminReceitasScreen é a Receita do Dia, de cozinha.)
void _abrirReceita(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminExtratoDonoScreen()));

/// 27/12/2026 (Danilo: "tudo clicável"): torna um bloco tocável sem mudar o desenho.
class _Toque extends StatelessWidget {
  const _Toque({required this.chave, required this.onTap, required this.child});
  final String chave;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(key: Key(chave), behavior: HitTestBehavior.opaque, onTap: onTap, child: IgnorePointer(child: child)),
      );
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.t);
  final String t;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)));
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor, this.nota, {required this.onTap});
  final String rotulo, valor, nota;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => _Toque(chave: 'hoje-numero-$rotulo', onTap: onTap, child: Container(
        width: 160,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.divider)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rotulo, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text(valor, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(nota, style: const TextStyle(fontSize: 10, color: AppColors.textSubtle)),
        ]),
      ));
}

/// Pedidos por dia (30 dias): uma barra por dia, entregues a verde e cancelados a cinzento empilhados, com o total
/// escrito por cima (a 360 px só de 5 em 5 dias e no último, para os números não se pisarem).
class _GraficoDias extends StatelessWidget {
  const _GraficoDias(this.pontos);
  final List<PontoDia> pontos;
  @override
  Widget build(BuildContext context) {
    if (pontos.isEmpty) return const SizedBox.shrink();
    final totais = [for (final p in pontos) p.entregues + p.cancelados];
    final maxY = totais.fold<int>(0, (a, b) => a > b ? a : b).toDouble();
    final totalEntregues = pontos.fold<int>(0, (a, p) => a + p.entregues);
    final totalCancelados = pontos.fold<int>(0, (a, p) => a + p.cancelados);
    return LayoutBuilder(builder: (context, c) {
      final todos = c.maxWidth >= 700 || pontos.length <= 14;
      bool mostraTotal(int i) => totais[i] > 0 && (todos || i % 5 == 0 || i == pontos.length - 1);
      return cartaoPainel(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Pedidos por dia (30 dias)', style: TextStyle(fontWeight: FontWeight.w700)),
            Text('$totalEntregues entregues · $totalCancelados cancelados', style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
            const SizedBox(height: 8),
            SizedBox(
              height: 150,
              child: BarChart(BarChartData(
                minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.3,
                gridData: FlGridData(show: true, drawVerticalLine: false, horizontalInterval: maxY <= 5 ? 1 : (maxY / 4).ceilToDouble(), getDrawingHorizontalLine: (_) => const FlLine(color: AppColors.divider, strokeWidth: 1)),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(
                  enabled: true,
                  handleBuiltInTouches: false,
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => Colors.transparent,
                    tooltipPadding: EdgeInsets.zero,
                    tooltipMargin: 2,
                    getTooltipItem: (g, gi, r, ri) => BarTooltipItem('${totais[g.x]}', const TextStyle(color: AppColors.textSecondary, fontSize: 9, fontWeight: FontWeight.w700)),
                  ),
                ),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 18, interval: 1, getTitlesWidget: (v, m) {
                    final i = v.toInt();
                    if (v != v.roundToDouble() || i < 0 || i >= pontos.length || i % 5 != 0) return const SizedBox.shrink();
                    final d = pontos[i].rotulo;
                    return Text(d.length >= 10 ? '${d.substring(8, 10)}/${d.substring(5, 7)}' : d, style: const TextStyle(fontSize: 9, color: AppColors.textSubtle));
                  })),
                ),
                barGroups: [
                  for (var i = 0; i < pontos.length; i++)
                    BarChartGroupData(x: i, showingTooltipIndicators: mostraTotal(i) ? const [0] : const [], barRods: [
                      BarChartRodData(
                        toY: totais[i].toDouble(),
                        width: todos ? 10 : 6,
                        borderRadius: BorderRadius.circular(2),
                        rodStackItems: [
                          BarChartRodStackItem(0, pontos[i].entregues.toDouble(), AppColors.primary),
                          BarChartRodStackItem(pontos[i].entregues.toDouble(), totais[i].toDouble(), AppColors.textSubtle),
                        ],
                      ),
                    ]),
                ],
              )),
            ),
            const Row(children: [
              Icon(Icons.square, size: 10, color: AppColors.primary), Text(' entregues  ', style: TextStyle(fontSize: 10)),
              Icon(Icons.square, size: 10, color: AppColors.textSubtle), Text(' cancelados', style: TextStyle(fontSize: 10)),
            ]),
          ]),
        ),
      );
    });
  }
}

class _GraficoSemanasSimples extends StatelessWidget {
  const _GraficoSemanasSimples({required this.titulo, required this.pontos, required this.unidade, this.linha = false});
  final String titulo, unidade;
  final List<PontoSemana> pontos;
  final bool linha;
  @override
  Widget build(BuildContext context) {
    if (pontos.isEmpty) return const SizedBox.shrink();
    final maxY = pontos.fold<double>(0, (a, p) => a > p.valor ? a : p.valor);
    final titulos = FlTitlesData(
      leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 18, interval: 1, getTitlesWidget: (v, m) {
        final i = v.toInt();
        if (v != v.roundToDouble() || i < 0 || i >= pontos.length || (pontos.length > 6 && i % 2 == 1)) return const SizedBox.shrink();
        return Text(pontos[i].rotulo, style: const TextStyle(fontSize: 9, color: AppColors.textSubtle));
      })),
    );
    final grelha = FlGridData(show: true, drawVerticalLine: false, horizontalInterval: maxY <= 0 ? 1 : maxY / 4, getDrawingHorizontalLine: (_) => const FlLine(color: AppColors.divider, strokeWidth: 1));
    String valorTexto(double v) => unidade.trim() == '€' ? '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2).replaceAll('.', ',')} €' : '${v.toStringAsFixed(0)}$unidade';
    return cartaoPainel(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(
            height: 130,
            child: linha
                ? LineChart(LineChartData(
                    minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.3, gridData: grelha, borderData: FlBorderData(show: false), titlesData: titulos,
                    lineTouchData: LineTouchData(touchTooltipData: LineTouchTooltipData(getTooltipColor: (_) => AppColors.textPrimary, getTooltipItems: (s) => [for (final p in s) LineTooltipItem(valorTexto(p.y), const TextStyle(color: Colors.white, fontSize: 11))])),
                    // Semana sem entregas: sem ponto nem linha (uma linha a zero seria falsa).
                    lineBarsData: [LineChartBarData(spots: [for (var i = 0; i < pontos.length; i++) pontos[i].semDados || pontos[i].valor <= 0 ? FlSpot.nullSpot : FlSpot(i.toDouble(), pontos[i].valor)], isCurved: true, preventCurveOverShooting: true, color: AppColors.accent, barWidth: 2.5, dotData: const FlDotData(show: true), belowBarData: BarAreaData(show: true, color: AppColors.accent.withValues(alpha: 0.10)))],
                  ))
                : BarChart(BarChartData(
                    minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.3, gridData: grelha, borderData: FlBorderData(show: false), titlesData: titulos,
                    barTouchData: BarTouchData(enabled: true, handleBuiltInTouches: false, touchTooltipData: BarTouchTooltipData(getTooltipColor: (_) => Colors.transparent, tooltipPadding: EdgeInsets.zero, tooltipMargin: 2, getTooltipItem: (g, gi, r, ri) => BarTooltipItem(valorTexto(r.toY), const TextStyle(color: AppColors.textSecondary, fontSize: 9, fontWeight: FontWeight.w700)))),
                    barGroups: [for (var i = 0; i < pontos.length; i++) BarChartGroupData(x: i, showingTooltipIndicators: pontos[i].valor > 0 && (pontos.length <= 6 || i % 2 == 1) ? const [0] : const [], barRods: [BarChartRodData(toY: pontos[i].valor, color: AppColors.primary, width: 12, borderRadius: BorderRadius.circular(3))])],
                  )),
          ),
        ]),
      ),
    );
  }
}
