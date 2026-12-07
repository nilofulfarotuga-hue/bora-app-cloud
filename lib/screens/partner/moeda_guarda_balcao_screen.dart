import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../services/moeda_guarda_service.dart';
import '../../utils/euros.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Cartão no separador "Loja" do parceiro (nota-90 B36). Só aparece com a
/// Moeda da Guarda ligada no painel.
class ParceiroMoedaGuardaCard extends StatefulWidget {
  const ParceiroMoedaGuardaCard({super.key, required this.restaurantId, this.servico});

  final String restaurantId;

  /// Só para testes: servidor a fingir.
  final MoedaGuardaService? servico;

  @override
  State<ParceiroMoedaGuardaCard> createState() => _ParceiroMoedaGuardaCardState();
}

class _ParceiroMoedaGuardaCardState extends State<ParceiroMoedaGuardaCard> {
  late final MoedaGuardaService _s = widget.servico ?? MoedaGuardaService();
  bool _ligada = false;

  @override
  void initState() {
    super.initState();
    _s.ligada().then((v) {
      if (mounted && v) setState(() => _ligada = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligada) return const SizedBox.shrink();
    return Card(
      key: const Key('parceiro_moeda_guarda'),
      margin: const EdgeInsets.only(bottom: Spacing.md),
      child: ListTile(
        leading: const Icon(Icons.qr_code_2, color: AppColors.primary),
        title: Text('Moeda da Guarda'.tr,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
            'Os clientes ganham e usam tokens do Bora ao teu balcão.'.tr),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => MoedaGuardaBalcaoScreen(
              restaurantId: widget.restaurantId, servico: _s),
        )),
      ),
    );
  }
}

/// O balcão: aderir/sair, registar uma compra e ver o dia e a semana.
class MoedaGuardaBalcaoScreen extends StatefulWidget {
  const MoedaGuardaBalcaoScreen({super.key, required this.restaurantId, this.servico});

  final String restaurantId;
  final MoedaGuardaService? servico;

  @override
  State<MoedaGuardaBalcaoScreen> createState() => _MoedaGuardaBalcaoScreenState();
}

