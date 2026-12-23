// Missão vigias-painel-2026-12-23 (bloco 3) — PAINEL DE EMPRESA GRANDE (PT-BR), atrás do interruptor
// feature_admin_painel_novo. Aproveita admin_menu_tarefas.dart (os grupos por tarefa) em vez de um terceiro menu:
//  · 6 áreas fixas: Hoje, Pedidos, Pessoas e Lojas, Dinheiro, Robôs, Definições (barra lateral no computador, barra em
//    baixo no telemóvel). Marketing entra em Pessoas e Lojas.
//  · cada área abre com no máximo 8 entradas; o resto fica em "Ver tudo" e na pesquisa. Nenhum ecrã antigo se perde: sai da
//    frente, continua na pesquisa (teste: todas as entradas do registo continuam a abrir pela pesquisa).
//  · Hoje: 1 Precisa de ti (vazio = "Nada precisa de ti"), 2 pedidos ao vivo com fase e há quanto tempo, 3 estafetas
//    ligados e lojas abertas, 4 dinheiro de hoje e da semana, 5 casos abertos por área, 6 gráficos (pedidos por dia 30 d,
//    receita por semana 12, tempo médio de entrega por semana).
// Legível a 360 px sem andar para o lado. Hora de Lisboa e sem demonstração vêm do servidor (skill painel-admin-limpo).

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../models/painel_novo_model.dart';
import '../../stores/painel_novo_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/admin/admin_para_que_serve.dart';
import '../../widgets/admin/robo_conversa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';
import '_hermes_widgets.dart';
import 'admin_casos_screen.dart';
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
  (kAreaDefinicoes, 'Definições', Icons.settings_outlined),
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

class AdminPainelNovoScreen extends StatefulWidget {
  const AdminPainelNovoScreen({super.key, this.store, this.secoes, this.aoVoltarAoPainelDeSempre, this.avisosPorLer = 0});

  final PainelNovoStore? store;

