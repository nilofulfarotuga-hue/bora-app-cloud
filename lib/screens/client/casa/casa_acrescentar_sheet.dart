import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../config/app_spacing.dart';
import '../../../config/bora_tema.dart';
import '../../../l10n/tr.dart';
import '../../../models/casa_models.dart';
import '../../../stores/casa_store.dart';
import '../../../widgets/bora/bora.dart';
import '../../../widgets/checkout_legal_notice.dart';
import 'casa_regras.dart';
import 'casa_widgets.dart';

/// CASA — acrescentar outro trabalho ao pedido (Danilo, 23/12/2026): a cliente
/// da cómoda quis também o varão do cortinado, com o mesmo profissional.
///
/// Cartão no acompanhamento: o que já foi acrescentado e o botão para juntar.
class CasaCartaoAcrescentar extends StatelessWidget {
  const CasaCartaoAcrescentar({
    super.key,
    required this.pedido,
    required this.onAcrescentar,
    required this.onAbrir,
  });

  final CasaPedido pedido;
  final VoidCallback? onAcrescentar;
  final ValueChanged<String> onAbrir;

  @override
  Widget build(BuildContext context) {
    return CasaCartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CasaTituloSecao('Precisas de mais alguma coisa?'.tr),
          for (final a in pedido.acrescentados)
            InkWell(
              onTap: () => onAbrir(a.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.servicoNome,
                              style: TextStyle(
                                  color: context.tema.texto,
                                  fontWeight: FontWeight.w600)),
                          Text(casaEstadoTr(a.estado),
                              style: TextStyle(
                                  color: context.tema.textoSecundario,
                                  fontSize: 13)),
                        ],
                      ),
                    ),
                    Text(casaEuro(a.totalCents),
                        style: TextStyle(color: context.tema.texto)),
                    Icon(Icons.chevron_right, color: context.tema.textoSuave),
                  ],
                ),
              ),
            ),
          if (pedido.podeAcrescentar)
            OutlinedButton.icon(
              key: const Key('casa_acrescentar'),
              onPressed: onAcrescentar,
              icon: const Icon(Icons.add),
              label: Text('Acrescentar outro trabalho'.tr),
            ),
        ],
      ),
    );
  }
}

/// Abre a folha. Devolve o pedido ligado que nasceu, ou null se desistiu.
Future<CasaPedido?> abrirCasaAcrescentar(
        BuildContext context, CasaPedido pedido) =>
    showModalBottomSheet<CasaPedido>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FolhaAcrescentar(pedido: pedido),
    );

class _FolhaAcrescentar extends StatefulWidget {
  const _FolhaAcrescentar({required this.pedido});

  final CasaPedido pedido;

  @override
  State<_FolhaAcrescentar> createState() => _FolhaAcrescentarState();
}

class _FolhaAcrescentarState extends State<_FolhaAcrescentar> {
  final _chave = const Uuid().v4();
  final _descricao = TextEditingController();
  late final CasaStore _store;
  List<CasaServico>? _servicos;
  CasaServico? _servico;
  double _quantidade = 1;
  bool _temMaterial = false;
  String? _metodo;
  String? _aviso;
  bool _aEnviar = false;

  @override
  void initState() {
    super.initState();
    _store = context.read<CasaStore>();
    _carregar();
  }

  @override
  void dispose() {
    _descricao.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    if (_aviso != null) setState(() => _aviso = null);
    try {
      if (!_store.configCarregada) await _store.refreshSettings();
      final l = await _store.servicosParaAcrescentar(widget.pedido.id);
      if (mounted) setState(() => _servicos = l);
    } catch (e) {
      if (mounted) setState(() => _aviso = casaMensagemDeErro(e));
    }
  }

  int get _total => ((_servico?.precoCents ?? 0) * _quantidade).round();

  void _acertarMetodo() {
    final metodos =
        casaMetodosPagamento(totalCents: _total, config: _store.config);
    if (!metodos.any((m) => m.codigo == _metodo && m.disponivel)) {
      _metodo = casaMetodoPorDefeito(totalCents: _total, config: _store.config);
    }
  }

  void _escolher(CasaServico s) => setState(() {
        _servico = s;
        _quantidade = s.minQuantidade;
        _temMaterial = false;
        _aviso = null;
        _acertarMetodo();
      });

  void _mudarQuantidade(double passo) => setState(() {
        final s = _servico!;
        _quantidade = (_quantidade + passo)
            .clamp(s.minQuantidade, s.maxQuantidade)
            .toDouble();
        _acertarMetodo();
      });

