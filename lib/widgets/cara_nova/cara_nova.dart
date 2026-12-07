import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../screens/client/pedido_grupo/pedido_grupo_criar_screen.dart';
import '../../services/interruptores_app.dart';
import '../../utils/promessa_entrega.dart';
import '../promessa_entrega_widgets.dart';

/// CARA NOVA da app do cliente (07/12/2026, desenho aprovado pelo Danilo;
/// missão fecho-tudo-2026-12-07, bloco A).
///
/// É uma TROCA DE PELE, não de lógica: os ecrãs Início, Loja, Carrinho e
/// Acompanhar o pedido continuam a usar os mesmos stores, os mesmos botões
/// nos mesmos sítios e o mesmo caminho do pedido. Só muda o conjunto visual
/// ([BoraTema.caraNovaClaro] / [BoraTema.caraNovaEscuro]) e meia dúzia de
/// peças desenhadas para a cara nova (cabeçalho do Início, faixa da garantia,
/// cartão da loja, hora de chegada do carrinho).
///
/// Regras:
///  · só vale com `feature_cara_nova_cliente` ligado no painel E por cima do
///    visual v2 (`feature_visual_v2`): com o v1 não há cara nova;
///  · claro ou escuro segue o que a pessoa escolheu (o escuro do v2);
///  · o laranja fica SÓ no botão principal de cada ecrã.

/// Pendura a cara nova por cima do ecrã que [builder] desenha.
///
/// O [builder] recebe um `context` já debaixo do tema novo (é por isso que é
/// um builder e não um `child`): é com ele que o ecrã lê `context.tema`.
class CaraNovaCliente extends StatefulWidget {
  const CaraNovaCliente({super.key, required this.builder, this.ligar});

  final WidgetBuilder builder;

  /// Só para testes: fixa o interruptor sem ir ao servidor.
  final bool? ligar;

  @override
  State<CaraNovaCliente> createState() => _CaraNovaClienteState();
}

class _CaraNovaClienteState extends State<CaraNovaCliente> {
  // Primeiro desenho sem piscar: o último valor conhecido do interruptor.
  bool _ligado =
      InterruptoresApp.instance.ligadoAgora(InterruptoresApp.caraNovaCliente);

  @override
  void initState() {
    super.initState();
    if (widget.ligar == null) _confirmar();
  }

  Future<void> _confirmar() async {
    final v =
        await InterruptoresApp.instance.ligado(InterruptoresApp.caraNovaCliente);
    if (mounted && v != _ligado) setState(() => _ligado = v);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final usar = (widget.ligar ?? _ligado) && t.ehV2 && !t.ehCaraNova;
    if (!usar) return Builder(builder: widget.builder);
    final cara = t.escuro ? BoraTema.caraNovaEscuro : BoraTema.caraNovaClaro;
    return Theme(data: temaDados(cara), child: Builder(builder: widget.builder));
  }
}

/// [base] com a letra dos títulos da cara nova (Space Grotesk). Fora da cara
/// nova devolve [base] tal e qual: o ecrã fica como era.
TextStyle comLetraDeTitulo(BuildContext context, TextStyle base) =>
    context.tema.ehCaraNova
        ? base.copyWith(fontFamily: context.tema.letraTitulos)
        : base;

/// "1 €" quando dá euros redondos, senão "1,50 €" (1 token = 0,005 €).
String eurosDaGarantia(int tokens) {
  final centimos = tokens ~/ 2;
  if (tokens.isEven && centimos % 100 == 0) return '${centimos ~/ 100} €';
  return eurosDosTokens(tokens);
}

/// O que a cara nova precisa de saber da garantia de pontualidade (B15).
@immutable
class GarantiaPontualidade {
  const GarantiaPontualidade({
    required this.ligada,
    required this.tokens,
    required this.atrasoMin,
  });

  /// `feature_tempos_justos` E `feature_garantia_pontualidade` ligados.
  final bool ligada;
  final int tokens;
  final int atrasoMin;

  static const desligada =
      GarantiaPontualidade(ligada: false, tokens: 0, atrasoMin: 0);

