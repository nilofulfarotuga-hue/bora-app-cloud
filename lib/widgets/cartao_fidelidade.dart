// Cartão de fidelidade da loja (missão parceiros-fidelidade-relatorio-2026-12-05, BLOCO B).
//   - EditorCartaoFidelidade: o cartão "Cartão de fidelidade" com o selo "Novidade",
//     explicação curta e o exemplo visual dos carimbos. Desligado por defeito: o parceiro
//     carrega em "Escolher regras e ligar", escolhe ELE a regra (à N.ª compra, 5 a 10;
//     um prato até X € ou Z % de desconto) e só então liga (Danilo, 05/12 09:32).
//   - FaltamComprasBanner: "Faltam 2 compras para o teu prémio" (cliente), só com o cartão ligado.
//   - PremioDoPedidoLinha: no pedido seguinte, a loja vê "Cliente com prémio do cartão: oferecer X".
// O desconto no pagamento é do servidor (B4); estes widgets só mostram.
import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../models/cartao_fidelidade.dart';
import '../services/cartao_fidelidade_service.dart';

/// Textos do editor: parceiro (app em PT-PT, com inglês) e admin (painel PT-BR).
class CartaoFidelidadeTextos {
  const CartaoFidelidadeTextos({
    required this.titulo,
    required this.novidade,
    required this.explicacao,
    required this.ligado,
    required this.desligado,
    required this.aCompra,
    required this.prato,
    required this.desconto,
    required this.valor,
    required this.resumo,
    required this.erro,
    required this.escolher,
    required this.ligarBotao,
    required this.cancelar,
    required this.regras,
    required this.exemplo,
    required this.premioNa,
  });

  final String titulo;
  final String novidade;
  final String explicacao;
  final String ligado;
  final String desligado;

  /// "À {0}.ª compra"
  final String aCompra;
  final String prato;
  final String desconto;
  final String valor;

  /// "{0} clientes com carimbos · {1} prémios ganhos · {2} oferecidos"
  final String resumo;
  final String erro;

  /// "Escolher regras e ligar" (desligado: abre a escolha da regra).
  final String escolher;

  /// "Ligar o cartão" (grava a regra escolhida já ligada).
  final String ligarBotao;
  final String cancelar;

  /// Título da escolha da regra.
  final String regras;

  /// Legenda do exemplo do cartão ("Assim o cliente vê o cartão").
  final String exemplo;

  /// "À {0}.ª compra: {1}" — por baixo dos carimbos.
  final String premioNa;

  static CartaoFidelidadeTextos get parceiro => CartaoFidelidadeTextos(
        titulo: 'Cartão de fidelidade'.tr,
        novidade: 'Novidade'.tr,
        explicacao:
            'Cada pedido entregue dá um carimbo ao cliente. Ao completar o cartão, o pedido seguinte dele tem o prémio que escolheres, descontado no teu acerto.'
                .tr,
        ligado: 'Ligado: os clientes já veem o cartão na tua loja.'.tr,
        desligado: 'Desligado: a tua loja fica como está.'.tr,
        aCompra: 'À {0}.ª compra'.tr,
        prato: 'Prato à escolha até'.tr,
        desconto: 'Desconto'.tr,
        valor: 'Valor'.tr,
        resumo: '{0} clientes com carimbos · {1} prémios ganhos · {2} oferecidos'.tr,
        erro: 'Não foi possível guardar. Tenta outra vez.'.tr,
        escolher: 'Escolher regras e ligar'.tr,
        ligarBotao: 'Ligar o cartão'.tr,
        cancelar: 'Cancelar'.tr,
        regras: 'A tua regra'.tr,
        exemplo: 'ASSIM O CLIENTE VÊ O CARTÃO'.tr,
        premioNa: 'À {0}.ª compra: {1}'.tr,
      );

