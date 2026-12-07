// Lista pronta de mercado (nota-90 B9, 05/12/2026).
//
// Três toques até ao carrinho: abrir a lista, escolher o mercado, "Pôr tudo
// no carrinho". Cada pedido de produto ("Leite") vem resolvido no catálogo do
// mercado escolhido com UMA marca já marcada; "Trocar" mostra as outras.
//
// Preços: o que se mostra é o preço do cartão do produto na loja
// (`precoMostrado` → PricingService) e o carrinho enche-se pelo caminho normal
// (`encherCarrinhoDaLista`). Aqui não se soma nem se calcula taxa nenhuma.
// Um laranja só: o botão "Pôr tudo no carrinho".
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../l10n/tr.dart';
import '../../../models/descobrir.dart';
import '../../../models/partner_product.dart';
import '../../../models/restaurant_model.dart';
import '../../../services/descobrir_service.dart';
import '../../../services/promocoes_service.dart';
import '../../../services/receita_service.dart';
import '../../../stores/restaurant_store.dart';
import '../../../utils/euros.dart';
import '../../../utils/lista_pronta_carrinho.dart';
import '../../../widgets/bora/bora_accent_button.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../widgets/bora/foto_rede.dart';
import 'encher_carrinho_da_lista.dart';

class ListaProntaScreen extends StatefulWidget {
  const ListaProntaScreen({
    super.key,
    required this.lista,
    this.fonte,
    this.mercados,
    this.produto,
    this.temOpcoes,
    this.encher,
  });

  final ListaPronta lista;

  /// De onde se resolve a lista. Por omissão, o servidor.
  final DescobrirFonte? fonte;

  /// Os mercados à escolha. Por omissão: supermercados não-parceiros abertos
  /// à venda (a mesma regra da Receita do Dia).
  final List<RestaurantModel>? mercados;

  /// Linha do servidor → produto. Por omissão, o parse do catálogo
  /// (`RestaurantStore.produtoDeLinha`).
  final PartnerProduct? Function(Map<String, dynamic> linha)? produto;

  /// O produto tem grupos de opções? Por omissão, `RestaurantStore.temOpcoes`.
  final bool Function(String productId)? temOpcoes;

  /// Enche o carrinho. Por omissão, `encherCarrinhoDaLista`.
  final Future<bool> Function(
    BuildContext context,
    RestaurantModel mercado,
    List<EscolhaLista> escolhas,
  )? encher;

  @override
  State<ListaProntaScreen> createState() => _ListaProntaScreenState();
}

class _ListaProntaScreenState extends State<ListaProntaScreen> {
  RestaurantModel? _mercado;
  ListaResolvida? _resolvida;

  /// Por linha: o índice da marca escolhida; null = não vai no carrinho.
  List<int?> _escolha = const [];
  bool _aProcurar = false;
  bool _falhou = false;
  bool _aEncher = false;
  bool _falhouEncher = false;
  int _versao = 0;

