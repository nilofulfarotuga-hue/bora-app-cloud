import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../services/moeda_guarda_service.dart';
import '../../utils/euros.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Perfil → Moeda da Guarda (nota-90 B36, 06/12/2026).
///
/// O cliente mostra este código ao balcão de uma loja parceira que aderiu.
/// O código muda sozinho (vale poucos segundos e só uma vez). Escolhe antes
/// se quer usar tokens nesta compra; o servidor nunca deixa passar de metade
/// do valor dos tokens que tem. Quando a loja regista, aparece aqui o resumo.
class MoedaGuardaScreen extends StatefulWidget {
  const MoedaGuardaScreen({super.key, this.servico});

  /// Só para testes: servidor a fingir.
  final MoedaGuardaService? servico;

  @override
  State<MoedaGuardaScreen> createState() => _MoedaGuardaScreenState();
}

class _MoedaGuardaScreenState extends State<MoedaGuardaScreen> {
  late final MoedaGuardaService _s = widget.servico ?? MoedaGuardaService();

  bool _aCarregar = true;
  bool _ligada = false;
  String? _erro;
  Map<String, dynamic>? _codigo;
  Map<String, dynamic>? _feito;
  int _descontoEscolhido = 0;
  int _segundos = 0;
  Timer? _relogio;
  int _tique = 0;

  @override
  void initState() {
    super.initState();
    _arrancar();
  }

  @override
  void dispose() {
    _relogio?.cancel();
    super.dispose();
  }

  Future<void> _arrancar() async {
    final ligada = await _s.ligada();
    if (!mounted) return;
    if (!ligada) {
      setState(() {
        _ligada = false;
        _aCarregar = false;
      });
      return;
    }
    _ligada = true;
    await _novoCodigo();
  }

