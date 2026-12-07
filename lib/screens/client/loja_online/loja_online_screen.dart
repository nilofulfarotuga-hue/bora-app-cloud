// lib/screens/client/loja_online/loja_online_screen.dart
//
// Categoria **Loja Online** (15/11/2026, fechar-tudo-15-11 ponto E, caixa 10):
// os produtos da loja Shopify da Bora, enviados pelo correio pelo fornecedor,
// dentro da app. No topo a "Novidade da semana" (os destaques do nicho da
// semana) e por baixo cada nicho com os seus produtos em grelha.
//
// Só aparece com `loja_online_ativa` ligado no painel (nasce desligado). Com o
// interruptor desligado ou as tabelas por instalar mostra "Em breve", calmo.
// Nesta versão não há pagamento: a ficha do produto tem o botão desligado.
// Um laranja só: a etiqueta "Novidade da semana".
//
// loja-nichos-15-11 (ordem do Danilo 18:52/18:56): a loja é uma lista de
// NICHOS (separadores no topo quando há mais de um) e cada nicho tem
// SUBCATEGORIAS (Todos, Cão, Gato, …). Dentro de cada um, os MAIS VENDIDOS
// vêm primeiro (posição do painel, vendas reais, ranking da CJ).
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../l10n/tr.dart';
import '../../../models/loja_online_produto.dart';
import '../../../services/loja_online_service.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import 'minhas_encomendas_loja_online_screen.dart';
import 'produto_loja_online_screen.dart';

class LojaOnlineScreen extends StatefulWidget {
  const LojaOnlineScreen({super.key, this.service});

  /// Por omissão [LojaOnlineService.instance]. Existe para os testes.
  final LojaOnlineService? service;

  @override
  State<LojaOnlineScreen> createState() => _LojaOnlineScreenState();
}

class _LojaOnlineScreenState extends State<LojaOnlineScreen> {
  late final LojaOnlineService _service;
  late Future<LojaOnlineCatalogo> _futuro;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? LojaOnlineService.instance;
    _futuro = _service.carregar();
  }

  void _recarregar() {
    setState(() => _futuro = _service.carregar(forcar: true));
  }

  void _abrirProduto(LojaOnlineProduto p) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProdutoLojaOnlineScreen(produto: p)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(
        title: 'Loja Online'.tr,
        actions: [
          IconButton(
            key: const Key('loja_online_minhas_encomendas'),
            tooltip: 'As minhas encomendas'.tr,
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const MinhasEncomendasLojaOnlineScreen())),
          ),
        ],
      ),
      body: FutureBuilder<LojaOnlineCatalogo>(
        future: _futuro,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final catalogo = snap.data;
          if (catalogo == null || snap.hasError) {
            return _Aviso.erro(onTentar: _recarregar);
          }
          switch (catalogo.estado) {
            case LojaOnlineEstado.desligada:
            case LojaOnlineEstado.emBreve:
              return const _EmBreve();
            case LojaOnlineEstado.erro:
              return _Aviso.erro(onTentar: _recarregar);
            case LojaOnlineEstado.pronta:
              break;
          }
          final vitrine = catalogo.vitrine;
          if (vitrine.vazia) return const _Aviso.vazia();
          return _Vitrine(vitrine: vitrine, onAbrir: _abrirProduto);
        },
      ),
    );
  }
}

class _Vitrine extends StatefulWidget {
  const _Vitrine({required this.vitrine, required this.onAbrir});

  final LojaOnlineVitrine vitrine;
  final ValueChanged<LojaOnlineProduto> onAbrir;

  @override
  State<_Vitrine> createState() => _VitrineState();
}

class _VitrineState extends State<_Vitrine> {
  /// Nicho escolhido nos separadores (null = todos, quando há só um).
  String? _nichoId;

  /// Subcategoria escolhida por nicho (ausente = "Todos").
  final Map<String, String?> _sub = {};