  Future<void> _pedir() async {
    final s = _servico;
    if (s == null || _aEnviar) return;
    if (casaServicoPedeMaterial(s) && !_temMaterial) {
      setState(() => _aviso =
          'Para pedir, confirma que já tens todo o material: o profissional leva só as ferramentas.'
              .tr);
      return;
    }
    final falta = casaFaltaNoPagamento(
        servico: s, metodo: _metodo, totalCents: _total, config: _store.config);
    final metodo = _metodo;
    if (falta != null || metodo == null) {
      setState(() => _aviso = falta?.mensagem ?? 'Escolhe como queres pagar.'.tr);
      return;
    }
    setState(() {
      _aEnviar = true;
      _aviso = null;
    });
    try {
      final novo = await _store.acrescentarServico(
        pedidoId: widget.pedido.id,
        servico: s,
        quantidade: _quantidade,
        descricao: _descricao.text.trim(),
        respostas: {
          if (casaServicoPedeMaterial(s))
            kCasaPerguntaMaterial: kCasaMaterialSim,
        },
        metodo: metodo,
        chave: _chave,
      );
      if (mounted) Navigator.pop(context, novo);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aEnviar = false;
        _aviso =
            casaMensagemDeErro(e, maxCashCents: _store.config.maxCashCents);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _servico;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          Spacing.lg,
          Spacing.lg,
          Spacing.lg,
          BoraBottomActionBar.folgaInferior(context) +
              MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s?.nome ?? 'O que queres acrescentar?'.tr,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: context.tema.texto)),
          const SizedBox(height: Spacing.xs),
          Text(
            'O pedido vai primeiro ao mesmo profissional. Se ele não puder, procuramos outro.'
                .tr,
            style: TextStyle(color: context.tema.textoSecundario),
          ),
          const SizedBox(height: Spacing.md),
          if (s == null) ..._lista() else ..._detalhe(s),
          if (_aviso != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.sm),
              child: Text(_aviso!,
                  style: TextStyle(
                      color: context.tema.erro, fontWeight: FontWeight.w600)),
            ),
          if (s != null) ...[
            BoraPrimaryButton(
              key: const Key('casa_acrescentar_confirmar'),
              label: 'Pedir com obrigação de pagar · {0}'
                  .trArgs([casaEuro(_total)]),
              loading: _aEnviar,
              onPressed: _pedir,
            ),
            TextButton(
              onPressed:
                  _aEnviar ? null : () => setState(() => _servico = null),
              child: Text('Escolher outro trabalho'.tr),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _lista() {
    final servicos = _servicos;
    if (servicos == null) {
      return [
        if (_aviso == null)
          const Center(child: CircularProgressIndicator())
        else
          TextButton(onPressed: _carregar, child: Text('Tentar outra vez'.tr)),
      ];
    }
    if (servicos.isEmpty) {
      return [
        Text(
          'Este profissional não tem mais trabalhos de preço certo. Faz um pedido novo na Casa.'
              .tr,
          style: TextStyle(color: context.tema.textoSecundario),
        ),
      ];
    }
    return [
      for (final x in servicos)
        InkWell(
          key: ValueKey('casa_acrescentar_${x.id}'),
          onTap: () => _escolher(x),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.md),
            child: Row(
              children: [
                Expanded(
                    child: Text(x.nome,
                        style: TextStyle(color: context.tema.texto))),
                const SizedBox(width: Spacing.sm),
                Text(
                    casaTextoPreco(x, quoteMaxPros: _store.config.quoteMaxPros),
                    style: TextStyle(
                        color: context.tema.texto,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _detalhe(CasaServico s) => [
        Text(s.descricao,
            style: TextStyle(color: context.tema.textoSecundario)),
        if (s.maxQuantidade > s.minQuantidade)
          Row(
            children: [
              Expanded(
                  child: Text(casaRotuloQuantidade(s),
                      style: TextStyle(color: context.tema.texto))),
              IconButton(
                  onPressed: _quantidade > s.minQuantidade
                      ? () => _mudarQuantidade(-1)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline)),
              Text(casaQuantidadeTexto(s, _quantidade),
                  style: TextStyle(color: context.tema.texto)),
              IconButton(
                  onPressed: _quantidade < s.maxQuantidade
                      ? () => _mudarQuantidade(1)
                      : null,
                  icon: const Icon(Icons.add_circle_outline)),
            ],
          ),
        if (casaServicoPedeMaterial(s))
          Row(
            children: [
              Checkbox(
                key: const Key('casa_acrescentar_material'),
                value: _temMaterial,
                onChanged: (v) => setState(() => _temMaterial = v ?? false),
              ),
              Expanded(
                  child: Text('Já tenho todo o material'.tr,
                      style: TextStyle(color: context.tema.texto))),
            ],
          ),
        TextField(
          controller: _descricao,
          maxLength: 500,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
              labelText: 'Explica o que é preciso (opcional)'.tr),
        ),
        CasaEscolhaPagamento(
          totalCents: _total,
          config: _store.config,
          metodo: _metodo,
          onEscolher: (m) => setState(() => _metodo = m),
        ),
        const SizedBox(height: Spacing.sm),
        const CheckoutLegalNotice(kind: CheckoutLegalKind.servico),
        const SizedBox(height: Spacing.sm),
      ];
}
