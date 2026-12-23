// Missão predio-bora-2026-12-23 (bloco 3; mudança do Danilo 23/12 16:13) — /admin/predio (PT-BR).
//
// A cena 3D (robôs que andam, conversam e trabalham à mesa) é a página web/predio/index.html que a Claude.ai entrega
// (three.js), mostrada aqui dentro num iframe e alimentada por postMessage com o jsonb de admin_predio_estado().
// Ao lado (ou por baixo, a 360 px) fica o que é do painel: os totais, a lista da equipa por andar, os trabalhos recentes,
// o separador de contratação, e a ficha de cada lugar com os botões do Danilo: ligar, desligar, dar tarefa,
// trocar substituto, mandar para estágio, contratar, seguir este trabalho. Exportar em CSV. Cabe em 360 px.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../config/app_colors.dart';
import '../../models/predio_bora_model.dart';
import '../../stores/predio_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '../../widgets/predio3d/predio3d.dart';
import '../../widgets/admin/robo_conversa.dart';
import '_admin_rpc_errors.dart';
import '_hermes_widgets.dart';

class AdminPredioScreen extends StatefulWidget {
  const AdminPredioScreen({super.key, this.store});

  /// Só para testes; em produção fica nulo e usa o Supabase.
  final PredioStore? store;

  @override
  State<AdminPredioScreen> createState() => _AdminPredioScreenState();
}

class _AdminPredioScreenState extends State<AdminPredioScreen> {
  late final PredioStore _store = widget.store ?? PredioStore();
  Map<String, Object?>? _dadosCena;
  PredioBora? _ultimoPredio;

  @override
  void initState() {
    super.initState();
    _store.carregar();
  }