  Future<void> _novoCodigo() async {
    setState(() {
      _aCarregar = true;
      _erro = null;
      _feito = null;
    });
    final r = await _s.meuCodigo(descontoCents: _descontoEscolhido);
    if (!mounted) return;
    if (r['ok'] != true) {
      setState(() {
        _aCarregar = false;
        _erro = MoedaGuardaService.mensagem(r['motivo']?.toString());
      });
      return;
    }
    setState(() {
      _aCarregar = false;
      _codigo = r;
      _segundos = (r['validade_seg'] as num?)?.toInt() ?? 90;
    });
    _relogio?.cancel();
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) => _aCadaSegundo());
  }

  Future<void> _aCadaSegundo() async {
    if (!mounted || _codigo == null) return;
    setState(() => _segundos = _segundos > 0 ? _segundos - 1 : 0);
    if (_segundos == 0) {
      _relogio?.cancel();
      await _novoCodigo();
      return;
    }
    // De 3 em 3 segundos pergunta se a loja já registou.
    _tique++;
    if (_tique % 3 != 0) return;
    final id = _codigo?['codigo_id']?.toString();
    if (id == null) return;
    final e = await _s.estadoDoCodigo(id);
    if (!mounted) return;
    if (e['usado'] == true) {
      _relogio?.cancel();
      setState(() => _feito = e);
    }
  }

  Future<void> _escolherDesconto(int cents) async {
    _descontoEscolhido = cents;
    await _novoCodigo();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Moeda da Guarda'.tr),
      body: SafeArea(
        child: _aCarregar
            ? const Center(child: CircularProgressIndicator())
            : !_ligada
                ? _Mensagem(texto: MoedaGuardaService.mensagem('desligado'))
                : _erro != null
                    ? _Mensagem(texto: _erro!, aoTentar: _novoCodigo)
                    : _feito != null
                        ? _Feito(dados: _feito!, aoNovo: _novoCodigo)
                        : _corpoCodigo(context),
      ),
    );
  }

  Widget _corpoCodigo(BuildContext context) {
    final c = _codigo!;
    final codigo = c['codigo']?.toString() ?? '';
    final saldo = (c['saldo_tokens'] as num?)?.toInt() ?? 0;
    final maximo = (c['desconto_max_cents'] as num?)?.toInt() ?? 0;
    final restanteHoje = (c['desconto_restante_hoje_cents'] as num?)?.toInt() ?? 0;
    final autorizado = (c['desconto_autorizado_cents'] as num?)?.toInt() ?? 0;
    final teto = maximo < restanteHoje ? maximo : restanteHoje;
    final opcoes = <int>{
      0,
      for (final v in const [100, 200, 500]) if (v <= teto) v,
      if (teto > 0) teto,
    }.toList()
      ..sort();
    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        Text(
          'Mostra este código ao balcão de uma loja parceira do Bora.'.tr,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: Spacing.lg),
        Center(
          child: Container(
            key: const Key('moeda_qr'),
            padding: const EdgeInsets.all(Spacing.md),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.primary, width: 2),
            ),
            child: QrImageView(
              data: 'BORA-MOEDA:$codigo',
              size: 200,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: Spacing.md),
        Center(
          child: SelectableText(
            MoedaGuardaService.codigoParaMostrar(codigo),
            key: const Key('moeda_codigo_texto'),
            style: const TextStyle(
                fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: 4),
          ),
        ),
        Center(
          child: Text('Muda daqui a {0} s'.trArgs([_segundos]),
              style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(height: Spacing.xl),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tens {0} tokens'.trArgs([saldo]),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: Spacing.xs),
                Text(
                  'Ganhas tokens em cada compra, como na app. Podes usar até metade do valor dos teus tokens.'
                      .tr,
                ),
                const SizedBox(height: Spacing.md),
                Text('Usar tokens nesta compra:'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: Spacing.sm),
                Wrap(
                  spacing: Spacing.sm,
                  runSpacing: Spacing.sm,
                  children: [
                    for (final v in opcoes)
                      ChoiceChip(
                        key: Key('moeda_desconto_$v'),
                        label: Text(v == 0 ? 'Só ganhar'.tr : 'Até {0}'.trArgs([eurCents(v)])),
                        selected: autorizado == v,
                        onSelected: (_) => _escolherDesconto(v),
                      ),
                  ],
                ),
                if (teto == 0 && saldo > 0) ...[
                  const SizedBox(height: Spacing.sm),
                  Text('Hoje já usaste o máximo de tokens ao balcão.'.tr,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Mensagem extends StatelessWidget {
  const _Mensagem({required this.texto, this.aoTentar});
  final String texto;
  final VoidCallback? aoTentar;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storefront_outlined, size: 48, color: AppColors.primary),
              const SizedBox(height: Spacing.md),
              Text(texto, textAlign: TextAlign.center),
              if (aoTentar != null) ...[
                const SizedBox(height: Spacing.md),
                FilledButton(onPressed: aoTentar, child: Text('Tentar de novo'.tr)),
              ],
            ],
          ),
        ),
      );
}

class _Feito extends StatelessWidget {
  const _Feito({required this.dados, required this.aoNovo});
  final Map<String, dynamic> dados;
  final VoidCallback aoNovo;

  int _i(String k) => (dados[k] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) => ListView(
        key: const Key('moeda_feito'),
        padding: const EdgeInsets.all(Spacing.xxl),
        children: [
          const Icon(Icons.check_circle, size: 64, color: AppColors.primary),
          const SizedBox(height: Spacing.md),
          Text('Compra registada em {0}'.trArgs([dados['loja']?.toString() ?? '']),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: Spacing.lg),
          Text('Valor da compra: {0}'.trArgs([eurCents(_i('valor_compra_cents'))]),
              textAlign: TextAlign.center),
          if (_i('tokens_usados') > 0)
            Text('Desconto com {0} tokens: {1}'
                    .trArgs([_i('tokens_usados'), eurCents(_i('desconto_cents'))]),
                textAlign: TextAlign.center),
          Text('Pagaste ao balcão: {0}'.trArgs([eurCents(_i('valor_pago_cents'))]),
              textAlign: TextAlign.center),
          const SizedBox(height: Spacing.md),
          Text('Ganhaste {0} tokens'.trArgs([_i('tokens_ganhos')]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
          const SizedBox(height: Spacing.xl),
          OutlinedButton(onPressed: aoNovo, child: Text('Mostrar um código novo'.tr)),
        ],
      );
}