  static const CartaoFidelidadeTextos admin = CartaoFidelidadeTextos(
    titulo: 'Cartão de fidelidade',
    novidade: 'Novidade',
    explicacao:
        'Cada pedido entregue dá um carimbo (selo) ao cliente. Ao completar o cartão, o pedido seguinte dele tem o prêmio escolhido pela loja, descontado no acerto (repasse semanal) da loja.',
    ligado: 'Ligado: os clientes veem o cartão nesta loja.',
    desligado: 'Desligado: a loja fica como está.',
    aCompra: 'Na {0}ª compra',
    prato: 'Prato à escolha até',
    desconto: 'Desconto',
    valor: 'Valor',
    resumo: '{0} clientes com carimbos · {1} prêmios ganhos · {2} oferecidos',
    erro: 'Não deu para salvar. Tente de novo.',
    escolher: 'Escolher regras e ligar',
    ligarBotao: 'Ligar o cartão',
    cancelar: 'Cancelar',
    regras: 'Regra da loja',
    exemplo: 'ASSIM O CLIENTE VÊ O CARTÃO',
    premioNa: 'Na {0}ª compra: {1}',
  );
}

String _fmt(String molde, List<Object?> args) {
  var out = molde;
  for (var i = 0; i < args.length; i++) {
    out = out.replaceAll('{$i}', '${args[i]}');
  }
  return out;
}

class EditorCartaoFidelidade extends StatefulWidget {
  const EditorCartaoFidelidade({
    super.key,
    required this.inicial,
    required this.onGuardar,
    required this.textos,
    this.mostrarNovidade = true,
  });

  final RegraCartaoFidelidade inicial;

  /// Grava a regra. null = correu bem; texto = erro (volta ao que estava).
  final Future<String?> Function(RegraCartaoFidelidade regra) onGuardar;
  final CartaoFidelidadeTextos textos;
  final bool mostrarNovidade;

  @override
  State<EditorCartaoFidelidade> createState() => _EditorCartaoFidelidadeState();
}

/// Danilo, 05/12/2026 09:32: desligado por defeito; o parceiro vê o exemplo do
/// cartão, carrega em "Escolher regras e ligar", escolhe ELE a regra (N.ª compra e
/// prémio) e só então liga. Ligado: a regra pode mudar (grava logo) e o
/// interruptor desliga.
class _EditorCartaoFidelidadeState extends State<EditorCartaoFidelidade> {
  late RegraCartaoFidelidade _regra = widget.inicial;
  late RegraCartaoFidelidade _rascunho = widget.inicial;
  bool _aEscolher = false;
  bool _aGravar = false;