  @override
  void dispose() {
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  Map<String, Object?>? _dados(PredioBora p) {
    if (!identical(p, _ultimoPredio)) {
      _ultimoPredio = p;
      _dadosCena = p.paraCena();
    }
    return _dadosCena;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Prédio da Bora',
        actions: [
          IconButton(tooltip: 'Segue um trabalho', icon: const Icon(Icons.route_outlined), onPressed: _seguirTrabalho),
          IconButton(tooltip: 'Exportar (CSV)', icon: const Icon(Icons.download_outlined), onPressed: _exportar),
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _store.carregar),
        ],
      ),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final p = _store.predio;
          if (_store.carregando && p == null) return const Center(child: CircularProgressIndicator());
          if (_store.erro != null && p == null) {
            return ListView(padding: const EdgeInsets.all(12), children: [ErroLeitura(humanizeAdminRpcError(_store.erro!))]);
          }
          if (p == null) return const SizedBox.shrink();
          final cena = Predio3dVista(
            dados: _dados(p),
            aoTocarAgente: (a) {
              final l = p.lugar(a);
              if (l != null) _abrirSala(l, p);
            },
          );
          final painel = _Painel(store: _store, predio: p, aoTocarLugar: (l) => _abrirSala(l, p), aoSeguir: (id) => _seguirTrabalho(id));
          return LayoutBuilder(builder: (context, c) {
            if (c.maxWidth >= 900) {
              return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: cena),
                SizedBox(width: 390, child: painel),
              ]);
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: (c.maxHeight * 0.34).clamp(140.0, 420.0), child: cena),
              Expanded(child: painel),
            ]);
          });
        },
      ),
    );
  }

  // ── ações ────────────────────────────────────────────────────────────────────────────────────────────────────

  Future<void> _exportar() async {
    final p = _store.predio;
    if (p == null) return;
    await Clipboard.setData(ClipboardData(text: predioCsv(p)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('CSV copiado: ${p.lugares.length} lugares. Cole numa folha de cálculo.')));
  }

  Future<void> _seguirTrabalho([int? id]) async {
    final escolhido = id ??
        await showDialog<int>(
          context: context,
          builder: (ctx) => _DialogoTexto(
            titulo: 'Segue um trabalho',
            rotulo: 'Número da tarefa (despacho)',
            dica: 'ex.: 2966',
            numerico: true,
            botao: 'Seguir',
            aoGuardar: (t) => Navigator.pop(ctx, int.tryParse(t.trim())),
          ),
        );
    if (escolhido == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final c = await _store.caminho(escolhido);
      if (!mounted) return;
      await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _CaminhoSheet(c));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(humanizeAdminRpcError(e))));
    }
  }

  Future<void> _abrirSala(LugarPredio l, PredioBora p) async {
    final acao = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SalaSheet(l, chefe: p.lugar(l.chefe ?? '')),
    );
    if (acao == null || !mounted) return;
    switch (acao) {
      case 'ligar':
        await _ligar(l, true);
      case 'desligar':
        await _ligar(l, false);
      case 'tarefa':
        await _darTarefa(l);
      case 'substituto':
        await _trocarSubstituto(l);
      case 'estagio':
        await _mudarFase(l, 'estagio');
      case 'contratar':
        await _mudarFase(l, 'contratado');
      case 'seguir':
        if (l.tarefa != null) await _seguirTrabalho(l.tarefa!.id);
      case 'falar':
        // vigias-painel B4: falar com o robô (responde pelo registo; ordem = tarefa no despacho).
        await abrirConversaComRobo(context, agente: l.agente, nome: l.nome, contexto: contextoDoRobo(l.paraJson()));
    }
  }

  Future<bool> _confirmar(String titulo, String texto) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar')),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<String?> _perguntarTexto(String titulo, String rotulo, {String inicial = '', int linhas = 1}) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _DialogoTexto(titulo: titulo, rotulo: rotulo, inicial: inicial, linhas: linhas, botao: 'Guardar', aoGuardar: (t) => Navigator.pop(ctx, t)),
    );
  }

  Future<void> _correr(Future<void> Function() acao, String feito) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await acao();
      messenger.showSnackBar(SnackBar(content: Text(feito)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível. ${humanizeAdminRpcError(e)}')));
    }
  }

  Future<void> _ligar(LugarPredio l, bool ligado) async {
    final motivo = await _perguntarTexto(ligado ? 'Ligar ${l.nome}' : 'Desligar ${l.nome}', 'Motivo (fica na auditoria)');
    if (motivo == null || motivo.trim().length < 3 || !mounted) return;
    await _correr(() => _store.ligar(l, ligado, motivo.trim()), '${l.nome}: ${ligado ? 'ligado' : 'desligado'}.');
  }

  Future<void> _darTarefa(LugarPredio l) async {
    final titulo = await _perguntarTexto('Dar tarefa a ${l.nome}', 'Título curto');
    if (titulo == null || titulo.trim().isEmpty || !mounted) return;
    final tarefa = await _perguntarTexto('O que é para fazer', 'Tarefa (em palavras simples)', linhas: 4);
    if (tarefa == null || tarefa.trim().isEmpty || !mounted) return;
    await _correr(() async {
      final id = await _store.darTarefa(l, titulo.trim(), tarefa.trim());
      if (id == 0) throw StateError('o despacho não devolveu o número');
    }, 'Tarefa entregue a ${l.nome} (fica no despacho; o Emerson reparte).');
  }

  Future<void> _trocarSubstituto(LugarPredio l) async {
    final s = await _perguntarTexto('Substituto de ${l.nome}', 'Quem fica no lugar quando falta', inicial: l.substituto ?? '');
    if (s == null || !mounted) return;
    await _correr(() => _store.trocarSubstituto(l, s), '${l.nome}: substituto guardado.');
  }

  Future<void> _mudarFase(LugarPredio l, String fase) async {
    final texto = fase == 'estagio'
        ? '${l.nome} passa a estágio: 7 dias em sombra, nada sai para fora, o fiscal confere tudo.'
        : '${l.nome} passa a contratado. A recomendação do contratador está registada?';
    if (!await _confirmar(fase == 'estagio' ? 'Mandar para estágio' : 'Contratar', texto)) return;
    await _correr(() => _store.mudarFase(l, fase), '${l.nome}: fase "$fase".');
  }
}

