// Missão estafeta-nao-se-engana (14/12/2026, pedido be861155 — Intermarché).
//
// O Danilo: "Essas coisas que tem gramas, quilo, tem que estar lá tipo 1 quilo
// bem grande... Pequeno, aí tem que estar lá com P bem grande, vermelho." O
// estafeta levou o Pantene de 500 ml em vez do de 225 ml porque o tamanho
// estava no fim do nome, em letra pequena.
//
// Peças do ecrã de compras do estafeta (e do painel admin, que mostra a mesma
// lista): a etiqueta grande do tamanho, a faixa vermelha "há outros tamanhos"
// e a confirmação de um toque "Pegaste o de 225 ml?".
import 'package:flutter/material.dart';

import '../l10n/tr.dart';
import '../services/tamanho_produto.dart';

const Color _vermelho = Color(0xFFDC2626);
const Color _vermelhoEscuro = Color(0xFF991B1B);

/// "o de 225 ml" / "o MÉDIO" — para as frases da faixa e da confirmação.
/// "o NORMAL" / "o MINI" (29/12/2026, McFlurry) leem-se como P/M/G, sem "de".
bool _soPmg(String tamanho) =>
    tamanhoSemPmg(tamanho) == null ||
    const {'NORMAL', 'MINI'}.contains(tamanho);

/// Etiqueta grande do tamanho, logo debaixo do nome: letra 24, negrito, fundo
/// amarelo-claro e borda escura. P/M/G (PEQUENO, MÉDIO, GRANDE) aparecem como
/// a letra num círculo vermelho grande com a palavra ao lado.
class EtiquetaTamanho extends StatelessWidget {
  const EtiquetaTamanho({super.key, required this.tamanho, this.riscado = false});

  final String tamanho;

  /// "Não há": fica cinzenta.
  final bool riscado;

  @override
  Widget build(BuildContext context) {
    final letra = letraPmg(tamanho);
    final resto = tamanhoSemPmg(tamanho);
    final filhos = <Widget>[];
    if (letra != null) {
      filhos.add(Row(
        key: const Key('tamanho_pmg'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: riscado ? Colors.grey : _vermelho,
              shape: BoxShape.circle,
            ),
            child: Text(
              letra,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                height: 1,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              palavraPmg(letra).tr,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: riscado ? Colors.grey : _vermelhoEscuro,
              ),
            ),
          ),
        ],
      ));
    }
    if (resto != null) {
      filhos.add(Container(
        key: const Key('tamanho_etiqueta'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: riscado ? Colors.grey.shade100 : const Color(0xFFFEF9C3),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: riscado ? Colors.grey : const Color(0xFF1F2937),
            width: 2,
          ),
        ),
        child: Text(
          resto,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            height: 1.15,
            color: riscado ? Colors.grey : Colors.black,
          ),
        ),
      ));
    }
    if (filhos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: filhos,
      ),
    );
  }
}

/// Faixa vermelha quando a mesma loja tem o produto noutros tamanhos.
class FaixaOutrosTamanhos extends StatelessWidget {
  const FaixaOutrosTamanhos({
    super.key,
    required this.tamanho,
    required this.outros,
  });

  final String tamanho;
  final List<String> outros;

  static String texto(String tamanho, List<String> outros) {
    final lista = outros.join(', ');
    return _soPmg(tamanho)
        ? 'ATENÇÃO: nesta loja há outros tamanhos ({0}). Leva o {1}.'
            .trArgs([lista, tamanho])
        : 'ATENÇÃO: nesta loja há outros tamanhos ({0}). Leva o de {1}.'
            .trArgs([lista, tamanho]);
  }

