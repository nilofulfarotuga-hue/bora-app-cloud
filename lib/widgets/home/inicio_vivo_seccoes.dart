// PÁGINA INICIAL VIVA (nota-90-2026-12-05 · B10) — as secções novas da página
// inicial do cliente: a faixa do evento de hoje, o cartão com atalhos (destaque
// da hora e sugestão do tempo) e o "Para ti".
//
// Regra do bloco: tudo o que aparece é clicável e leva à página de venda certa
// (loja, categoria, cozinha, produto ou a pesquisa já com o termo). Nada
// decorativo morto: o que não tem para onde ir não se desenha.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/bora_lang.dart';
import '../../l10n/tr.dart';
import '../../models/inicio_vivo.dart';
import '../../models/restaurant_model.dart';
import '../../stores/inicio_vivo_store.dart';
import '../../stores/restaurant_store.dart';
import '../../utils/cozinhas.dart';
import '../../utils/home_destino.dart';
import '../../utils/inicio_vivo.dart';

/// Abre um destino (`abrirDestino`). Trocável nos testes.
typedef AbrirDestinoInicio = void Function(String tipo, String destino);

void _abrir(BuildContext context, AbrirDestinoInicio? outro, String tipo,
    String destino) {
  if (outro != null) {
    outro(tipo, destino);
    return;
  }
  abrirDestino(context, tipo: tipo, destino: destino);
}

/// As chaves de cozinha que hoje têm pelo menos uma loja a vender (online e
/// sem "Em breve"). Serve para [atalhosComSaida].
Set<String> cozinhasComLojas(Iterable<RestaurantModel> lojas) => {
      for (final r in lojas)
        if (r.isOnline &&
            !r.comingSoon &&
            r.belongsTo(BusinessCategory.restaurant))
          ...cozinhaChaves(r.cuisineType),
    };

IconData iconeDaFaixa(FaixaHoraria faixa) => switch (faixa) {
      FaixaHoraria.pequenoAlmoco => Icons.free_breakfast_outlined,
      FaixaHoraria.almoco => Icons.restaurant_outlined,
      FaixaHoraria.lanche => Icons.bakery_dining_outlined,
      FaixaHoraria.jantar => Icons.dinner_dining_outlined,
      FaixaHoraria.noite => Icons.nightlight_outlined,
    };

IconData iconeDoTempo(EstadoDoTempo? estado) => switch (estado) {
      EstadoDoTempo.chuvaEFrio || EstadoDoTempo.chuva => Icons.umbrella_outlined,
      EstadoDoTempo.frio => Icons.ac_unit,
      EstadoDoTempo.calor => Icons.wb_sunny_outlined,
      EstadoDoTempo.ameno || null => Icons.wb_cloudy_outlined,
    };

IconData _iconeDoEvento(String tipo) => switch (tipo) {
      'feriado_nacional' || 'feriado_municipal' => Icons.celebration_outlined,
      _ => Icons.event_outlined,
    };

/// Faixa discreta do evento de hoje (feriado ou outro dia especial). Um toque
/// leva ao destino escolhido no painel.
class FaixaEventoInicio extends StatelessWidget {
  const FaixaEventoInicio({super.key, required this.evento, this.aoAbrir});

  final EventoInicio evento;
  final AbrirDestinoInicio? aoAbrir;