// ── pedaços ───────────────────────────────────────────────────────────────────────────────────────────────────

Color corDoEstado(EstadoLugar e) => switch (e) {
      EstadoLugar.aTrabalhar => AppColors.primary,
      EstadoLugar.livre => AppColors.info,
      EstadoLugar.parado => AppColors.warning,
      EstadoLugar.semTrabalho => AppColors.textSubtle,
      EstadoLugar.desligado => AppColors.textSubtle,
      EstadoLugar.semSinal => AppColors.error,
      EstadoLugar.vaga => AppColors.accent,
      EstadoLugar.candidato => const Color(0xFFCA8A04),
    };

/// O lado do painel: totais, separadores Equipa / Trabalhos / Contratar.
class _Painel extends StatelessWidget {
  const _Painel({required this.store, required this.predio, required this.aoTocarLugar, required this.aoSeguir});
  final PredioStore store;
  final PredioBora predio;
  final void Function(LugarPredio) aoTocarLugar;
  final void Function(int) aoSeguir;

  @override
  Widget build(BuildContext context) {
    final p = predio;
    return DefaultTabController(
      length: 3,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 4), child: _Totais(p)),
        if (p.modoReserva)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: FaixaNaoLigado(
                detalhe: 'A função admin_predio_estado ainda não está no servidor: a lista está a ser calculada aqui, com as mesmas regras; os robôs do relógio e das Edge ficam sem sinal até ela existir.'),
          ),
        if (store.erro != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ErroLeitura(humanizeAdminRpcError(store.erro!))),
        const TabBar(labelColor: AppColors.textPrimary, tabs: [Tab(text: 'Equipa'), Tab(text: 'Trabalhos'), Tab(text: 'Contratar')]),
        Expanded(
          child: TabBarView(children: [
            _Equipa(p, aoTocar: aoTocarLugar),
            _Trabalhos(p, aoSeguir: aoSeguir),
            _Contratar(p, aoTocar: aoTocarLugar),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Text(
            'Lido às ${dataHoraLisboa(p.lidoEm?.toIso8601String())} (Lisboa). Verde = à mesa, a trabalhar (tarefa a correr ou sinal há menos de 6 min). '
            'Azul = livre, a andar pela sala. Apagado = desligado, de pé. Estar só ligado não acende nada.',
            style: const TextStyle(fontSize: 11, color: AppColors.textSubtle),
          ),
        ),
      ]),
    );
  }
}

class _Totais extends StatelessWidget {
  const _Totais(this.p);
  final PredioBora p;

  @override
  Widget build(BuildContext context) {
    final t = p.totais;
    Widget chip(String rotulo, int? n, Color cor) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: cor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
          child: Text(n == null ? rotulo : '$n $rotulo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cor)),
        );
    return Wrap(spacing: 6, runSpacing: 6, children: [
      chip('lugares', t['lugares'], AppColors.textSecondary),
      chip('a trabalhar', t['a_trabalhar'], AppColors.primary),
      chip('livres', t['livres'], AppColors.info),
      chip('parados', t['parados'], AppColors.warning),
      chip('sem sinal', t['sem_sinal'], AppColors.error),
      chip('desligados', t['desligados'], AppColors.textSubtle),
      if ((t['em_revisao'] ?? 0) > 0) chip('em revisão (14 dias a dormir)', t['em_revisao'], AppColors.error),
      if ((t['a_estudar'] ?? 0) > 0) chip('a estudar', t['a_estudar'], AppColors.info),
      if ((t['vagas'] ?? 0) + (t['em_entrevista'] ?? 0) + (t['em_estagio'] ?? 0) > 0)
        chip('RH: ${t['vagas'] ?? 0} vaga, ${t['em_entrevista'] ?? 0} entrevista, ${t['em_estagio'] ?? 0} estágio', null, AppColors.accent),
    ]);
  }
}

