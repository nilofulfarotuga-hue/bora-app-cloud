import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/metas_semana_model.dart';
import '../../models/resumo_ganhos_estafeta.dart';
import '../../screens/driver/agenda_estafeta_screen.dart'
    show BotaoAgendaEstafeta;
import '../../screens/driver/caminho_casa_screen.dart' show BotaoCaminhoCasa;
import '../../screens/driver/mapa_procura_estafeta_screen.dart'
    show BotaoMapaProcuraEstafeta;
import '../../screens/driver/pedidos_a_espera_screen.dart'
    show BotaoPedidosAEspera;
import '../../screens/ganhos_screen.dart';
import '../../services/interruptores_app.dart';
import '../../services/metas_semana_service.dart';
import '../barra_falta_conta.dart';
import 'metas_semana_barra.dart';

/// Lê `meus_ganhos_semana`. Trocável nos testes.
typedef LerGanhosSemana = Future<Object?> Function();

Future<Object?> _lerGanhosDoServidor() async {
  // `Supabase.instance` rebenta sem arranque (teste de widget): fica no try
  // de quem chama, tal como a chamada.
  final sb = Supabase.instance.client;
  if (sb.auth.currentUser == null) return null;
  return sb.rpc('meus_ganhos_semana');
}

/// topo-estafeta-uber (08/12/2026) — o topo do mapa do estafeta, ao jeito da
/// Uber Driver (fotos do Danilo de 08/12 17:15).
///
/// FECHADO (sempre que o ecrã abre): uma pastilha pequena ao centro com o
/// ganho de hoje e uma setinha ("€0,00 ▾"), a tira fina das metas da semana
/// por baixo e, só quando falta algo à conta, a barra vermelha. O mapa fica
/// livre — antes o cartão tapava dois terços do ecrã.
///
/// ABERTO (toque na pastilha): um cartão por cima do mapa com páginas que se
/// passam para o lado — Hoje, Metas da semana, Última entrega — e os quatro
/// atalhos numa grelha 2x2. Fecha com a setinha, tocando fora ou arrastando
/// para cima. Quando entra uma oferta, o mapa ocioso sai da árvore e o topo
/// volta fechado.
///
/// Os números vêm das MESMAS funções de antes: `meus_ganhos_semana` (a do
/// cartão "Ganhos de hoje" e do gráfico do ecrã Ganhos), com a mesma cadência
/// de leitura (no máximo uma a cada 30 s), e `metas_semana_meu_progresso`.
/// Não nasce conta nenhuma nova.
class TopoEstafeta extends StatefulWidget {
  const TopoEstafeta({
    super.key,
    this.recarregarQuando,
    this.aoAbrirGanhos,
    this.aoAbrirPedidos,
    this.aoFicarComPedido,
    this.lerGanhos,
    this.metasServico,
    this.metasLigadoParaTeste,
    this.faltaConta,
    this.margemTopo = 6,
    this.reservaDireita = 0,
  });

  /// Largura à direita, na linha da pastilha, que é de outro (o chip dos
  /// tokens). A pastilha fica ao centro e só se desvia se lhe tocasse.
  final double reservaDireita;

  /// Store dos pedidos: quando notifica (uma entrega acabou), relê.
  final Listenable? recarregarQuando;

  /// Separador Ganhos (dentro da barra). Vazio = abre o ecrã Ganhos por cima.
  final VoidCallback? aoAbrirGanhos;

  /// Separador Pedidos (histórico). Vazio = a página "Última entrega" não
  /// leva a lado nenhum.
  final VoidCallback? aoAbrirPedidos;

  /// Depois de "Fico com este" nos pedidos livres.
  final Future<void> Function(String orderId)? aoFicarComPedido;

  final LerGanhosSemana? lerGanhos;
  final MetasSemanaService? metasServico;

  /// Para testes: salta a leitura do interruptor das metas.
  final bool? metasLigadoParaTeste;

  /// A barra "Falta: NIF, IBAN…". null = a de sempre ([BarraFaltaConta]).
  final Widget? faltaConta;

  /// Distância ao topo seguro (alinha a pastilha com o chip dos tokens).
  final double margemTopo;

  /// Onde fica guardado o olho (esconder valores), no aparelho.
  static const String chaveEsconder = 'bora_estafeta.topo_esconder_valores';

  @override
  State<TopoEstafeta> createState() => _TopoEstafetaState();
}

enum _Pagina { hoje, metas, ultima }

