import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/bora_tema.dart';
import '../l10n/tr.dart';
import '../models/bora_mais.dart';
import '../services/bora_mais_service.dart';
import '../utils/euros.dart';
import '../utils/hora_lisboa.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/bora_screen_app_bar.dart';

/// "06/01/2027" em hora de Lisboa.
String dataBoraMais(DateTime? d) {
  if (d == null) return '—';
  final l = horaLisboa(d);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(l.day)}/${dd(l.month)}/${l.year}';
}

Future<bool> _abrirNoNavegador(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// BORA+ (nota-90 · B32, 06/12/2026) — Perfil > Bora+.
///
/// Assinatura de 4,99 €/mês ou 49,99 €/ano (IVA incluído) com entrega grátis
/// (a taxa base até 4 km) em pedidos a partir de 15 € de restaurantes,
/// mercados e lojas. Cancela num toque e fica até ao fim do período pago.
/// Os valores são os do servidor; a entrega grátis é aplicada pelo servidor
/// em cada pedido (o carrinho já mostra a taxa a 0).
class BoraMaisScreen extends StatefulWidget {
  const BoraMaisScreen({super.key, this.servico, this.abrirUrl});

  /// Só para testes.
  final BoraMaisService? servico;

  /// Só para testes: abre o pagamento seguro sem sair da app.
  final Future<bool> Function(Uri url)? abrirUrl;

  @override
  State<BoraMaisScreen> createState() => _BoraMaisScreenState();
}

class _BoraMaisScreenState extends State<BoraMaisScreen>
    with WidgetsBindingObserver {
  BoraMaisEstado? _estado;
  String? _erro;
  String _plano = 'mensal';
  bool _aTrabalhar = false;

  /// Saiu para o pagamento: ao voltar à app confirma-se na Stripe.
  bool _foiPagar = false;

  /// Já pediu ao servidor para conferir um pagamento aberto (uma vez por ecrã).
  bool _conferiu = false;

  BoraMaisService get _servico => widget.servico ?? BoraMaisService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_ler());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _foiPagar) {
      _foiPagar = false;
      unawaited(_confirmar());
    }
  }

  Future<void> _ler() async {
    try {
      final e = await _servico.estado();
      if (mounted) {
        setState(() {
          _estado = e;
          _erro = null;
        });
      }
      // Pagou no navegador e a app perdeu o regresso (app morta, ou voltou
      // pelo site): confere já na Stripe, em vez de oferecer "Assinar" outra vez.
      if (mounted && e.porConfirmar && !_conferiu && !_aTrabalhar) {
        _conferiu = true;
        unawaited(_confirmar());
      }
    } on BoraMaisErro catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _assinar() async {
    setState(() => _aTrabalhar = true);
    try {
      final url = await _servico.assinar(_plano);
      _foiPagar = true;
      final abriu = await (widget.abrirUrl ?? _abrirNoNavegador)(url);
      if (!abriu) {
        _foiPagar = false;
        _aviso('Não foi possível abrir o pagamento. Tenta outra vez.'.tr);
      }
    } on BoraMaisErro catch (e) {
      _aviso(e.mensagem);
    } finally {
      if (mounted) setState(() => _aTrabalhar = false);
    }
  }

  Future<void> _confirmar() async {
    setState(() => _aTrabalhar = true);
    try {
      await _servico.confirmar();
    } on BoraMaisErro catch (e) {
      _aviso(e.mensagem);
    }
    await _ler();
    if (mounted) setState(() => _aTrabalhar = false);
  }

  Future<void> _cancelar() async {
    final a = _estado?.assinatura;
    final sim = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancelar o Bora+?'.tr),
        content: Text(a?.falhou == true
            ? 'Cancelas já e não voltamos a tentar cobrar.'.tr
            : 'Continuas com entrega grátis até {0} e não voltas a pagar.'.trArgs([dataBoraMais(a?.fimPeriodo)])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Manter'.tr),
          ),
          TextButton(
            key: const Key('bora_mais_confirmar_cancelar'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Cancelar Bora+'.tr),
          ),
        ],
      ),
    );
    if (sim != true || !mounted) return;
    setState(() => _aTrabalhar = true);
    try {
      final fim = await _servico.cancelar();
      _aviso(a?.falhou == true
          ? 'Bora+ cancelado.'.tr
          : 'Cancelado. Tens o Bora+ até {0}.'.trArgs([dataBoraMais(fim)]));
    } on BoraMaisErro catch (e) {
      _aviso(e.mensagem);
    }
    await _ler();
    if (mounted) setState(() => _aTrabalhar = false);
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Bora+'.tr),
      body: e == null
          ? Center(
              child: _erro == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_erro!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        TextButton(onPressed: _ler, child: Text('Tentar outra vez'.tr)),
                      ]),
                    ),
            )
          : RefreshIndicator(
              onRefresh: _ler,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  _Vantagens(estado: e),
                  const SizedBox(height: 16),
                  if (e.assinatura?.falhou == true)
                    _EmFalta(aTrabalhar: _aTrabalhar, onCancelar: _cancelar)
                  else if (e.assinante)
                    _Ativo(
                      estado: e,
                      aTrabalhar: _aTrabalhar,
                      onCancelar: _cancelar,
                    )
                  else if (!e.ligado)
                    Text('O Bora+ ainda não está disponível.'.tr,
                        key: const Key('bora_mais_indisponivel'),
                        textAlign: TextAlign.center)
                  else ...[
                    _Plano(
                      chave: 'mensal',
                      titulo: 'Mensal'.tr,
                      preco: '{0} por mês'.trArgs([eurCents(e.precoMensalCents)]),
                      escolhido: _plano == 'mensal',
                      onTap: () => setState(() => _plano = 'mensal'),
                    ),
                    const SizedBox(height: 8),
                    _Plano(
                      chave: 'anual',
                      titulo: 'Anual'.tr,
                      preco: '{0} por ano'.trArgs([eurCents(e.precoAnualCents)]),
                      selo: e.poupancaAnualCents > 0
                          ? 'Poupas {0}'.trArgs([eurCents(e.poupancaAnualCents)])
                          : null,
                      escolhido: _plano == 'anual',
                      onTap: () => setState(() => _plano = 'anual'),
                    ),
                    const SizedBox(height: 8),
                    Text('IVA incluído no preço.'.tr,
                        style: TextStyle(color: context.tema.textoSecundario)),
                    if (e.primeiroMesGratis) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Os primeiros {0} dias são grátis.'.trArgs(['${e.diasGratis}']),
                        key: const Key('bora_mais_mes_gratis'),
                        style: TextStyle(
                            color: context.tema.sucessoTexto,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 16),
                    BoraPrimaryButton(
                      key: const Key('bora_mais_assinar'),
                      label: 'Assinar Bora+'.tr,
                      loading: _aTrabalhar,
                      onPressed: _aTrabalhar ? null : _assinar,
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('bora_mais_ja_paguei'),
                      onPressed: _aTrabalhar ? null : _confirmar,
                      child: Text('Já paguei: atualizar'.tr),
                    ),
                  ],
                  const SizedBox(height: 24),
                  _Termos(estado: e),
                ],
              ),
            ),
    );
  }
}

