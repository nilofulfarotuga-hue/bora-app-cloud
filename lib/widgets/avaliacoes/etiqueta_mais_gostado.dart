import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../services/avaliacoes_loja_service.dart';
import '../../services/interruptores_app.dart';

/// Etiqueta "Mais gostado" de um prato (nota-90 · B6). Verde da casa, nunca
/// laranja (regra de um só elemento laranja por ecrã).
class EtiquetaMaisGostado extends StatelessWidget {
  const EtiquetaMaisGostado({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: Spacing.sm, vertical: Spacing.xs),
      decoration: BoxDecoration(
        color: AppColors.primaryWash,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.thumb_up_alt_rounded,
              size: 12, color: AppColors.primaryDark),
          const SizedBox(width: Spacing.xs),
          Text(
            'Mais gostado'.tr,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDark,
            ),
          ),
        ],
      ),
    );
  }
}

/// Os pratos "Mais gostado" de cada loja, guardados 5 minutos em memória para
/// o menu não ir ao servidor por cada prato. Com o interruptor
/// `feature_avaliacoes_cliente` desligado devolve sempre vazio, sem chamar nada.
class MaisGostadosDaLoja {
  MaisGostadosDaLoja._();

  static const _validade = Duration(minutes: 5);
  static final Map<String, ({DateTime lidoEm, Set<String> ids})> _cache = {};
  static final Map<String, Future<Set<String>>> _emVoo = {};

  /// Só para testes.
  @visibleForTesting
  static AvaliacoesLojaPorta? portaParaTeste;

  @visibleForTesting
  static void esquecer() {
    _cache.clear();
    _emVoo.clear();
  }

  /// Os `product_id` com a etiqueta nesta loja (no máximo 3). Nunca lança.
  static Future<Set<String>> ids(String restaurantId) {
    final guardado = _cache[restaurantId];
    if (guardado != null &&
        DateTime.now().difference(guardado.lidoEm) < _validade) {
      return Future.value(guardado.ids);
    }
    // O bloco tem de devolver `void`: se devolvesse o que `remove` devolve (o
    // próprio futuro), o `whenComplete` ficava à espera de si mesmo para sempre.
    return _emVoo[restaurantId] ??= _ler(restaurantId).whenComplete(() {
      _emVoo.remove(restaurantId);
    });
  }

  static Future<Set<String>> _ler(String restaurantId) async {
    if (!await InterruptoresApp.instance
        .ligado(InterruptoresApp.avaliacoesCliente)) {
      return const <String>{};
    }
    final porta = portaParaTeste ?? AvaliacoesLojaServidor();
    final ids = {
      for (final p in await porta.maisGostados(restaurantId)) p.productId,
    };
    _cache[restaurantId] = (lidoEm: DateTime.now(), ids: ids);
    return ids;
  }
}

/// Desenha a etiqueta "Mais gostado" só se o prato [productId] for um dos
/// mais gostados da loja [restaurantId]; senão não ocupa espaço.
///
/// LIGAR no menu da loja (`lib/screens/restaurant_menu_screen.dart`, ficheiro
/// reservado a outra sessão): ver o relatório do bloco B6.
class EtiquetaMaisGostadoSe extends StatefulWidget {
  const EtiquetaMaisGostadoSe({
    super.key,
    required this.restaurantId,
    required this.productId,
  });

  final String restaurantId;
  final String productId;

  @override
  State<EtiquetaMaisGostadoSe> createState() => _EtiquetaMaisGostadoSeState();
}

class _EtiquetaMaisGostadoSeState extends State<EtiquetaMaisGostadoSe> {
  Set<String> _ids = const <String>{};

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void didUpdateWidget(covariant EtiquetaMaisGostadoSe antigo) {
    super.didUpdateWidget(antigo);
    if (antigo.restaurantId != widget.restaurantId) _ler();
  }

  Future<void> _ler() async {
    final ids = await MaisGostadosDaLoja.ids(widget.restaurantId);
    if (mounted) setState(() => _ids = ids);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ids.contains(widget.productId)) return const SizedBox.shrink();
    return const EtiquetaMaisGostado();
  }
}