class _Equipa extends StatelessWidget {
  const _Equipa(this.p, {required this.aoTocar});
  final PredioBora p;
  final void Function(LugarPredio) aoTocar;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
      children: [
        for (final a in p.andares)
          ExpansionTile(
            key: PageStorageKey('andar-${a.andar}'),
            initiallyExpanded: a.andar >= 3,
            leading: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: a.acesa ? AppColors.textPrimary : AppColors.divider, borderRadius: BorderRadius.circular(6)),
              child: Text('${a.andar}', style: TextStyle(color: a.acesa ? Colors.white : AppColors.textSubtle, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
            title: Text(a.nome, style: TextStyle(fontWeight: FontWeight.w700, color: a.acesa ? AppColors.textPrimary : AppColors.textSubtle)),
            subtitle: Text('${a.lugares.length} lugares · ${a.lugares.where((l) => l.estado == EstadoLugar.aTrabalhar).length} à mesa', style: const TextStyle(fontSize: 12)),
            children: [for (final l in a.lugares) _LinhaLugar(l, chefe: l == a.chefe, aoTocar: () => aoTocar(l))],
          ),
      ],
    );
  }
}

class _LinhaLugar extends StatelessWidget {
  const _LinhaLugar(this.l, {required this.chefe, required this.aoTocar});
  final LugarPredio l;
  final bool chefe;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: Key('sala-${l.agente}'),
      dense: true,
      onTap: aoTocar,
      leading: _Lampada(cor: corDoEstado(l.estado), pisca: l.estado == EstadoLugar.aTrabalhar),
      title: Row(children: [
        Flexible(
            child: Text(l.nome,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: chefe ? FontWeight.w800 : FontWeight.w600, fontStyle: l.fase == 'contratado' ? FontStyle.normal : FontStyle.italic))),
        if (chefe) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.star_rounded, size: 14, color: AppColors.accent)),
      ]),
      subtitle: Text(
        '${l.estado.rotulo}${l.ultimoSinal != null ? ' · ${l.ultimoSinalTexto}' : (l.notaSinal != null ? ' · ${l.notaSinal}' : '')}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.chevron_right, size: 18, color: AppColors.textSubtle),
    );
  }
}

class _Trabalhos extends StatelessWidget {
  const _Trabalhos(this.p, {required this.aoSeguir});
  final PredioBora p;
  final void Function(int) aoSeguir;

  @override
  Widget build(BuildContext context) {
    final ts = p.trabalhos.isNotEmpty
        ? p.trabalhos
        : [
            for (final l in p.lugares)
              if (l.tarefa != null)
                TrabalhoRecente(id: l.tarefa!.id, titulo: l.tarefa!.titulo, para: l.agente, estado: l.tarefa!.estado, origem: l.tarefa!.origem, criada: l.tarefa!.inicio, fim: l.tarefa!.fim)
          ];
    if (ts.isEmpty) return const Padding(padding: EdgeInsets.all(16), child: Text('Sem trabalhos recentes no despacho.', style: TextStyle(color: AppColors.textSubtle)));
    return ListView(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
      children: [
        for (final t in ts)
          ListTile(
            key: Key('trabalho-${t.id}'),
            dense: true,
            onTap: () => aoSeguir(t.id),
            leading: CircleAvatar(
              radius: 12,
              backgroundColor: t.estado == 'executando'
                  ? AppColors.primary
                  : (t.estado == 'feita' ? AppColors.success : (t.estado == 'falhou' ? AppColors.error : AppColors.textSubtle)),
              child: const Icon(Icons.route_outlined, size: 13, color: Colors.white),
            ),
            title: Text('#${t.id} ${t.titulo ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                '${t.origem ?? '?'} → ${t.para ?? '?'}${t.passos.isNotEmpty ? ' → ${t.passos.join(' → ')}' : ''} · ${t.estado ?? '?'} · ${dataHoraLisboa(t.criada?.toIso8601String())}${t.fiscal != null ? ' · ${t.fiscal}' : ''}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12)),
          ),
      ],
    );
  }
}

