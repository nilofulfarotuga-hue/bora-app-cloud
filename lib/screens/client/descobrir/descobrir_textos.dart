// Títulos, legendas e desenhos da secção "Descobrir" (nota-90 B9, 05/12/2026).
// Num sítio só, para a página inicial e os ecrãs dizerem o mesmo.
import 'package:flutter/material.dart';

import '../../../l10n/tr.dart';
import '../../../models/descobrir.dart';

/// "A bombar hoje" conta as últimas 24 h. Quando a Guarda teve poucos pedidos
/// o servidor alarga a janela, e o título diz a verdade: "esta semana".
String tituloDaColecao(ColecaoLojas c) => switch (c.colecao) {
      ColecaoDescobrir.aBombarHoje => (c.janelaHoras ?? 24) > 24
          ? 'A bombar esta semana'.tr
          : 'A bombar hoje'.tr,
      ColecaoDescobrir.bemAvaliados => 'Bem avaliados'.tr,
      ColecaoDescobrir.osDaTerra => 'Os da terra'.tr,
      ColecaoDescobrir.baratosEBons => 'Baratos e bons'.tr,
      ColecaoDescobrir.novosNoBora => 'Novos no Bora'.tr,
      ColecaoDescobrir.paraOFrio => 'Para o frio'.tr,
    };

String legendaDaColecao(ColecaoLojas c) => switch (c.colecao) {
      ColecaoDescobrir.aBombarHoje => (c.janelaHoras ?? 24) > 24
          ? 'Onde a Guarda mais pediu nos últimos dias'.tr
          : 'Onde a Guarda mais pediu nas últimas horas'.tr,
      ColecaoDescobrir.bemAvaliados => 'As melhores notas de quem já pediu'.tr,
      ColecaoDescobrir.osDaTerra => 'Negócios da Guarda, não cadeias'.tr,
      ColecaoDescobrir.baratosEBons => 'Boa nota e preços simpáticos'.tr,
      ColecaoDescobrir.novosNoBora => 'Acabaram de chegar ao Bora'.tr,
      ColecaoDescobrir.paraOFrio => 'Sopas e pratos quentes para aquecer'.tr,
    };

IconData iconeDaColecao(ColecaoDescobrir c) => switch (c) {
      ColecaoDescobrir.aBombarHoje => Icons.local_fire_department_outlined,
      ColecaoDescobrir.bemAvaliados => Icons.star_outline_rounded,
      ColecaoDescobrir.osDaTerra => Icons.home_work_outlined,
      ColecaoDescobrir.baratosEBons => Icons.savings_outlined,
      ColecaoDescobrir.novosNoBora => Icons.fiber_new_outlined,
      ColecaoDescobrir.paraOFrio => Icons.ac_unit_rounded,
    };

/// O desenho de uma lista pronta (`listas_prontas.icone`). Chave que esta
/// versão não conhece cai no cesto.
IconData iconeDaLista(String chave) => switch (chave) {
      'cafe' => Icons.free_breakfast_outlined,
      'panela' => Icons.soup_kitchen_outlined,
      'brasa' => Icons.outdoor_grill_outlined,
      _ => Icons.shopping_basket_outlined,
    };