  @override
  void initState() {
    super.initState();
    if (widget.mercados == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final store = context.read<RestaurantStore>();
        if (!store.restaurantsLoadedOnce) {
          unawaited(store.loadRestaurantsFromSupabase());
        }
      });
    }
  }

  List<RestaurantModel> _mercados(BuildContext context) {
    final dados = widget.mercados;
    if (dados != null) return dados;
    final lojas = context.watch<RestaurantStore>().restaurants;
    final ids = ReceitaService.mercadosNaoParceiros(lojas).toSet();
    return [
      for (final r in lojas)
        if (ids.contains(r.id)) r,
    ];
  }

  Future<void> _escolherMercado(RestaurantModel m) async {
    if (_aEncher) return;
    final minha = ++_versao;
    final parse =
        widget.produto ?? context.read<RestaurantStore>().produtoDeLinha;
    final temOpcoes =
        widget.temOpcoes ?? context.read<RestaurantStore>().temOpcoes;
    setState(() {
      _mercado = m;
      _resolvida = null;
      _escolha = const [];
      _aProcurar = true;
      _falhou = false;
      _falhouEncher = false;
    });
    try {
      final pedido = (widget.fonte ?? DescobrirService.instance)
          .resolver(widget.lista.slug, m.id, parse);
      // Promoções da loja (nunca lança): o preço mostrado é o que se cobra.
      await PromocoesLoja.instance.garantir(m.id);
      final r = await pedido;
      if (!mounted || minha != _versao) return;
      // Regra do "+": mesmo que o servidor deixasse passar, produto com
      // opções ou sem preço nunca entra direto.
      final linhas = [
        for (final l in r.linhas)
          LinhaListaResolvida(
            nome: l.nome,
            unidades: l.unidades,
            opcoes: [
              for (final p in l.opcoes)
                if (podeEntrarDireto(p, temOpcoes: temOpcoes)) p,
            ],
          ),
      ];
      setState(() {
        _resolvida = ListaResolvida(linhas: linhas, erro: r.erro);
        _escolha = [for (final l in linhas) l.opcoes.isEmpty ? null : 0];
        _aProcurar = false;
      });
    } catch (e) {
      debugPrint('[ListaPronta] resolver: $e');
      if (!mounted || minha != _versao) return;
      setState(() {
        _aProcurar = false;
        _falhou = true;
      });
    }
  }

  List<EscolhaLista> _escolhas() {
    final r = _resolvida;
    if (r == null) return const [];
    return [
      for (var i = 0; i < r.linhas.length; i++)
        if (i < _escolha.length && _escolha[i] != null)
          EscolhaLista(
            produto: r.linhas[i].opcoes[_escolha[i]!],
            unidades: r.linhas[i].unidades,
          ),
    ];
  }

  Future<void> _porTudoNoCarrinho() async {
    final m = _mercado;
    final escolhas = _escolhas();
    if (m == null || escolhas.isEmpty || _aEncher) return;
    setState(() {
      _aEncher = true;
      _falhouEncher = false;
    });
    try {
      await (widget.encher ?? encherCarrinhoDaLista)(context, m, escolhas);
    } catch (e) {
      debugPrint('[ListaPronta] carrinho: $e');
      if (mounted) setState(() => _falhouEncher = true);
    } finally {
      if (mounted) setState(() => _aEncher = false);
    }
  }

  Future<void> _trocar(int i) async {
    final r = _resolvida;
    final m = _mercado;
    if (r == null || m == null) return;
    final linha = r.linhas[i];
    // -1 = não levar; null = fechou sem escolher.
    final escolhido = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: context.tema.superficie,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(context.tema.raioXl)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: Spacing.md),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, Spacing.sm, Spacing.lg, Spacing.sm),
                child: Text(
                  'Escolhe a marca de {0}'.trArgs([linha.nome.tr]),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              for (var j = 0; j < linha.opcoes.length; j++)
                ListTile(
                  key: Key('lista_opcao_${i}_$j'),
                  leading: _FotoProduto(url: linha.opcoes[j].photoUrl),
                  title: Text(linha.opcoes[j].name,
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(eur(precoMostrado(linha.opcoes[j],
                      lojaParceira: m.isPartner, lojaId: m.id))),
                  trailing: _escolha[i] == j
                      ? Icon(Icons.check_circle, color: context.tema.marcaTexto)
                      : null,
                  onTap: () => Navigator.pop(ctx, j),
                ),
              ListTile(
                key: Key('lista_nao_levar_$i'),
                leading: Icon(Icons.remove_shopping_cart_outlined,
                    color: context.tema.textoSecundario),
                title: Text('Não levar este produto'.tr),
                onTap: () => Navigator.pop(ctx, -1),
              ),
            ],
          ),
        ),
      ),
    );
    if (escolhido == null || !mounted) return;
    setState(() {
      _escolha = [..._escolha]..[i] = escolhido < 0 ? null : escolhido;
    });
  }

  @override
  Widget build(BuildContext context) {
    final mercados = _mercados(context);
    final r = _resolvida;
    final temEscolhas = _escolhas().isNotEmpty;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: widget.lista.titulo.tr),
      bottomNavigationBar: r == null || !temEscolhas
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, Spacing.sm, Spacing.lg, Spacing.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_falhouEncher)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Spacing.sm),
                        child: Text(
                          'Não foi possível montar o carrinho agora. Tenta outra vez.'
                              .tr,
                          style: TextStyle(
                              fontSize: 13, color: context.tema.erro),
                        ),
                      ),
                    BoraAccentButton(
                      key: const Key('lista_por_tudo_no_carrinho'),
                      label: 'Pôr tudo no carrinho'.tr,
                      icon: Icons.shopping_cart_outlined,
                      loading: _aEncher,
                      onPressed: _aEncher ? null : _porTudoNoCarrinho,
                    ),
                  ],
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            Spacing.lg, Spacing.lg, Spacing.lg, Spacing.xxxl),
        children: [
          if (widget.lista.descricao.isNotEmpty) ...[
            Text(
              widget.lista.descricao.tr,
              style:
                  TextStyle(fontSize: 14, color: context.tema.textoSecundario),
            ),
            const SizedBox(height: Spacing.lg),
          ],
          Text(
            'Escolhe o mercado'.tr,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: Spacing.sm),
          if (mercados.isEmpty)
            Text(
              'Não há mercados abertos de momento. Tenta mais tarde.'.tr,
              style:
                  TextStyle(fontSize: 14, color: context.tema.textoSecundario),
            )
          else
            Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.sm,
              children: [
                for (final m in mercados)
                  ChoiceChip(
                    key: Key('lista_mercado_${m.id}'),
                    label: Text(m.name),
                    selected: _mercado?.id == m.id,
                    backgroundColor: context.tema.superficie,
                    selectedColor: context.tema.marcaLavada,
                    checkmarkColor: context.tema.marcaTexto,
                    side: BorderSide(
                      color: _mercado?.id == m.id
                          ? context.tema.marca
                          : context.tema.divisor,
                    ),
                    onSelected: (_) => _escolherMercado(m),
                  ),
              ],
            ),
          const SizedBox(height: Spacing.lg),
          ..._corpo(r),
        ],
      ),
    );
  }

  List<Widget> _corpo(ListaResolvida? r) {
    final m = _mercado;
    if (m == null) {
      // Antes de escolher o mercado: o que a lista leva.
      return [
        Text(
          'Escolhe um mercado para veres os produtos e os preços.'.tr,
          style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
        ),
        const SizedBox(height: Spacing.md),
        for (final item in widget.lista.itens)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline,
                    size: 20, color: context.tema.marcaTexto),
                const SizedBox(width: Spacing.sm),
                Expanded(
                  child: Text(
                    item.unidades > 1
                        ? '{0} × {1}'.trArgs([item.unidades, item.nome.tr])
                        : item.nome.tr,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
      ];
    }
    if (_aProcurar) {
      return [
        const SizedBox(height: Spacing.xl),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: Spacing.md),
        Center(
          child: Text(
            'A procurar os produtos…'.tr,
            style:
                TextStyle(fontSize: 14, color: context.tema.textoSecundario),
          ),
        ),
      ];
    }
    if (_falhou || r == null) {
      return [
        _Aviso(
          key: const Key('lista_erro'),
          texto:
              'Não conseguimos carregar esta lista agora. Vê a tua ligação e tenta outra vez.'
                  .tr,
          acao: 'Tentar de novo'.tr,
          aoTocar: () => _escolherMercado(m),
        ),
      ];
    }
    if (r.erro == 'mercado_indisponivel') {
      return [
        _Aviso(
          key: const Key('lista_mercado_indisponivel'),
          texto:
              'Este mercado não está disponível de momento. Escolhe outro.'.tr,
        ),
      ];
    }
    if (r.erro != null || !r.temProdutos) {
      return [
        _Aviso(
          key: const Key('lista_sem_produtos'),
          texto:
              'Este mercado não tem os produtos desta lista. Escolhe outro.'.tr,
        ),
      ];
    }
    return [
      for (var i = 0; i < r.linhas.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: _Linha(
            key: Key('lista_linha_$i'),
            linha: r.linhas[i],
            escolhido: i < _escolha.length ? _escolha[i] : null,
            lojaParceira: m.isPartner,
            lojaId: m.id,
            aoTrocar: r.linhas[i].opcoes.isEmpty ? null : () => _trocar(i),
            chaveTrocar: Key('lista_trocar_$i'),
          ),
        ),
    ];
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({super.key, required this.texto, this.acao, this.aoTocar});

  final String texto;
  final String? acao;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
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
          Text(texto,
              style:
                  TextStyle(fontSize: 14, color: context.tema.texto)),
          if (acao != null) ...[
            const SizedBox(height: Spacing.sm),
            TextButton(onPressed: aoTocar, child: Text(acao!)),
          ],
        ],
      ),
    );
  }
}

