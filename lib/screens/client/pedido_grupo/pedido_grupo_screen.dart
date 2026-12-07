import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../l10n/tr.dart';
import '../../../models/cart_item.dart';
import '../../../models/pedido_grupo.dart';
import '../../../services/pedido_grupo_service.dart';
import '../../../stores/cart_store.dart';
import '../../../stores/pedido_grupo_store.dart';
import '../../../utils/euros.dart';
import '../../../utils/home_destino.dart';
import '../../../utils/hora_lisboa.dart';
import '../../../utils/origem_partilha.dart';
import '../../../widgets/bora/bora_primary_button.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../widgets/bora/lista_estado.dart';
import '../../cart_screen.dart';

String _horaDoPrazo(DateTime prazo) {
  final l = horaLisboa(prazo);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(l.hour)}:${dd(l.minute)}';
}

String _opcoesEmTexto(ItemPedidoGrupo item) =>
    item.opcoes.map((o) => '${o.group}: ${o.items.join(', ')}').join('\n');

/// O ecrã do grupo (nota-90-2026-12-05 · B13): quem está, o que cada um
/// pediu, e os botões de cada papel. O convidado junta e tira os pratos dele;
/// só o anfitrião fecha, e os pratos de todos seguem para o carrinho dele com
/// o nome de cada pessoa.
class PedidoGrupoScreen extends StatefulWidget {
  const PedidoGrupoScreen({
    super.key,
    required this.codigo,
    this.store,
    this.api,
    this.abrirLoja,
    this.abrirCarrinho,
    this.partilhar,
  });

  final String codigo;

  /// Só para testes: estado com servidor a fingir.
  final PedidoGrupoStore? store;

  /// Só para testes: servidor a fingir, quando o ecrã cria o seu estado.
  final PedidoGrupoApi? api;

  /// Só para testes: em vez de abrir a página da loja.
  final Future<void> Function(BuildContext context, String restaurantId)?
      abrirLoja;

  /// Só para testes: em vez de abrir o ecrã do carrinho.
  final void Function(BuildContext context)? abrirCarrinho;

  /// Só para testes: em vez da folha de partilha do telemóvel.
  final Future<void> Function(String texto)? partilhar;

  @override
  State<PedidoGrupoScreen> createState() => _PedidoGrupoScreenState();
}

