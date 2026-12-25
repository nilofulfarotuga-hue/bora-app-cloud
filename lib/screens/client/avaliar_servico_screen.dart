import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../services/tip_service.dart';
import '../../stores/servicos_acabados_store.dart';
import '../../widgets/bora/bora.dart';
import '../../widgets/tip_selector.dart';

/// Avaliação do cliente, igual para Lavagem, Limpeza e Casa (25/12/2026).
/// Segue o ecrã do delivery e o da viagem: estrelas, comentário opcional e
/// "Agora não". Devolve `true` quando a nota ficou gravada.
///
/// Gorjeta (regras de 30/10/2026): opcional, cobrada à parte por cartão ou MB
/// WAY depois de a nota estar gravada, mesmo que o serviço tenha sido pago em
/// dinheiro. Se a cobrança falhar a nota fica e pode-se tentar outra vez.
class AvaliarServicoScreen extends StatefulWidget {
  const AvaliarServicoScreen({
    super.key,
    required this.categoria,
    required this.id,
    this.profissional = '',
    this.porConfirmar = false,
    this.gorjetaLigada,
    this.cobrar,
  });

  final String categoria;
  final String id;
  final String profissional;

  /// O serviço acabou mas o cliente ainda não o confirmou: avaliar fecha-o.
  final bool porConfirmar;

  /// Só os testes os trocam; em produção são os do [TipService].
  final Future<bool> Function()? gorjetaLigada;
  final Future<TipResult> Function(int cents, String metodo)? cobrar;

  static Future<bool> abrir(
    BuildContext context, {
    required String categoria,
    required String id,
    String profissional = '',
    bool porConfirmar = false,
  }) async =>
      await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => AvaliarServicoScreen(
                categoria: categoria,
                id: id,
                profissional: profissional,
                porConfirmar: porConfirmar,
              ))) ??
      false;

  @override
  State<AvaliarServicoScreen> createState() => _AvaliarServicoScreenState();
}

class _AvaliarServicoScreenState extends State<AvaliarServicoScreen> {
  int _estrelas = 5;
  final _comentario = TextEditingController();
  bool _aEnviar = false;

  bool _gorjetaLigada = false;
  int _gorjetaCents = 0;
  String _metodo = 'mbway';

  /// A nota já está no servidor; falta só a gorjeta.
  bool _notaGravada = false;

  @override
  void initState() {
    super.initState();
    final pago = context
        .read<ServicosAcabadosStore>()
        .procurar(widget.categoria, widget.id)
        ?.paymentMethod;
    if (pago == 'card') _metodo = 'card';
    // Marcações: as casas não têm por onde receber a gorjeta (25/12/2026).
    if (widget.categoria == 'marcacao') return;
    (widget.gorjetaLigada ?? TipService.ligada)().then((v) {
      if (mounted) setState(() => _gorjetaLigada = v);
    });
  }

  @override
  void dispose() {
    _comentario.dispose();
    super.dispose();
  }

  String get _pergunta => switch (widget.categoria) {
        'lavagem' => 'Como correu a lavagem?'.tr,
        'limpeza' => 'Como correu a limpeza?'.tr,
        'marcacao' => 'Como correu a marcação?'.tr,
        _ => 'Como correu o trabalho?'.tr,
      };

