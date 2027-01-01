// BUG-OPCOES-ESTAFETA (2026-09-20, pedido real 9cba3644 — McDonald's): a
// lista de compras do estafeta reconstruía cada CartItem SÓ com id/nome/
// preço/quantidade e descartava `selected_options`, `selected_options_priced`
// e `basePrice` — o estafeta via "McMenu Big Mac" mas nunca o tamanho, a
// bebida, o acompanhamento, os complementos nem as remoções que o cliente
// escolheu. Este ficheiro é a fonte única dessa cópia e da apresentação das
// opções, pública para o teste de regressão (test/driver_item_options_test.dart).
//
// A6 ronda-fecho (2026-09-23): a apresentação deixou de passar por
// CartItem.displayOptions (que devolve SÓ a lista com preço quando ela
// existe) — [optionsForDriver] junta as escolhas grátis e os extras pagos.
import 'package:flutter/material.dart';

import '../l10n/tr.dart';
import '../models/cart_item.dart';
import '../models/product_option.dart';
import '../services/opcoes_legiveis.dart';
import '../services/tamanho_menu.dart';
import '../services/weight_portions.dart';

export '../services/opcoes_legiveis.dart'
    show ehGrupoTamanho, ehRemocao, ehRespostaNao;

/// Cópia defensiva dos items do pedido para a lista de compras do estafeta:
/// preserva TODOS os campos (incluindo opções e basePrice) em objects novos,
/// para o estado bought/unavailable da sheet não mutar os items do pedido
/// original. Era aqui que as opções se perdiam.
List<CartItem> copyOrderItemsForDriverSheet(List<CartItem> items) {
  return items
      .map((i) => CartItem(
            productId: i.productId,
            name: i.name,
            price: i.price,
            quantity: i.quantity,
            purchaseStatus: i.purchaseStatus,
            actualPrice: i.actualPrice,
            basePrice: i.basePrice,
            selectedOptions: i.selectedOptions,
            selectedOptionsPriced: i.selectedOptionsPriced,
            // fechar-app-15-11 (Bloco 3a): sem a versão crua do servidor o
            // estado das compras gravava os itens SEM `selected_options_priced`
            // e o preço de balcão perdia as opções. As marcas de maiores de 18
            // e de produto ao quilo perdiam-se pelo mesmo caminho.
            selectedOptionsPricedRaw: i.selectedOptionsPricedRaw,
            ageRestricted: i.ageRestricted,
            variableWeight: i.variableWeight,
            optionsPriceAdd: i.optionsPriceAdd,
            // Depósito Volta (09/11): sem isto o estado das compras gravava
            // `deposit_units: 0` por cima do que o servidor pôs no item.
            depositUnits: i.depositUnits,
            // 28/11/2026 (balcao-real): sem isto o estado das compras gravava
            // os itens sem o balcão real e o estafeta voltava a ver o preço
            // de catálogo.
            balcaoReal: i.balcaoReal,
          ))
      .toList();
}