class _PedidoGrupoScreenState extends State<PedidoGrupoScreen>
    with WidgetsBindingObserver {
  late final PedidoGrupoStore _store =
      widget.store ?? PedidoGrupoStore(api: widget.api);

  /// Nota para a cozinha de cada linha do carrinho ainda por juntar.
  final Map<String, TextEditingController> _notas = {};

  /// Aviso deste ecrã que não vem do servidor (loja fechada, carrinho noutra loja).
  String? _avisoLocal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_store.grupo?.codigo != widget.codigo) _store.abrir(widget.codigo);
    _store.comecarAReler();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A lista só se relê com a app à frente.
    if (state == AppLifecycleState.resumed) {
      _store
        ..comecarAReler()
        ..atualizar();
    } else {
      _store.pararDeReler();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final c in _notas.values) {
      c.dispose();
    }
    if (widget.store == null) {
      _store.dispose();
    } else {
      _store.pararDeReler();
    }
    super.dispose();
  }

  CartStore get _cart => context.read<CartStore>();

  Future<void> _partilhar(PedidoGrupo g) async {
    final texto =
        PedidoGrupoLink.convite(lojaNome: g.lojaNome, codigo: g.codigo);
    if (widget.partilhar != null) return widget.partilhar!(texto);
    try {
      await Share.share(texto, sharePositionOrigin: origemDaPartilha(context));
    } catch (e) {
      debugPrint('[PedidoGrupo] partilhar falhou: $e');
      if (mounted) {
        setState(() => _avisoLocal =
            'Não foi possível abrir a partilha. O link do grupo é: {0}'
                .trArgs([PedidoGrupoLink.url(g.codigo)]));
      }
    }
  }

  Future<void> _escolherPratos(PedidoGrupo g) async {
    setState(() => _avisoLocal = null);
    if (widget.abrirLoja != null) {
      await widget.abrirLoja!(context, g.restaurantId);
    } else {
      await abrirLojaPorId(context, g.restaurantId);
    }
    if (mounted) setState(() {});
  }

  Future<void> _juntar() async {
    setState(() => _avisoLocal = null);
    await _store.juntarDoCarrinho(
      _cart,
      notas: {
        for (final e in _notas.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      },
    );
    if (mounted) setState(() {});
  }

  void _verCarrinho() {
    if (widget.abrirCarrinho != null) return widget.abrirCarrinho!(context);
    Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const CartScreen()));
  }

  Future<void> _fechar() async {
    setState(() => _avisoLocal = null);
    final r = await _store.fecharParaOCarrinho(_cart);
    if (!mounted) return;
    switch (r.desfecho) {
      case DesfechoFechoPedidoGrupo.lojaFechada:
        setState(() => _avisoLocal =
            'A loja está fechada agora. O grupo fica guardado: fecha-o quando a loja abrir.'
                .tr);
      case DesfechoFechoPedidoGrupo.lojaErrada:
        setState(() => _avisoLocal =
            'Para fechar, o teu carrinho tem de estar nesta loja. Toca em Escolher os meus pratos, volta aqui e fecha o grupo.'
                .tr);
      case DesfechoFechoPedidoGrupo.recusado:
        break; // a frase do servidor já está em _store.aviso
      case DesfechoFechoPedidoGrupo.feito:
        if (r.deFora.isNotEmpty) {
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Alguns pratos ficaram de fora'.tr),
              content: Text([
                'Já não estão disponíveis na loja e não entraram no carrinho:'.tr,
                '',
                for (final l in r.deFora)
                  '• {0}× {1} ({2})'.trArgs([l.quantidade, l.produto, l.pessoa]),
              ].join('\n')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text('Percebi'.tr),
                ),
              ],
            ),
          );
          if (!mounted) return;
        }
        _verCarrinho();
    }
  }

  Future<bool> _confirmar(String titulo, String texto, String sim) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Voltar'.tr),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(sim),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _cancelar() async {
    if (!await _confirmar(
        'Cancelar o grupo?'.tr,
        'Os pratos que as pessoas juntaram perdem-se e o link deixa de funcionar.'.tr,
        'Cancelar o grupo'.tr)) {
      return;
    }
    if (await _store.cancelar() && mounted) Navigator.of(context).maybePop();
  }

  Future<void> _sair() async {
    if (!await _confirmar(
        'Sair do grupo?'.tr,
        'Os pratos que juntaste saem contigo.'.tr,
        'Sair do grupo'.tr)) {
      return;
    }
    if (await _store.sair() && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Pedido em grupo'.tr),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) => switch (_store.estado) {
          EstadoEcraPedidoGrupo.aCarregar => const ListaACarregar(),
          EstadoEcraPedidoGrupo.erro => ListaComErro(
              onRetry: () => _store.abrir(widget.codigo),
              message: _store.falha?.mensagem,
            ),
          EstadoEcraPedidoGrupo.pronto => _corpo(_store.grupo!),
        },
      ),
    );
  }

  Widget _corpo(PedidoGrupo g) {
    final cart = context.watch<CartStore>();
    final porJuntar = g.aceitaPratos
        ? PedidoGrupoStore.linhasParaJuntar(cart, g.restaurantId)
        : const <CartItem>[];
    final aviso = _store.aviso ?? _avisoLocal;
    final aberto = g.estado == EstadoPedidoGrupo.aberto;

    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        _Cabecalho(grupo: g),
        if (aberto) ...[
          const SizedBox(height: Spacing.md),
          OutlinedButton.icon(
            key: const Key('pedido_grupo_partilhar'),
            onPressed: () => _partilhar(g),
            icon: const Icon(Icons.ios_share),
            label: Text('Partilhar o link do grupo'.tr),
          ),
        ],
        if (aviso != null) ...[
          const SizedBox(height: Spacing.md),
          _Aviso(key: const Key('pedido_grupo_aviso'), texto: aviso, erro: true),
        ],
        if (aberto && !g.lojaAberta) ...[
          const SizedBox(height: Spacing.md),
          _Aviso(
            key: const Key('pedido_grupo_loja_fechada'),
            texto:
                'A loja está fechada agora. Podem continuar a escolher; o pedido só segue quando a loja abrir.'
                    .tr,
          ),
        ],
        if (_store.semLigacao) ...[
          const SizedBox(height: Spacing.md),
          _Aviso(texto: 'Sem ligação: a lista pode estar desatualizada.'.tr),
        ],
        if (porJuntar.isNotEmpty) ...[
          const SizedBox(height: Spacing.lg),
          _porJuntar(porJuntar),
        ],
        if (g.aceitaPratos) ...[
          const SizedBox(height: Spacing.md),
          OutlinedButton.icon(
            key: const Key('pedido_grupo_escolher'),
            onPressed: _store.ocupado ? null : () => _escolherPratos(g),
            icon: const Icon(Icons.restaurant_menu),
            label: Text('Escolher os meus pratos'.tr),
          ),
        ],
        const SizedBox(height: Spacing.xl),
        Text(
          'Quem está no grupo'.tr,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: context.tema.texto,
          ),
        ),
        const SizedBox(height: Spacing.sm),
        for (final p in g.pessoas) _pessoa(g, p),
        const SizedBox(height: Spacing.xl),
        ..._acoes(g),
      ],
    );
  }

  Widget _porJuntar(List<CartItem> linhas) {
    return Container(
      key: const Key('pedido_grupo_por_juntar'),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'No teu carrinho, por juntar ao grupo'.tr,
            style: TextStyle(
                fontWeight: FontWeight.w700, color: context.tema.texto),
          ),
          const SizedBox(height: Spacing.sm),
          for (final l in linhas) ...[
            Text(
              '{0}× {1}'.trArgs([l.quantity, l.name]),
              style: TextStyle(color: context.tema.texto),
            ),
            if (l.selectedOptions.isNotEmpty)
              Text(
                l.selectedOptions
                    .map((o) => '${o.group}: ${o.items.join(', ')}')
                    .join('\n'),
                style: TextStyle(
                    fontSize: 12, color: context.tema.textoSecundario),
              ),
            TextField(
              controller:
                  _notas.putIfAbsent(l.lineKey, TextEditingController.new),
              maxLength: 140,
              decoration: InputDecoration(
                isDense: true,
                counterText: '',
                hintText: 'Nota para a cozinha (opcional)'.tr,
              ),
            ),
            const SizedBox(height: Spacing.sm),
          ],
          BoraPrimaryButton(
            key: const Key('pedido_grupo_juntar'),
            label: 'Juntar ao pedido do grupo'.tr,
            loading: _store.ocupado,
            onPressed: _store.ocupado ? null : _juntar,
          ),
        ],
      ),
    );
  }

  Widget _pessoa(PedidoGrupo g, PessoaPedidoGrupo p) {
    final etiquetas = [
      if (p.eu) 'tu'.tr,
      if (p.anfitriao) 'abriu o grupo'.tr,
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              etiquetas.isEmpty ? p.nome : '${p.nome} (${etiquetas.join(', ')})',
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: context.tema.texto),
            ),
            if (p.itens.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.xs),
                child: Text(
                  'Ainda não escolheu nada.'.tr,
                  style: TextStyle(color: context.tema.textoSecundario),
                ),
              ),
            for (final i in p.itens)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('{0}× {1}'.trArgs([i.quantidade, i.produto])),
                          if (i.opcoes.isNotEmpty)
                            Text(
                              _opcoesEmTexto(i),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: context.tema.textoSecundario),
                            ),
                          if (i.nota != null)
                            Text(
                              'Nota: {0}'.trArgs([i.nota]),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: context.tema.textoSecundario),
                            ),
                        ],
                      ),
                    ),
                    if (p.eu &&
                        i.id != null &&
                        g.estado == EstadoPedidoGrupo.aberto)
                      IconButton(
                        key: Key('pedido_grupo_tirar_${i.id}'),
                        tooltip: 'Tirar este prato'.tr,
                        icon: Icon(Icons.delete_outline,
                            color: context.tema.textoSecundario),
                        onPressed:
                            _store.ocupado ? null : () => _store.tirar(i),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _acoes(PedidoGrupo g) {
    if (g.souAnfitriao && g.estado == EstadoPedidoGrupo.aberto) {
      return [
        BoraPrimaryButton(
          key: const Key('pedido_grupo_fechar'),
          label: 'Fechar e levar tudo para o carrinho'.tr,
          loading: _store.ocupado,
          onPressed: _store.ocupado || g.totalArtigos == 0 ? null : _fechar,
        ),
        if (g.totalArtigos == 0)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.sm),
            child: Text(
              'Fecha o grupo quando alguém tiver juntado pratos.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
          ),
        TextButton(
          key: const Key('pedido_grupo_cancelar'),
          onPressed: _store.ocupado ? null : _cancelar,
          child: Text('Cancelar o grupo'.tr),
        ),
      ];
    }
    if (g.souAnfitriao && g.estado == EstadoPedidoGrupo.fechado) {
      return [
        BoraPrimaryButton(
          key: const Key('pedido_grupo_ver_carrinho'),
          label: 'Ver o carrinho e pagar'.tr,
          onPressed: _verCarrinho,
        ),
        TextButton(
          key: const Key('pedido_grupo_repor'),
          onPressed: _store.ocupado ? null : _fechar,
          child: Text('Os pratos não estão no carrinho? Pôr outra vez'.tr),
        ),
        TextButton(
          onPressed: _store.ocupado ? null : _cancelar,
          child: Text('Cancelar o grupo'.tr),
        ),
      ];
    }
    if (!g.souAnfitriao && g.estado == EstadoPedidoGrupo.aberto) {
      return [
        TextButton(
          key: const Key('pedido_grupo_sair'),
          onPressed: _store.ocupado ? null : _sair,
          child: Text('Sair do grupo'.tr),
        ),
      ];
    }
    return const [];
  }
}