  void _dizer(String texto) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(texto.tr)));

  Future<void> _enviar() async {
    if (_aEnviar) return;
    setState(() => _aEnviar = true);
    final store = context.read<ServicosAcabadosStore>();
    try {
      if (!_notaGravada) {
        try {
          await store.avaliar(widget.categoria, widget.id, _estrelas,
              comentario: _comentario.text.trim());
        } catch (e) {
          // A nota ficou à primeira mas a resposta perdeu-se na rede: a gorjeta
          // que o cliente escolheu segue na mesma.
          if (!erroJaAvaliado(e) || !_gorjetaLigada || _gorjetaCents == 0) {
            rethrow;
          }
        }
        _notaGravada = true;
      }
      if (!mounted) return;
      if (_gorjetaLigada && _gorjetaCents > 0) {
        setState(() {}); // mostra que a nota já ficou enquanto se paga
        final r = await _cobrar();
        if (!mounted) return;
        _dizer(r.mensagem);
        if (!r.ok) {
          setState(() => _aEnviar = false);
          return;
        }
      } else {
        _dizer('Obrigado pela avaliação!');
      }
      Navigator.of(context).pop(true);
      unawaited(store.carregar());
    } catch (e) {
      debugPrint('AvaliarServicoScreen._enviar => $e');
      if (!mounted) return;
      _dizer(textoErroAvaliar(e));
      if (erroJaAvaliado(e)) {
        Navigator.of(context).pop(true);
        unawaited(store.carregar());
        return;
      }
      setState(() => _aEnviar = false);
    }
  }

  Future<TipResult> _cobrar() =>
      widget.cobrar?.call(_gorjetaCents, _metodo) ??
      TipService.cobrar(
          target: widget.categoria,
          id: widget.id,
          cents: _gorjetaCents,
          moment: 'after',
          metodo: _metodo);

  void _agoraNao() {
    if (_notaGravada) {
      unawaited(context.read<ServicosAcabadosStore>().carregar());
      Navigator.of(context).pop(true);
      return;
    }
    unawaited(context
        .read<ServicosAcabadosStore>()
        .agoraNao(widget.categoria, widget.id));
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final cor = context.tema;
    return Scaffold(
      backgroundColor: cor.fundo,
      appBar: BoraScreenAppBar(title: 'Avaliar'.tr),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Spacing.lg, Spacing.xl, Spacing.lg,
            BoraBottomActionBar.folgaInferior(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.check_circle, size: 64, color: cor.marcaTexto),
            const SizedBox(height: Spacing.md),
            Text(_pergunta,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700, color: cor.texto)),
            if (widget.profissional.isNotEmpty) ...[
              const SizedBox(height: Spacing.xs),
              Text(widget.profissional,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cor.textoSecundario)),
            ],
            const SizedBox(height: Spacing.lg),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      key: ValueKey('avaliar-estrela-$i'),
                      tooltip: '{0} de 5 estrelas'.trArgs([i]),
                      iconSize: 40,
                      onPressed: _aEnviar || _notaGravada
                          ? null
                          : () => setState(() => _estrelas = i),
                      icon: Icon(i <= _estrelas ? Icons.star : Icons.star_border,
                          color: AppColors.accent),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextField(
              controller: _comentario,
              enabled: !_notaGravada,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                labelText: 'Comentário (opcional)'.tr,
                alignLabelWithHint: true,
              ),
            ),
            if (_gorjetaLigada) ...[
              const SizedBox(height: Spacing.sm),
              TipSelector(
                enabled: !_aEnviar,
                onChanged: (cents) => setState(() => _gorjetaCents = cents),
              ),
              if (_gorjetaCents > 0) ...[
                const SizedBox(height: Spacing.md),
                Text('Como pagas a gorjeta?'.tr,
                    style: TextStyle(
                        fontWeight: FontWeight.w600, color: cor.texto)),
                const SizedBox(height: Spacing.sm),
                SegmentedButton<String>(
                  key: const Key('gorjeta_metodo'),
                  segments: [
                    const ButtonSegment(value: 'mbway', label: Text('MB WAY')),
                    ButtonSegment(value: 'card', label: Text('Cartão'.tr)),
                  ],
                  selected: {_metodo},
                  onSelectionChanged: _aEnviar
                      ? null
                      : (v) => setState(() => _metodo = v.first),
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                    _aEnviar && _metodo == 'mbway'
                        ? 'Aprova a gorjeta na app MB WAY.'.tr
                        : 'A gorjeta é um pagamento à parte e a Bora não fica com nada.'
                            .tr,
                    style:
                        TextStyle(color: cor.textoSecundario, fontSize: 13)),
              ],
            ],
            if (_notaGravada) ...[
              const SizedBox(height: Spacing.sm),
              Text('A tua avaliação já ficou guardada.'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cor.textoSecundario, fontSize: 13)),
            ] else if (widget.porConfirmar) ...[
              const SizedBox(height: Spacing.sm),
              Text('Ao enviar, confirmas que está tudo certo e o pedido fica fechado.'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cor.textoSecundario, fontSize: 13)),
            ],
            const SizedBox(height: Spacing.lg),
            BoraPrimaryButton(
              key: const Key('avaliar_enviar'),
              label: _notaGravada ? 'Enviar gorjeta'.tr : 'Enviar avaliação'.tr,
              icon: Icons.send,
              loading: _aEnviar,
              onPressed: _notaGravada && _gorjetaCents == 0 ? null : _enviar,
            ),
            const SizedBox(height: Spacing.sm),
            TextButton(
                onPressed: _aEnviar ? null : _agoraNao,
                child: Text(_notaGravada ? 'Fechar'.tr : 'Agora não'.tr)),
          ],
        ),
      ),
    );
  }
}