class _TopoEstafetaState extends State<TopoEstafeta>
    with WidgetsBindingObserver {
  static const Color _pastilhaCor = Color(0xFF111827);

  ResumoGanhosEstafeta _resumo = const ResumoGanhosEstafeta();
  MetasSemana _metas = const MetasSemana();
  bool _metasLigado = false;
  bool _aberto = false;
  bool _esconder = false;
  int _pagina = 0;
  PageController? _paginas;

  late final MetasSemanaService _metasServico =
      widget.metasServico ?? MetasSemanaService();

  // Cadência igual à do GanhoDeHojeCard (ganhos, 30 s) e da MetasSemanaBarra
  // (metas, 15 s): a store dos pedidos notifica de 3 em 3 s.
  static const Duration _intervaloGanhos = Duration(seconds: 30);
  static const Duration _intervaloMetas = Duration(seconds: 15);
  DateTime? _ganhosLidosEm;
  DateTime? _metasLidasEm;
  Timer? _ganhosMarcados;
  Timer? _metasMarcadas;
  bool _aLerGanhos = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.recarregarQuando?.addListener(_pedirLeituras);
    _lerOlho();
    _lerGanhos();
    _arrancarMetas();
  }

  @override
  void didUpdateWidget(covariant TopoEstafeta old) {
    super.didUpdateWidget(old);
    if (old.recarregarQuando != widget.recarregarQuando) {
      old.recarregarQuando?.removeListener(_pedirLeituras);
      widget.recarregarQuando?.addListener(_pedirLeituras);
    }
  }

  @override
  void dispose() {
    widget.recarregarQuando?.removeListener(_pedirLeituras);
    WidgetsBinding.instance.removeObserver(this);
    _ganhosMarcados?.cancel();
    _metasMarcadas?.cancel();
    _paginas?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _lerGanhos();
      _lerMetas();
    }
  }

  // ── Leituras ─────────────────────────────────────────────────────────────

  void _pedirLeituras() {
    _ganhosMarcados = _comCadencia(
        _ganhosLidosEm, _intervaloGanhos, _ganhosMarcados, _lerGanhos);
    if (_metasLigado) {
      _metasMarcadas = _comCadencia(
          _metasLidasEm, _intervaloMetas, _metasMarcadas, _lerMetas);
    }
  }

  Timer? _comCadencia(DateTime? lidoEm, Duration intervalo, Timer? marcado,
      Future<void> Function() ler) {
    if (lidoEm == null) {
      ler();
      return marcado;
    }
    final passou = DateTime.now().difference(lidoEm);
    if (passou >= intervalo) {
      ler();
      return marcado;
    }
    if (marcado?.isActive ?? false) return marcado;
    return Timer(intervalo - passou, () {
      if (mounted) ler();
    });
  }

  Future<void> _lerGanhos() async {
    if (_aLerGanhos) return;
    _aLerGanhos = true;
    _ganhosLidosEm = DateTime.now();
    _ganhosMarcados?.cancel();
    try {
      final r = await (widget.lerGanhos ?? _lerGanhosDoServidor)();
      final novo = ResumoGanhosEstafeta.daRpc(r);
      if (mounted && novo != null) setState(() => _resumo = novo);
    } catch (e) {
      // Sem rede: fica o último valor (zero seria mentir sobre o dia dele).
      debugPrint('[TopoEstafeta] meus_ganhos_semana: $e');
    } finally {
      _aLerGanhos = false;
    }
  }

  Future<void> _arrancarMetas() async {
    final ligado = widget.metasLigadoParaTeste ??
        await InterruptoresApp.instance.ligado(InterruptoresApp.metasSemana);
    if (!mounted) return;
    _metasLigado = ligado;
    if (ligado) await _lerMetas();
  }

  Future<void> _lerMetas() async {
    if (!_metasLigado) return;
    _metasLidasEm = DateTime.now();
    _metasMarcadas?.cancel();
    final m = await _metasServico.meuProgresso();
    if (mounted) setState(() => _metas = m);
  }

  Future<void> _lerOlho() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getBool(TopoEstafeta.chaveEsconder) ?? false;
      if (mounted && v != _esconder) setState(() => _esconder = v);
    } catch (_) {}
  }

  Future<void> _trocarOlho() async {
    setState(() => _esconder = !_esconder);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(TopoEstafeta.chaveEsconder, _esconder);
    } catch (_) {}
  }

  // ── Abrir e fechar ───────────────────────────────────────────────────────

  List<_Pagina> get _listaPaginas => [
        _Pagina.hoje,
        if (_metasLigado && _metas.mostrar) _Pagina.metas,
        _Pagina.ultima,
      ];

  void _abrir([_Pagina pagina = _Pagina.hoje]) {
    final i = _listaPaginas.indexOf(pagina).clamp(0, _listaPaginas.length - 1);
    _paginas?.dispose();
    _paginas = PageController(viewportFraction: 0.9, initialPage: i);
    setState(() {
      _pagina = i;
      _aberto = true;
    });
  }

  void _fechar() {
    if (!_aberto) return;
    setState(() => _aberto = false);
  }

  void _irPara(VoidCallback? destino, {VoidCallback? senao}) {
    _fechar();
    (destino ?? senao)?.call();
  }

  void _abrirGanhos() => _irPara(widget.aoAbrirGanhos,
      senao: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const GanhosScreen()))
          .then((_) => _lerGanhos()));

  // ── Desenho ──────────────────────────────────────────────────────────────

  String get _valorHoje => _esconder ? '€••,••' : eurosTopo(_resumo.hojeCents);

  @override
  Widget build(BuildContext context) {
    final topo = MediaQuery.of(context).padding.top + widget.margemTopo;
    return Stack(
      children: [
        if (_aberto)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('topo_fundo'),
              behavior: HitTestBehavior.opaque,
              onTap: _fechar,
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.2)),
            ),
          ),
        Positioned(
          top: topo,
          left: 12,
          right: 12,
          child: Column(
            key: const Key('topo_estafeta'),
            mainAxisSize: MainAxisSize.min,
            children: [
              // Ao centro, como na Uber — mas nunca por cima do chip dos
              // tokens (ecrãs estreitos: encosta-se um pouco à esquerda).
              SizedBox(
                height: 40 *
                    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
                child: CustomSingleChildLayout(
                  delegate: _PastilhaAoCentro(widget.reservaDireita *
                      MediaQuery.textScalerOf(context)
                          .scale(1)
                          .clamp(1.0, 2.0)),
                  child: _pastilha(context),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                alignment: Alignment.topCenter,
                child: _aberto ? _cartaoAberto(context) : _fechado(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pastilha(BuildContext context) {
    final t = context.tema;
    return Semantics(
      button: true,
      label: (_aberto
              ? 'Ganhos de hoje: {0}. Toca para fechar.'
              : 'Ganhos de hoje: {0}. Toca para ver mais.')
          .trArgs([_valorHoje]),
      excludeSemantics: true,
      child: Material(
        color: _pastilhaCor,
        shape: StadiumBorder(
          side: t.escuro
              ? const BorderSide(color: Color(0x33FFFFFF))
              : BorderSide.none,
        ),
        elevation: 4,
        shadowColor: const Color(0x55000000),
        child: InkWell(
          key: const Key('topo_pastilha'),
          customBorder: const StadiumBorder(),
          onTap: () => _aberto ? _fechar() : _abrir(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 7, 10, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _valorHoje,
                  key: const Key('topo_valor_hoje'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  _aberto ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                  key: Key(_aberto ? 'topo_seta_cima' : 'topo_seta_baixo'),
                  color: Colors.white,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Fechado: a tira fina das metas e, se faltar algo à conta, a barra.
  Widget _fechado(BuildContext context) {
    return Column(
      key: const Key('topo_fechado'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_metasLigado && _metas.mostrar)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: _TiraMetas(
                  metas: _metas,
                  esconder: _esconder,
                  aoTocar: () => _abrir(_Pagina.metas),
                ),
              ),
            ),
          ),
        widget.faltaConta ??
            const BarraFaltaConta(margem: EdgeInsets.only(top: 6)),
      ],
    );
  }

  Widget _cartaoAberto(BuildContext context) {
    final t = context.tema;
    final paginas = _listaPaginas;
    final escala = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final alturaPaginas = 162.0 * escala;
    final media = MediaQuery.of(context);
    final maxAltura =
        media.size.height - media.padding.top - widget.margemTopo - 140;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GestureDetector(
        // Arrastar para cima fecha (como a Uber).
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -250) _fechar();
        },
        child: Material(
          key: const Key('topo_cartao_aberto'),
          color: t.superficie,
          elevation: 8,
          shadowColor: const Color(0x55000000),
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints:
                BoxConstraints(maxHeight: maxAltura < 260 ? 260 : maxAltura),
            // O cabeçalho fica fora da parte que rola: arrastá-lo para cima
            // fecha sempre, mesmo num ecrã pequeno onde o resto rola.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Os teus ganhos'.tr,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: t.texto)),
                      ),
                      IconButton(
                        key: const Key('topo_olho'),
                        tooltip: _esconder
                            ? 'Mostrar valores'.tr
                            : 'Esconder valores'.tr,
                        onPressed: _trocarOlho,
                        icon: Icon(
                          _esconder
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: t.textoSecundario,
                        ),
                      ),
                      IconButton(
                        key: const Key('topo_fechar'),
                        tooltip: 'Fechar'.tr,
                        onPressed: _fechar,
                        icon: Icon(Icons.keyboard_arrow_up,
                            color: t.textoSecundario),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: alturaPaginas,
                          child: PageView.builder(
                            key: const Key('topo_paginas'),
                            controller: _paginas,
                            padEnds: false,
                            itemCount: paginas.length,
                            onPageChanged: (i) => setState(() => _pagina = i),
                            itemBuilder: (context, i) => Padding(
                              padding: EdgeInsets.only(
                                  left: i == 0 ? 14 : 5,
                                  right: i == paginas.length - 1 ? 14 : 5),
                              child: _paginaWidget(context, paginas[i]),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          key: const Key('topo_pontinhos'),
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < paginas.length; i++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                width: i == _pagina ? 16 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color:
                                      i == _pagina ? t.marca : t.divisorForte,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                          child: LayoutBuilder(builder: (context, c) {
                            // Grelha 2x2. Um atalho desligado no painel desaparece
                            // e os outros sobem (Wrap sem espaçamento: o espaço
                            // vive dentro de cada ladrilho).
                            final metade = (c.maxWidth / 2).floorToDouble();
                            return Wrap(
                              key: const Key('topo_atalhos'),
                              children: [
                                BotaoMapaProcuraEstafeta(largura: metade),
                                BotaoCaminhoCasa(largura: metade),
                                BotaoPedidosAEspera(
                                    largura: metade,
                                    aoFicar: widget.aoFicarComPedido),
                                BotaoAgendaEstafeta(largura: metade),
                              ],
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _paginaWidget(BuildContext context, _Pagina p) {
    switch (p) {
      case _Pagina.hoje:
        return _PaginaTopo(
          key: const Key('topo_pagina_hoje'),
          aoTocar: _abrirGanhos,
          link: 'VER GANHOS DA SEMANA'.tr,
          child: _conteudoHoje(context),
        );
      case _Pagina.metas:
        return _PaginaTopo(
          key: const Key('topo_pagina_metas'),
          aoTocar: _abrirGanhos,
          semPadding: true,
          child: MetasSemanaBarra(
            dados: _metas,
            comCartao: false,
            margem: EdgeInsets.zero,
            esconderValores: _esconder,
          ),
        );
      case _Pagina.ultima:
        final destino = widget.aoAbrirPedidos;
        return _PaginaTopo(
          key: const Key('topo_pagina_ultima'),
          aoTocar: destino == null ? null : () => _irPara(destino),
          link: destino == null ? null : 'VER ATIVIDADE'.tr,
          child: _conteudoUltima(context),
        );
    }
  }

  Widget _conteudoHoje(BuildContext context) {
    final t = context.tema;
    final n = _resumo.entregasHoje;
    final k = _resumo.tokensHoje;
    final entregas = n == 1
        ? '{0} entrega concluída'.trArgs([n])
        : '{0} entregas concluídas'.trArgs([n]);
    final tokens = k == 1 ? '1 token'.tr : '{0} tokens'.trArgs([k]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Rotulo('HOJE'.tr),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            _valorHoje,
            key: const Key('topo_hoje_grande'),
            style: TextStyle(
                fontSize: 36, fontWeight: FontWeight.w900, color: t.marcaTexto),
          ),
        ),
        Text(
          '$entregas · $tokens',
          key: const Key('topo_hoje_resumo'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: t.textoSecundario),
        ),
      ],
    );
  }

  Widget _conteudoUltima(BuildContext context) {
    final t = context.tema;
    final u = _resumo.ultima;
    if (u == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _Rotulo('ÚLTIMA ENTREGA'.tr),
          const SizedBox(height: 10),
          Text('Ainda sem entregas esta semana'.tr,
              key: const Key('topo_ultima_vazia'),
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w700, color: t.texto)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Rotulo('ÚLTIMA ENTREGA'.tr),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            _esconder ? '€••,••' : eurosTopo(u.ganhouCents),
            key: const Key('topo_ultima_valor'),
            style: TextStyle(
                fontSize: 32, fontWeight: FontWeight.w900, color: t.marcaTexto),
          ),
        ),
        Text(
          u.hora.isEmpty ? u.dia : '{0} às {1}'.trArgs([u.dia, u.hora]),
          key: const Key('topo_ultima_quando'),
          style: TextStyle(
              fontSize: 14, fontWeight: FontWeight.w600, color: t.texto),
        ),
        Text(
          u.descricao,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: t.textoSecundario),
        ),
      ],
    );
  }
}

/// Põe a pastilha ao centro da linha; se o centro a levasse para cima da
/// reserva da direita (o chip dos tokens), encosta-a à esquerda dela.
class _PastilhaAoCentro extends SingleChildLayoutDelegate {
  _PastilhaAoCentro(this.reservaDireita);
  final double reservaDireita;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var x = (size.width - childSize.width) / 2;
    final limite = size.width - reservaDireita - childSize.width;
    if (reservaDireita > 0 && x > limite) x = limite;
    if (x < 0) x = 0;
    return Offset(x, (size.height - childSize.height) / 2);
  }

  @override
  bool shouldRelayout(_PastilhaAoCentro old) =>
      old.reservaDireita != reservaDireita;
}

/// Uma página do cartão aberto: fundo claro, tocável inteira, link em baixo.
class _PaginaTopo extends StatelessWidget {
  const _PaginaTopo({
    super.key,
    required this.child,
    this.aoTocar,
    this.link,
    this.semPadding = false,
  });

  final Widget child;
  final VoidCallback? aoTocar;
  final String? link;
  final bool semPadding;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Material(
      color: t.marca.withValues(alpha: t.escuro ? 0.14 : 0.06),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: aoTocar,
        child: Padding(
          padding: semPadding
              ? EdgeInsets.zero
              : const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    maxHeight: double.infinity,
                    child: child,
                  ),
                ),
              ),
              if (link != null)
                Row(
                  children: [
                    Flexible(
                      child: Text(link!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: t.marcaTexto)),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: t.marcaTexto),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rotulo extends StatelessWidget {
  const _Rotulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Text(
        texto,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 1,
          color: context.tema.textoSecundario,
        ),
      );
}

/// A tira fina das metas (uma linha): bandeira, "2/30 entregas", barrinha e
/// o próximo degrau ("+5,00 € aos 15"). Toque abre o cartão nas Metas.
class _TiraMetas extends StatelessWidget {
  const _TiraMetas({
    required this.metas,
    required this.esconder,
    required this.aoTocar,
  });

  final MetasSemana metas;
  final bool esconder;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final m = metas;
    final prox = m.proximo;
    String euros(int c) => esconder ? '+•,•• €' : '+${eurosMeta(c)}';
    final String direita;
    if (prox == null) {
      direita = esconder
          ? 'Metas cumpridas'.tr
          : 'Metas cumpridas · {0}'.trArgs([eurosMeta(m.bonusGanhoCents)]);
    } else if (m.tetoEsgotado) {
      direita = 'Bónus esgotado'.tr;
    } else {
      direita = '{0} aos {1}'.trArgs([euros(prox.bonusCents), prox.entregas]);
    }
    return Material(
      color: t.superficie,
      elevation: 3,
      shadowColor: const Color(0x44000000),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('topo_tira_metas'),
        onTap: aoTocar,
        child: Semantics(
          label: 'Metas da semana: {0} de {1} entregas'
              .trArgs([m.entregas, m.alvoFinal]),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            // Letra grande ou inglês comprido: a frase da direita encolhe com
            // reticências, nunca estoura a linha.
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(Icons.flag_outlined, size: 16, color: t.marcaTexto),
                const SizedBox(width: 6),
                Text(
                  '{0}/{1} entregas'.trArgs([m.entregas, m.alvoFinal]),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: t.texto),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      key: const Key('topo_tira_progresso'),
                      value: m.progresso,
                      minHeight: 6,
                      color: t.marca,
                      backgroundColor: t.marca.withValues(alpha: 0.15),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 3,
                  child: Text(
                    direita,
                    key: const Key('topo_tira_proximo'),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: t.marcaTexto),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
