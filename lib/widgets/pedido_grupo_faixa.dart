import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../models/pedido_grupo.dart';
import '../screens/client/pedido_grupo/pedido_grupo_criar_screen.dart';
import '../screens/client/pedido_grupo/pedido_grupo_entrar_screen.dart';
import '../screens/client/pedido_grupo/pedido_grupo_screen.dart';
import '../services/interruptores_app.dart';
import '../services/pedido_grupo_service.dart';
import '../stores/cart_store.dart';

/// Faixa do pedido em grupo no topo do carrinho (nota-90-2026-12-05 · B13).
///
/// Com um grupo a decorrer leva de volta a ele; sem grupo, deixa abrir um na
/// loja do carrinho ou entrar num com o link que alguém enviou. Com o
/// interruptor `feature_pedido_grupo` desligado não ocupa espaço nenhum.
class PedidoGrupoFaixa extends StatefulWidget {
  const PedidoGrupoFaixa({super.key, this.abrir, this.api});

  /// Só para testes: em vez de navegar para o ecrã.
  final void Function(Widget ecra)? abrir;

  /// Só para testes: o servidor a fingir.
  final PedidoGrupoApi? api;

  @override
  State<PedidoGrupoFaixa> createState() => _PedidoGrupoFaixaState();
}

class _PedidoGrupoFaixaState extends State<PedidoGrupoFaixa> {
  bool _ligado =
      InterruptoresApp.instance.ligadoAgora(InterruptoresApp.pedidoGrupo);

  @override
  void initState() {
    super.initState();
    _arrancar();
  }

  Future<void> _arrancar() async {
    final ligadoAgora =
        InterruptoresApp.instance.ligado(InterruptoresApp.pedidoGrupo);
    final codigo = await PedidoGrupoAtivo.instance.ler();
    final v = await ligadoAgora;
    if (mounted && v != _ligado) setState(() => _ligado = v);
    // o grupo guardado pode ter acabado (pago, cancelado, expirado) sem esta
    // pessoa abrir o ecrã dele: confere-se, para a faixa não ficar para sempre
    if (v && codigo != null) {
      await PedidoGrupoAtivo.instance
          .conferir(widget.api ?? const PedidoGrupoService());
    }
  }

  void _abrir(Widget ecra) {
    if (widget.abrir != null) return widget.abrir!(ecra);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ecra));
  }

  Future<void> _tenhoUmLink() async {
    final codigo = await showDialog<String>(
      context: context,
      builder: (_) => const _ColarLinkDialog(),
    );
    if (codigo != null && mounted) {
      _abrir(PedidoGrupoEntrarScreen(codigo: codigo));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    final cart = context.watch<CartStore>();
    final lojaId = cart.vendorRestaurantId;
    return ValueListenableBuilder<String?>(
      valueListenable: PedidoGrupoAtivo.instance.codigo,
      builder: (context, codigo, _) => Container(
        key: const Key('pedido_grupo_faixa'),
        margin: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.md, Spacing.lg, 0),
        padding:
            const EdgeInsets.symmetric(horizontal: Spacing.md, vertical: Spacing.xs),
        decoration: BoxDecoration(
          color: AppColors.primaryWash,
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(
          children: [
            const Icon(Icons.groups_outlined, color: AppColors.primaryDark),
            const SizedBox(width: Spacing.sm),
            if (codigo != null) ...[
              Expanded(
                child: Text(
                  'Tens um pedido em grupo a decorrer.'.tr,
                  style: const TextStyle(color: AppColors.textPrimary),
                ),
              ),
              TextButton(
                key: const Key('pedido_grupo_faixa_ver'),
                onPressed: () => _abrir(PedidoGrupoScreen(codigo: codigo)),
                child: Text('Ver o grupo'.tr),
              ),
            ] else
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (lojaId != null && cart.items.isNotEmpty)
                      TextButton(
                        key: const Key('pedido_grupo_faixa_criar'),
                        onPressed: () => _abrir(PedidoGrupoCriarScreen(
                          restaurantId: lojaId,
                          lojaNome: cart.vendorName ?? '',
                        )),
                        child: Text('Pedir em grupo'.tr),
                      ),
                    TextButton(
                      key: const Key('pedido_grupo_faixa_link'),
                      onPressed: _tenhoUmLink,
                      child: Text('Tenho um link de grupo'.tr),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Colar o link (ou o código) que alguém enviou. O erro aparece dentro da
/// própria janela.
class _ColarLinkDialog extends StatefulWidget {
  const _ColarLinkDialog();

  @override
  State<_ColarLinkDialog> createState() => _ColarLinkDialogState();
}

class _ColarLinkDialogState extends State<_ColarLinkDialog> {
  final TextEditingController _texto = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _continuar() {
    final codigo = PedidoGrupoLink.codigoDe(_texto.text);
    if (codigo == null) {
      setState(() => _erro =
          'Não parece um link de grupo. Cola o link inteiro que te enviaram.'.tr);
      return;
    }
    Navigator.of(context).pop(codigo);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Entrar num pedido em grupo'.tr),
      content: TextField(
        key: const Key('pedido_grupo_link_campo'),
        controller: _texto,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'Link ou código do grupo'.tr,
          errorText: _erro,
          errorMaxLines: 3,
        ),
        onSubmitted: (_) => _continuar(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Voltar'.tr),
        ),
        TextButton(
          key: const Key('pedido_grupo_link_continuar'),
          onPressed: _continuar,
          child: Text('Continuar'.tr),
        ),
      ],
    );
  }
}