/// As opções a listar ao estafeta por baixo do nome do produto: as escolhas
/// grátis (`selected_options` — "Sem cebola", "Sem molho") E os extras pagos
/// (`selected_options_priced` — "Chicken McNuggets 4 (+€2.30)"), juntos.
///
/// Não usa [CartItem.displayOptions] sozinho: esse getter devolve SÓ a lista
/// com preço quando ela existe — se o servidor gravar em
/// `selected_options_priced` apenas os grupos pagos, as escolhas grátis
/// desapareciam do ecrã do estafeta. Regra da junção: um grupo que está nas
/// duas listas entra UMA vez, na versão com preço (a do servidor, que diz o
/// que foi cobrado). A porção ao peso ([WeightPortions.kGroupName]) sai porque
/// já vai no nome ([WeightPortions.displayName]).
///
/// ORDEM (missão estafeta-nao-se-engana, 14/12/2026 — KFC: "a sequência vem
/// ao contrário da máquina"): antes saíam primeiro os grupos pagos e depois os
/// grátis, baralhado. Agora segue a ordem do quiosque:
///   1. o grupo do tamanho (nome com "Tamanho") vai sempre em primeiro;
///   2. com [ordemGrupos] (`product_option_groups.sort_order` deste produto,
///      nome do grupo → ordem) segue o catálogo; os grupos que não estão no
///      catálogo vão para o fim;
///   3. sem catálogo (ou para desempatar) fica a ordem do checkout
///      (`selected_options`, que o ecrã do produto grava pela ordem dos
///      grupos), e os grupos que só existem na lista com preço a seguir.
List<SelectedOption> optionsForDriver(
  CartItem item, {
  Map<String, int>? ordemGrupos,
}) {
  // 13/12/2026 (camisola): a versão com preço do servidor não traz o nome/
  // número escrito; [CartItem.displayOptions] junta-o pelo nome do grupo.
  final priced = item.selectedOptionsPriced.isEmpty
      ? const <SelectedOption>[]
      : item.displayOptions;
  final pricedPorGrupo = <String, SelectedOption>{
    for (final o in priced) o.group: o,
  };
  // Ordem do checkout: as escolhas locais primeiro, depois os só-pagos.
  final juntos = <SelectedOption>[];
  final vistos = <String>{};
  for (final o in item.selectedOptions) {
    if (!vistos.add(o.group)) continue;
    juntos.add(pricedPorGrupo[o.group] ?? o);
  }
  for (final o in priced) {
    if (vistos.add(o.group)) juntos.add(o);
  }
  final semPeso = juntos
      .where((o) => o.group != WeightPortions.kGroupName)
      .toList();
  final posCheckout = <String, int>{
    for (var i = 0; i < semPeso.length; i++) semPeso[i].group: i,
  };
  int chave(SelectedOption o) {
    if (ehGrupoTamanho(o.group)) return -1;
    final cat = ordemGrupos?[o.group];
    if (ordemGrupos != null && ordemGrupos.isNotEmpty) {
      return cat ?? (1 << 20);
    }
    return 0;
  }

  semPeso.sort((a, b) {
    final c = chave(a).compareTo(chave(b));
    if (c != 0) return c;
    return posCheckout[a.group]!.compareTo(posCheckout[b.group]!);
  });
  return semPeso;
}

/// 20/12/2026 (fecho-20-12, bloco 2): o tamanho do menu, bem visível em cada linha do estafeta.
/// Desde 01/01/2027 é só a palavra ("MÉDIO", "GRANDE"): menu médio = tudo médio, não é preciso
/// explicar. `null` quando o item não é um menu (sem grupo de tamanho com palavra de tamanho, ou sem bebida/acompanhamento).
String? avisoTamanhoMenu(CartItem item, {Map<String, int>? ordemGrupos}) {
  final opts = optionsForDriver(item, ordemGrupos: ordemGrupos);
  final eMenu = opts.any((o) {
    final g = o.group.toLowerCase();
    return g.contains('bebida') || g.contains('acompanhamento');
  });
  if (!eMenu) return null;
  for (final o in opts) {
    if (!ehGrupoTamanho(o.group) || o.items.isEmpty) continue;
    switch (tamanhoDoTexto(o.items.first)) {
      case TamanhoMenu.grande:
        return 'GRANDE'.tr;
      case TamanhoMenu.medio:
        return 'MÉDIO'.tr;
      case TamanhoMenu.pequeno:
        return 'PEQUENO'.tr;
      case null:
        return null;
    }
  }
  return null;
}

/// 14/11/2026 (B.6b): na lista do estafeta a opção diz só o que é ("Média
/// (18 peças)"); o preço já está somado no preço de balcão da linha, à
/// direita. Tira o sufixo " (+2,00 €)" que o modelo põe nas opções pagas.
String semPrecoDaOpcao(String item) =>
    item.replaceFirst(RegExp(r' \(\+[^()]*\)$'), '');