  /// A escolhida, só se ainda existir neste nicho; senão "Todos" (null).
  String? _valida(LojaOnlineNichoComProdutos g) {
    final e = _sub[g.nicho.id];
    return g.subcategorias.any((s) => s.id == e) ? e : null;
  }

  @override
  Widget build(BuildContext context) {
    final vitrine = widget.vitrine;
    final onAbrir = widget.onAbrir;
    final nichoSemana = vitrine.nichoDaSemana;
    final variosNichos = vitrine.porNicho.length > 1;
    final escolhido = variosNichos
        ? (vitrine.porNicho
                .where((g) => g.nicho.id == _nichoId)
                .firstOrNull ??
            vitrine.porNicho.first)
        : null;
    final grupos = escolhido == null ? vitrine.porNicho : [escolhido];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          Spacing.lg, Spacing.md, Spacing.lg, Spacing.xxl),
      children: [
        Text(
          'Produtos da nossa loja, enviados pelo correio para a tua casa.'.tr,
          style: TextStyle(
            fontSize: 14,
            color: context.tema.textoSecundario,
          ),
        ),
        if (variosNichos) ...[
          const SizedBox(height: Spacing.md),
          SizedBox(
            height: 40,
            child: ListView(
              key: const Key('loja_online_nichos'),
              scrollDirection: Axis.horizontal,
              children: [
                for (final g in vitrine.porNicho)
                  Padding(
                    padding: const EdgeInsets.only(right: Spacing.sm),
                    child: ChoiceChip(
                      label: Text(g.nicho.nome),
                      selected: g.nicho.id == escolhido?.nicho.id,
                      onSelected: (_) => setState(() => _nichoId = g.nicho.id),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (vitrine.novidade.isNotEmpty && nichoSemana != null &&
            (escolhido == null || escolhido.nicho.id == nichoSemana.id)) ...[
          const SizedBox(height: Spacing.lg),
          _TituloNovidade(nicho: nichoSemana),
          const SizedBox(height: Spacing.md),
          SizedBox(
            height: 236,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: vitrine.novidade.length,
              separatorBuilder: (_, __) => const SizedBox(width: Spacing.md),
              itemBuilder: (context, i) => SizedBox(
                width: 164,
                child: _ProdutoCard(
                  produto: vitrine.novidade[i],
                  onTap: () => onAbrir(vitrine.novidade[i]),
                ),
              ),
            ),
          ),
        ],
        for (final grupo in grupos) ...[
          const SizedBox(height: Spacing.xl),
          Text(
            grupo.nicho.nome,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: context.tema.texto,
            ),
          ),
          Text(
            'Os mais vendidos primeiro'.tr,
            style: TextStyle(fontSize: 12, color: context.tema.textoSecundario),
          ),
          if (grupo.subcategorias.isNotEmpty) ...[
            // Juiz 15/11 (7): se a subcategoria escolhida desaparecer, volta a "Todos".
            const SizedBox(height: Spacing.sm),
            SizedBox(
              height: 40,
              child: ListView(
                key: Key('loja_online_subcategorias_${grupo.nicho.slug}'),
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: Spacing.sm),
                    child: ChoiceChip(
                      label: Text('Todos'.tr),
                      selected: _valida(grupo) == null,
                      onSelected: (_) =>
                          setState(() => _sub.remove(grupo.nicho.id)),
                    ),
                  ),
                  for (final sc in grupo.subcategorias)
                    Padding(
                      padding: const EdgeInsets.only(right: Spacing.sm),
                      child: ChoiceChip(
                        key: Key('loja_online_sub_${sc.slug}'),
                        label: Text(sc.nome),
                        selected: _valida(grupo) == sc.id,
                        onSelected: (_) =>
                            setState(() => _sub[grupo.nicho.id] = sc.id),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: Spacing.md),
          Builder(builder: (context) {
            final lista = grupo.daSubcategoria(_valida(grupo));
            return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: lista.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: Spacing.md,
              crossAxisSpacing: Spacing.md,
              childAspectRatio: 0.72,
            ),
            itemBuilder: (context, i) => _ProdutoCard(
              produto: lista[i],
              onTap: () => onAbrir(lista[i]),
            ),
          );
          }),
        ],
      ],
    );
  }
}

/// Etiqueta laranja "Novidade da semana" + nome do nicho. O único laranja.
class _TituloNovidade extends StatelessWidget {
  const _TituloNovidade({required this.nicho});

  final LojaOnlineNicho nicho;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.md, vertical: Spacing.xs),
          decoration: BoxDecoration(
            color: context.tema.destaque,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            'Novidade da semana'.tr,
            style: TextStyle(
              color: context.tema.sobreDestaque,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: Spacing.md),
        Expanded(
          child: Text(
            nicho.nome,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: context.tema.texto,
            ),
          ),
        ),
      ],
    );
  }
}