class _MoedaGuardaBalcaoScreenState extends State<MoedaGuardaBalcaoScreen> {
  late final MoedaGuardaService _s = widget.servico ?? MoedaGuardaService();
  final _codigo = TextEditingController();
  final _valor = TextEditingController();
  bool _usarTokens = true;
  bool _aCarregar = true;
  bool _aGravar = false;
  Map<String, dynamic> _estado = const {};
  String? _erro;
  Map<String, dynamic>? _ultimo;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _codigo.dispose();
    _valor.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final e = await _s.estadoDaLoja(widget.restaurantId);
    if (!mounted) return;
    setState(() {
      _estado = e;
      _aCarregar = false;
      _erro = e['ok'] == true ? null : MoedaGuardaService.mensagem(e['motivo']?.toString());
    });
  }

  Future<void> _aderir(bool aderir) async {
    if (!aderir) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Sair da Moeda da Guarda?'.tr),
          content: Text(
              'Os clientes deixam de ganhar e usar tokens no teu balcão. O que já foi registado entra no acerto desta semana.'
                  .tr),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancelar'.tr)),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('Sair'.tr)),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _aGravar = true);
    final r = await _s.aderir(widget.restaurantId, aderir);
    if (!mounted) return;
    setState(() => _aGravar = false);
    if (r['ok'] != true) {
      _aviso(MoedaGuardaService.mensagem(r['motivo']?.toString()));
      return;
    }
    await _carregar();
  }

  Future<void> _registar() async {
    final codigo = MoedaGuardaService.limparCodigo(_codigo.text);
    final cents = MoedaGuardaService.centsDoTexto(_valor.text);
    if (codigo.length != 8) {
      _aviso(MoedaGuardaService.mensagem('codigo_invalido'));
      return;
    }
    if (cents == null) {
      _aviso(MoedaGuardaService.mensagem('valor_invalido'));
      return;
    }
    setState(() => _aGravar = true);
    final r = await _s.registarCompra(
        restaurantId: widget.restaurantId,
        codigo: codigo,
        valorCents: cents,
        usarDesconto: _usarTokens);
    if (!mounted) return;
    setState(() => _aGravar = false);
    if (r['ok'] != true) {
      _aviso(MoedaGuardaService.mensagem(r['motivo']?.toString()));
      return;
    }
    _codigo.clear();
    _valor.clear();
    setState(() => _ultimo = r);
    await _carregar();
  }

  void _aviso(String texto) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));

  int _i(Map? m, String k) => (m?[k] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Moeda da Guarda'.tr),
      body: SafeArea(
        child: _aCarregar
            ? const Center(child: CircularProgressIndicator())
            : _erro != null
                ? Center(child: Padding(
                    padding: const EdgeInsets.all(Spacing.xxl),
                    child: Text(_erro!, textAlign: TextAlign.center)))
                : _corpo(context),
      ),
    );
  }

  Widget _corpo(BuildContext context) {
    final aderiu = _estado['aderiu'] == true;
    final podeDinheiro = _estado['pode_dinheiro'] == true;
    final hoje = _estado['hoje'] as Map?;
    final semana = _estado['semana'] as Map?;
    final ultimas = (_estado['ultimas'] as List?) ?? const [];
    final porEuro = _i(_estado, 'tokens_por_euro');
    final valorToken =
        (_i(_estado, 'token_valor_x100') / 10000).toString().replaceAll('.', ',');
    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        if (!aderiu) ...[
          Text('Como funciona'.tr, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Spacing.sm),
          Text('1. O cliente mostra o código da app do Bora (muda sozinho).'.tr),
          Text('2. Escreves aqui o código e o valor da compra.'.tr),
          Text('3. O cliente ganha {0} tokens por euro, como na app. No acerto semanal pagas esses tokens ao valor do token ({1} € cada).'
              .trArgs([porEuro, valorToken])),
          Text('4. Se o cliente usar tokens, cobras menos e o Bora devolve-te esse desconto no acerto semanal.'
              .tr),
          const SizedBox(height: Spacing.lg),
          if (_estado['bloqueada_admin'] == true)
            Text(MoedaGuardaService.mensagem('bloqueada_admin'))
          else if (podeDinheiro)
            FilledButton(
              key: const Key('moeda_aderir'),
              onPressed: _aGravar ? null : () => _aderir(true),
              child: Text('Aderir à Moeda da Guarda'.tr),
            )
          else
            Text('Só o dono da loja (ou quem vê o dinheiro) pode aderir.'.tr),
        ] else ...[
          TextField(
            key: const Key('moeda_campo_codigo'),
            controller: _codigo,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
                labelText: 'Código do cliente (8 letras)'.tr,
                prefixIcon: const Icon(Icons.qr_code)),
          ),
          const SizedBox(height: Spacing.md),
          TextField(
            key: const Key('moeda_campo_valor'),
            controller: _valor,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: 'Valor da compra (€)'.tr,
                prefixIcon: const Icon(Icons.euro)),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _usarTokens,
            onChanged: (v) => setState(() => _usarTokens = v),
            title: Text('Aceitar os tokens que o cliente escolheu usar'.tr),
          ),
          FilledButton(
            key: const Key('moeda_registar'),
            onPressed: _aGravar ? null : _registar,
            child: Text('Registar compra'.tr),
          ),
          if (_ultimo != null) _ResultadoCompra(r: _ultimo!),
          const SizedBox(height: Spacing.lg),
          Text('Hoje: {0} compras · {1} em descontos com tokens'
              .trArgs([_i(hoje, 'compras'), eurCents(_i(hoje, 'desconto_cents'))])),
          if (semana != null) ...[
            const SizedBox(height: Spacing.md),
            Text('Esta semana (entra no acerto)'.tr,
                style: Theme.of(context).textTheme.titleSmall),
            Text('Tokens ganhos pelos clientes (pagas): {0}'
                .trArgs([eur(-((semana['custo_tokens_ganhos_eur'] as num?) ?? 0))])),
            Text('Descontos com tokens (o Bora devolve-te): {0}'
                .trArgs([eur((semana['desconto_a_receber_eur'] as num?) ?? 0)])),
            Text('Saldo da Moeda da Guarda: {0}'
                .trArgs([eur((semana['saldo_eur'] as num?) ?? 0)]),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          if (ultimas.isNotEmpty) ...[
            const SizedBox(height: Spacing.md),
            for (final u in ultimas.take(10))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(eurCents(_i(u as Map, 'valor_compra_cents'))),
                subtitle: Text('Desconto {0} · {1} tokens ganhos'
                    .trArgs([eurCents(_i(u, 'desconto_cents')), _i(u, 'tokens_ganhos')])),
                trailing: u['estado'] == 'anulado' ? Text('Anulada'.tr) : null,
              ),
          ],
          const SizedBox(height: Spacing.md),
          Text('Enganaste-te num valor? Pede ao suporte do Bora para anular a compra.'.tr,
              style: Theme.of(context).textTheme.bodySmall),
          if (podeDinheiro)
            TextButton(
              onPressed: _aGravar ? null : () => _aderir(false),
              child: Text('Sair da Moeda da Guarda'.tr),
            ),
        ],
      ],
    );
  }
}

class _ResultadoCompra extends StatelessWidget {
  const _ResultadoCompra({required this.r});
  final Map<String, dynamic> r;

  int _i(String k) => (r[k] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) => Card(
        key: const Key('moeda_resultado'),
        color: AppColors.primary.withValues(alpha: 0.08),
        margin: const EdgeInsets.only(top: Spacing.md),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.lg),
          child: Column(
            children: [
              Text('Cobrar ao cliente'.tr),
              Text(eurCents(_i('a_pagar_cents')),
                  style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
              if (_i('desconto_cents') > 0)
                Text('Desconto com tokens: {0} (o Bora devolve-te no acerto)'
                    .trArgs([eurCents(_i('desconto_cents'))])),
              Text('O cliente ganhou {0} tokens'.trArgs([_i('tokens_ganhos')])),
            ],
          ),
        ),
      );
}