  Future<bool> _gravar(RegraCartaoFidelidade nova) async {
    if (_aGravar) return false;
    final antes = _regra;
    setState(() {
      _regra = nova;
      _aGravar = true;
    });
    final erro = await widget.onGuardar(nova);
    if (!mounted) return false;
    setState(() {
      _aGravar = false;
      if (erro != null) _regra = antes;
      if (erro == null) {
        _rascunho = _regra;
        _aEscolher = false;
      }
    });
    if (erro != null) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(widget.textos.erro)));
    }
    return erro == null;
  }

  /// A regra que se está a mostrar: ligada = a gravada; a escolher = o rascunho.
  RegraCartaoFidelidade get _visivel => _regra.ligado ? _regra : _rascunho;

  void _mudarRegra(RegraCartaoFidelidade nova) {
    if (_regra.ligado) {
      _gravar(nova);
    } else {
      setState(() => _rascunho = nova);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.textos;
    final theme = Theme.of(context);
    final r = _visivel;
    final ligado = _regra.ligado;
    return Card(
      key: const Key('cartao_fidelidade_editor'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: ligado
                ? AppColors.primary.withValues(alpha: 0.4)
                : Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.loyalty_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(t.titulo,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                if (widget.mostrarNovidade) ...[
                  const SizedBox(width: 8),
                  Container(
                    key: const Key('cartao_fidelidade_novidade'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(t.novidade,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700)),
                  ),
                ],
                const Spacer(),
                if (ligado)
                  Switch(
                    key: const Key('cartao_fidelidade_interruptor'),
                    value: true,
                    activeThumbColor: AppColors.primary,
                    onChanged: _aGravar
                        ? null
                        : (v) => _gravar(_regra.copyWith(ligado: v)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(t.explicacao, style: theme.textTheme.bodySmall),
            const SizedBox(height: 10),
            CartaoCarimbosExemplo(regra: r, textos: t),
            const SizedBox(height: 8),
            Text(ligado ? t.ligado : t.desligado,
                key: const Key('cartao_fidelidade_estado'),
                style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: ligado ? AppColors.primary : Colors.grey.shade600)),
            if (!ligado && !_aEscolher) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('cartao_fidelidade_escolher'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary),
                  onPressed: () => setState(() => _aEscolher = true),
                  icon: const Icon(Icons.tune),
                  label: Text(t.escolher),
                ),
              ),
            ],
            if (ligado || _aEscolher) ...[
              const SizedBox(height: 10),
              Text(t.regras,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(fontWeight: FontWeight.w700)),
              _Regras(
                regra: r,
                textos: t,
                ativo: !_aGravar,
                onMudou: _mudarRegra,
              ),
            ],
            if (!ligado && _aEscolher)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _aGravar
                        ? null
                        : () => setState(() {
                              _aEscolher = false;
                              _rascunho = _regra;
                            }),
                    child: Text(t.cancelar),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('cartao_fidelidade_ligar'),
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary),
                    onPressed: _aGravar
                        ? null
                        : () => _gravar(_rascunho.copyWith(ligado: true)),
                    child: Text(t.ligarBotao),
                  ),
                ],
              ),
            if (ligado)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _fmt(t.resumo, [
                    _regra.clientesComCarimbos,
                    _regra.premiosGanhos,
                    _regra.premiosOferecidos
                  ]),
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: Colors.grey.shade600),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A escolha da regra: à N.ª compra (5 a 10) e o prémio (prato até X € ou Z %).
class _Regras extends StatelessWidget {
  const _Regras({
    required this.regra,
    required this.textos,
    required this.ativo,
    required this.onMudou,
  });

  final RegraCartaoFidelidade regra;
  final CartaoFidelidadeTextos textos;
  final bool ativo;
  final ValueChanged<RegraCartaoFidelidade> onMudou;

  @override
  Widget build(BuildContext context) {
    final t = textos;
    final r = regra;
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DropdownButton<int>(
          key: const Key('cartao_fidelidade_compras'),
          value: r.comprasNecessarias
              .clamp(LimitesCartao.comprasMin, LimitesCartao.comprasMax),
          items: [
            for (var n = LimitesCartao.comprasMin;
                n <= LimitesCartao.comprasMax;
                n++)
              DropdownMenuItem(value: n, child: Text(_fmt(t.aCompra, [n]))),
          ],
          onChanged: !ativo
              ? null
              : (n) => n == null ? null : onMudou(r.copyWith(comprasNecessarias: n)),
        ),
        DropdownButton<TipoPremioCartao>(
          key: const Key('cartao_fidelidade_tipo'),
          value: r.premioTipo,
          items: [
            DropdownMenuItem(
                value: TipoPremioCartao.pratoAte, child: Text(t.prato)),
            DropdownMenuItem(
                value: TipoPremioCartao.descontoPct, child: Text(t.desconto)),
          ],
          onChanged: !ativo
              ? null
              : (v) => v == null ? null : onMudou(r.copyWith(premioTipo: v)),
        ),
        if (r.premioTipo == TipoPremioCartao.pratoAte)
          DropdownButton<int>(
            key: const Key('cartao_fidelidade_valor'),
            value: LimitesCartao.valoresEuros.contains(r.premioValorCents ~/ 100)
                ? r.premioValorCents ~/ 100
                : null,
            hint: Text(t.valor),
            items: [
              for (final e in LimitesCartao.valoresEuros)
                DropdownMenuItem(value: e, child: Text('$e €')),
            ],
            onChanged: !ativo
                ? null
                : (e) =>
                    e == null ? null : onMudou(r.copyWith(premioValorCents: e * 100)),
          )
        else
          DropdownButton<int>(
            key: const Key('cartao_fidelidade_pct'),
            value: LimitesCartao.percentagens.contains(r.premioPct)
                ? r.premioPct
                : null,
            hint: Text(t.valor),
            items: [
              for (final p in LimitesCartao.percentagens)
                DropdownMenuItem(value: p, child: Text('$p %')),
            ],
            onChanged: !ativo
                ? null
                : (p) => p == null ? null : onMudou(r.copyWith(premioPct: p)),
          ),
      ],
    );
  }
}