  @override
  Widget build(BuildContext context) {
    final ingles = BoraLang.isEnglish;
    final titulo = evento.tituloNoIdioma(ingles: ingles);
    final subtitulo = evento.subtituloNoIdioma(ingles: ingles);
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.md),
      child: Semantics(
        button: true,
        label: titulo,
        child: Material(
          color: AppColors.primaryWash,
          borderRadius: BorderRadius.circular(Radii.md),
          child: InkWell(
            key: const Key('inicio_vivo_evento'),
            borderRadius: BorderRadius.circular(Radii.md),
            onTap: () =>
                _abrir(context, aoAbrir, evento.tipoDestino, evento.destino),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.md, vertical: Spacing.sm),
              child: Row(
                children: [
                  Icon(_iconeDoEvento(evento.tipo),
                      size: 20, color: AppColors.primaryDark),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (subtitulo != null)
                          Text(
                            subtitulo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      color: AppColors.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cartão com título, uma linha e atalhos: serve o destaque da hora e a
/// sugestão do tempo. Sem atalhos com saída não se desenha.
class CartaoAtalhosInicio extends StatelessWidget {
  const CartaoAtalhosInicio({
    super.key,
    required this.cartao,
    required this.icone,
    this.aoAbrir,
  });

  final CartaoInicio cartao;
  final IconData icone;
  final AbrirDestinoInicio? aoAbrir;

  @override
  Widget build(BuildContext context) {
    if (cartao.atalhos.isEmpty) return const SizedBox.shrink();
    // A altura dos botões cresce com o tamanho de letra do telemóvel.
    final altura = MediaQuery.textScalerOf(context).scale(20) + 16;
    // 16/12/2026 (titulos-escuro): título e linha estão direto sobre o fundo
    // da página; na cara nova seguem a cor de texto do tema (lê-se em escuro).
    final tema = context.tema;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, size: 20, color: AppColors.primary),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(
                  cartao.titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: tema.ehCaraNova ? tema.texto : AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.xxs),
          Text(
            cartao.subtitulo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 12,
                color: tema.ehCaraNova
                    ? tema.textoSecundario
                    : AppColors.textSecondary),
          ),
          const SizedBox(height: Spacing.sm),
          SizedBox(
            height: altura,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: cartao.atalhos.length,
              separatorBuilder: (_, __) => const SizedBox(width: Spacing.sm),
              itemBuilder: (context, i) {
                final a = cartao.atalhos[i];
                return _BotaoAtalho(
                  key: Key('atalho_${a.tipo}_${a.destino}'),
                  rotulo: a.rotulo,
                  onTap: () => _abrir(context, aoAbrir, a.tipo, a.destino),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BotaoAtalho extends StatelessWidget {
  const _BotaoAtalho({super.key, required this.rotulo, required this.onTap});

  final String rotulo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: rotulo,
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        shape: const StadiumBorder(
          side: BorderSide(color: AppColors.primaryLight),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
            child: Center(
              child: Text(
                rotulo,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryDark,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Para ti": os pratos que a pessoa mais pede (um toque abre o prato na loja)
/// e as lojas dela e parecidas (um toque abre a loja). Só entram lojas que
/// estão na lista de lojas à venda ([lojasPorId]); sem nada, não se desenha.
class ParaTiInicio extends StatelessWidget {
  const ParaTiInicio({
    super.key,
    required this.dados,
    required this.lojasPorId,
    this.aoAbrirPrato,
    this.aoAbrirLoja,
  });

  final ParaTi dados;
  final Map<String, RestaurantModel> lojasPorId;
  final void Function(PratoParaTi prato)? aoAbrirPrato;
  final void Function(RestaurantModel loja)? aoAbrirLoja;

  bool _aVenda(RestaurantModel? r) => r != null && r.isOnline && !r.comingSoon;

  @override
  Widget build(BuildContext context) {
    final cartoes = <Widget>[];
    for (final p in dados.pratos) {
      final loja = lojasPorId[p.restaurantId];
      if (!_aVenda(loja)) continue;
      cartoes.add(_CartaoParaTi(
        key: Key('para_ti_prato_${p.productId}'),
        icone: Icons.restaurant_menu,
        titulo: p.nome,
        linha: p.vezes > 1
            ? '{0} · pediste {1} vezes'.trArgs([loja!.name, p.vezes])
            : loja!.name,
        onTap: () {
          final f = aoAbrirPrato;
          if (f != null) {
            f(p);
          } else {
            abrirProduto(context, p.productId);
          }
        },
      ));
    }
    for (final l in dados.lojas) {
      final loja = lojasPorId[l.id];
      if (!_aVenda(loja)) continue;
      cartoes.add(_CartaoParaTi(
        key: Key('para_ti_loja_${l.id}'),
        icone: Icons.storefront_outlined,
        titulo: loja!.name,
        linha: !l.habitual
            ? 'Parecida com as que pedes'.tr
            : l.vezes > 1
                ? 'Pediste {0} vezes'.trArgs([l.vezes])
                : 'Já pediste aqui'.tr,
        onTap: () {
          final f = aoAbrirLoja;
          if (f != null) {
            f(loja);
          } else {
            abrirLoja(context, loja);
          }
        },
      ));
    }
    if (cartoes.isEmpty) return const SizedBox.shrink();
    final altura = MediaQuery.textScalerOf(context).scale(48) + 16;
    return Padding(
      key: const Key('inicio_vivo_para_ti'),
      padding: const EdgeInsets.only(bottom: Spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Para ti'.tr,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              // 16/12/2026 (titulos-escuro): direto sobre o fundo da página.
              color: context.tema.ehCaraNova
                  ? context.tema.texto
                  : AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: Spacing.xs),
          SizedBox(
            height: altura < 60 ? 60 : altura,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: cartoes.length,
              separatorBuilder: (_, __) => const SizedBox(width: Spacing.sm),
              itemBuilder: (_, i) => cartoes[i],
            ),
          ),
        ],
      ),
    );
  }
}

class _CartaoParaTi extends StatelessWidget {
  const _CartaoParaTi({
    super.key,
    required this.icone,
    required this.titulo,
    required this.linha,
    required this.onTap,
  });

  final IconData icone;
  final String titulo;
  final String linha;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: Semantics(
        button: true,
        label: '$titulo. $linha',
        excludeSemantics: true,
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(Radii.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.lg),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.md, vertical: Spacing.sm),
              child: Row(
                children: [
                  Icon(icone, size: 22, color: AppColors.primary),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          linha,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      color: AppColors.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Uma das secções vivas da página inicial (evento, tempo, destaque da hora ou
/// "Para ti"), desenhada a partir do [InicioVivoStore]. As outras secções
/// (habituais, check-in, categorias, receita, faixas, lojas) são as de sempre
/// e ficam com a própria página.
class SeccaoVivaInicio extends StatelessWidget {
  const SeccaoVivaInicio({
    super.key,
    required this.seccao,
    required this.store,
    this.lojas,
    this.aoAbrir,
    this.aoAbrirPrato,
    this.aoAbrirLoja,
  });

  final SeccaoInicio seccao;
  final InicioVivoStore store;

  /// As lojas à venda. Por omissão, as do `RestaurantStore`.
  final Iterable<RestaurantModel>? lojas;

  final AbrirDestinoInicio? aoAbrir;
  final void Function(PratoParaTi prato)? aoAbrirPrato;
  final void Function(RestaurantModel loja)? aoAbrirLoja;

  @override
  Widget build(BuildContext context) {
    switch (seccao) {
      case SeccaoInicio.evento:
        final evento = store.evento;
        if (evento == null) return const SizedBox.shrink();
        return FaixaEventoInicio(evento: evento, aoAbrir: aoAbrir);
      case SeccaoInicio.tempo:
        final cartao = store.cartaoDoTempo;
        if (cartao == null) return const SizedBox.shrink();
        return CartaoAtalhosInicio(
          key: const Key('inicio_vivo_tempo'),
          cartao: _comSaida(context, cartao),
          icone: iconeDoTempo(
              estadoDoTempo(store.tempo, limites: store.limites)),
          aoAbrir: aoAbrir,
        );
      case SeccaoInicio.destaqueDaHora:
        final faixa = store.faixa;
        return CartaoAtalhosInicio(
          key: const Key('inicio_vivo_destaque'),
          cartao: _comSaida(context, destaqueDaHora(faixa)),
          icone: iconeDaFaixa(faixa),
          aoAbrir: aoAbrir,
        );
      case SeccaoInicio.paraTi:
        return ParaTiInicio(
          dados: store.paraTi,
          lojasPorId: {for (final r in _lojas(context)) r.id: r},
          aoAbrirPrato: aoAbrirPrato,
          aoAbrirLoja: aoAbrirLoja,
        );
      case SeccaoInicio.habituais:
      case SeccaoInicio.checkin:
      case SeccaoInicio.categorias:
      case SeccaoInicio.receita:
      case SeccaoInicio.faixas:
      case SeccaoInicio.lojas:
        return const SizedBox.shrink();
    }
  }

  Iterable<RestaurantModel> _lojas(BuildContext context) =>
      lojas ?? context.watch<RestaurantStore>().restaurants;

  CartaoInicio _comSaida(BuildContext context, CartaoInicio c) => CartaoInicio(
        titulo: c.titulo,
        subtitulo: c.subtitulo,
        atalhos: atalhosComSaida(c.atalhos, cozinhasComLojas(_lojas(context))),
      );
}