/// As linhas de opções de um item para o estafeta: ordem do quiosque
/// ([optionsForDriver]), sem preços, sem tamanho repetido num menu com tamanho,
/// e em texto que se percebe ao balcão ([linhasDasOpcoes]).
List<LinhaOpcao> linhasParaEstafeta(CartItem item, {Map<String, int>? ordemGrupos}) {
  // 20/12 (fecho-20-12, bloco 2): num menu com tamanho, a bebida e o acompanhamento aparecem sem
  // tamanho ("Coca-Cola", não "Coca-Cola Média" num menu Grande); a faixa do tamanho diz o resto.
  final menuComTamanho = avisoTamanhoMenu(item, ordemGrupos: ordemGrupos) != null;
  return linhasDasOpcoes([
    for (final o in optionsForDriver(item, ordemGrupos: ordemGrupos))
      SelectedOption(
        group: o.group,
        items: [
          for (final e in o.items)
            menuComTamanho && !ehGrupoTamanho(o.group)
                ? nomeSemTamanho(semPrecoDaOpcao(e))
                : semPrecoDaOpcao(e),
        ],
        texto: o.texto,
      ),
  ]);
}

/// Escolhas que sozinhas não dizem nada ao balcão ("Sim", "2", "Com nome"):
/// só estas ficam com o nome do grupo à frente.
final RegExp _escolhaVaga = RegExp(
    r'^\s*(sim|nenhuma?|nada|com|sem|normal|outr[oa]s?|\d+)\b\s*(nome|n[uú]mero)?\s*$',
    caseSensitive: false);

/// Grupos em que tirar o nome mudava o sentido ("Trocar o pão: Bolo do caco").
final RegExp _grupoComSentido = RegExp(
    r'\b(trocar|remover|retirar|tirar|sem|alerg\w*|intoler\w*|lactose|gl[uú]ten)\b',
    caseSensitive: false);

final RegExp _jaDizMolho =
    RegExp(r'molho|ketchup|maionese|mostarda|\bdip\b', caseSensitive: false);

/// Taxas que vêm do Glovo como se fossem um produto ("Tasa SDR PT").
final RegExp _naoEProduto = RegExp(r'^\s*tasa\b', caseSensitive: false);

/// Uma linha curta para o estafeta: só o que é para pegar (ou tirar).
class LinhaPegar {
  const LinhaPegar(this.texto, {this.tirar = false});

  final String texto;

  /// "SEM CEBOLA": a vermelho.
  final bool tirar;
}

