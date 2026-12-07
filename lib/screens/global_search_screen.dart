import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_spacing.dart';
import '../config/bora_tema.dart';
import '../l10n/tr.dart';
import '../models/restaurant_model.dart';
import '../models/service_provider_model.dart';
import '../services/pesquisa_aprendizagem.dart';
import '../services/registo_pesquisa.dart';
import '../services/home_feed_service.dart';
import '../services/pricing_service.dart';
import '../stores/casa_store.dart';
import '../stores/restaurant_store.dart';
import '../stores/services_store.dart';
import '../stores/tvde_store.dart';
import '../utils/cozinhas.dart';
import '../utils/home_destino.dart';
import '../utils/lupa_sugestoes.dart';
import '../utils/pesquisa_atalhos.dart';
import '../utils/pesquisa_lupa.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/bora/coming_soon.dart';
import '../models/destaque_bora.dart';
import '../widgets/destaque_bora_faixa.dart';
import '../widgets/lupa_sugestoes_painel.dart';
import '../widgets/pesquisa_sem_resultado.dart';
import 'client/services/provider_detail_screen.dart';
import 'restaurants_screen.dart' show RestaurantTile;
import '../utils/euros.dart';

/// A lupa da home (05/10): acha lojas de todas as secções e produtos.
/// Desde 15/10 é a pesquisa única: também leva ao motorista, à limpeza e às
/// barbearias/salões (`service_providers`) — ver `utils/pesquisa_atalhos.dart`.
///
/// Pesquisa no banco pela RPC `cliente_pesquisar` (ignora acentos e
/// maiúsculas, tolera erros). O que o banco não liga ao termo — ex.
/// 'hamburguer' não dá o McDonald's, que é 'Fast Food' — junta-se aqui pelas
/// cozinhas (`utils/cozinhas.dart`). Preço do produto pelo MESMO caminho do
/// resto da app (`PricingService.applyMarkup`) — nunca calculado à mão.
class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key, this.consultaInicial});

  /// nota-90 B10 (05/12/2026): a pesquisa já abre com este termo escrito e
  /// os resultados à vista (atalhos "Sopas", "Gelados"… da página inicial).
  final String? consultaInicial;

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  static const _kRecentes = 'bora.pesquisa.recentes';

  final _ctrl = TextEditingController();
  Timer? _debounce;
  String _q = '';
  bool _aProcurar = false;
  bool _falhou = false;
  List<RestaurantModel> _lojas = const [];
  List<Map<String, dynamic>> _produtos = const [];
  List<String> _atalhos = const [];
  // B2 (20/10): também regista a pesquisa que o cliente deixa parada sem
  // tocar em nada — as que não deram resultado são as que o painel precisa.
  final RegistoPesquisa _registo = RegistoPesquisa();
  List<String> _recentes = const [];
  int _pedido = 0; // descarta respostas antigas

  @override
  void initState() {
    super.initState();
    _lerRecentes();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<RestaurantStore>();
      if (!store.restaurantsLoadedOnce && !store.restaurantsLoading) {
        store.loadRestaurantsFromSupabase();
      }
      final servicos = context.read<ServicesStore>();
      if (servicos.providers.isEmpty) servicos.fetchProviders();
      final inicial = (widget.consultaInicial ?? '').trim();
      if (inicial.isNotEmpty) _usarTermo(inicial);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _registo.dispose();
    PesquisaAprendizagem.instance.sairDoEcra();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _lerRecentes() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (mounted) setState(() => _recentes = p.getStringList(_kRecentes) ?? []);
    } catch (_) {}
  }

  Future<void> _guardarRecente(String q) async {
    final t = q.trim();
    if (t.length < 2) return;
    final l = [t, ..._recentes.where((r) => r.toLowerCase() != t.toLowerCase())]
        .take(8)
        .toList();
    setState(() => _recentes = l);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_kRecentes, l);
    } catch (_) {}
  }

  Future<void> _limparRecentes() async {
    setState(() => _recentes = const []);
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kRecentes);
    } catch (_) {}
  }

  void _mudou(String v) {
    setState(() {
      _q = v;
      _atalhos = atalhosDaPesquisa(v);
    });
    _debounce?.cancel();
    _registo.aoEscrever(v);
    // 17/11 (lupa-sugestoes): com 1-2 letras mostram-se as sugestões
    // (LupaSugestoesPainel); a pesquisa completa só a partir de 3 letras.
    if (modoDaLupa(v) != ModoLupa.pesquisa) {
      setState(() {
        _lojas = const [];
        _produtos = const [];
        _aProcurar = false;
        _falhou = false;
      });
      return;
    }
    // 17/11 (servidor-busca-leve): sai quando a pessoa pára 400 ms; a resposta
    // da mesma pesquisa nos últimos 5 min vem da memória (HomeFeedService).
    _debounce = Timer(kEsperaLupa, () => _procurar(v));
  }

  /// Regista a pesquisa para o painel "KPIs de pesquisa" (client_search_history
  /// estava a 0 linhas a 15/10: nada o escrevia). Já, quando o cliente escolhe
  /// um resultado ou carrega em pesquisar; parado sem tocar, pelo [_registo]
  /// ao fim de uns segundos. Sem sessão, o RPC recusa e ignora-se.
  void _registar() => _registo.registarJa(_q);

  /// Barbearias e salões: são poucos e já estão no [ServicesStore], por isso
  /// filtram-se aqui, pelo nome, pela descrição e pelo tipo. Chamado no build
  /// com a lista vista por `watch`: se os prestadores chegarem depois de o
  /// cliente escrever, a secção aparece sozinha.
  List<ServiceProviderModel> _servicosDaPesquisa(
      String q, List<ServiceProviderModel> prestadores) {
    final n = normalizarTexto(q);
    if (n.length < 2) return const [];
    const tipos = {'barbershop': 'barbearia barbeiro', 'beauty': 'beleza salao'};
    return prestadores.where((p) {
      final texto = normalizarTexto(
          '${p.name} ${p.description ?? ''} ${tipos[p.category] ?? p.category ?? ''}');
      return texto.contains(n);
    }).toList();
  }

  void _usarTermo(String t) {
    _ctrl.text = t;
    _ctrl.selection = TextSelection.collapsed(offset: t.length);
    _mudou(t);
  }

  Future<void> _procurar(String q) async {
    final n = ++_pedido;
    setState(() {
      _aProcurar = true;
      _falhou = false;
    });
    final store = context.read<RestaurantStore>();
    try {
      final res = await HomeFeedService.instance.pesquisar(q.trim());
      if (!mounted || n != _pedido) return;
      final porId = {for (final r in store.restaurants) r.id: r};
      final lojas = <RestaurantModel>[];
      for (final m in res['lojas']!) {
        final r = porId[(m['id'] ?? '').toString()];
        if (r != null && !lojas.contains(r)) lojas.add(r);
      }
      // Sinónimos que o banco não cobre: junta as lojas da mesma cozinha.
      final cozinha = cozinhaDaPesquisa(q);
      if (cozinha != null) {
        for (final r in store.restaurants) {
          if (!r.isOnline || lojas.contains(r)) continue;
          if (cozinhaChaves(r.cuisineType).contains(cozinha)) lojas.add(r);
        }
      }
      setState(() {
        _lojas = lojas;
        _produtos = res['produtos']!;
        _aProcurar = false;
      });
      _guardarRecente(q);
      // m11 (09/11): nada achado na lupa → fica registado para o painel.
      if (lojas.isEmpty && _produtos.isEmpty) {
        PesquisaAprendizagem.instance.semResultado(q, origem: 'lupa');
      } else {
        PesquisaAprendizagem.instance.comResultado();
      }
    } catch (e) {
      debugPrint('[pesquisa] $e');
      if (!mounted || n != _pedido) return;
      setState(() {
        // Sem rede não ficam à vista os resultados da pesquisa anterior.
        _lojas = const [];
        _produtos = const [];
        _aProcurar = false;
        _falhou = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      resizeToAvoidBottomInset: true,
      appBar: BoraScreenAppBar(title: 'Pesquisar'.tr),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Spacing.lg, Spacing.md, Spacing.lg, Spacing.sm),
            child: Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
              decoration: BoxDecoration(
                color: context.tema.superficie2,
                borderRadius: BorderRadius.circular(Radii.pill),
                border: Border.all(color: context.tema.divisor),
              ),
              child: Row(
                children: [
                  Icon(Icons.search,
                      color: context.tema.textoSecundario, size: 22),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: _mudou,
                      onSubmitted: (v) {
                        _debounce?.cancel();
                        if (modoDaLupa(v) == ModoLupa.pesquisa) {
                          _registar();
                          _procurar(v);
                        }
                      },
                      decoration: InputDecoration(
                        // Bora Motorista so se anuncia a quem tem acesso (30/09)
                        // e com o interruptor tvde_app_visivel aberto (04/11).
                        hintText: context.watch<TvdeStore>().mostrarBoraMotorista
                            ? 'Lojas, produtos, serviços, motorista…'.tr
                            : 'Lojas, produtos e serviços…'.tr,
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  if (_q.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: 'Limpar'.tr,
                      onPressed: () => _usarTermo(''),
                    ),
                ],
              ),
            ),
          ),
          // nota-90 B18 (06/12/2026): Destaque Bora no topo da pesquisa, só
          // com resultados à vista e a etiqueta "Patrocinado". Some com o
          // interruptor desligado.
          if (modoDaLupa(_q) == ModoLupa.pesquisa)
            const DestaqueBoraFaixa(lugar: DestaqueLugar.pesquisa),
          Expanded(
            child: switch (modoDaLupa(_q)) {
              ModoLupa.vazio => _sugestoes(),
              ModoLupa.sugestoes => _sugestoesDaLupa(),
              ModoLupa.pesquisa => _resultados(),
            },
          ),
        ],
      ),
    );
  }

  // ─── Antes de escrever ─────────────────────────────────────────────────

  Widget _sugestoes() {
    final store = context.watch<RestaurantStore>();
    final contagem = <String, int>{};
    for (final r in store.restaurants) {
      if (!r.isOnline || !r.belongsTo(BusinessCategory.restaurant)) continue;
      for (final k in cozinhaChaves(r.cuisineType)) {
        contagem[k] = (contagem[k] ?? 0) + 1;
      }
    }
    final cozinhas = contagem.entries.where((e) => e.value >= 2).toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
          Spacing.lg, Spacing.sm, Spacing.lg, Spacing.xxxl),
      children: [
        if (_recentes.isNotEmpty) ...[
          Row(
            children: [
              Expanded(child: _Cabecalho(texto: 'Pesquisas recentes'.tr)),
              TextButton(
                onPressed: _limparRecentes,
                child: Text('Limpar'.tr),
              ),
            ],
          ),
          for (final r in _recentes)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history, size: 20),
              title: Text(r),
              onTap: () => _usarTermo(r),
            ),
          const SizedBox(height: Spacing.md),
        ],
        _Cabecalho(texto: 'Categorias'.tr),
        const SizedBox(height: Spacing.sm),
        Wrap(
          spacing: Spacing.sm,
          runSpacing: Spacing.sm,
          children: [
            for (final e in categoriasDestino.entries)
              // Bora Motorista so aparece a quem tem acesso (regra 30/09).
              // Casa (31/10) so com a categoria aberta (nasce desligada).
              if ((e.key != 'motorista' ||
                      context.watch<TvdeStore>().mostrarBoraMotorista) &&
                  (e.key != 'casa' || context.watch<CasaStore>().enabled))
              ActionChip(
                label: Text(e.value.tr),
                onPressed: () => abrirCategoria(context, e.key),
              ),
          ],
        ),
        if (cozinhas.isNotEmpty) ...[
          const SizedBox(height: Spacing.lg),
          _Cabecalho(texto: 'Cozinhas populares'.tr),
          const SizedBox(height: Spacing.sm),
          Wrap(
            spacing: Spacing.sm,
            runSpacing: Spacing.sm,
            children: [
              for (final c in cozinhas.take(12))
                ActionChip(
                  label: Text(nomeCozinha(c.key)),
                  onPressed: () => _usarTermo(nomeCozinha(c.key)),
                ),
            ],
          ),
        ],
      ],
    );
  }

  // ─── 1-2 letras: sugestões (lupa-sugestoes 17/11) ──────────────────────

  Widget _sugestoesDaLupa() {
    // Os atalhos (motorista, limpeza…) continuam à mão, como nos resultados.
    final tvde = context.watch<TvdeStore>().mostrarBoraMotorista;
    final casa = context.watch<CasaStore>().enabled;
    final atalhos = _atalhos
        .where((k) => (k != 'motorista' || tvde) && (k != 'casa' || casa))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (atalhos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Spacing.lg, Spacing.sm, Spacing.lg, 0),
            child: Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.sm,
              children: [
                for (final k in atalhos)
                  ActionChip(
                    avatar: Icon(_iconeAtalho(k), size: 18),
                    label: Text(categoriasDestino[k]!.tr),
                    onPressed: () {
                      _registar();
                      abrirCategoria(context, k);
                    },
                  ),
              ],
            ),
          ),
        Expanded(
          child: LupaSugestoesPainel(
            texto: _q,
            aoEscolher: _escolherSugestao,
          ),
        ),
      ],
    );
  }

  /// Tocou numa sugestão: loja → abre a loja; o resto → pesquisa completa
  /// com esse texto, já, sem esperar.
  void _escolherSugestao(SugestaoLupa s) {
    if (s.tipo == TipoSugestao.loja) {
      final id = s.ref ?? s.restaurantId;
      final store = context.read<RestaurantStore>();
      for (final r in store.restaurants) {
        if (r.id == id) {
          _registo.registarJa(s.texto);
          abrirLoja(context, r);
          return;
        }
      }
    }
    _usarTermo(s.texto);
    _debounce?.cancel();
    if (modoDaLupa(s.texto) == ModoLupa.pesquisa) {
      _registar();
      _procurar(s.texto);
    }
  }

  // ─── Resultados ────────────────────────────────────────────────────────

  Widget _resultados() {
    // Bora Motorista so aparece a quem tem acesso (regra 30/09) e com o
    // interruptor tvde_app_visivel aberto (04/11/2026).
    final tvde = context.watch<TvdeStore>().mostrarBoraMotorista;
    // Casa (31/10): só com a categoria aberta, como o ladrilho da home.
    final casa = context.watch<CasaStore>().enabled;
    final atalhos = _atalhos
        .where((k) => (k != 'motorista' || tvde) && (k != 'casa' || casa))
        .toList();
    final prestadores = _servicosDaPesquisa(
        _q, context.watch<ServicesStore>().providers);
    final temExtra = atalhos.isNotEmpty || prestadores.isNotEmpty;
    if (_aProcurar && _lojas.isEmpty && _produtos.isEmpty && !temExtra) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_falhou && !temExtra) {
      return _Vazio(
        texto: 'Não foi possível pesquisar agora. Verifica a ligação.'.tr,
        acao: TextButton(
          onPressed: () => _procurar(_q),
          child: Text('Tentar outra vez'.tr),
        ),
      );
    }
    if (_lojas.isEmpty && _produtos.isEmpty && !temExtra) {
      // m11 (09/11): nunca beco sem saída — "Pede ao Amigo" e as sugestões.
      return PesquisaSemResultado(
        termo: _q,
        extra: Wrap(
          spacing: Spacing.sm,
          children: [
            for (final s in const ['Pizza', 'Sushi', 'Açaí', 'Leite'])
              ActionChip(label: Text(s), onPressed: () => _usarTermo(s)),
          ],
        ),
      );
    }

    final restaurantes =
        _lojas.where((r) => r.category == BusinessCategory.restaurant ||
            r.category == BusinessCategory.festas ||
            r.category == BusinessCategory.sobremesa);
    final mercados =
        _lojas.where((r) => r.category == BusinessCategory.supermarket);
    final lojas = _lojas.where((r) => r.category == BusinessCategory.store);
    final farmacias =
        _lojas.where((r) => r.category == BusinessCategory.pharmacy);
    final servicos = _lojas.where((r) => r.category == BusinessCategory.beauty);

    final store = context.read<RestaurantStore>();
    final porId = {for (final r in store.restaurants) r.id: r};

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
          Spacing.lg, Spacing.sm, Spacing.lg, Spacing.xxxl),
      children: [
        if (_falhou)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Não foi possível pesquisar agora. Verifica a ligação.'.tr,
                    style: TextStyle(
                        fontSize: 13, color: context.tema.textoSecundario),
                  ),
                ),
                TextButton(
                  onPressed: () => _procurar(_q),
                  child: Text('Tentar outra vez'.tr),
                ),
              ],
            ),
          ),
        if (atalhos.isNotEmpty) ...[
          _Cabecalho(texto: 'Ir para'.tr),
          const SizedBox(height: Spacing.sm),
          Wrap(
            spacing: Spacing.sm,
            runSpacing: Spacing.sm,
            children: [
              for (final k in atalhos)
                ActionChip(
                  avatar: Icon(_iconeAtalho(k), size: 18),
                  label: Text(categoriasDestino[k]!.tr),
                  onPressed: () {
                    _registar();
                    abrirCategoria(context, k);
                  },
                ),
            ],
          ),
          const SizedBox(height: Spacing.md),
        ],
        ..._grupo('Restaurantes'.tr, restaurantes),
        ..._grupo('Supermercados'.tr, mercados),
        ..._grupo('Lojas'.tr, lojas),
        ..._grupo('Farmácia'.tr, farmacias),
        ..._grupo('Beleza'.tr, servicos),
        if (prestadores.isNotEmpty) ...[
          _Cabecalho(texto: 'Serviços'.tr),
          const SizedBox(height: Spacing.sm),
          for (final p in prestadores)
            _ServicoLinha(provider: p, aoAbrir: _registar),
          const SizedBox(height: Spacing.md),
        ],
        if (_produtos.isNotEmpty) ...[
          _Cabecalho(texto: 'Produtos'.tr),
          const SizedBox(height: Spacing.sm),
          for (final p in _produtos)
            _ProdutoLinha(
                produto: p,
                loja: porId[p['restaurant_id']],
                aoAbrir: _registar),
        ],
      ],
    );
  }

  IconData _iconeAtalho(String chave) => switch (chave) {
        'motorista' => Icons.local_taxi_outlined,
        'limpeza' => Icons.cleaning_services_outlined,
        'casa' => Icons.handyman_outlined,
        'servicos' => Icons.content_cut,
        'supermercados' => Icons.shopping_cart_outlined,
        'farmacia' => Icons.local_pharmacy_outlined,
        'festas' => Icons.celebration_outlined,
        'sobremesas' => Icons.icecream_outlined,
        'lojas' => Icons.storefront_outlined,
        _ => Icons.restaurant_outlined,
      };

  List<Widget> _grupo(String titulo, Iterable<RestaurantModel> lojas) {
    if (lojas.isEmpty) return const [];
    return [
      _Cabecalho(texto: titulo),
      const SizedBox(height: Spacing.sm),
      for (final r in lojas)
        RestaurantTile(
            business: r,
            onTap: () {
              _registar();
              abrirLoja(context, r);
            }),
      const SizedBox(height: Spacing.md),
    ];
  }
}

