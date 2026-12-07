import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../services/cartao_presente_service.dart';
import '../../utils/euros.dart';
import '../../utils/origem_partilha.dart';
import '../../widgets/bora/bora_primary_button.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// O cartão-presente está pago: enviar o link a quem o vai receber
/// (nota-90 · B14). O link é a única forma de usar o cartão — por isso o
/// ecrã diz para o guardar e como pedir outro se se perder.
class CartaoPresentePartilharScreen extends StatefulWidget {
  const CartaoPresentePartilharScreen({
    super.key,
    required this.valorCents,
    required this.codigo,
    required this.url,
    required this.validadeMeses,
    this.paraNome = '',
    this.partilhar,
  });

  final int valorCents;
  final String codigo;
  final String url;
  final int validadeMeses;
  final String paraNome;

  /// Só para testes: em vez da folha de partilha do telemóvel.
  final Future<void> Function(String texto)? partilhar;

  @override
  State<CartaoPresentePartilharScreen> createState() =>
      _CartaoPresentePartilharScreenState();
}

class _CartaoPresentePartilharScreenState
    extends State<CartaoPresentePartilharScreen> {
  String? _aviso;

  Future<void> _partilhar() async {
    final texto = CartaoPresenteService.textoDePartilha(
        valorCents: widget.valorCents, url: widget.url);
    try {
      if (widget.partilhar != null) {
        await widget.partilhar!(texto);
      } else {
        await Share.share(texto,
            sharePositionOrigin: origemDaPartilha(context));
      }
    } catch (e) {
      debugPrint('[cartao_presente] partilha falhou: $e');
      if (mounted) {
        setState(() => _aviso =
            'Não deu para abrir a partilha. Copia o link e envia-o tu.'.tr);
      }
    }
  }

  Future<void> _copiar() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (mounted) setState(() => _aviso = 'Link copiado.'.tr);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Cartão-presente pronto'.tr),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            Container(
              key: const Key('cartao_pronto'),
              padding: const EdgeInsets.all(Spacing.xl),
              decoration: BoxDecoration(
                gradient: AppColors.headerGradient,
                borderRadius: BorderRadius.circular(context.tema.raioXl),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.card_giftcard,
                      color: context.tema.sobreMarca, size: 32),
                  const SizedBox(height: Spacing.md),
                  Text(
                    widget.paraNome.isEmpty
                        ? 'Cartão-presente Bora'.tr
                        : 'Cartão-presente para {0}'
                            .trArgs([widget.paraNome]),
                    style: TextStyle(
                        color: context.tema.sobreMarca, fontSize: 14),
                  ),
                  const SizedBox(height: Spacing.xs),
                  Text(
                    eurCents(widget.valorCents),
                    style: TextStyle(
                        color: context.tema.sobreMarca,
                        fontSize: 36,
                        fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: Spacing.md),
                  SelectableText(
                    CartaoPresenteService.codigoLegivel(widget.codigo),
                    style: TextStyle(
                        color: context.tema.sobreMarca,
                        fontSize: 13,
                        letterSpacing: 1),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Spacing.lg),
            Text(
              'Pagamento recebido. Envia agora o link a quem queres oferecer.'
                  .tr,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              'Quem abrir o link e entrar na sua conta Bora fica com o valor na Carteira. O cartão só pode ser usado uma vez e é válido por {0} meses.'
                  .trArgs(['${widget.validadeMeses}']),
              style: TextStyle(color: context.tema.textoSecundario),
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              'Guarda este link: é com ele que se usa o cartão. Se o perderes, pedes um novo em "Os cartões que ofereci".'
                  .tr,
              style: TextStyle(
                  fontSize: 12, color: context.tema.textoSecundario),
            ),
            const SizedBox(height: Spacing.xl),
            BoraPrimaryButton(
              key: const Key('cartao_partilhar'),
              label: 'Partilhar o link'.tr,
              icon: Icons.ios_share,
              onPressed: _partilhar,
            ),
            const SizedBox(height: Spacing.sm),
            TextButton.icon(
              key: const Key('cartao_copiar'),
              onPressed: _copiar,
              icon: const Icon(Icons.copy, size: 18),
              label: Text('Copiar o link'.tr),
            ),
            if (_aviso != null)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.sm),
                child: Text(
                  _aviso!,
                  key: const Key('cartao_partilhar_aviso'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.tema.textoSecundario),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