  @override
  Widget build(BuildContext context) {
    if (outros.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('faixa_outros_tamanhos'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _vermelho,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 20),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              texto(tamanho, outros),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                height: 1.3,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// O que a confirmação devolve.
enum RespostaTamanho { sim, voltar, lerCodigo }

/// Confirmação de um toque ao marcar como comprado um produto com tamanho:
/// "Pegaste o de 225 ml?" [Sim, é o de 225 ml] [Não, voltar]. Com
/// [mostrarLerCodigo] (interruptor `estafeta_codigo_barras_ativo`) aparece
/// também "Ler código de barras".
class ConfirmarTamanhoDialogo extends StatelessWidget {
  const ConfirmarTamanhoDialogo({
    super.key,
    required this.tamanho,
    required this.nome,
    this.mostrarLerCodigo = false,
  });

  final String tamanho;
  final String nome;
  final bool mostrarLerCodigo;

  static String pergunta(String tamanho) => _soPmg(tamanho)
      ? 'Pegaste o {0}?'.trArgs([tamanho])
      : 'Pegaste o de {0}?'.trArgs([tamanho]);

  static String botaoSim(String tamanho) => _soPmg(tamanho)
      ? 'Sim, é o {0}'.trArgs([tamanho])
      : 'Sim, é o de {0}'.trArgs([tamanho]);

  /// Abre a confirmação. Fechar sem escolher conta como "voltar".
  static Future<RespostaTamanho> perguntar(
    BuildContext context, {
    required String tamanho,
    required String nome,
    bool mostrarLerCodigo = false,
  }) async {
    final r = await showDialog<RespostaTamanho>(
      context: context,
      builder: (_) => ConfirmarTamanhoDialogo(
        tamanho: tamanho,
        nome: nome,
        mostrarLerCodigo: mostrarLerCodigo,
      ),
    );
    return r ?? RespostaTamanho.voltar;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('confirmar_tamanho'),
      title: Text(
        pergunta(tamanho),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(nome,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          EtiquetaTamanho(tamanho: tamanho),
        ],
      ),
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowButtonSpacing: 8,
      actions: [
        if (mostrarLerCodigo)
          OutlinedButton.icon(
            key: const Key('tamanho_ler_codigo'),
            onPressed: () => Navigator.of(context).pop(RespostaTamanho.lerCodigo),
            icon: const Icon(Icons.qr_code_scanner),
            label: Text('Ler código de barras'.tr),
          ),
        TextButton(
          key: const Key('tamanho_voltar'),
          onPressed: () => Navigator.of(context).pop(RespostaTamanho.voltar),
          child: Text('Não, voltar'.tr),
        ),
        ElevatedButton(
          key: const Key('tamanho_sim'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(RespostaTamanho.sim),
          child: Text(botaoSim(tamanho)),
        ),
      ],
    );
  }
}

/// Aviso vermelho logo a seguir à foto do talão, antes de fechar a compra:
/// "O talão mostra 500 ml e o pedido era 225 ml. Volta à caixa e troca antes
/// de sair." [Vou trocar] [Fica assim]. Devolve `true` = fica assim,
/// `false` = vai trocar (fechar sem escolher conta como "vou trocar").
class AvisoTamanhoTalaoDialogo extends StatelessWidget {
  const AvisoTamanhoTalaoDialogo({super.key, required this.linhas});

  /// (artigo, tamanho do pedido, tamanho do talão).
  final List<(String, String, String)> linhas;

  static String frase(String pedido, String talao) =>
      'O talão mostra {0} e o pedido era {1}. Volta à caixa e troca antes de sair.'
          .trArgs([talao, pedido]);

  static Future<bool> perguntar(
    BuildContext context,
    List<(String, String, String)> linhas,
  ) async {
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AvisoTamanhoTalaoDialogo(linhas: linhas),
    );
    return r ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('aviso_tamanho_talao'),
      backgroundColor: const Color(0xFFFEF2F2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _vermelho, width: 3),
      ),
      title: Row(
        children: [
          const Icon(Icons.error, color: _vermelho, size: 30),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Tamanho errado no talão'.tr,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: _vermelhoEscuro,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in linhas) ...[
              Text(l.$1,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                frase(l.$2, l.$3),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.3,
                  color: _vermelhoEscuro,
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          key: const Key('tamanho_fica_assim'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('Fica assim'.tr,
              style: TextStyle(color: Colors.grey.shade700)),
        ),
        ElevatedButton(
          key: const Key('tamanho_vou_trocar'),
          style: ElevatedButton.styleFrom(
            backgroundColor: _vermelho,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('Vou trocar'.tr),
        ),
      ],
    );
  }
}
