import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../services/recibo_cliente_service.dart';

/// "Como passo?" — passo a passo para o prestador passar a fatura-recibo ao cliente no Portal das
/// Finanças (missão recibo-ao-cliente-2026-12-21, bloco 3). Cada campo tem botão de copiar.
/// O IVA nunca se adivinha: isento = "IVA – regime de isenção" (art. 53.º); quem não sabe o seu
/// regime confirma no Portal.
class ComoPassarRecibo extends StatelessWidget {
  const ComoPassarRecibo({super.key, required this.servico, this.abrirPortal});

  final ReciboClientePendente servico;

  /// Para os testes.
  final Future<void> Function(Uri)? abrirPortal;

  /// Entrada dos recibos no Portal das Finanças (Faturas e Recibos).
  static final portal = Uri.parse('https://irs.portaldasfinancas.gov.pt/recibos/portal/');

  static Future<void> mostrar(BuildContext context, ReciboClientePendente s) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          builder: (_, sc) => SingleChildScrollView(
            controller: sc,
            child: ComoPassarRecibo(servico: s),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = servico;
    var n = 0;
    return Padding(
      key: const Key('como_passar_recibo'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Como passo o recibo?'.tr,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          if (s.textoPrazo != null) ...[
            const SizedBox(height: 6),
            Text('Prazo: até {0}.'.trArgs([s.textoPrazo!]),
                key: const Key('recibo_prazo'),
                style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
          ],
          const SizedBox(height: 12),
          _Passo(
            n: ++n,
            texto: 'Abre o Portal das Finanças: Faturas e Recibos → Emitir → Fatura-Recibo.'.tr,
            acao: OutlinedButton.icon(
              key: const Key('abrir_portal'),
              onPressed: () => (abrirPortal ??
                  (u) => launchUrl(u, mode: LaunchMode.externalApplication))(portal),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text('Abrir o Portal'.tr),
            ),
          ),
          if (s.textoDataServico != null)
            _Passo(n: ++n, texto: 'Data do serviço'.tr, valor: s.textoDataServico!),
          s.clienteNif == null
              ? _Passo(n: ++n, texto: 'NIF do cliente: deixa em branco (consumidor final).'.tr)
              : _Passo(n: ++n, texto: 'NIF do cliente'.tr, valor: s.clienteNif!),
          _Passo(n: ++n, texto: 'Descrição'.tr, valor: s.descricao),
          _Passo(
              key: const Key('passo_valor'),
              n: ++n,
              texto: 'Total do recibo, o que o cliente pagou (€)'.tr,
              valor: s.valorSemMoeda),
          _Passo(
            n: ++n,
            texto:
                'IVA: se estás isento, escolhe "IVA – regime de isenção" (art. 53.º) e o valor base é este total. Se cobras IVA, este total já inclui o IVA: põe no Portal o valor sem IVA, de forma que o total do recibo dê este valor. Se não sabes o teu regime, confirma no Portal antes de emitir.'
                    .tr,
          ),
          _Passo(n: ++n, texto: 'Emite, guarda o PDF e carrega em "Anexar recibo".'.tr),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Declaras o valor total. A comissão da Bora vem na fatura que te passamos.'.tr,
              key: const Key('recibo_linha_comissao'),
              style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF166534)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Passo extends StatelessWidget {
  const _Passo({super.key, required this.n, required this.texto, this.valor, this.acao});

  final int n;
  final String texto;
  final String? valor;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: AppColors.primary,
            child: Text('$n',
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(texto, style: const TextStyle(fontSize: 14)),
                if (valor != null)
                  Row(children: [
                    Expanded(
                      child: SelectableText(valor!,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                    TextButton.icon(
                      key: Key('copiar_$n'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: valor!));
                        if (context.mounted) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              SnackBar(content: Text('Copiado.'.tr), duration: const Duration(seconds: 1)));
                        }
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: Text('Copiar'.tr),
                    ),
                  ]),
                if (acao != null) Padding(padding: const EdgeInsets.only(top: 4), child: acao!),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