class _Vantagens extends StatelessWidget {
  const _Vantagens({required this.estado});

  final BoraMaisEstado estado;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    Widget linha(IconData i, String texto) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 20, color: t.marcaTexto),
            const SizedBox(width: 10),
            Expanded(child: Text(texto, style: TextStyle(color: t.texto))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.marcaSuave,
        borderRadius: BorderRadius.circular(t.raioLg),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Entrega grátis, sempre que pedires'.tr,
            style: TextStyle(
                color: t.texto, fontSize: 20, fontWeight: FontWeight.w800)),
        linha(Icons.delivery_dining_outlined,
            'Sem taxa de entrega em pedidos a partir de {0}.'.trArgs([eurCents(estado.pedidoMinimoCents)])),
        linha(Icons.storefront_outlined,
            'Em restaurantes, mercados e lojas da Guarda.'.tr),
        linha(Icons.route_outlined,
            'Inclui os primeiros 4 km; os km a mais pagam-se como sempre.'.tr),
        linha(Icons.favorite_border,
            'O estafeta recebe o mesmo: a entrega grátis é por conta do Bora.'.tr),
        linha(Icons.touch_app_outlined,
            'Cancelas quando quiseres, num toque.'.tr),
      ]),
    );
  }
}

class _Plano extends StatelessWidget {
  const _Plano({
    required this.chave,
    required this.titulo,
    required this.preco,
    required this.escolhido,
    required this.onTap,
    this.selo,
  });