/// O exemplo visual do cartão: N carimbos (2 já carimbados, como exemplo) e o
/// prémio na última casa — é assim que o cliente o vê.
class CartaoCarimbosExemplo extends StatelessWidget {
  const CartaoCarimbosExemplo(
      {super.key, required this.regra, required this.textos});

  final RegraCartaoFidelidade regra;
  final CartaoFidelidadeTextos textos;

  @override
  Widget build(BuildContext context) {
    final n = regra.comprasNecessarias
        .clamp(LimitesCartao.comprasMin, LimitesCartao.comprasMax);
    return Container(
      key: const Key('cartao_fidelidade_exemplo'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          AppColors.primary.withValues(alpha: 0.12),
          AppColors.primary.withValues(alpha: 0.04),
        ]),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(textos.exemplo,
              style: const TextStyle(
                  fontSize: 11, color: Colors.black54, letterSpacing: 0.3)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < n; i++)
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < 2 ? AppColors.primary : Colors.white,
                    border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.6)),
                  ),
                  child: Icon(
                    i == n - 1
                        ? Icons.card_giftcard
                        : (i < 2 ? Icons.check : null),
                    size: 16,
                    color: i < 2 ? Colors.white : AppColors.primary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _fmt(textos.premioNa, [n, regra.textoPremio]),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// O cartão no separador "Loja" do painel do parceiro. Sem a regra lida
/// (erro, servidor ainda sem o cartão) não aparece nada.
class ParceiroCartaoFidelidadeCard extends StatefulWidget {
  const ParceiroCartaoFidelidadeCard(
      {super.key, required this.restaurantId, this.servico});

  final String restaurantId;

  /// Para testes; por defeito o serviço real.
  final CartaoFidelidadeService? servico;

  @override
  State<ParceiroCartaoFidelidadeCard> createState() =>
      _ParceiroCartaoFidelidadeCardState();
}

class _ParceiroCartaoFidelidadeCardState
    extends State<ParceiroCartaoFidelidadeCard> {
  RegraCartaoFidelidade? _regra;

  CartaoFidelidadeService get _svc =>
      widget.servico ?? CartaoFidelidadeService.instance;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final r = await _svc.regraDaLoja(widget.restaurantId);
    if (mounted) setState(() => _regra = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _regra;
    if (r == null) return const SizedBox.shrink();
    return EditorCartaoFidelidade(
      inicial: r,
      textos: CartaoFidelidadeTextos.parceiro,
      onGuardar: (nova) => _svc.guardar(widget.restaurantId, nova),
    );
  }
}

/// "Faltam 2 compras para o teu prémio" com os carimbos desenhados.
/// Cartão desligado (ou sem dados) = nada.
class FaltamComprasBanner extends StatelessWidget {
  const FaltamComprasBanner({super.key, required this.progresso});

  final ProgressoCartao progresso;

  @override
  Widget build(BuildContext context) {
    final p = progresso;
    if (!p.ativo || p.comprasNecessarias <= 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cheios = p.premiosPorUsar > 0
        ? p.comprasNecessarias
        : p.carimbos.clamp(0, p.comprasNecessarias);
    return Container(
      key: const Key('cartao_fidelidade_banner'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.loyalty_outlined,
                  color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(p.frase,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < p.comprasNecessarias; i++)
                Icon(
                  i < cheios ? Icons.check_circle : Icons.circle_outlined,
                  size: 20,
                  color: i < cheios ? AppColors.primary : Colors.grey.shade400,
                ),
            ],
          ),
          if (p.premiosPorUsar == 0) ...[
            const SizedBox(height: 6),
            Text('Prémio: {0}'.trArgs([p.textoPremio]),
                style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// Carrega o progresso do cliente e mostra o [FaltamComprasBanner].
class CartaoFidelidadeClienteBanner extends StatefulWidget {
  const CartaoFidelidadeClienteBanner(
      {super.key, required this.restaurantId, this.servico});

  final String restaurantId;

  /// Para testes; por defeito o serviço real.
  final CartaoFidelidadeService? servico;

  @override
  State<CartaoFidelidadeClienteBanner> createState() =>
      _CartaoFidelidadeClienteBannerState();
}

class _CartaoFidelidadeClienteBannerState
    extends State<CartaoFidelidadeClienteBanner> {
  ProgressoCartao _p = ProgressoCartao.inativo;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (widget.restaurantId.isEmpty) return;
    final p = await (widget.servico ?? CartaoFidelidadeService.instance)
        .progresso(widget.restaurantId);
    if (mounted) setState(() => _p = p);
  }

  @override
  Widget build(BuildContext context) => FaltamComprasBanner(progresso: _p);
}

/// No cartão do pedido da loja: "Cliente com prémio do cartão: oferecer X".
class PremioDoPedidoLinha extends StatefulWidget {
  const PremioDoPedidoLinha(
      {super.key, required this.orderId, this.paraCliente = false});

  final String orderId;

  /// No ecrã do cliente mostra só "menos X neste pedido".
  final bool paraCliente;

  @override
  State<PremioDoPedidoLinha> createState() => _PremioDoPedidoLinhaState();
}

class _PremioDoPedidoLinhaState extends State<PremioDoPedidoLinha> {
  PremioDoPedido _p = PremioDoPedido.nenhum;
  bool _aGravar = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final p = await CartaoFidelidadeService.instance.premioDoPedido(widget.orderId);
    if (mounted) setState(() => _p = p);
  }

  Future<void> _jaOferecido() async {
    final id = _p.premioId;
    if (id == null) return;
    setState(() => _aGravar = true);
    await CartaoFidelidadeService.instance.marcarOferecido(id, widget.orderId);
    await _carregar();
    if (mounted) setState(() => _aGravar = false);
  }

  @override
  Widget build(BuildContext context) => PremioDoPedidoAviso(
      premio: _p,
      aGravar: _aGravar,
      onOferecido: _jaOferecido,
      paraCliente: widget.paraCliente);
}

/// A parte visível de [PremioDoPedidoLinha] (sem rede, para testar).
class PremioDoPedidoAviso extends StatelessWidget {
  const PremioDoPedidoAviso({
    super.key,
    required this.premio,
    this.aGravar = false,
    this.onOferecido,
    this.paraCliente = false,
  });

  final PremioDoPedido premio;

  /// true = ecrã do cliente (só o desconto já aplicado; nunca o "Já ofereci").
  final bool paraCliente;
  final bool aGravar;
  final VoidCallback? onOferecido;

  @override
  Widget build(BuildContext context) {
    if (!premio.temPremio) return const SizedBox.shrink();
    if (paraCliente && !premio.usado) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Container(
      key: const Key('cartao_fidelidade_premio_pedido'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.card_giftcard, color: AppColors.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              premio.usado
                  ? (paraCliente
                      ? 'Prémio do cartão da loja: menos {0} neste pedido.'
                          .trArgs([premio.descontoTexto])
                      : 'Prémio do cartão: o cliente pagou menos {0}. Sai do teu acerto.'
                          .trArgs([premio.descontoTexto]))
                  : premio.oferecido
                      ? 'Prémio do cartão oferecido: {0}'
                          .trArgs([premio.textoPremio])
                      : 'Cliente com prémio do cartão: oferecer {0}'
                          .trArgs([premio.textoPremio]),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (!premio.oferecido && !premio.usado && !paraCliente)
            TextButton(
              key: const Key('cartao_fidelidade_ja_ofereci'),
              onPressed: aGravar ? null : onOferecido,
              child: Text('Já ofereci'.tr),
            ),
        ],
      ),
    );
  }
}