class _ProdutoCard extends StatelessWidget {
  const _ProdutoCard({required this.produto, required this.onTap});

  final LojaOnlineProduto produto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(16),
        boxShadow: context.tema.sombraCartao,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: FotoLojaOnline(url: produto.fotoPrincipal)),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      produto.titulo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: context.tema.texto,
                      ),
                    ),
                    const SizedBox(height: Spacing.xs),
                    Text(
                      produto.precoTexto,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.tema.marcaTexto,
                      ),
                    ),
                    const SizedBox(height: Spacing.xs),
                    Row(
                      children: [
                        Icon(Icons.local_shipping_outlined,
                            size: 14, color: context.tema.textoSecundario),
                        const SizedBox(width: Spacing.xs),
                        Expanded(
                          child: Text(
                            textoPrazoCurto(produto.prazoMinDias,
                                    produto.prazoMaxDias)
                                .isNotEmpty
                                ? textoPrazoCurto(
                                    produto.prazoMinDias, produto.prazoMaxDias)
                                : 'Enviado pelo correio'.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: context.tema.textoSecundario,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fotografia do produto (cache) ou um fundo neutro com ícone quando não há.
/// Partilhada com a ficha do produto.
class FotoLojaOnline extends StatelessWidget {
  const FotoLojaOnline({super.key, this.url, this.tamanhoIcone = 40});

  final String? url;
  final double tamanhoIcone;

  @override
  Widget build(BuildContext context) {
    final u = url;
    final semFoto = Container(
      color: context.tema.marcaLavada,
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined,
          size: tamanhoIcone,
          color: context.tema.textoSecundario.withValues(alpha: .5)),
    );
    if (u == null || u.isEmpty) return semFoto;
    return CachedNetworkImage(
      imageUrl: u,
      fit: BoxFit.cover,
      placeholder: (_, __) => Container(color: context.tema.superficie2),
      errorWidget: (_, __, ___) => semFoto,
    );
  }
}

class _EmBreve extends StatelessWidget {
  const _EmBreve();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.storefront_outlined,
                size: 56, color: context.tema.textoSecundario.withValues(alpha: .4)),
            const SizedBox(height: Spacing.md),
            Text(
              'Em breve'.tr,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: context.tema.texto,
              ),
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              'A Loja Online da Bora está quase pronta. Volta em breve.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
          ],
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso.erro({required this.onTentar})
      : _icone = Icons.wifi_off_outlined,
        _vazia = false;

  const _Aviso.vazia()
      : onTentar = null,
        _icone = Icons.inventory_2_outlined,
        _vazia = true;

  final VoidCallback? onTentar;
  final IconData _icone;
  final bool _vazia;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icone,
                size: 56, color: context.tema.textoSecundario.withValues(alpha: .4)),
            const SizedBox(height: Spacing.md),
            Text(
              _vazia
                  ? 'Ainda não há produtos nesta loja.'.tr
                  : 'Não foi possível carregar a loja. Tenta outra vez.'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
            if (onTentar != null) ...[
              const SizedBox(height: Spacing.lg),
              OutlinedButton(
                onPressed: onTentar,
                child: Text('Tentar outra vez'.tr),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