  /// Só para testes (o registo verdadeiro liga ao Supabase nos builders).
  final List<AdminMenuSection>? secoes;
  final VoidCallback? aoVoltarAoPainelDeSempre;
  final int avisosPorLer;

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
        appBar: const BoraScreenAppBar(title: 'Pesquisar um ecrã'),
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
        ? HojeNovoView(store: _store, aoIrParaCasos: () => setState(() => _area = 4))
        : AreaView(
            area: areaId,
            titulo: kAreasPainelNovo[_area].$2,
            todas: _porArea[areaId] ?? const [],
            aoAbrir: _abrirItem,
            extra: areaId == kAreaRobos
                ? _casosEmbutidos()
                : (areaId == kAreaDefinicoes && widget.aoVoltarAoPainelDeSempre != null
                    ? OutlinedButton.icon(key: const Key('painel-voltar-ao-de-sempre'), onPressed: widget.aoVoltarAoPainelDeSempre, icon: const Icon(Icons.undo, size: 18), label: const Text('Voltar ao painel de sempre (só nesta sessão)'))
                    : null),
            extraTitulo: areaId == kAreaRobos ? 'Casos do vigia' : null,
          );
    final barra = BoraScreenAppBar(
      title: 'Painel · ${kAreasPainelNovo[_area].$2}',
      actions: [
        IconButton(icon: const Icon(Icons.search), tooltip: 'Pesquisar um ecrã (todos os antigos continuam aqui)', onPressed: _pesquisar),
        Badge(
          isLabelVisible: widget.avisosPorLer > 0,
          label: Text('${widget.avisosPorLer}'),
          child: IconButton(icon: const Icon(Icons.notifications_outlined), tooltip: 'Avisos', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminNotificationsInboxScreen()))),
        ),
        IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: _store.carregarHoje),
      ],
    );
    final fab = FloatingActionButton.extended(
      key: const Key('painel-dono-conversa'),
      onPressed: () => abrirConversaComRobo(context, agente: 'dono-do-painel', nome: 'Dono do Painel', store: _store),
      icon: const Icon(Icons.smart_toy_outlined),
      label: const Text('Falar com o painel'),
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
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 88), children: [
      for (final i in frente)
        Card(
          key: ValueKey('area-item-${i.id}'),
          margin: const EdgeInsets.only(bottom: 6),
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
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _VerTudoScreen(titulo: titulo, itens: todas, aoAbrir: aoAbrir))),
          icon: const Icon(Icons.list_alt_outlined, size: 18),
          label: Text('Ver tudo (${todas.length} ecrãs)'),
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
  const HojeNovoView({super.key, required this.store, this.aoIrParaCasos});
  final PainelNovoStore store;
  final VoidCallback? aoIrParaCasos;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final h = store.hoje;
        if (store.carregando && h == null) return const Center(child: CircularProgressIndicator());
        if (store.erro != null && h == null) return ListView(padding: const EdgeInsets.all(12), children: [ErroLeitura(humanizeAdminRpcError(store.erro!))]);
        if (h == null) return const SizedBox.shrink();
        return RefreshIndicator(
          onRefresh: store.carregarHoje,
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 88), children: [
            Text('Hoje${h.rotuloDia.isNotEmpty ? ' · ${h.rotuloDia}' : ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const Text('Hora de Lisboa · sem demonstração · só leitura', style: TextStyle(fontSize: 12, color: AppColors.textSubtle)),
            if (h.modoReserva)
              const Padding(padding: EdgeInsets.only(top: 6), child: FaixaNaoLigado(detalhe: 'A função admin_painel_hoje ainda não está no servidor: mostro o que o painel de sempre já tem (sem casos nem gráficos de semanas).')),
            const SizedBox(height: 12),
            // 1. Precisa de ti
            const _Titulo('1 · Precisa de ti'),
            if (h.precisaDeTi.isEmpty)
              const Card(key: Key('hoje-nada-precisa'), child: ListTile(leading: Icon(Icons.check_circle_outline, color: AppColors.success), title: Text('Nada precisa de ti')))
            else
              for (final p in h.precisaDeTi)
                Card(
                  key: ValueKey('hoje-precisa-${p.chave}'),
                  child: ListTile(
                    leading: CircleAvatar(backgroundColor: AppColors.accent.withValues(alpha: 0.15), child: Text('${p.quantos}', style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w800))),
                    title: Text(p.titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: p.detalhe == null ? null : Text(p.detalhe!, style: const TextStyle(fontSize: 12)),
                    trailing: p.rota == null ? null : const Icon(Icons.chevron_right, size: 18),
                    onTap: p.rota == null ? null : () => Navigator.of(context).pushNamed(p.rota!),
                  ),
                ),
            // 2. Pedidos ao vivo
            _Titulo('2 · Pedidos ao vivo (${h.pedidosAoVivo.length})'),
            if (h.pedidosAoVivo.isEmpty)
              const Text('Nenhum pedido em curso agora.', style: TextStyle(fontSize: 13, color: AppColors.textSubtle))
            else
              for (final p in h.pedidosAoVivo)
                ListTile(
                  key: ValueKey('hoje-pedido-${p.id}'),
                  dense: true,
                  leading: const Icon(Icons.delivery_dining, color: AppColors.primary),
                  title: Text('${p.loja ?? p.tipo ?? 'Pedido'} · ${p.faseTexto}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('há ${p.minutos} min${p.estafeta != null ? ' · ${p.estafeta}' : ''} · ${p.id.length > 8 ? p.id.substring(0, 8) : p.id}', style: const TextStyle(fontSize: 12)),
                  onTap: () => Navigator.of(context).pushNamed('/admin/pedidos'),
                ),
            // 3. Estafetas ligados e lojas abertas
            const _Titulo('3 · Agora'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _Numero('Estafetas ligados', '${h.estafetasLigados}', 'sinal nos últimos 5 min'),
              _Numero('Lojas abertas', '${h.lojasAbertas}', 'de ${h.lojasParceiras} parceiras'),
            ]),
            // 4. Dinheiro
            const _Titulo('4 · Dinheiro do Bora'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _Numero('Hoje', eurosDeCents(h.receitaHojeCents), 'receita do Bora'),
              _Numero('Esta semana', eurosDeCents(h.receitaSemanaCents), h.rotuloSemana.isEmpty ? 'segunda a domingo' : h.rotuloSemana),
            ]),
            // 5. Casos por área
            _Titulo('5 · Casos abertos por área (${h.casosAbertos})'),
            if (h.casosPorArea.isEmpty)
              const Text('Nenhum caso aberto.', style: TextStyle(fontSize: 13, color: AppColors.textSubtle))
            else
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in h.casosPorArea.entries)
                  ActionChip(key: ValueKey('hoje-caso-area-${e.key}'), label: Text('${CasoVigia.areas[e.key] ?? e.key}: ${e.value}'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminCasosScreen(areaInicial: e.key)))),
              ]),
            // 6. Gráficos
            const _Titulo('6 · Gráficos'),
            _GraficoDias(h.pedidosPorDia),
            _GraficoSemanasSimples(titulo: 'Receita do Bora por semana (12 semanas, €)', pontos: h.receitaPorSemana, unidade: ' €'),
            _GraficoSemanasSimples(titulo: 'Tempo médio de entrega por semana (min)', pontos: h.tempoPorSemana, unidade: ' min', linha: true),
            if (h.lidoEm != null) Text('Lido às ${dataHoraLisboa(h.lidoEm!.toIso8601String())} (Lisboa)', style: const TextStyle(fontSize: 11, color: AppColors.textSubtle)),
          ]),
        );
      },
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.t);
  final String t;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)));
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor, this.nota);
  final String rotulo, valor, nota;
  @override
  Widget build(BuildContext context) => Container(
        width: 160,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.divider)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rotulo, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text(valor, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(nota, style: const TextStyle(fontSize: 10, color: AppColors.textSubtle)),
        ]),
      );
}

