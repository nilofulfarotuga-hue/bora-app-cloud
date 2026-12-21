// Link que enche o carrinho (13/12/2026, pedido do Danilo para o Guarda FC).
//
// FORMATO (o site do clube usa-o — não mudar sem avisar a sessão do site):
//   https://app.boraguarda.com/#/loja/<loja>?add=<product_id>&kit=principal|gr
//       &tam=S|M|L|XL|XXL&nome=SILVA&num=7&qtd=1
//
// - Cada `add` começa uma linha nova; os parâmetros que vêm a seguir (até ao
//   próximo `add`) são dessa linha. Pode haver vários `add` (máx. 10).
// - `kit` (só camisolas do clube): escolhe a camisola principal ou a de
//   guarda-redes, seja qual for o `add` das duas.
// - `tam` é obrigatório nos produtos com tamanho; `nome`, `num` e `qtd` são
//   opcionais (`qtd` de 1 a 10, por defeito 1).
// - `reservar=1`: abre logo a reserva de mesa da loja (21/12/2026, sites dos
//   parceiros). Loja sem reservas ligadas: fica no ecrã da loja.
// - `demo=<chave>`: demonstração de uma loja escondida (ver VitrineDemo).
// - O PREÇO É SEMPRE O DO SERVIDOR (produto + opções carregados da loja);
//   nada do link mexe no preço. Valores inválidos são ignorados com aviso.
import '../models/cart_item.dart';
import '../models/partner_product.dart';
import '../models/product_option.dart';
import '../l10n/tr.dart';
import 'pricing_service.dart';

/// A loja do Guarda FC.
const kLojaGuardaFc = 'guarda-fc-loja';

/// As duas camisolas do clube (os mesmos ids da ficha da camisola).
const kGfcKitPrincipal = 'gfc-camisola-principal-2026-27';
const kGfcKitGr = 'gfc-camisola-gr-2026-27';

class LinhaDoLink {
  LinhaDoLink(this.productId);
  final String productId;
  String? kit;
  String? tam;
  String? nome;
  String? num;
  String? qtd;
}

class LinkCarrinho {
  LinkCarrinho(this.linhas,
      {this.chaveDemo, this.cortadas = 0, this.codigoCheckout, this.reservar = false});

  /// 21/12/2026: `reservar=1` — o botão "Reservar mesa" do site do parceiro.
  final bool reservar;

  /// 14/12/2026: `checkout=<código>` — o pedido feito no site (carrinho +
  /// contacto) guardado no servidor (ver services/checkout_site.dart).
  final String? codigoCheckout;

