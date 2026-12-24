// Missão vigias-painel-2026-12-23 (bloco 3) — CASOS do vigia (PT-BR): lista por área e prioridade, história e botões
// "Manda consertar", "Ignorar com motivo", "Reabrir". Lê admin_casos_listar; age por admin_caso_acao (fica no auditoria).
// A sentinela antiga (avisos um a um) continua em /admin/sentinela.

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../models/painel_novo_model.dart';
import '../../stores/painel_novo_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';
import '_hermes_widgets.dart';

/// Cores do painel novo: verde Bora, laranja Bora e cinzentos neutros (sem roxos nem azuis do tema por omissão).
/// Urgente a vermelho (semântico), Importante a laranja, Para ver e Sem pressa a cinzento.
Color corDaPrioridade(String p) => switch (p) {
      'P0' => AppColors.error,
      'P1' => AppColors.accent,
      'P2' => AppColors.textSecondary,
      _ => AppColors.textSubtle,
    };

/// O cartão do painel novo: fundo branco, borda cinzenta fina, sem sombra nem contorno preto.
Widget cartaoPainel({Key? key, required Widget child, EdgeInsetsGeometry? margin, Color? cor}) => Card(
      key: key,
      elevation: 0,
      color: cor ?? AppColors.surface,
      margin: margin ?? const EdgeInsets.only(bottom: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.divider)),
      clipBehavior: Clip.antiAlias,
      child: child,
    );

class AdminCasosScreen extends StatefulWidget {
  const AdminCasosScreen({super.key, this.store, this.areaInicial, this.comBarra = true});

  final PainelNovoStore? store;
  final String? areaInicial;

  /// false quando o ecrã vive dentro do painel novo (que já tem a barra de cima).
  final bool comBarra;

  @override
  State<AdminCasosScreen> createState() => _AdminCasosScreenState();
}

class _AdminCasosScreenState extends State<AdminCasosScreen> {
  late final PainelNovoStore _store = widget.store ?? PainelNovoStore();

  @override
  void initState() {
    super.initState();
    _store.carregarCasos(area: widget.areaInicial);
  }