  /// Lê os dois interruptores e os dois números do painel. Nunca lança.
  static Future<GarantiaPontualidade> ler() async {
    final i = InterruptoresApp.instance;
    final lidos = await Future.wait([
      i.ligado(InterruptoresApp.temposJustos),
      i.ligado(InterruptoresApp.garantiaPontualidade),
    ]);
    if (!lidos.every((v) => v)) return desligada;
    return GarantiaPontualidade(
      ligada: true,
      tokens: await i.inteiro(InterruptoresApp.garantiaTokens),
      atrasoMin: await i.inteiro(InterruptoresApp.garantiaAtrasoMin),
    );
  }
}

typedef LerGarantia = Future<GarantiaPontualidade> Function();

/// Entrega a [builder] a garantia lida (desligada até o servidor responder).
class _ComGarantia extends StatefulWidget {
  const _ComGarantia({required this.builder, this.ler});

  final Widget Function(BuildContext context, GarantiaPontualidade g) builder;
  final LerGarantia? ler;

  @override
  State<_ComGarantia> createState() => _ComGarantiaState();
}

class _ComGarantiaState extends State<_ComGarantia> {
  GarantiaPontualidade _g = GarantiaPontualidade.desligada;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final g = await (widget.ler ?? GarantiaPontualidade.ler)();
    if (mounted) setState(() => _g = g);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _g);
}

// ─── Início ────────────────────────────────────────────────────────────────

/// O cabeçalho verde do Início na cara nova: "Entregar em <morada> ▾", a
/// saudação, o tempo na Guarda (quando a página viva o tem) e a pesquisa.
/// Os botões são os de sempre (idioma, sino, mudar modo), no mesmo sítio: em
/// cima, à direita.
class CabecalhoInicioCaraNova extends StatelessWidget {
  const CabecalhoInicioCaraNova({
    super.key,
    required this.morada,
    required this.onMorada,
    required this.saudacao,
    required this.dicaPesquisa,
    required this.onPesquisar,
    this.linhaTempo,
    this.subLinha,
    this.acoes = const [],
  });

  final String morada;
  final VoidCallback onMorada;
  final String saudacao;

  /// "Está frio na Guarda: 6 °C" (página viva com tempo); `null` sem tempo.
  final String? linhaTempo;