class _Contratar extends StatelessWidget {
  const _Contratar(this.p, {required this.aoTocar});
  final PredioBora p;
  final void Function(LugarPredio) aoTocar;

  @override
  Widget build(BuildContext context) {
    final rh = p.lugares.where((l) => l.fase == 'vaga' || l.fase == 'entrevista' || l.fase == 'estagio').toList();
    final parados = p.lugares.where((l) => l.fase == 'contratado' && (l.estado == EstadoLugar.semTrabalho || l.estado == EstadoLugar.parado) && l.ePessoaDoHermes).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 16), children: [
      const Text('Vagas, entrevistas e estágios', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      const Text('O contratador recomenda; a Claude.ai aprova. Toque no lugar para mandar para estágio ou contratar.', style: TextStyle(fontSize: 12, color: AppColors.textSubtle)),
      if (rh.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Sem vagas nem candidatos.', style: TextStyle(color: AppColors.textSubtle))),
      for (final l in rh) _LinhaLugar(l, chefe: false, aoTocar: () => aoTocar(l)),
      const Divider(height: 24),
      const Text('Parados há mais de um dia (candidatos a juntar ou sair)', style: TextStyle(fontWeight: FontWeight.w800)),
      if (parados.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Ninguém parado.', style: TextStyle(color: AppColors.textSubtle))),
      for (final l in parados) _LinhaLugar(l, chefe: false, aoTocar: () => aoTocar(l)),
    ]);
  }
}

/// Luz do lugar: verde a piscar só quando está mesmo à mesa a trabalhar.
class _Lampada extends StatefulWidget {
  const _Lampada({required this.cor, required this.pisca});
  final Color cor;
  final bool pisca;

  @override
  State<_Lampada> createState() => _LampadaState();
}

class _LampadaState extends State<_Lampada> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (widget.pisca) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _Lampada old) {
    super.didUpdateWidget(old);
    if (widget.pisca && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.pisca && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(shape: BoxShape.circle, color: widget.pisca ? widget.cor.withValues(alpha: 0.4 + 0.6 * _c.value) : widget.cor),
      ),
    );
  }
}

class _SalaSheet extends StatelessWidget {
  const _SalaSheet(this.l, {this.chefe});
  final LugarPredio l;
  final LugarPredio? chefe;