  final String chave;
  final String titulo;
  final String preco;
  final bool escolhido;
  final VoidCallback onTap;
  final String? selo;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Semantics(
      selected: escolhido,
      button: true,
      label: '$titulo, $preco',
      child: InkWell(
        key: Key('bora_mais_plano_$chave'),
        borderRadius: BorderRadius.circular(t.raioMd),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.superficie,
            borderRadius: BorderRadius.circular(t.raioMd),
            border: Border.all(
                color: escolhido ? t.marca : t.divisor,
                width: escolhido ? 2 : 1),
          ),
          child: Row(children: [
            Icon(escolhido ? Icons.radio_button_checked : Icons.radio_button_off,
                color: escolhido ? t.marca : t.textoSuave),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo,
                    style: TextStyle(
                        color: t.texto, fontWeight: FontWeight.w700, fontSize: 16)),
                Text(preco, style: TextStyle(color: t.textoSecundario)),
              ]),
            ),
            if (selo != null)
              // O único laranja do ecrã (regra 1 laranja por ecrã).
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: t.destaque,
                  borderRadius: BorderRadius.circular(t.raioSm),
                ),
                child: Text(selo!,
                    style: TextStyle(
                        color: t.sobreDestaque,
                        fontWeight: FontWeight.w700,
                        fontSize: 12)),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Ativo extends StatelessWidget {
  const _Ativo({
    required this.estado,
    required this.aTrabalhar,
    required this.onCancelar,
  });

  final BoraMaisEstado estado;
  final bool aTrabalhar;
  final VoidCallback onCancelar;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final a = estado.assinatura!;
    final plano = a.anual
        ? '{0} por ano'.trArgs([eurCents(a.precoCents)])
        : '{0} por mês'.trArgs([eurCents(a.precoCents)]);
    final quando = a.aTerminar
        ? 'Cancelado. Tens o Bora+ até {0}.'.trArgs([dataBoraMais(a.fimPeriodo)])
        : a.emTeste
            ? 'Período grátis até {0}.'.trArgs([dataBoraMais(a.fimPeriodo)])
            : 'Renova a {0}.'.trArgs([dataBoraMais(a.fimPeriodo)]);
    return Container(
      key: const Key('bora_mais_ativo'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(t.raioLg),
        border: Border.all(color: t.divisor),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.verified, color: t.marcaTexto),
          const SizedBox(width: 8),
          Text('Bora+ ativo'.tr,
              style: TextStyle(
                  color: t.texto, fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 6),
        Text(plano, style: TextStyle(color: t.textoSecundario)),
        Text(quando, style: TextStyle(color: t.texto)),
        const SizedBox(height: 12),
        Text(
          'Já poupaste {0} em {1} entregas.'.trArgs(
              [eur(estado.poupado), '${estado.entregasGratis}']),
          key: const Key('bora_mais_poupado'),
          style: TextStyle(color: t.sucessoTexto, fontWeight: FontWeight.w700),
        ),
        if (!a.aTerminar) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('bora_mais_cancelar'),
              onPressed: aTrabalhar ? null : onCancelar,
              child: Text('Cancelar Bora+'.tr),
            ),
          ),
        ],
      ]),
    );
  }
}

/// A última cobrança falhou (a Stripe ainda tenta): sem entrega grátis.
/// A Stripe volta a tentar cobrar; o cliente pode cancelar aqui. Nunca
/// lhe aparece "Assinar" por cima de uma subscrição ainda a cobrar.
class _EmFalta extends StatelessWidget {
  const _EmFalta({required this.aTrabalhar, required this.onCancelar});

  final bool aTrabalhar;
  final VoidCallback onCancelar;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Container(
      key: const Key('bora_mais_em_falta'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(t.raioLg),
        border: Border.all(color: t.divisor),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('O último pagamento falhou'.tr,
            style: TextStyle(
                color: t.texto, fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(
          'Enquanto o pagamento estiver em falta não tens entrega grátis. Voltamos a tentar cobrar nos próximos dias; se não quiseres continuar, cancela aqui.'.tr,
          style: TextStyle(color: t.textoSecundario),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('bora_mais_cancelar'),
            onPressed: aTrabalhar ? null : onCancelar,
            child: Text('Cancelar Bora+'.tr),
          ),
        ),
      ]),
    );
  }
}

class _Termos extends StatelessWidget {
  const _Termos({required this.estado});

  final BoraMaisEstado estado;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Text(
      'Termos: a assinatura renova-se sozinha no fim de cada período e é cobrada no cartão. Cancelas no Perfil a qualquer momento; o Bora+ fica até ao fim do período já pago e não há reembolso do período em curso. A entrega grátis vale para a taxa base (até 4 km) em pedidos a partir de {0} de restaurantes, mercados e lojas; não inclui os km a mais, o suplemento de apartamento, a taxa de serviço nem o saco. Preços com IVA incluído.'.trArgs([eurCents(estado.pedidoMinimoCents)]),
      key: const Key('bora_mais_termos'),
      style: TextStyle(color: t.textoSuave, fontSize: 12, height: 1.4),
    );
  }
}