  /// Linha pequena por baixo ("Sopas e pratos quentes…" ou "O que precisas
  /// hoje?").
  final String? subLinha;
  final String dicaPesquisa;
  final VoidCallback onPesquisar;
  final List<Widget> acoes;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final topo = MediaQuery.of(context).padding.top;
    final titulo = TextStyle(
      fontFamily: t.letraTitulos,
      fontSize: 28,
      height: 1.12,
      fontWeight: FontWeight.w700,
      color: t.sobreBarraTopo,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Container(
        key: const Key('cara_nova_cabecalho_inicio'),
        width: double.infinity,
        decoration: BoxDecoration(
          color: t.barraTopo,
          borderRadius:
              BorderRadius.vertical(bottom: Radius.circular(t.raioXxl)),
        ),
        padding: EdgeInsets.fromLTRB(
            Spacing.lg + 4, topo + Spacing.md, Spacing.md, Spacing.xl),
        child: IconTheme(
          data: IconThemeData(color: t.sobreBarraTopo),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: '${'Entregar em'.tr}: $morada',
                      child: InkWell(
                        key: const Key('cara_nova_morada'),
                        onTap: onMorada,
                        borderRadius: BorderRadius.circular(t.raioSm),
                        child: ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Entregar em'.tr.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    letterSpacing: 0.5,
                                    color: t.sobreBarraTopoSuave,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        morada,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: t.sobreBarraTopo,
                                        ),
                                      ),
                                    ),
                                    Icon(Icons.expand_more,
                                        size: 20, color: t.sobreBarraTopo),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ...acoes,
                ],
              ),
              const SizedBox(height: Spacing.md),
              Padding(
                padding: const EdgeInsets.only(right: Spacing.sm),
                child: Text(
                  linhaTempo == null ? saudacao : '$saudacao\n$linhaTempo',
                  key: const Key('cara_nova_saudacao'),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: titulo,
                ),
              ),
              if (subLinha != null) ...[
                const SizedBox(height: Spacing.xs),
                Text(
                  subLinha!,
                  style: TextStyle(
                      fontSize: 14, color: t.sobreBarraTopoSuave, height: 1.3),
                ),
              ],
              const SizedBox(height: Spacing.md),
              Padding(
                padding: const EdgeInsets.only(right: Spacing.sm),
                child: Material(
                  color: t.superficie,
                  borderRadius: BorderRadius.circular(t.raioCampo),
                  child: InkWell(
                    key: const Key('cara_nova_pesquisa'),
                    onTap: onPesquisar,
                    borderRadius: BorderRadius.circular(t.raioCampo),
                    child: SizedBox(
                      height: 50,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Icon(Icons.search, size: 20, color: t.textoSecundario),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              dicaPesquisa,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 15, color: t.textoSuave),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A faixa "Só na Guarda — Chega a horas ou ganhas 1 €" do Início.
///
/// Só aparece com os TEMPOS JUSTOS e a GARANTIA DE PONTUALIDADE (B15) os dois
/// ligados no painel; os números (tokens e minutos) vêm do painel, não se
/// escrevem aqui. Não paga nada: quem dá os tokens é o servidor.
class FaixaGarantiaPontualidade extends StatelessWidget {
  const FaixaGarantiaPontualidade({super.key, this.ler});

  /// Só para testes: a garantia sem ir ao servidor.
  final LerGarantia? ler;

  @override
  Widget build(BuildContext context) {
    return _ComGarantia(
      ler: ler,
      builder: (context, g) {
        if (!g.ligada || g.tokens <= 0) return const SizedBox.shrink();
        final t = context.tema;
        final fundo = t.escuro ? t.superficie2 : t.texto;
        final letra = t.escuro ? t.texto : t.superficie;
        return Container(
          key: const Key('faixa_garantia_pontualidade'),
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: Spacing.lg),
          padding: const EdgeInsets.all(Spacing.lg),
          decoration: BoxDecoration(
            color: fundo,
            borderRadius: BorderRadius.circular(t.raioXl),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: t.marcaSuave,
                  borderRadius: BorderRadius.circular(t.raioPill),
                ),
                child: Text(
                  'Só na Guarda'.tr,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.marcaTexto,
                  ),
                ),
              ),
              const SizedBox(height: Spacing.sm),
              Text(
                'Chega a horas ou ganhas {0}.'
                    .trArgs([eurosDaGarantia(g.tokens)]),
                style: TextStyle(
                  fontFamily: t.letraTitulos,
                  fontSize: 22,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: letra,
                ),
              ),
              const SizedBox(height: Spacing.xs),
              Text(
                'Nas lojas com hora prometida: se o pedido chegar mais de {0} min depois, damos-te {1} tokens.'
                    .trArgs([g.atrasoMin, g.tokens]),
                style: TextStyle(
                    fontSize: 14, height: 1.35, color: letra.withValues(alpha: 0.85)),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─── Loja ──────────────────────────────────────────────────────────────────

/// Uma das três caixinhas do cartão da loja (Nota · Chega · Entrega).
class CaixaMetricaLoja extends StatelessWidget {
  const CaixaMetricaLoja({super.key, required this.rotulo, required this.valor});

  final String rotulo;
  final Widget valor;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: t.superficie2,
        borderRadius: BorderRadius.circular(t.raioMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo,
              style: TextStyle(fontSize: 12, color: t.textoSecundario)),
          const SizedBox(height: 2),
          DefaultTextStyle.merge(
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w700, color: t.texto),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            child: valor,
          ),
        ],
      ),
    );
  }
}

/// "Pedir em grupo com amigos" no cartão da loja (B13). Só aparece com
/// `feature_pedido_grupo` ligado; abre o mesmo ecrã que a faixa do carrinho.
class BotaoPedirEmGrupoLoja extends StatefulWidget {
  const BotaoPedirEmGrupoLoja({
    super.key,
    required this.restaurantId,
    required this.lojaNome,
    this.ligar,
    this.abrir,
  });

  final String restaurantId;
  final String lojaNome;

  /// Só para testes: o interruptor e a navegação a fingir.
  final bool? ligar;
  final void Function(Widget ecra)? abrir;

  @override
  State<BotaoPedirEmGrupoLoja> createState() => _BotaoPedirEmGrupoLojaState();
}

class _BotaoPedirEmGrupoLojaState extends State<BotaoPedirEmGrupoLoja> {
  late bool _ligado = widget.ligar ??
      InterruptoresApp.instance.ligadoAgora(InterruptoresApp.pedidoGrupo);

  @override
  void initState() {
    super.initState();
    if (widget.ligar == null) _confirmar();
  }

  Future<void> _confirmar() async {
    final v = await InterruptoresApp.instance.ligado(InterruptoresApp.pedidoGrupo);
    if (mounted && v != _ligado) setState(() => _ligado = v);
  }

  void _abrir() {
    final ecra = PedidoGrupoCriarScreen(
      restaurantId: widget.restaurantId,
      lojaNome: widget.lojaNome,
    );
    if (widget.abrir != null) return widget.abrir!(ecra);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ecra));
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.sm + 2),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: const Key('cara_nova_pedir_em_grupo'),
          onPressed: _abrir,
          style: OutlinedButton.styleFrom(minimumSize: const Size(88, 44)),
          icon: const Icon(Icons.groups_outlined, size: 20),
          label: Text('Pedir em grupo com amigos'.tr),
        ),
      ),
    );
  }
}