  @override
  void dispose() {
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final corpo = ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final r = _store.casos;
        if (_store.carregando && r == null) return const Center(child: CircularProgressIndicator());
        if (_store.erro != null && r == null) return ListView(padding: const EdgeInsets.all(12), children: [ErroLeitura(humanizeAdminRpcError(_store.erro!))]);
        final casos = r?.casos ?? const <CasoVigia>[];
        return RefreshIndicator(
          onRefresh: () => _store.carregarCasos(manterArea: true),
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
            const Text('Cada caso junta os avisos repetidos do vigia; os urgentes e importantes já têm tarefa com o chefe.', style: TextStyle(fontSize: 12, color: AppColors.textSubtle)),
            const SizedBox(height: 8),
            _totais(r),
            const SizedBox(height: 8),
            _filtros(r),
            const SizedBox(height: 8),
            if (_store.erro != null) ErroLeitura(humanizeAdminRpcError(_store.erro!)),
            if (casos.isEmpty && _store.erro == null)
              const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: Text('Nenhum caso por aqui. Está tudo calmo.', style: TextStyle(color: AppColors.textSubtle)))),
            for (final c in casos) _cartao(c),
            if (r?.lidoEm != null)
              Padding(padding: const EdgeInsets.only(top: 12), child: Text('Lido às ${dataHoraLisboa(r!.lidoEm!.toIso8601String())} (Lisboa)', style: const TextStyle(fontSize: 11, color: AppColors.textSubtle))),
          ]),
        );
      },
    );
    if (!widget.comBarra) return corpo;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: 'Casos do vigia', actions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: () => _store.carregarCasos(manterArea: true)),
      ]),
      body: corpo,
    );
  }

  Widget _totais(CasosResposta? r) {
    final t = r?.totais ?? const {};
    Widget chip(String rotulo, int? n, Color cor) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: cor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
          child: Text('${n ?? 0} $rotulo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cor)),
        );
    return Wrap(spacing: 6, runSpacing: 6, children: [
      chip('abertos', t['abertos'], AppColors.textSecondary),
      chip('urgentes', t['p0'], AppColors.error),
      chip('importantes', t['p1'], AppColors.accent),
      chip('com a Claude', t['com_a_claude'], AppColors.textSecondary),
      chip('à sua espera', t['espera_danilo'], AppColors.accent),
      chip('fechados em 7 d', t['fechados_7d'], AppColors.success),
    ]);
  }

  Widget _filtros(CasosResposta? r) {
    final porArea = r?.porArea ?? const {};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 36,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: const Text('Todas as áreas'), selectedColor: AppColors.primary.withValues(alpha: 0.15), selected: _store.areaCasos == null, onSelected: (_) => _store.carregarCasos(area: null))),
          for (final a in CasoVigia.areas.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(label: Text('${a.value}${porArea[a.key] != null ? ' (${porArea[a.key]})' : ''}'), selectedColor: AppColors.primary.withValues(alpha: 0.15), selected: _store.areaCasos == a.key, onSelected: (_) => _store.carregarCasos(area: a.key)),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 6, children: [
        for (final e in const [('abertos', 'Abertos'), ('com-a-claude', 'Com a Claude'), ('fechado', 'Fechados'), ('ignorado', 'Ignorados'), ('todos', 'Todos')])
          ChoiceChip(label: Text(e.$2), selectedColor: AppColors.primary.withValues(alpha: 0.15), selected: _store.estadoCasos == e.$1, onSelected: (_) => _store.carregarCasos(estado: e.$1, manterArea: true)),
      ]),
    ]);
  }

  Widget _cartao(CasoVigia c) {
    final cor = corDaPrioridade(c.prioridade);
    return cartaoPainel(
      key: ValueKey('caso-${c.id}'),
      cor: c.aberto ? AppColors.surface : AppColors.surface2,
      child: ListTile(
        onTap: () => _abrir(c),
        leading: Container(width: 64, height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: cor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
            child: Text(c.prioridadeTexto, textAlign: TextAlign.center, style: TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 11))),
        title: Text(c.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${c.areaTexto} · ${c.vezes}x · ${c.estadoTexto}${c.esperaDanilo ? ' · à sua espera' : ''} · ${dataHoraLisboa(c.ultimaVez?.toIso8601String())}'
          '${c.chefe != null ? ' · chefe ${c.chefe}' : ''}',
          maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right, size: 18, color: AppColors.textSubtle),
      ),
    );
  }

  Future<void> _abrir(CasoVigia c) async {
    final acao = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CasoSheet(c),
    );
    if (acao == null || !mounted) return;
    String? motivo;
    if (acao == 'ignorar' || acao == 'consertar' || acao == 'fechar') {
      motivo = await _pedirTexto(acao == 'ignorar' ? 'Ignorar com motivo' : (acao == 'fechar' ? 'Fechar o caso' : 'Mandar consertar'),
          acao == 'ignorar' ? 'Motivo (obrigatório, fica no caso)' : 'Nota para quem conserta (opcional)');
      if (motivo == null || (acao == 'ignorar' && motivo.trim().isEmpty) || !mounted) return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await _store.acaoCaso(c.id, acao, motivo: motivo);
      final desp = r['despacho_id'];
      messenger.showSnackBar(SnackBar(content: Text(switch (acao) {
        'consertar' => 'Tarefa criada para ${c.chefe ?? 'o chefe'}${desp != null ? ' (número $desp)' : ''}.',
        'ignorar' => 'Caso ignorado com motivo.',
        'reabrir' => 'Caso reaberto.',
        'fechar' => 'Caso fechado.',
        _ => 'Feito.',
      })));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível: ${humanizeAdminRpcError(e)}')));
    }
  }

  Future<String?> _pedirTexto(String titulo, String rotulo) {
    return showDialog<String>(context: context, builder: (ctx) => _DialogoTexto(titulo: titulo, rotulo: rotulo));
  }
}

class _CasoSheet extends StatelessWidget {
  const _CasoSheet(this.c);
  final CasoVigia c;