  @override
  Widget build(BuildContext context) {
    final t = l.tarefa;
    Widget linha(String r, String? v) => v == null || v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: RichText(
              text: TextSpan(style: const TextStyle(fontSize: 13, color: AppColors.textPrimary), children: [
                TextSpan(text: '$r: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: v),
              ]),
            ),
          );
    final podeLigar = l.ePessoaDoHermes && l.fase != 'saiu';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (ctx, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Row(children: [
            _Lampada(cor: corDoEstado(l.estado), pisca: l.estado == EstadoLugar.aTrabalhar),
            const SizedBox(width: 8),
            Expanded(child: Text(l.nome, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            EtiquetaHermes(l.estado.rotulo, cor: corDoEstado(l.estado)),
          ]),
          const SizedBox(height: 4),
          Text('${kAndaresNomes[l.andar] ?? 'Andar ${l.andar}'} · andar ${l.andar} · ${l.agente} · fase: ${l.fase}', style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
          const Divider(height: 20),
          linha('Na cena', '${l.cenaTexto}${l.motivoDormir != null ? ' · ${l.motivoDormir}' : ''}${l.estudo != null ? ' · a estudar: ${l.estudo!['video'] ?? l.estudo!['motivo'] ?? ''}' : ''}'),
          linha('Cargo', l.papel),
          linha('Chefe', chefe?.nome ?? l.chefe),
          linha('Onde corre', l.computador),
          linha('Horário', l.horario),
          linha('Último sinal', '${l.ultimoSinalTexto} (${l.fonteSinal})${l.notaSinal != null ? ' · ${l.notaSinal}' : ''}'),
          linha('Substituto', l.substituto ?? 'ninguém'),
          linha('Skills', l.skills.isEmpty ? (l.ePessoaDoHermes ? 'pasta .claude/skills/agentes/${l.agente}/ (ver no repositório)' : null) : l.skills.join(', ')),
          const Divider(height: 20),
          const Text('Trabalho', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (t == null)
            Text(l.ePessoaDoHermes ? 'Sem tarefa no despacho nos últimos 30 dias.' : 'Robô automático: não recebe tarefas do despacho.',
                style: const TextStyle(fontSize: 13, color: AppColors.textSubtle))
          else ...[
            linha(t.estado == 'executando' ? 'Tarefa atual' : 'Última tarefa', '#${t.id} ${t.titulo ?? ''} (${t.estado ?? '?'}, de ${t.origem ?? '?'})'),
            linha('Quando', '${dataHoraLisboa(t.inicio?.toIso8601String())} → ${dataHoraLisboa(t.fim?.toIso8601String())}'),
            linha('Resultado', t.resultado),
            linha('Prova', t.prova),
            linha('Fiscal', t.auditada == null ? null : (t.auditada! ? 'aceitou' : 'chumbou: ${t.auditoriaNota ?? ''}')),
          ],
          const SizedBox(height: 6),
          Wrap(spacing: 10, runSpacing: 4, children: [
            Text('Corridas 7 d: ${l.corridas7d}', style: const TextStyle(fontSize: 12)),
            Text('Falhas 7 d: ${l.falhas7d}', style: TextStyle(fontSize: 12, color: l.falhas7d > 0 ? AppColors.error : AppColors.textPrimary)),
            Text('Chumbos do fiscal 7 d: ${l.chumbosFiscal7d}', style: TextStyle(fontSize: 12, color: l.chumbosFiscal7d > 0 ? AppColors.error : AppColors.textPrimary)),
            Text('Sinais 24 h: ${l.sinais24h}', style: const TextStyle(fontSize: 12)),
            Text('Na fila: ${l.naFila}', style: const TextStyle(fontSize: 12)),
            Text('Custo 7 d: ${euros(l.custo7dEur)}${l.custo7dUsd > 0 ? ' + ${dolares(l.custo7dUsd)}' : ''}', style: const TextStyle(fontSize: 12)),
            if (l.tetoDiaEur != null) Text('Teto/dia: ${euros(l.tetoDiaEur)}', style: const TextStyle(fontSize: 12)),
          ]),
          const Divider(height: 24),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (podeLigar && !l.ligado)
              FilledButton.icon(onPressed: () => Navigator.pop(ctx, 'ligar'), icon: const Icon(Icons.power_settings_new, size: 18), label: const Text('Ligar')),
            if (podeLigar && l.ligado)
              OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'desligar'), icon: const Icon(Icons.power_settings_new, size: 18), label: const Text('Desligar')),
            if (l.ePessoaDoHermes && l.fase == 'contratado')
              FilledButton.tonalIcon(onPressed: () => Navigator.pop(ctx, 'tarefa'), icon: const Icon(Icons.assignment_outlined, size: 18), label: const Text('Dar tarefa')),
            OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'substituto'), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('Trocar substituto')),
            if (l.fase == 'contratado' || l.fase == 'entrevista')
              OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'estagio'), icon: const Icon(Icons.school_outlined, size: 18), label: const Text('Mandar para estágio')),
            if (l.fase == 'estagio')
              OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'contratar'), icon: const Icon(Icons.verified_outlined, size: 18), label: const Text('Contratar')),
            if (t != null) TextButton.icon(onPressed: () => Navigator.pop(ctx, 'seguir'), icon: const Icon(Icons.route_outlined, size: 18), label: const Text('Seguir este trabalho')),
            FilledButton.icon(key: const Key('sala-falar'), onPressed: () => Navigator.pop(ctx, 'falar'), icon: const Icon(Icons.chat_bubble_outline, size: 18), label: const Text('Falar com o robô')),
          ]),
          const SizedBox(height: 8),
          const Text('Dinheiro, preços e banir não se mexem aqui: é do Danilo. Contratar de vez é a Claude.ai que aprova, com a recomendação do contratador.',
              style: TextStyle(fontSize: 11, color: AppColors.textSubtle)),
        ],
      ),
    );
  }
}