class _Cabecalho extends StatelessWidget {
  const _Cabecalho({required this.texto});
  final String texto;

  @override
  Widget build(BuildContext context) => Text(
        texto,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: context.tema.texto,
        ),
      );
}

class _Vazio extends StatelessWidget {
  const _Vazio({required this.texto, this.acao});
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(Spacing.xxl),
      children: [
        Icon(Icons.search_off,
            size: 56, color: context.tema.textoSecundario.withValues(alpha: 0.4)),
        const SizedBox(height: Spacing.md),
        Text(
          texto,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: context.tema.textoSecundario),
        ),
        if (acao != null) ...[
          const SizedBox(height: Spacing.md),
          Center(child: acao!),
        ],
      ],
    );
  }
}

class _ProdutoLinha extends StatelessWidget {
  const _ProdutoLinha(
      {required this.produto, required this.loja, required this.aoAbrir});

  final Map<String, dynamic> produto;
  final RestaurantModel? loja;
  final VoidCallback aoAbrir;

  @override
  Widget build(BuildContext context) {
    final nome = (produto['name'] ?? '').toString();
    final lojaNome = loja?.name ??
        (produto['restaurant_name'] ?? '').toString();
    final foto = (produto['photo_url'] ?? '').toString();
    final base = (produto['price'] as num?)?.toDouble() ?? 0;
    final emBreve = loja?.comingSoon ?? (produto['coming_soon'] == true);
    // Preço exibido = cobrado: o mesmo caminho dos ecrãs das lojas.
    final preco = loja == null || base <= 0
        ? null
        : PricingService.applyMarkup(base, loja!.isPartner);

    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: Material(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.tema.raioMd),
          onTap: () {
            aoAbrir();
            abrirProduto(context, (produto['id'] ?? '').toString());
          },
          child: Padding(
            padding: const EdgeInsets.all(Spacing.sm),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(context.tema.raioSm),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: foto.isEmpty
                        ? ColoredBox(
                            color: context.tema.superficie2,
                            child: Icon(Icons.fastfood_outlined,
                                color: context.tema.textoSuave),
                          )
                        : CachedNetworkImage(
                            imageUrl: foto,
                            fit: BoxFit.cover,
                            memCacheWidth: 168,
                            errorWidget: (_, __, ___) =>
                                ColoredBox(color: context.tema.superficie2),
                          ),
                  ),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nome,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(lojaNome,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: context.tema.textoSecundario)),
                      if (emBreve) ...[
                        const SizedBox(height: 4),
                        const ComingSoonChip(dense: true),
                      ],
                    ],
                  ),
                ),
                if (preco != null)
                  Text(
                    eur(preco),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServicoLinha extends StatelessWidget {
  const _ServicoLinha({required this.provider, required this.aoAbrir});

  final ServiceProviderModel provider;
  final VoidCallback aoAbrir;

  @override
  Widget build(BuildContext context) {
    final foto = (provider.photoUrl ?? '').trim();
    final tipo = switch (provider.category) {
      'barbershop' => 'Barbearia'.tr,
      'beauty' => 'Beleza'.tr,
      _ => 'Serviços'.tr,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: Material(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.tema.raioMd),
          onTap: () {
            aoAbrir();
            Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => ProviderDetailScreen(provider: provider)),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(Spacing.sm),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(context.tema.raioSm),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: foto.isEmpty
                        ? ColoredBox(
                            color: context.tema.superficie2,
                            child: Icon(Icons.content_cut,
                                color: context.tema.textoSuave),
                          )
                        : CachedNetworkImage(
                            imageUrl: foto,
                            fit: BoxFit.cover,
                            memCacheWidth: 168,
                            errorWidget: (_, __, ___) =>
                                ColoredBox(color: context.tema.superficie2),
                          ),
                  ),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(provider.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(tipo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: context.tema.textoSecundario)),
                      if (provider.comingSoon) ...[
                        const SizedBox(height: 4),
                        const ComingSoonChip(dense: true),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: context.tema.textoSuave),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
