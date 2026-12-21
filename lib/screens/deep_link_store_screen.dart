import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../services/checkout_site.dart';
import '../services/destino_pendente.dart';
import '../services/entrega_semanal.dart';
import '../models/product_option.dart';
import '../models/restaurant_model.dart';
import '../services/link_carrinho.dart';
import '../services/loja_colunas.dart';
import '../services/vitrine_demo.dart';
import '../stores/cart_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/business_opener.dart';
import '../stores/services_store.dart';
import 'client/pedido_grupo/pedido_grupo_entrar_screen.dart';
import 'cart_screen.dart';
import 'client/reservation/reservation_availability_screen.dart';
import 'client/services/provider_detail_screen.dart';
import 'client_login_screen.dart';

import '../l10n/tr.dart';

/// true se a resposta de `lojas_escondidas_para_mim()` (lista de ids que a
/// sessão atual NÃO pode ver) traz esta loja.
bool lojaEstaEscondida(Object? resposta, String id) =>
    resposta is List && resposta.any((e) => e?.toString() == id);

/// Ecrã de uma loja escondida aberta por link sem acesso (sem sessão ou fora
/// da lista): não diz o nome nem mostra nada da loja, só pede para entrar.
class LojaEscondidaAviso extends StatelessWidget {
  const LojaEscondidaAviso({super.key, required this.onEntrar});

