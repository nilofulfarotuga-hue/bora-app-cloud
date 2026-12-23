// Missão predio-bora-2026-12-23 (bloco 3) — /admin/predio: a empresa vista como um prédio de lado (PT-BR).
//
// Um andar por departamento (10 Direção … 0 Casa das máquinas), salas acesas só com trabalho nas últimas 24 h,
// elevador à esquerda que leva ao andar tocado. Ao tocar numa sala: cargo, chefe, tarefa atual ou última, resultado,
// prova, chumbos do fiscal, custo, substituto e skills, com os botões ligar/desligar, dar tarefa, trocar substituto,
// mandar para estágio e exportar. Vista "Segue um trabalho": o caminho real de uma tarefa pelos andares.
// Cabe em 360 px sem andar para o lado (o elevador tem 44 px; as salas quebram linha).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../config/app_colors.dart';
import '../../models/predio_bora_model.dart';
import '../../stores/predio_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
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
  final _scroll = ScrollController();
  final Map<int, GlobalKey> _chaves = {for (final n in kAndaresNomes.keys) n: GlobalKey()};
  int? _andarNoElevador;

  @override
  void initState() {
    super.initState();
    _store.carregar();
  }

  @override
  void dispose() {
    _scroll.dispose();
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  Future<void> _elevador(int andar) async {
    setState(() => _andarNoElevador = andar);
    final ctx = _chaves[andar]?.currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 450), curve: Curves.easeInOut, alignment: 0.05);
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
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Elevador(andares: p.andares, atual: _andarNoElevador, aoTocar: _elevador),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _store.carregar,
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(8, 10, 10, 24),
                  children: [
                    _Totais(p),
                    if (p.modoReserva)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: FaixaNaoLigado(
                            detalhe: 'A função admin_predio_estado ainda não está no servidor. O prédio está a ser calculado aqui, '
                                'com as mesmas regras; andares e chefes vêm da tabela do painel.'),
                      ),
                    if (_store.erro != null) ErroLeitura(humanizeAdminRpcError(_store.erro!)),
                    const SizedBox(height: 8),
                    for (final a in p.andares) _Andar(key: _chaves[a.andar], andar: a, aoTocarSala: (l) => _abrirSala(l, p)),
                    const SizedBox(height: 6),
                    Text(
                      'Lido às ${dataHoraLisboa(p.lidoEm?.toIso8601String())} (Lisboa). Sala acesa = trabalho nas últimas 24 h; '
                      'verde a piscar = a trabalhar agora (despacho em execução ou corrida aberta). Estar só ligado não acende nada.',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSubtle),
                    ),
                  ],
                ),
              ),
            ),
          ]);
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
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _CaminhoSheet(c),
      );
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
      builder: (ctx) => _DialogoTexto(
        titulo: titulo,
        rotulo: rotulo,
        inicial: inicial,
        linhas: linhas,
        botao: 'Guardar',
        aoGuardar: (t) => Navigator.pop(ctx, t),
      ),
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
      EstadoLugar.acabouHaPouco => AppColors.success,
      EstadoLugar.aEspera => AppColors.warning,
      EstadoLugar.parado => AppColors.accent,
      EstadoLugar.semTrabalho => AppColors.textSubtle,
      EstadoLugar.desligado => AppColors.textSubtle,
      EstadoLugar.semSinal => AppColors.error,
      EstadoLugar.vaga => AppColors.info,
    };

class _Elevador extends StatelessWidget {
  const _Elevador({required this.andares, required this.atual, required this.aoTocar});
  final List<AndarPredio> andares;
  final int? atual;
  final void Function(int) aoTocar;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      color: AppColors.surface2,
      child: Column(children: [
        const Padding(padding: EdgeInsets.only(top: 10, bottom: 4), child: Icon(Icons.elevator_outlined, size: 18, color: AppColors.textSubtle)),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (final a in andares)
                InkWell(
                  key: Key('elevador-${a.andar}'),
                  onTap: () => aoTocar(a.andar),
                  child: Container(
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: atual == a.andar ? AppColors.primary : Colors.transparent,
                      border: Border(bottom: BorderSide(color: AppColors.divider.withValues(alpha: 0.6))),
                    ),
                    child: Text('${a.andar}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: atual == a.andar ? Colors.white : (a.acesa ? AppColors.textPrimary : AppColors.textSubtle),
                        )),
                  ),
                ),
            ],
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
      chip('acesos 24 h', t['acesas_24h'], AppColors.warning),
      chip('sem sinal', t['sem_sinal'], AppColors.error),
      chip('desligados', t['desligados'], AppColors.textSubtle),
      if ((t['vagas'] ?? 0) + (t['em_entrevista'] ?? 0) + (t['em_estagio'] ?? 0) > 0)
        chip('RH: ${t['vagas'] ?? 0} vaga, ${t['em_entrevista'] ?? 0} entrevista, ${t['em_estagio'] ?? 0} estágio', null, AppColors.info),
    ]);
  }
}

class _Andar extends StatelessWidget {
  const _Andar({super.key, required this.andar, required this.aoTocarSala});
  final AndarPredio andar;
  final void Function(LugarPredio) aoTocarSala;