class _Cabecalho extends StatelessWidget {
  const _Cabecalho({required this.grupo});

  final PedidoGrupo grupo;

  String _estado() {
    final g = grupo;
    switch (g.estado) {
      case EstadoPedidoGrupo.aberto:
        return g.prazoPassado
            ? 'O prazo para juntar pratos já passou.'.tr
            : 'Aberto: ainda dá para juntar pratos.'.tr;
      case EstadoPedidoGrupo.fechado:
        return g.souAnfitriao
            ? 'Fechado. Os pratos de todos estão no teu carrinho: revê e paga.'.tr
            : 'Fechado. {0} está a tratar do pagamento.'.trArgs([g.anfitriaoNome]);
      case EstadoPedidoGrupo.pago:
        return 'Pedido feito. Bom apetite!'.tr;
      case EstadoPedidoGrupo.cancelado:
        return 'Este grupo foi cancelado por quem o abriu.'.tr;
      case EstadoPedidoGrupo.expirado:
        return 'Este grupo já expirou.'.tr;
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = grupo;
    final leve = TextStyle(color: context.tema.textoSecundario);
    return Container(
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            g.lojaNome,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: context.tema.texto,
            ),
          ),
          const SizedBox(height: Spacing.xs),
          Text('Grupo aberto por {0}'.trArgs([g.anfitriaoNome]), style: leve),
          const SizedBox(height: Spacing.sm),
          Text(
            _estado(),
            key: const Key('pedido_grupo_estado'),
            style: const TextStyle(
                fontWeight: FontWeight.w600, color: AppColors.primaryDark),
          ),
          if (g.estado == EstadoPedidoGrupo.aberto &&
              g.prazo != null &&
              !g.prazoPassado)
            Text('Dá para juntar pratos até às {0}.'.trArgs([_horaDoPrazo(g.prazo!)]),
                style: leve),
          if (g.limitePorPessoaCents != null)
            Text(
              'Até {0} por pessoa. Tu já tens {1}.'.trArgs([
                eurCents(g.limitePorPessoaCents!),
                eurCents(g.meuTotalCents),
              ]),
              key: const Key('pedido_grupo_limite'),
              style: leve,
            ),
        ],
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({super.key, required this.texto, this.erro = false});

  final String texto;
  final bool erro;

  @override
  Widget build(BuildContext context) {
    final cor = erro ? context.tema.erro : context.tema.textoSecundario;
    return Container(
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(context.tema.raioMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(erro ? Icons.error_outline : Icons.info_outline,
              size: 20, color: cor),
          const SizedBox(width: Spacing.sm),
          Expanded(child: Text(texto, style: TextStyle(color: cor))),
        ],
      ),
    );
  }
}