/// Só o que o estafeta tem de pedir, em poucas palavras (Danilo, 01/01/2027,
/// pedido real 640d4fbc — McDonald's: "tem um monte de letra, tem de ter
/// poucas palavras"). Parte de [linhasParaEstafeta] e tira o que não se pede:
///   · as recusas ("Não quer: molho, ketchup") não aparecem;
///   · "Acompanhamento: Batata" → "Batata"; "Bebida: Sumol" → "Sumol";
///   · o tamanho só aparece se a etiqueta grande ainda não o disser
///     ([tamanhoJaVisivel]);
///   · extras com "+" à frente; remoções em maiúsculas (podem ser alergias).
List<LinhaPegar> linhasParaPegar(
  CartItem item, {
  Map<String, int>? ordemGrupos,
  bool tamanhoJaVisivel = false,
}) {
  final saida = <LinhaPegar>[];
  for (final l in linhasParaEstafeta(item, ordemGrupos: ordemGrupos)) {
    final escolhas = [
      for (final e in l.escolhas)
        if (!_naoEProduto.hasMatch(e)) e,
    ];
    if (escolhas.isEmpty) continue;
    final junto = escolhas.join(', ');
    final rotulo = l.rotulo?.tr;
    switch (l.tipo) {
      case TipoOpcao.naoQuer:
        break;
      case TipoOpcao.tamanho:
        final simples = l.rotulo == 'Tamanho';
        // "Média (18 peças)" diz mais do que a etiqueta "MÉDIO": fica.
        final soTamanho = escolhas.length == 1 &&
            tamanhoDoTexto(junto) != null &&
            !junto.trim().contains(' ');
        if (simples && soTamanho && tamanhoJaVisivel && l.fim.isEmpty) break;
        saida.add(LinhaPegar('${simples ? '' : '$rotulo: '}$junto${l.fim}'));
      case TipoOpcao.extra:
        saida.add(LinhaPegar('+ ${escolhas.join(' + ')}${l.fim}'));
      case TipoOpcao.remocao:
        // Com rótulo ("Remover a cebola: Sim") a frase fica inteira.
        saida.add(LinhaPegar(
            '${rotulo == null ? '' : '$rotulo: '}$junto'.toUpperCase() + l.fim,
            tirar: true));
      case TipoOpcao.escolha:
        final r = l.rotulo;
        final precisaRotulo = r != null &&
            ((l.texto ?? '').trim().isNotEmpty ||
                _grupoComSentido.hasMatch(r) ||
                escolhas.any(_escolhaVaga.hasMatch) ||
                (r.toLowerCase().startsWith('molho') &&
                    !escolhas.every(_jaDizMolho.hasMatch)));
        saida.add(LinhaPegar('${precisaRotulo ? '$rotulo: ' : ''}$junto${l.fim}'));
    }
  }
  return saida;
}

/// O que pegar, por baixo do nome do produto: uma coisa por linha, letra
/// grande, sem números nem nomes de grupos ([linhasParaPegar]). As remoções a
/// vermelho. Produtos sem opções não mostram nada.
class DriverItemOptions extends StatelessWidget {
  const DriverItemOptions({
    super.key,
    required this.item,
    this.ordemGrupos,
    this.tamanhoJaVisivel = false,
  });

  final CartItem item;

  /// `product_option_groups.sort_order` deste produto (nome → ordem).
  final Map<String, int>? ordemGrupos;

  /// A etiqueta grande (MÉDIO/GRANDE) já está por cima.
  final bool tamanhoJaVisivel;

  static const Color _vermelho = Color(0xFFB91C1C);

  @override
  Widget build(BuildContext context) {
    final linhas = linhasParaPegar(item,
        ordemGrupos: ordemGrupos, tamanhoJaVisivel: tamanhoJaVisivel);
    if (linhas.isEmpty) return const SizedBox.shrink();
    // 04/12/2026 (compra-estafeta-legivel): sempre por inteiro (sem maxLines
    // nem "…") e UM só Text (Text.rich, para as cores).
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text.rich(
        TextSpan(children: [
          for (var i = 0; i < linhas.length; i++)
            TextSpan(
              text: '${i == 0 ? '' : '\n'}${linhas[i].texto}',
              style: linhas[i].tirar
                  ? const TextStyle(
                      color: _vermelho, fontWeight: FontWeight.w900)
                  : null,
            ),
        ]),
        softWrap: true,
        style: const TextStyle(
          fontSize: 16,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: Colors.black87,
        ),
      ),
    );
  }
}

/// Faixa bem visível com o tamanho do menu ("GRANDE"). Widget à parte
/// (fora de [DriverItemOptions], cujos testes contam um só Text). Nada se não for um menu.
class AvisoTamanhoMenu extends StatelessWidget {
  const AvisoTamanhoMenu({super.key, required this.item, this.ordemGrupos});

  final CartItem item;
  final Map<String, int>? ordemGrupos;

  @override
  Widget build(BuildContext context) {
    final aviso = avisoTamanhoMenu(item, ordemGrupos: ordemGrupos);
    if (aviso == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Container(
        key: const Key('aviso_tamanho_menu'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          aviso,
          style: const TextStyle(
              fontSize: 16, fontWeight: FontWeight.w900, color: Colors.black),
        ),
      ),
    );
  }
}