// ─── Carrinho ──────────────────────────────────────────────────────────────

/// O cartão verde "Chega entre as 12:35 e as 12:45" no topo do carrinho.
/// A hora é a promessa da loja (TEMPOS JUSTOS, B15) para a morada do
/// carrinho; sem promessa (interruptor desligado, sem rede) não ocupa espaço.
/// A frase da garantia só aparece com a garantia ligada.
class ChegadaPrometidaCarrinho extends StatelessWidget {
  const ChegadaPrometidaCarrinho({
    super.key,
    required this.restaurantId,
    required this.cliente,
    this.agora,
    this.lerGarantia,
  });

  final String? restaurantId;
  final LatLng? cliente;

  /// Só para testes: fixa o relógio e a garantia.
  final DateTime? agora;
  final LerGarantia? lerGarantia;

  @override
  Widget build(BuildContext context) {
    return PromessaEntregaDaLoja(
      restaurantId: restaurantId,
      cliente: cliente,
      builder: (context, promessa) {
        if (promessa == null) return const SizedBox.shrink();
        final t = context.tema;
        final ja = agora ?? DateTime.now();
        final titulo = textoPromessaDoPedido(
          ja.add(Duration(minutes: promessa.deMin)),
          ja.add(Duration(minutes: promessa.ateMin)),
        );
        return Container(
          key: const Key('cara_nova_chegada_carrinho'),
          width: double.infinity,
          padding: const EdgeInsets.all(Spacing.lg),
          decoration: BoxDecoration(
            color: t.barraTopo,
            borderRadius: BorderRadius.circular(t.raioLg),
          ),
          child: Row(
            children: [
              Icon(Icons.timer_outlined,
                  size: 30, color: t.sobreBarraTopoSuave),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: TextStyle(
                        fontFamily: t.letraTitulos,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: t.sobreBarraTopo,
                      ),
                    ),
                    _ComGarantia(
                      ler: lerGarantia,
                      builder: (context, g) => g.ligada && g.tokens > 0
                          ? Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Prometido. Atraso de mais de {0} min dá tokens.'
                                    .trArgs([g.atrasoMin]),
                                key: const Key('cara_nova_garantia_carrinho'),
                                style: TextStyle(
                                    fontSize: 13,
                                    color: t.sobreBarraTopoSuave),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