  final VoidCallback onEntrar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        backgroundColor: context.tema.fundo,
        elevation: 0,
        foregroundColor: context.tema.texto,
        // achado-28: o tema põe os ícones das barras a branco; sem isto a seta
        // de voltar não se via neste fundo claro.
        iconTheme: IconThemeData(color: context.tema.texto),
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline,
                    size: 56, color: context.tema.textoSecundario),
                const SizedBox(height: Spacing.md),
                Text(
                  'Esta loja ainda não está aberta.'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                ),
                const SizedBox(height: Spacing.sm),
                Text(
                  'Entra com a tua conta para a ver.'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.tema.textoSecundario),
                ),
                const SizedBox(height: Spacing.lg),
                FilledButton(
                  onPressed: onEntrar,
                  child: Text('Entrar'.tr),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ponto de entrada para links vindos de fora: o site, um QR, o WhatsApp.
///
/// URLs canónicas (o site depende delas — não renomear):
///   https://bora-app-web.pages.dev/#/loja/{restaurant_id}
///   https://bora-app-web.pages.dev/#/servico/{service_provider_id}
///
/// A leitura é pública: quem não tem sessão vê a ficha na mesma. Só ao tocar
/// em marcar/pedir é que é encaminhado para o registo — e aí o destino fica
/// guardado em [DestinoPendente] para voltar aqui e não à home.
class DeepLinkStoreScreen extends StatefulWidget {
  const DeepLinkStoreScreen(
      {super.key, required this.tipo, required this.id, this.query});

  /// 'loja' (restaurants) ou 'servico' (service_providers).
  final String tipo;
  final String id;

  /// 13/12/2026 (Guarda FC): o que vem depois do `?` no link da loja —
  /// produtos para o carrinho (`add`, `kit`, `tam`, `nome`, `num`, `qtd`) e a
  /// chave da demonstração (`demo`). Ver `services/link_carrinho.dart`.
  final String? query;

  static const String prefixoLoja = '/loja/';
  static const String prefixoServico = '/servico/';

  @override
  State<DeepLinkStoreScreen> createState() => _DeepLinkStoreScreenState();
}

class _DeepLinkStoreScreenState extends State<DeepLinkStoreScreen> {
  late Future<Widget> _destino;
  late final LinkCarrinho _link = LinkCarrinho.ler(widget.query);

  /// O carrinho do link só se enche uma vez (o login volta a carregar a loja).
  bool _linkAplicado = false;

  @override
  void initState() {
    super.initState();
    final demo = _link.chaveDemo;
    if (widget.tipo == 'loja' && demo != null) VitrineDemo.ligar(demo);
    _destino = _carregar();
  }

  Future<Widget> _carregar() async {
    // nota-90 B13: quem criou conta a partir do link de um grupo volta a ele.
    if (widget.tipo == 'grupo') return PedidoGrupoEntrarScreen(codigo: widget.id);
    if (widget.tipo == 'servico') {
      final p = await context.read<ServicesStore>().fetchProviderDetail(widget.id);
      if (p == null) return _naoEncontrado('Não encontrámos este serviço.'.tr);
      return ProviderDetailScreen(provider: p);
    }

    // Loja. Adendo 2 (13/12/2026): o link abre a loja pelo MESMO caminho da
    // lista de lojas (`prepararNegocio`): pergunta "Carrinho activo" se houver
    // carrinho de outra loja, configura o carrinho para esta loja e mostra o
    // mesmo ecrã (categorias com capa, logótipo e nome; restaurante pelo menu).
    // Antes ia direto ao MarketStoreScreen sem `configureSession` e os ovos
    // entraram no carrinho da Boom (takeaway, janelas e embalagem da Boom).
    final restaurantStore = context.read<RestaurantStore>();
    var loja = restaurantStore.restaurantById(widget.id);
    if (loja == null) {
      final sb = Supabase.instance.client;
      final linha = await sb
          .from('restaurants')
          .select(LojaColunas.doModeloAgora(sb))
          .eq('id', widget.id)
          .maybeSingle();
      if (linha == null) {
        // baresi 03/12: uma loja escondida (so_lista_permissao) não vem para
        // quem está fora da lista — o servidor diz quais são, sem mostrar mais
        // nada delas. Em vez de "não encontrámos", pede-se que entre na conta.
        if (await _escondidaParaMim(widget.id)) return _lojaFechada();
        return _naoEncontrado('Não encontrámos esta loja.'.tr);
      }
      if (linha['approval_status'] != 'approved') {
        return _naoEncontrado('Não encontrámos esta loja.'.tr);
      }
      loja = RestaurantStore.lojaDaLinha(linha);
      // 14/12/2026: loja escondida aberta com a chave da demonstração — o
      // arranque leu a lista sem a chave e ela não estava lá (roda a girar
      // para sempre no ecrã da loja, produtos nunca carregavam).
      if (VitrineDemo.chave != null) restaurantStore.juntarLojaDaDemo(loja);
    }
    if (!mounted) return const SizedBox.shrink();
    final ecra = await prepararNegocio(context, restaurantStore, loja);
    if (ecra != null) {
      final codigo = _link.codigoCheckout;
      if (codigo != null && !_linkAplicado && mounted) {
        // 14/12/2026: pedido feito no site do clube → carrinho, contacto e
        // morada já preenchidos, e segue logo para o pagamento.
        _linkAplicado = true;
        final r = await _abrirPedidoDoSite(loja, codigo);
        WidgetsBinding.instance.addPostFrameCallback(
            (_) => _abrirCarrinho(r, finalizar: r.itens.isNotEmpty));
      } else if (!_link.vazio && !_linkAplicado && mounted) {
        _linkAplicado = true;
        final r = await _encherCarrinho(loja, _link);
        WidgetsBinding.instance.addPostFrameCallback((_) => _abrirCarrinho(r));
      } else if (!_linkAplicado &&
          linkAbreReserva(
            pedido: _link.reservar,
            parceira: loja.isPartner,
            reservasLigadas: loja.reservationsEnabled,
            emBreve: loja.comingSoon,
            demonstracao: VitrineDemo.chave != null,
          )) {
        // 21/12/2026 (sites dos parceiros): o botão "Reservar mesa" do site
        // abre a reserva por cima da loja; "voltar" fica na loja.
        _linkAplicado = true;
        final daReserva = loja;
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _abrirReserva(daReserva));
      }
      return ecra;
    }
    // "Voltar" no diálogo do carrinho: fica onde estava.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop();
      } else {
        nav.popUntil((r) => r.isFirst);
      }
    });
    return const Scaffold(body: SizedBox.shrink());
  }

  /// Põe no carrinho o que o link pede, com produtos e opções lidos do
  /// servidor (o preço nunca vem do link).
  Future<ResultadoLink> _encherCarrinho(RestaurantModel loja, LinkCarrinho link) async {
    final restaurantStore = context.read<RestaurantStore>();
    final cart = context.read<CartStore>();
    final ids = <String>{
      for (final l in link.linhas) l.productId,
      if (link.linhas.any((l) => l.kit != null)) ...[kGfcKitPrincipal, kGfcKitGr],
    };
    try {
      final produtos = [
        for (final p in await Future.wait(ids.map(restaurantStore.fetchProductById)))
          if (p != null && p.restaurantId == loja.id) p,
      ];
      final grupos = <String, List<ProductOptionGroup>>{};
      if (produtos.isNotEmpty) {
        final res = await Supabase.instance.client
            .from('product_option_groups')
            .select(
                'id,product_id,name,description,is_required,min_choices,max_choices,sort_order,input_tipo,input_max_len,input_min,input_max,product_option_items(id,name,price_add,is_available,sort_order)')
            .inFilter('product_id', [for (final p in produtos) p.id])
            .order('sort_order');
        for (final e in res as List) {
          final g = ProductOptionGroup.fromMap(e as Map<String, dynamic>);
          grupos.putIfAbsent(g.productId, () => []).add(g);
        }
      }
      final r = montarItensDoLink(link,
          produtos: produtos, grupos: grupos, isPartnerStore: loja.isPartner);
      if (r.itens.isNotEmpty && cart.lojaFechada) {
        return ResultadoLink(const [], [...r.avisos, cart.avisoLojaFechada]);
      }
      // O carrinho fica igual ao link: o que lá estava desta loja sai antes
      // (antes somava — a mesma camisola ficava com quantidade 3).
      cart.trocarItensPelosDoLink(r.itens);
      return r;
    } catch (e) {
      debugPrint('DeepLinkStoreScreen._encherCarrinho: $e');
      return ResultadoLink(
          const [], ['Não foi possível pôr os produtos do link no carrinho.'.tr]);
    }
  }

  /// O pedido do site (código de uso único): as linhas validadas no servidor
  /// entram no carrinho pelo mesmo caminho do link (preço sempre da loja), o
  /// contacto fica para pré-preencher a conta, a morada passa a ser a do
  /// pedido e a entrega escolhida no site marca-se se ainda valer.
  Future<ResultadoLink> _abrirPedidoDoSite(RestaurantModel loja, String codigo) async {
    final cart = context.read<CartStore>();
    final PedidoDoSite pedido;
    try {
      pedido = await CheckoutSite.instance.ler(codigo);
    } on ErroCheckoutSite catch (e) {
      return ResultadoLink(const [], [CheckoutSite.mensagem(e.codigo).tr]);
    }
    if (!mounted) return const ResultadoLink([], []);
    if (pedido.lojaId != loja.id) {
      return ResultadoLink(const [], [CheckoutSite.mensagem('erro').tr]);
    }
    final r = await _encherCarrinho(loja, pedido.link);
    if (!mounted || r.itens.isEmpty) return r;
    CheckoutSite.instance.guardar(loja.id, pedido.contacto);
    final c = pedido.contacto;
    if (c != null && c.morada.isNotEmpty) {
      cart.usarMoradaDoSite(street: c.morada, postalCode: c.codigoPostal);
    }
    final entrega = pedido.entrega;
    if (entrega != null) {
      final semanal = EntregaSemanalEstado.instance;
      await semanal.verificarLoja(loja.id);
      if (semanal.eSemanal(loja.id)) await semanal.escolher(loja.id, entrega);
    }
    return r;
  }

  void _abrirReserva(RestaurantModel loja) {
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ReservationAvailabilityScreen(
        restaurantId: loja.id,
        restaurantName: loja.name,
        restaurantPhotoUrl: loja.photoUrl,
      ),
    ));
  }

  /// Abre o carrinho por cima da loja e mostra os avisos do link. Com
  /// [finalizar] (pedido do site) o carrinho segue sozinho para o pagamento.
  void _abrirCarrinho(ResultadoLink r, {bool finalizar = false}) {
    if (!mounted) return;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (r.itens.isNotEmpty) {
      nav.push(MaterialPageRoute<void>(
          builder: (_) => CartScreen(finalizarAoAbrir: finalizar)));
    }
    if (r.avisos.isNotEmpty && messenger != null) {
      messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(r.avisos.join('\n')),
      ));
    }
  }

  Future<bool> _escondidaParaMim(String id) async {
    try {
      final r = await Supabase.instance.client.rpc('lojas_escondidas_para_mim');
      return lojaEstaEscondida(r, id);
    } catch (_) {
      return false;
    }
  }

  /// Quem entra a partir daqui volta a esta loja: o destino fica guardado
  /// (o registo termina com popUntil e a home traz a pessoa de volta) e, se
  /// o login voltar a este ecrã, a loja carrega-se outra vez já com a sessão.
  Future<void> _entrar() async {
    await DestinoPendente.guardar('loja', widget.id);
    if (!mounted) return;
    final entrou = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
      ),
    );
    if (!mounted || entrou != true) return;
    await DestinoPendente.limpar();
    if (!mounted) return;
    setState(() => _destino = _carregar());
  }

  Widget _lojaFechada() => LojaEscondidaAviso(onEntrar: _entrar);

  Widget _naoEncontrado(String mensagem) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.storefront_outlined,
                    size: 56, color: context.tema.textoSecundario),
                const SizedBox(height: Spacing.md),
                Text(
                  mensagem,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto,
                  ),
                ),
                const SizedBox(height: Spacing.sm),
                Text(
                  'Pode ter mudado de morada ou já não estar disponível.'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.tema.textoSecundario),
                ),
                const SizedBox(height: Spacing.lg),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                  child: Text('Ver tudo o que há no Bora'.tr),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _destino,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Scaffold(
            backgroundColor: context.tema.superficie,
            body: Center(
              child: CircularProgressIndicator(color: context.tema.marca),
            ),
          );
        }
        if (snap.hasError) {
          return _naoEncontrado('Não foi possível abrir esta página.'.tr);
        }
        return snap.data!;
      },
    );
  }
}