class _FotoProduto extends StatelessWidget {
  const _FotoProduto({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    final vazio = ColoredBox(
      color: context.tema.marcaLavada,
      child: Icon(Icons.shopping_basket_outlined,
          color: context.tema.marcaTexto, size: 22),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(context.tema.raioSm),
      child: SizedBox(
        width: 48,
        height: 48,
        child: url.trim().isEmpty
            ? vazio
            : FotoRede(url,
                largura: 48, altura: 48, fit: BoxFit.contain, erro: vazio),
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha({
    super.key,
    required this.linha,
    required this.escolhido,
    required this.lojaParceira,
    required this.lojaId,
    required this.aoTrocar,
    required this.chaveTrocar,
  });

  final LinhaListaResolvida linha;
  final int? escolhido;
  final bool lojaParceira;
  final String lojaId;
  final VoidCallback? aoTrocar;
  final Key chaveTrocar;

  @override
  Widget build(BuildContext context) {
    final p = escolhido == null ? null : linha.opcoes[escolhido!];
    final nomeDaLinha = linha.unidades > 1
        ? '{0} × {1}'.trArgs([linha.unidades, linha.nome.tr])
        : linha.nome.tr;
    return Container(
      padding: const EdgeInsets.fromLTRB(
          Spacing.md, Spacing.sm, Spacing.xs, Spacing.sm),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraCartao,
      ),
      child: Row(
        children: [
          _FotoProduto(url: p?.photoUrl ?? ''),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nomeDaLinha,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.tema.marcaTexto,
                  ),
                ),
                const SizedBox(height: Spacing.xxs),
                Text(
                  p?.name ??
                      (linha.opcoes.isEmpty
                          ? 'Não há neste mercado'.tr
                          : 'Não vai no carrinho'.tr),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: p == null ? FontWeight.w400 : FontWeight.w600,
                    color: p == null
                        ? context.tema.textoSecundario
                        : context.tema.texto,
                  ),
                ),
                if (p != null) ...[
                  const SizedBox(height: Spacing.xxs),
                  Text(
                    eur(precoMostrado(p, lojaParceira: lojaParceira, lojaId: lojaId)),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (aoTrocar != null)
            TextButton(
              key: chaveTrocar,
              onPressed: aoTrocar,
              child: Text('Trocar'.tr),
            ),
        ],
      ),
    );
  }
}
