import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/cartao_presente.dart';
import '../../services/cartao_presente_service.dart';
import '../../utils/euros.dart';
import '../../widgets/bora/bora_primary_button.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import 'cartao_presente_partilhar_screen.dart';

/// Comprar um cartão-presente Bora (nota-90 · B14, 05/12/2026).
///
/// O cliente escolhe o valor (10, 20, 50 € ou outro, dentro do mínimo e do
/// máximo), paga com cartão ou MB WAY e fica com um link para enviar.
/// ⚠️ Dinheiro: o valor e os limites são confirmados pelo servidor; a app só
/// mostra. Os erros aparecem dentro do ecrã, por cima do botão.
class CartaoPresenteComprarScreen extends StatefulWidget {
  const CartaoPresenteComprarScreen({
    super.key,
    this.servico,
    this.intervaloEspera = const Duration(seconds: 4),
  });

  /// Só para testes.
  final CartaoPresenteService? servico;
  final Duration intervaloEspera;

  @override
  State<CartaoPresenteComprarScreen> createState() =>
      _CartaoPresenteComprarScreenState();
}

class _CartaoPresenteComprarScreenState
    extends State<CartaoPresenteComprarScreen> {
  final TextEditingController _outro = TextEditingController();
  final TextEditingController _para = TextEditingController();
  final TextEditingController _mensagem = TextEditingController();
  final TextEditingController _telefone = TextEditingController();

  CartaoPresenteConfig _config = const CartaoPresenteConfig();
  bool _aCarregar = true;
  int? _valorCents;
  bool _outroValor = false;
  String _metodo = 'card';
  bool _aPagar = false;
  bool _aEsperarMbway = false;
  bool _cancelouEspera = false;
  String? _erro;

  CartaoPresenteService get _servico =>
      widget.servico ?? CartaoPresenteService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  @override
  void dispose() {
    _cancelouEspera = true;
    _outro.dispose();
    _para.dispose();
    _mensagem.dispose();
    _telefone.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final c = await _servico.config();
    if (!mounted) return;
    setState(() {
      _config = c;
      _valorCents = c.valoresCents.isEmpty ? null : c.valoresCents.first;
      _aCarregar = false;
    });
  }

  /// O valor escolhido em cêntimos, ou `null` se ainda não vale.
  int? get _escolhido {
    if (!_outroValor) return _valorCents;
    final t = _outro.text.trim().replaceAll(',', '.');
    final euros = double.tryParse(t);
    if (euros == null) return null;
    final cents = (euros * 100).round();
    return _config.valorValido(cents) ? cents : null;
  }

  String? _validar() {
    if (_escolhido == null) {
      return 'Escolhe um valor entre {0} e {1}.'.trArgs(
          [eurCents(_config.minCents), eurCents(_config.maxCents)]);
    }
    if (_metodo == 'mbway' &&
        !RegExp(r'^9\d{8}$').hasMatch(_telefone.text.trim())) {
      return 'Escreve o teu número MB WAY com 9 dígitos.'.tr;
    }
    return null;
  }

  Future<void> _pagar() async {
    if (_aPagar) return;
    FocusScope.of(context).unfocus();
    final erro = _validar();
    if (erro != null) {
      setState(() => _erro = erro);
      return;
    }
    final servico = _servico;
    setState(() {
      _aPagar = true;
      _erro = null;
      _cancelouEspera = false;
    });

    CartaoPresenteCompra compra;
    try {
      compra = await servico.iniciarCompra(
        valorCents: _escolhido!,
        metodo: _metodo,
        telefoneMbway: _metodo == 'mbway' ? _telefone.text.trim() : null,
        paraNome: _para.text,
        mensagem: _mensagem.text,
      );
    } on CartaoPresenteErro catch (e) {
      _falhou(e.mensagem);
      return;
    }

    String estado;
    if (_metodo == 'card') {
      final pagou = await servico.pagarComCartao(compra);
      // Folha fechada ou recusada: desiste-se do cartão. Se afinal o banco
      // cobrou, o servidor responde "pago" e segue-se para a partilha.
      estado = pagou
          ? await servico.esperarPagamento(compra.cartaoId,
              tentativas: 8, intervalo: const Duration(seconds: 2))
          : await servico.desistir(compra.cartaoId);
    } else {
      if (mounted) setState(() => _aEsperarMbway = true);
      estado = await servico.esperarPagamento(
        compra.cartaoId,
        tentativas: 75,
        intervalo: widget.intervaloEspera,
        parar: () => _cancelouEspera,
      );
      // Cancelou (ou passou o tempo): anular o pedido MB WAY.
      if (estado == 'por_pagar') {
        estado = await servico.desistir(compra.cartaoId);
      }
    }
    if (!mounted) return;

    switch (estado) {
      case 'pago':
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => CartaoPresentePartilharScreen(
              valorCents: compra.valorCents,
              codigo: compra.codigo,
              url: compra.url,
              validadeMeses: compra.validadeMeses,
              paraNome: _para.text.trim(),
            ),
          ),
        );
      case 'cancelado':
        _falhou('O pagamento não foi concluído. Não te cobrámos nada.'.tr);
      case 'por_pagar':
        _falhou(
            'Ainda não recebemos a confirmação do pagamento. Se o valor saiu da tua conta, o cartão aparece em "Os cartões que ofereci" dentro de minutos.'
                .tr);
      default:
        _falhou(CartaoPresenteService.mensagemDeErro('por_rever'));
    }
  }

  void _falhou(String mensagem) {
    if (!mounted) return;
    setState(() {
      _aPagar = false;
      _aEsperarMbway = false;
      _erro = mensagem;
    });
  }

  InputDecoration _campo(String rotulo, {String? ajuda, String? prefixo}) =>
      InputDecoration(
        labelText: rotulo,
        helperText: ajuda,
        helperMaxLines: 3,
        prefixText: prefixo,
        isDense: true,
        border:
            OutlineInputBorder(borderRadius: BorderRadius.circular(context.tema.raioMd)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Oferecer um cartão-presente'.tr),
      body: SafeArea(
        child: _aCarregar
            ? const Center(child: CircularProgressIndicator())
            : _aEsperarMbway
                ? _esperaMbway()
                : _formulario(),
      ),
    );
  }

  Widget _esperaMbway() => Padding(
        key: const Key('cartao_espera_mbway'),
        padding: const EdgeInsets.all(Spacing.xxl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: Spacing.xl),
            Text(
              'Aceita o pagamento na app MB WAY'.tr,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              'Assim que aceitares, o cartão-presente fica pronto para enviar. Não feches este ecrã.'
                  .tr,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
            const SizedBox(height: Spacing.xl),
            TextButton(
              key: const Key('cartao_cancelar_mbway'),
              onPressed: _cancelouEspera
                  ? null
                  : () => setState(() => _cancelouEspera = true),
              child: Text(_cancelouEspera ? 'A cancelar…'.tr : 'Cancelar'.tr),
            ),
          ],
        ),
      );

  Widget _formulario() {
    final escolhido = _escolhido;
    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        Text('Quanto queres oferecer?'.tr,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: Spacing.sm),
        Wrap(
          spacing: Spacing.sm,
          runSpacing: Spacing.sm,
          children: [
            for (final v in _config.valoresCents)
              ChoiceChip(
                key: Key('cartao_valor_$v'),
                label: Text(eurCents(v)),
                selected: !_outroValor && _valorCents == v,
                selectedColor: context.tema.marcaSuave,
                onSelected: _aPagar
                    ? null
                    : (_) => setState(() {
                          _outroValor = false;
                          _valorCents = v;
                          _erro = null;
                        }),
              ),
            ChoiceChip(
              key: const Key('cartao_valor_outro'),
              label: Text('Outro valor'.tr),
              selected: _outroValor,
              selectedColor: context.tema.marcaSuave,
              onSelected: _aPagar
                  ? null
                  : (_) => setState(() {
                        _outroValor = true;
                        _erro = null;
                      }),
            ),
          ],
        ),
        if (_outroValor) ...[
          const SizedBox(height: Spacing.md),
          TextField(
            key: const Key('cartao_outro_valor'),
            controller: _outro,
            enabled: !_aPagar,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              LengthLimitingTextInputFormatter(6),
            ],
            onChanged: (_) => setState(() => _erro = null),
            decoration: _campo(
              'Valor em euros'.tr,
              ajuda: 'Entre {0} e {1}.'.trArgs(
                  [eurCents(_config.minCents), eurCents(_config.maxCents)]),
            ),
          ),
        ],
        const SizedBox(height: Spacing.xl),
        TextField(
          key: const Key('cartao_para'),
          controller: _para,
          enabled: !_aPagar,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: _campo('Para quem é? (opcional)'.tr)
              .copyWith(counterText: ''),
        ),
        const SizedBox(height: Spacing.md),
        TextField(
          key: const Key('cartao_mensagem'),
          controller: _mensagem,
          enabled: !_aPagar,
          maxLength: 200,
          maxLines: 3,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
          decoration: _campo('Mensagem (opcional)'.tr),
        ),
        const SizedBox(height: Spacing.md),
        Text('Como queres pagar?'.tr,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: Spacing.sm),
        Row(
          children: [
            Expanded(
              child: _Metodo(
                chave: const Key('cartao_metodo_card'),
                icone: Icons.credit_card,
                rotulo: 'Cartão'.tr,
                marcado: _metodo == 'card',
                onTap: _aPagar ? null : () => setState(() => _metodo = 'card'),
              ),
            ),
            const SizedBox(width: Spacing.sm),
            Expanded(
              child: _Metodo(
                chave: const Key('cartao_metodo_mbway'),
                icone: Icons.phone_iphone,
                rotulo: 'MB WAY',
                marcado: _metodo == 'mbway',
                onTap:
                    _aPagar ? null : () => setState(() => _metodo = 'mbway'),
              ),
            ),
          ],
        ),
        if (_metodo == 'mbway') ...[
          const SizedBox(height: Spacing.md),
          TextField(
            key: const Key('cartao_telefone_mbway'),
            controller: _telefone,
            enabled: !_aPagar,
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(9),
            ],
            decoration:
                _campo('O teu número MB WAY'.tr, prefixo: '+351 '),
          ),
        ],
        const SizedBox(height: Spacing.xl),
        Container(
          key: const Key('cartao_condicoes'),
          padding: const EdgeInsets.all(Spacing.md),
          decoration: BoxDecoration(
            color: context.tema.superficie2,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
          ),
          child: Text(
            'Válido por {0} meses a contar da compra. O valor entra na Carteira Bora de quem o receber e serve para pagar pedidos na Bora. Não dá para levantar em dinheiro nem para passar a outra conta.'
                .trArgs(['${_config.validadeMeses}']),
            style:
                TextStyle(fontSize: 12, color: context.tema.textoSecundario),
          ),
        ),
        if (_erro != null) ...[
          const SizedBox(height: Spacing.md),
          Container(
            key: const Key('cartao_erro'),
            padding: const EdgeInsets.all(Spacing.md),
            decoration: BoxDecoration(
              color: context.tema.erro.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(context.tema.raioMd),
              border:
                  Border.all(color: context.tema.erro.withValues(alpha: 0.4)),
            ),
            child: Text(_erro!,
                style: TextStyle(color: context.tema.erro, fontSize: 13)),
          ),
        ],
        const SizedBox(height: Spacing.lg),
        BoraPrimaryButton(
          key: const Key('cartao_pagar'),
          label: escolhido == null
              ? 'Pagar'.tr
              : 'Pagar {0}'.trArgs([eurCents(escolhido)]),
          loading: _aPagar,
          onPressed: _pagar,
        ),
      ],
    );
  }
}

class _Metodo extends StatelessWidget {
  const _Metodo({
    required this.chave,
    required this.icone,
    required this.rotulo,
    required this.marcado,
    required this.onTap,
  });

  final Key chave;
  final IconData icone;
  final String rotulo;
  final bool marcado;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cor = marcado ? context.tema.marca : context.tema.divisorForte;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: marcado,
      label: rotulo,
      child: InkWell(
        key: chave,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.md, vertical: Spacing.md),
          decoration: BoxDecoration(
            color: marcado ? context.tema.marcaLavada : context.tema.superficie,
            borderRadius: BorderRadius.circular(context.tema.raioMd),
            border: Border.all(color: cor, width: marcado ? 2 : 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icone,
                  size: 20,
                  color:
                      marcado ? context.tema.marcaTexto : context.tema.textoSecundario),
              const SizedBox(width: Spacing.sm),
              Flexible(
                child: Text(
                  rotulo,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