/// Pedidos por dia (30 dias): entregues a verde, cancelados a laranja.
class _GraficoDias extends StatelessWidget {
  const _GraficoDias(this.pontos);
  final List<PontoDia> pontos;
  @override
  Widget build(BuildContext context) {
    if (pontos.isEmpty) return const SizedBox.shrink();
    final maxY = pontos.fold<int>(0, (a, p) => [a, p.entregues, p.cancelados].reduce((x, y) => x > y ? x : y)).toDouble();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Pedidos por dia (30 dias): entregues e cancelados', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(
            height: 130,
            child: BarChart(BarChartData(
              minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.2, gridData: const FlGridData(show: false), borderData: FlBorderData(show: false),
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
                  BarChartGroupData(x: i, barsSpace: 1, barRods: [
                    BarChartRodData(toY: pontos[i].entregues.toDouble(), color: AppColors.primary, width: 4),
                    BarChartRodData(toY: pontos[i].cancelados.toDouble(), color: AppColors.accent, width: 4),
                  ]),
              ],
            )),
          ),
          const Row(children: [
            Icon(Icons.square, size: 10, color: AppColors.primary), Text(' entregues  ', style: TextStyle(fontSize: 10)),
            Icon(Icons.square, size: 10, color: AppColors.accent), Text(' cancelados', style: TextStyle(fontSize: 10)),
          ]),
        ]),
      ),
    );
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
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(
            height: 120,
            child: linha
                ? LineChart(LineChartData(
                    minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.2, gridData: const FlGridData(show: false), borderData: FlBorderData(show: false), titlesData: titulos,
                    lineBarsData: [LineChartBarData(spots: [for (var i = 0; i < pontos.length; i++) FlSpot(i.toDouble(), pontos[i].valor)], isCurved: true, preventCurveOverShooting: true, color: AppColors.info, barWidth: 2.5, dotData: const FlDotData(show: true))],
                  ))
                : BarChart(BarChartData(
                    minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.2, gridData: const FlGridData(show: false), borderData: FlBorderData(show: false), titlesData: titulos,
                    barGroups: [for (var i = 0; i < pontos.length; i++) BarChartGroupData(x: i, barRods: [BarChartRodData(toY: pontos[i].valor, color: AppColors.primary, width: 10, borderRadius: BorderRadius.circular(3))])],
                  )),
          ),
        ]),
      ),
    );
  }
}