class _CaminhoSheet extends StatelessWidget {
  const _CaminhoSheet(this.c);
  final CaminhoTrabalho c;

  @override
  Widget build(BuildContext context) {
    final d = c.despacho;
    final estacoes = c.estacoes();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (ctx, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('Trabalho #${d['id']} — ${d['titulo'] ?? ''}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Estado: ${d['estado'] ?? '?'} · criada ${dataHoraLisboa(d['criada'])} · início ${dataHoraLisboa(d['inicio'])} · fim ${dataHoraLisboa(d['fim'])}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
          const SizedBox(height: 12),
          const Text('Caminho pelos andares', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, runSpacing: 4, children: [
            for (var i = 0; i < estacoes.length; i++) ...[
              EtiquetaHermes(estacoes[i], cor: i == 0 ? AppColors.info : (estacoes[i] == 'fiscal' ? AppColors.accent : AppColors.primary)),
              if (i < estacoes.length - 1) const Icon(Icons.arrow_forward, size: 14, color: AppColors.textSubtle),
            ],
          ]),
          const Divider(height: 24),
          if (c.passos.isEmpty)
            const Text('Sem corridas registadas para esta tarefa (as corridas só começaram a ter início a 23/12/2026).', style: TextStyle(fontSize: 13, color: AppColors.textSubtle)),
          for (final p in c.passos)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 12,
                backgroundColor: p['aberta'] == true ? AppColors.primary : (p['ok'] == true ? AppColors.success : AppColors.error),
                child: Text('${p['n'] ?? ''}', style: const TextStyle(fontSize: 11, color: Colors.white)),
              ),
              title: Text('${p['agente']} · ${dataHoraLisboa(p['quando'])}${p['ms'] != null ? ' · ${p['ms']} ms' : ''}'),
              subtitle: Text(p['aberta'] == true ? 'a correr' : (p['ok'] == true ? '${p['resultado'] ?? 'feito'}' : 'falhou: ${p['erro'] ?? p['resultado'] ?? ''}'),
                  maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
          const Divider(height: 24),
          Text('Resultado: ${d['resultado'] ?? '—'}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 6),
          Text('Prova: ${d['prova'] ?? '—'}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 6),
          Text(
            d['auditada'] == null
                ? (d['precisa_auditoria'] == true ? 'Fiscal: ainda não conferiu.' : 'Fiscal: não precisava.')
                : (d['auditada'] == true ? 'Fiscal: aceitou.' : 'Fiscal: chumbou — ${d['auditoria_nota'] ?? ''}'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: d['auditada'] == false ? AppColors.error : AppColors.textPrimary),
          ),
        ],
      ),
    );
  }
}

/// Caixa de texto com o controlador dentro: libertado só quando a caixa sai da árvore.
class _DialogoTexto extends StatefulWidget {
  const _DialogoTexto(
      {required this.titulo, required this.rotulo, required this.botao, required this.aoGuardar, this.inicial = '', this.dica, this.linhas = 1, this.numerico = false});
  final String titulo, rotulo, botao, inicial;
  final String? dica;
  final int linhas;
  final bool numerico;
  final void Function(String texto) aoGuardar;

  @override
  State<_DialogoTexto> createState() => _DialogoTextoState();
}

class _DialogoTextoState extends State<_DialogoTexto> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: TextField(
        controller: _ctrl,
        maxLines: widget.linhas,
        autofocus: true,
        keyboardType: widget.numerico ? TextInputType.number : null,
        decoration: InputDecoration(labelText: widget.rotulo, hintText: widget.dica),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => widget.aoGuardar(_ctrl.text), child: Text(widget.botao)),
      ],
    );
  }
}