  @override
  Widget build(BuildContext context) {
    Widget linha(String r, String? v) => v == null || v.isEmpty
        ? const SizedBox.shrink()
        : Padding(padding: const EdgeInsets.only(bottom: 6), child: RichText(text: TextSpan(style: const TextStyle(fontSize: 13, color: AppColors.textPrimary), children: [
            TextSpan(text: '$r: ', style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: v)])));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (ctx, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Row(children: [
          EtiquetaHermes(c.prioridadeTexto, cor: corDaPrioridade(c.prioridade)),
          const SizedBox(width: 8),
          Expanded(child: Text(c.titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 4),
        Text('Caso #${c.id} · ${c.areaTexto} · ${c.prioridadeTexto}: ${CasoVigia.prioridadesDetalhe[c.prioridade] ?? ''}', style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
        const Divider(height: 20),
        linha('Estado', '${c.estadoTexto}${c.esperaDanilo ? ' (dinheiro: à sua espera)' : ''}'),
        linha('Chefe', c.chefe),
        linha('Vezes', '${c.vezes}${c.pessoasAfetadas > 0 ? ' · ${c.pessoasAfetadas} pessoa(s) afetada(s)' : ''}${c.reabertoVezes > 0 ? ' · reaberto ${c.reabertoVezes}x' : ''}'),
        linha('Primeira vez', dataHoraLisboa(c.primeiraVez?.toIso8601String())),
        linha('Última vez', dataHoraLisboa(c.ultimaVez?.toIso8601String())),
        linha('Tarefa', c.despachoId == null ? null : '#${c.despachoId} (${c.tarefaEstado ?? 'estado desconhecido'})'),
        linha('Causa', c.causa),
        linha('Passos', c.passos),
        linha('Conserto', c.conserto),
        linha('Prova', c.prova),
        linha('Ignorado porque', c.motivoIgnorado),
        if (c.dados.isNotEmpty) linha('Dados', c.dados.entries.map((e) => '${e.key}=${e.value}').take(8).join(' · ')),
        const Divider(height: 20),
        const Text('História', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        if (c.historia.isEmpty) const Text('Sem eventos ligados.', style: TextStyle(fontSize: 12, color: AppColors.textSubtle)),
        for (final h in c.historia)
          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• ${dataHoraLisboa(h['quando'])} — ${h['titulo']}', style: const TextStyle(fontSize: 12))),
        const Divider(height: 24),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (c.aberto) FilledButton.icon(key: const Key('caso-consertar'), onPressed: () => Navigator.pop(ctx, 'consertar'), icon: const Icon(Icons.build_outlined, size: 18), label: const Text('Mandar consertar')),
          if (c.aberto) OutlinedButton.icon(key: const Key('caso-ignorar'), onPressed: () => Navigator.pop(ctx, 'ignorar'), icon: const Icon(Icons.visibility_off_outlined, size: 18), label: const Text('Ignorar com motivo')),
          if (c.aberto) OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'fechar'), icon: const Icon(Icons.check, size: 18), label: const Text('Fechar')),
          if (c.aberto && c.estado != 'em-observacao') TextButton.icon(onPressed: () => Navigator.pop(ctx, 'observar'), icon: const Icon(Icons.remove_red_eye_outlined, size: 18), label: const Text('Em observação')),
          if (!c.aberto) FilledButton.tonalIcon(key: const Key('caso-reabrir'), onPressed: () => Navigator.pop(ctx, 'reabrir'), icon: const Icon(Icons.replay, size: 18), label: const Text('Reabrir')),
        ]),
        const SizedBox(height: 8),
        const Text('Dinheiro (preços, comissões, devoluções) não se mexe daqui: fica à sua espera e a Claude.ai prepara.', style: TextStyle(fontSize: 11, color: AppColors.textSubtle)),
      ]),
    );
  }
}

class _DialogoTexto extends StatefulWidget {
  const _DialogoTexto({required this.titulo, required this.rotulo});
  final String titulo, rotulo;
  @override
  State<_DialogoTexto> createState() => _DialogoTextoState();
}

class _DialogoTextoState extends State<_DialogoTexto> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titulo),
        content: TextField(controller: _c, autofocus: true, maxLines: 3, decoration: InputDecoration(labelText: widget.rotulo)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text('Salvar')),
        ],
      );
}