  @override
  Widget build(BuildContext context) {
    final acesa = andar.acesa;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: acesa ? AppColors.surface : AppColors.surface2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: andar.aTrabalhar ? AppColors.primary : AppColors.divider, width: andar.aTrabalhar ? 1.5 : 1),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: acesa ? AppColors.textPrimary : AppColors.divider, borderRadius: BorderRadius.circular(6)),
            child: Text('${andar.andar}', style: TextStyle(color: acesa ? Colors.white : AppColors.textSubtle, fontWeight: FontWeight.w800, fontSize: 12)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(andar.nome, style: TextStyle(fontWeight: FontWeight.w700, color: acesa ? AppColors.textPrimary : AppColors.textSubtle))),
          Icon(acesa ? Icons.lightbulb : Icons.lightbulb_outline, size: 18, color: acesa ? AppColors.warning : AppColors.textSubtle),
        ]),
        const SizedBox(height: 8),
        if (andar.lugares.isEmpty)
          const Text('Andar vazio.', style: TextStyle(fontSize: 12, color: AppColors.textSubtle))
        else
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final l in andar.lugares) _Sala(l, chefe: l == andar.chefe, aoTocar: () => aoTocarSala(l)),
          ]),
      ]),
    );
  }
}

class _Sala extends StatelessWidget {
  const _Sala(this.l, {required this.chefe, required this.aoTocar});
  final LugarPredio l;
  final bool chefe;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final cor = corDoEstado(l.estado);
    final acesa = l.salaAcesa;
    return InkWell(
      key: Key('sala-${l.agente}'),
      borderRadius: BorderRadius.circular(8),
      onTap: aoTocar,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 150),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: acesa ? AppColors.warning.withValues(alpha: 0.10) : AppColors.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: l.estado == EstadoLugar.aTrabalhar ? AppColors.primary : AppColors.divider, width: l.estado == EstadoLugar.aTrabalhar ? 1.5 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _Lampada(cor: cor, pisca: l.estado == EstadoLugar.aTrabalhar),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              l.nome,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: chefe ? FontWeight.w800 : FontWeight.w500,
                  color: acesa ? AppColors.textPrimary : AppColors.textSubtle, fontStyle: l.fase == 'contratado' ? FontStyle.normal : FontStyle.italic),
            ),
          ),
          if (chefe) const Padding(padding: EdgeInsets.only(left: 3), child: Icon(Icons.star_rounded, size: 12, color: AppColors.accent)),
        ]),
      ),
    );
  }
}

/// Luz da sala: verde a piscar só quando está mesmo a trabalhar.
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
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.pisca ? widget.cor.withValues(alpha: 0.4 + 0.6 * _c.value) : widget.cor,
        ),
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
    final podeLigar = l.fonteSinal == 'corridas' && l.fase != 'saiu';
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
          Text('${kAndaresNomes[l.andar] ?? 'Andar ${l.andar}'} · andar ${l.andar} · fase: ${l.fase}', style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
          const Divider(height: 20),
          linha('Cargo', l.papel),
          linha('Chefe', chefe?.nome ?? l.chefe),
          linha('Onde corre', l.computador),
          linha('Último sinal', '${l.ultimoSinalTexto} (${l.fonteSinal})'),
          linha('Substituto', l.substituto ?? 'ninguém'),
          linha('Skills', l.skills.isEmpty ? 'pasta .claude/skills/agentes/${l.agente}/ (ver no repositório)' : l.skills.join(', ')),
          const Divider(height: 20),
          const Text('Trabalho', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (t == null)
            const Text('Sem tarefa no despacho nos últimos 30 dias.', style: TextStyle(fontSize: 13, color: AppColors.textSubtle))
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
            Text('Na fila: ${l.naFila}', style: const TextStyle(fontSize: 12)),
            Text('Custo 7 d: ${euros(l.custo7dEur)}${l.custo7dUsd > 0 ? ' + ${dolares(l.custo7dUsd)}' : ''}', style: const TextStyle(fontSize: 12)),
            if (l.tetoDiaEur != null) Text('Teto/dia: ${euros(l.tetoDiaEur)}', style: const TextStyle(fontSize: 12)),
          ]),
          const Divider(height: 24),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (podeLigar && !l.ligado) FilledButton.icon(onPressed: () => Navigator.pop(ctx, 'ligar'), icon: const Icon(Icons.power_settings_new, size: 18), label: const Text('Ligar')),
            if (podeLigar && l.ligado) OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'desligar'), icon: const Icon(Icons.power_settings_new, size: 18), label: const Text('Desligar')),
            if (l.fonteSinal == 'corridas' && l.fase == 'contratado')
              FilledButton.tonalIcon(onPressed: () => Navigator.pop(ctx, 'tarefa'), icon: const Icon(Icons.assignment_outlined, size: 18), label: const Text('Dar tarefa')),
            OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'substituto'), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('Trocar substituto')),
            if (l.fase == 'contratado' || l.fase == 'entrevista')
              OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'estagio'), icon: const Icon(Icons.school_outlined, size: 18), label: const Text('Mandar para estágio')),
            if (l.fase == 'estagio')
              OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'contratar'), icon: const Icon(Icons.verified_outlined, size: 18), label: const Text('Contratar')),
            if (t != null) TextButton.icon(onPressed: () => Navigator.pop(ctx, 'seguir'), icon: const Icon(Icons.route_outlined, size: 18), label: const Text('Seguir este trabalho')),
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
            const Text('Sem corridas registadas para esta tarefa (as corridas só começaram a ter início a 23/12/2026).',
                style: TextStyle(fontSize: 13, color: AppColors.textSubtle)),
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
              subtitle: Text(
                p['aberta'] == true ? 'a correr' : (p['ok'] == true ? '${p['resultado'] ?? 'feito'}' : 'falhou: ${p['erro'] ?? p['resultado'] ?? ''}'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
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

/// Caixa de texto com o controlador dentro: libertado só quando a caixa sai da árvore (libertá-lo logo a seguir ao
/// showDialog rebentava com "TextEditingController was used after being disposed" durante a animação de fecho).
class _DialogoTexto extends StatefulWidget {
  const _DialogoTexto({required this.titulo, required this.rotulo, required this.botao, required this.aoGuardar,
      this.inicial = '', this.dica, this.linhas = 1, this.numerico = false});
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