  /// As linhas que o servidor validou (`site_checkout_ler`), no formato do
  /// link: [{"add","kit","tam","nome","num","qtd"}].
  static LinkCarrinho deItens(Object? itens) {
    final linhas = <LinhaDoLink>[];
    if (itens is List) {
      for (final e in itens) {
        if (e is! Map || linhas.length >= maxLinhas) continue;
        final id = (e['add'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        String? t(String k) {
          final v = e[k]?.toString().trim();
          return v == null || v.isEmpty ? null : v;
        }

        linhas.add(LinhaDoLink(id)
          ..kit = t('kit')
          ..tam = t('tam')
          ..nome = t('nome')
          ..num = t('num')
          ..qtd = t('qtd'));
      }
    }
    return LinkCarrinho(linhas);
  }

  static const int maxLinhas = 10;
  static const int maxQtd = 10;

  final List<LinhaDoLink> linhas;
  final String? chaveDemo;

  /// Linhas a mais que ficaram de fora (acima de [maxLinhas]).
  final int cortadas;

  bool get vazio => linhas.isEmpty;

  static const _campos = {'kit', 'tam', 'nome', 'num', 'qtd'};

  /// Lê a parte depois do `?` (com ou sem o `?`), pela ordem em que vem.
  ///
  /// 14/12/2026 (2 camisolas, só entrou a última): o Flutter refaz a rota que
  /// chega com a app aberta (App Link no Android, troca do # na web, `/l/`)
  /// com `Uri(queryParameters: uri.queryParametersAll)` e AGRUPA os
  /// parâmetros pelo nome: `add=A&add=B&kit=a&kit=b&tam=M&tam=M…`. Nessa
  /// forma (vários `add` seguidos e campos repetidos) os campos vão por
  /// posição: o 1.º `kit` com o 1.º `add`, o 2.º com o 2.º. O site manda
  /// sempre as 6 chaves em cada linha, por isso as posições batem.
  static LinkCarrinho ler(String? query) {
    final linhas = <LinhaDoLink>[];
    String? demo;
    String? checkout;
    var reservar = false;
    var cortadas = 0;
    var q = query ?? '';
    final i = q.indexOf('?');
    if (i >= 0) q = q.substring(i + 1);

    final pares = <(String, String)>[];
    for (final par in q.split('&')) {
      if (par.isEmpty) continue;
      final eq = par.indexOf('=');
      final chave = (eq < 0 ? par : par.substring(0, eq)).trim().toLowerCase();
      try {
        pares.add((chave, eq < 0 ? '' : Uri.decodeQueryComponent(par.substring(eq + 1)).trim()));
      } catch (_) {
        continue;
      }
    }

    var addsSeguidos = false;
    for (var k = 0; k + 1 < pares.length; k++) {
      if (pares[k].$1 == 'add' && pares[k + 1].$1 == 'add') addsSeguidos = true;
    }
    final vezes = <String, int>{};
    for (final (chave, _) in pares) {
      if (_campos.contains(chave)) vezes[chave] = (vezes[chave] ?? 0) + 1;
    }
    final agrupado = addsSeguidos && vezes.values.any((n) => n > 1);

    // Cada `add` tem uma posição (mesmo os vazios e os cortados, para as
    // posições dos campos agrupados baterem certo).
    final porPosicao = <LinhaDoLink?>[];
    final usados = <String, int>{};
    LinhaDoLink? atual;
    for (final (chave, valor) in pares) {
      switch (chave) {
        case 'add':
          if (valor.isEmpty) {
            atual = null;
          } else if (linhas.length >= maxLinhas) {
            cortadas++;
            atual = null;
          } else {
            atual = LinhaDoLink(valor);
            linhas.add(atual);
          }
          porPosicao.add(atual);
        case 'demo':
          if (valor.isNotEmpty) demo = valor;
        case 'checkout':
          if (valor.isNotEmpty) checkout = valor;
        case 'reservar':
          reservar = valor == '1';
        default:
          if (!_campos.contains(chave)) break;
          LinhaDoLink? alvo = atual;
          if (agrupado) {
            final n = usados[chave] ?? 0;
            usados[chave] = n + 1;
            alvo = n < porPosicao.length ? porPosicao[n] : null;
          }
          if (alvo == null) break;
          switch (chave) {
            case 'kit':
              alvo.kit = valor;
            case 'tam':
              alvo.tam = valor;
            case 'nome':
              alvo.nome = valor;
            case 'num':
              alvo.num = valor;
            case 'qtd':
              alvo.qtd = valor;
          }
      }
    }
    return LinkCarrinho(linhas,
        chaveDemo: demo, cortadas: cortadas, codigoCheckout: checkout, reservar: reservar);
  }
}

class ResultadoLink {
  const ResultadoLink(this.itens, this.avisos);
  final List<CartItem> itens;
  final List<String> avisos;
}

/// Transforma as linhas do link em itens do carrinho, com os produtos e os
/// grupos de opções que vieram do servidor. Puro (sem rede) para se testar.
ResultadoLink montarItensDoLink(
  LinkCarrinho link, {
  required List<PartnerProduct> produtos,
  required Map<String, List<ProductOptionGroup>> grupos,
  required bool isPartnerStore,
}) {
  final itens = <CartItem>[];
  final avisos = <String>[];
  if (link.cortadas > 0) {
    avisos.add('O link tem mais de {0} produtos: só entraram os primeiros.'
        .trArgs([LinkCarrinho.maxLinhas]));
  }
  final porId = {for (final p in produtos) p.id: p};
  for (final l in link.linhas) {
    var id = l.productId;
    final kit = l.kit?.toLowerCase();
    if (kit != null && kit.isNotEmpty) {
      if (kit != 'principal' && kit != 'gr') {
        avisos.add('Kit inválido no link: {0} (ignorado).'.trArgs([l.kit!]));
      } else if (id == kGfcKitPrincipal || id == kGfcKitGr) {
        id = kit == 'gr' ? kGfcKitGr : kGfcKitPrincipal;
      }
    }
    final p = porId[id];
    if (p == null) {
      avisos.add('Este produto do link não existe nesta loja: {0}.'.trArgs([id]));
      continue;
    }
    if (!p.isAvailable) {
      avisos.add('{0} está esgotado.'.trArgs([p.name]));
      continue;
    }
    var qtd = 1;
    if (l.qtd != null && l.qtd!.isNotEmpty) {
      final n = int.tryParse(l.qtd!);
      if (n == null || n < 1 || n > LinkCarrinho.maxQtd) {
        avisos.add('Quantidade inválida no link: {0} (fica 1).'.trArgs([l.qtd!]));
      } else {
        qtd = n;
      }
    }
    final gs = grupos[p.id] ?? const <ProductOptionGroup>[];
    final tamanhos = gs.where((g) => g.inputTipo == null && g.isRequired).toList();
    final outrosObrigatorios =
        gs.where((g) => g.inputTipo != null && g.isRequired).toList();
    if (tamanhos.length > 1 || outrosObrigatorios.isNotEmpty) {
      avisos.add('{0} tem opções para escolher: abre-o na loja.'.trArgs([p.name]));
      continue;
    }
    final opcoes = <SelectedOption>[];
    var extras = 0.0;
    if (tamanhos.length == 1) {
      final g = tamanhos.single;
      final t = (l.tam ?? '').toUpperCase();
      if (t.isEmpty) {
        avisos.add('Falta o tamanho de {0} no link.'.trArgs([p.name]));
        continue;
      }
      final it = g.items
          .where((i) => i.isAvailable && i.name.toUpperCase() == t)
          .firstOrNull;
      if (it == null) {
        avisos.add('Tamanho inválido no link: {0}.'.trArgs([l.tam!]));
        continue;
      }
      opcoes.add(SelectedOption(group: g.name, items: [it.name]));
      extras += it.priceAdd;
    }
    final gNome = gs.where((g) => g.inputTipo == 'texto').firstOrNull;
    final nome = (l.nome ?? '').trim().toUpperCase();
    if (nome.isNotEmpty) {
      if (gNome == null || gNome.items.isEmpty || !gNome.textoValido(nome)) {
        avisos.add('Nome inválido no link: {0} (ignorado).'.trArgs([l.nome!]));
      } else {
        opcoes.add(SelectedOption(
            group: gNome.name, items: [gNome.items.first.name], texto: nome));
        extras += gNome.items.first.priceAdd;
      }
    }
    final gNum = gs.where((g) => g.inputTipo == 'numero').firstOrNull;
    final numTxt = (l.num ?? '').trim();
    if (numTxt.isNotEmpty) {
      final n = int.tryParse(numTxt);
      final limpo = n == null ? numTxt : '$n';
      if (gNum == null || gNum.items.isEmpty || n == null || !gNum.textoValido(limpo)) {
        avisos.add('Número inválido no link: {0} (ignorado).'.trArgs([l.num!]));
      } else {
        opcoes.add(SelectedOption(
            group: gNum.name, items: [gNum.items.first.name], texto: limpo));
        extras += gNum.items.first.priceAdd;
      }
    }
    // Exibido = cobrado (como na ficha): (base + extras) com a regra da loja.
    itens.add(CartItem(
      productId: p.id,
      name: p.name,
      price: PricingService.applyMarkup(p.price + extras, isPartnerStore),
      basePrice: p.price,
      quantity: qtd,
      selectedOptions: opcoes,
      ageRestricted: p.ageRestricted,
      variableWeight: p.variableWeight,
      depositUnits: p.depositUnits,
    ));
  }
  return ResultadoLink(itens, avisos);
}

/// O link `reservar=1` abre mesmo a reserva? Só com as reservas ligadas; numa
/// loja "Abre em breve" só com a chave da demonstração (é para o dono ver).
bool linkAbreReserva({
  required bool pedido,
  required bool parceira,
  required bool reservasLigadas,
  required bool emBreve,
  required bool demonstracao,
}) =>
    pedido && parceira && reservasLigadas && (!emBreve || demonstracao);
