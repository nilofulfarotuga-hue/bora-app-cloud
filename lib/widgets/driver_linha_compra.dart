// Lista de compras do estafeta legível (04/12/2026, missão
// compra-estafeta-legivel, pedido real 2266f65e — Burger King).
//
// O Danilo, ao balcão do Burger King, via "Prémio Bora Todo Dia: Double Che…"
// e "King Fries (+ Cheddar + Bac…": o nome saía cortado a 1 linha e faltava o
// "+ Cebola". O aviso laranja do prémio tapava o produto e as notas do cliente
// ("SEM TALHERES", "sem picles e sem mostarda") só estavam no painel do mapa.
//
// Este ficheiro é a fonte única do TEXTO de cada linha da lista (quantidade à
// frente e grande, nome inteiro, extras do nome um por linha, opções, etiqueta
// PRÉMIO) e do cartão amarelo das notas. Público para o teste de regressão
// (test/driver_lista_compra_legivel_test.dart) e para o painel admin, que
// mostra a mesma lista (Bloco D).
import 'package:flutter/material.dart';

import '../models/cart_item.dart';
import '../services/weight_portions.dart';
import '../utils/premio_checkin_linha.dart';
import 'driver_item_options.dart';
import '../l10n/tr.dart';

/// O nome de uma linha partido para o balcão: o nome base em cima e cada
/// extra que vinha escrito no nome entre parênteses numa linha própria.
class NomeCompra {
  const NomeCompra(this.base, this.extras);

  final String base;

  /// "+ Cheddar", "+ Bacon", "+ Cebola" — pela ordem do nome, nenhum perdido.
  final List<String> extras;
}

final RegExp _extrasNoFim = RegExp(r'\(\s*(\+[^()]*)\)\s*$');

/// "King Fries (+ Cheddar + Bacon + Cebola)" → base "King Fries" e extras
/// ["+ Cheddar", "+ Bacon", "+ Cebola"]. "Prémio Bora Todo Dia: Double
/// Cheeseburger" → "Double Cheeseburger" (o prefixo comia o espaço; a etiqueta
/// PRÉMIO diz o mesmo). Só parte parênteses que começam por "+" — "(ao peso)",
/// "(250 g)" ou "(Picante)" ficam no nome. O nome GUARDADO no pedido não muda:
/// o servidor casa o talão por ele.
NomeCompra partirNomeCompra(String nome) {
  var base = nome.trim();
  if (ehLinhaPremioCheckin(base)) base = nomeSemPrefixoPremio(base);
  final m = _extrasNoFim.firstMatch(base);
  if (m == null) return NomeCompra(base, const []);
  final extras = m
      .group(1)!
      .split('+')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .map((e) => '+ $e')
      .toList(growable: false);
  final semExtras = base.substring(0, m.start).trim();
  if (extras.isEmpty || semExtras.isEmpty) return NomeCompra(base, const []);
  return NomeCompra(semExtras, extras);
}

/// O texto de uma linha da lista: "1×" à frente e grande, o nome inteiro (sem
/// corte, quebra em quantas linhas precisar), a etiqueta PRÉMIO, os extras do
/// nome e as opções escolhidas, cada um na sua linha.
class DriverLinhaCompraTexto extends StatelessWidget {
  const DriverLinhaCompraTexto({
    super.key,
    required this.item,
    this.riscado = false,
  });

  final CartItem item;

  /// "Não há": o nome fica riscado e cinzento.
  final bool riscado;

  @override
  Widget build(BuildContext context) {
    final premio = ehLinhaPremioCheckin(item.name, productId: item.productId);
    final nome = partirNomeCompra(WeightPortions.displayName(item));
    final corNome = riscado ? Colors.grey : Colors.black87;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${item.quantity}×',
          key: Key('qtd_${item.productId}'),
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            height: 1.2,
            color: riscado ? Colors.grey : const Color(0xFF16A34A),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: nome.base),
                  if (premio)
                    const WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: EtiquetaPremio(),
                      ),
                    ),
                ]),
                key: Key('nome_${item.productId}'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                  color: corNome,
                  decoration: riscado ? TextDecoration.lineThrough : null,
                ),
              ),
              for (final extra in nome.extras)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    extra,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: riscado ? Colors.grey : Colors.black87,
                    ),
                  ),
                ),
              DriverItemOptions(item: item),
            ],
          ),
        ),
      ],
    );
  }
}

/// Etiqueta pequena "PRÉMIO" ao lado do nome da linha do prémio do check-in.
class EtiquetaPremio extends StatelessWidget {
  const EtiquetaPremio({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFF97316)),
      ),
      child: Text(
        'PRÉMIO'.tr,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
          color: Color(0xFF9A3412),
        ),
      ),
    );
  }
}

/// A linha curta por baixo dos botões da linha do prémio — sem caixa, não tapa
/// nada.
class DriverPremioRodape extends StatelessWidget {
  const DriverPremioRodape({super.key});

  static String get texto =>
      'Prémio do cliente — pagas no balcão e a Bora devolve-te.'.tr;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Color(0xFF9A3412),
        ),
      ),
    );
  }
}

/// Depois de confirmar o talão: "A Bora devolve-te X € no acerto da semana",
/// com o valor em número grande (o que o servidor gravou).
class AvisoBoraDevolve extends StatelessWidget {
  const AvisoBoraDevolve({super.key, required this.cents});

  final int cents;

  static String euros(int cents) =>
      '${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} €';

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('aviso_bora_devolve'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Talão registado. A Bora devolve-te'.tr,
            style: const TextStyle(fontSize: 14, color: Colors.white)),
        Text(
          euros(cents),
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        Text('no acerto da semana.'.tr,
            style: const TextStyle(fontSize: 14, color: Colors.white)),
      ],
    );
  }
}

/// Cartão amarelo no topo da lista com as notas do cliente
/// (`orders.customer_notes`, a mesma fonte do painel do mapa). É no balcão
/// que o estafeta precisa delas. Sem notas não desenha nada.
class DriverNotasClienteCartao extends StatelessWidget {
  const DriverNotasClienteCartao({super.key, required this.notas});

  final String? notas;

  @override
  Widget build(BuildContext context) {
    final texto = (notas ?? '').trim();
    if (texto.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('notas_cliente_lista'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF9C3),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFACC15), width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.sticky_note_2_outlined,
              size: 20, color: Color(0xFF854D0E)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'O cliente pediu:'.tr,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF854D0E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  texto,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
