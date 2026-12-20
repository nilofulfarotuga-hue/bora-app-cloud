import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../config/bora_tema.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/casa_models.dart';
import '../../stores/handyman_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora.dart';
import '../../widgets/passa_recibo_ao_cliente.dart';
import '../../widgets/recibo_verde_secao.dart';
import 'casa_profissional_ui.dart';

/// CASA — ganhos do profissional (`casa_meus_ganhos`): a semana atual, os
/// acertos semanais e os trabalhos. A comissão explica-se em palavras com o
/// que o servidor diz (comissao_pct e sem_comissao_ate); a app não calcula
/// nada.
class HandymanGanhosScreen extends StatefulWidget {
  const HandymanGanhosScreen({super.key});

  @override
  State<HandymanGanhosScreen> createState() => _HandymanGanhosScreenState();
}

class _HandymanGanhosScreenState extends State<HandymanGanhosScreen> {
  bool _carregou = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await context.read<HandymanStore>().carregarGanhos();
      if (mounted) setState(() => _carregou = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HandymanStore>();
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Os meus ganhos'.tr),
      body: !_carregou
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: store.carregarGanhos,
              child: CasaGanhosConteudo(
                ganhos: store.ganhos,
                perfil: store.perfil,
                // Missão 12 (15/11/2026): recibo verde do mês passado.
                topo: const Column(children: [
                  PassaReciboAoCliente(),
                  ReciboVerdeSecao(),
                ]),
              ),
            ),
    );
  }
}

/// O conteúdo do ecrã dos ganhos (sem rede — testável).
class CasaGanhosConteudo extends StatelessWidget {
  const CasaGanhosConteudo({
    super.key,
    required this.ganhos,
    this.perfil,
    this.agora,
    this.topo,
  });

  final CasaGanhos ganhos;
  final CasaPerfil? perfil;
  final DateTime? agora;

  /// Mostrado antes de tudo (o recibo verde do mês); fora dos testes sem rede.
  final Widget? topo;

  String _data(DateTime? d) =>
      d == null ? '—' : '${casaDiaMes(d)}/${d.year}';

  @override
  Widget build(BuildContext context) {
    final g = ganhos;
    final p = perfil;
    return ListView(
      padding: EdgeInsets.fromLTRB(Spacing.lg, Spacing.lg, Spacing.lg,
          BoraBottomActionBar.folgaInferior(context)),
      children: [
        if (topo != null) ...[topo!, const SizedBox(height: Spacing.lg)],
        CasaCaixa(
          destaque: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                g.inicio == null
                    ? 'Esta semana'.tr
                    : 'Esta semana ({0} a {1})'.trArgs([
                        casaDiaMes(g.inicio!),
                        g.fim == null ? '—' : casaDiaMes(g.fim!),
                      ]),
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: context.tema.texto),
              ),
              const SizedBox(height: Spacing.sm),
              CasaGanhoGrande(cents: g.ganhoCents, legenda: 'Ganhaste'.tr),
              const SizedBox(height: Spacing.sm),
              _Par('Trabalhos'.tr, '${g.trabalhos}'),
              _Par('Recebido em mão'.tr, casaEuro(g.recebidoEmMaoCents)),
              Builder(builder: (_) {
                final a = casaAcertoDaSemana(g.aReceberCents);
                return _Par(a.rotulo, a.valor,
                    key: const Key('casa_ganhos_acerto_semana'));
              }),
              _Par('Comissão do Bora'.tr, casaEuro(g.comissaoCents)),
            ],
          ),
        ),
        if (p != null)
          CasaCaixa(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: context.tema.marcaTexto),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        casaTextoComissao(p.comissaoPct, p.semComissaoAte,
                            agora: agora),
                        key: const Key('casa_ganhos_comissao'),
                        style: TextStyle(color: context.tema.texto),
                      ),
                      const SizedBox(height: Spacing.xs),
                      Text(
                        'A comissão só conta nos trabalhos concluídos. O que recebes em dinheiro abate no acerto da semana.'.tr,
                        style: TextStyle(
                            color: context.tema.textoSecundario, fontSize: 12.5),
                      ),
                      if (!p.valoresAutorizados)
                        Padding(
                          padding: const EdgeInsets.only(top: Spacing.xs),
                          child: Text(
                            'Os valores da Casa ainda estão a ser aprovados.'.tr,
                            style: TextStyle(
                                color: context.tema.aviso, fontSize: 12.5),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        CasaSeccao('Acertos semanais'.tr),
        if (g.acertos.isEmpty)
          Text('Ainda não há acertos.'.tr,
              style: TextStyle(color: context.tema.textoSecundario))
        else
          for (final a in g.acertos)
            CasaCaixa(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Semana de {0} a {1}'.trArgs([_data(a.inicio), _data(a.fim)]),
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: context.tema.texto)),
                        Text(
                          [
                            '{0} trabalhos'.trArgs([a.trabalhos]),
                            casaDirecaoAcertoTexto(a),
                            a.pago
                                ? 'pago em {0}'.trArgs([_data(a.pagoEm)])
                                : 'por pagar'.tr,
                          ].join(' · '),
                          style: TextStyle(
                              color: context.tema.textoSecundario, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  Text(casaEuro(a.liquidoCents.abs()),
                      key: ValueKey('casa_acerto_valor_${a.id}'),
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: a.aReceber
                              ? AppColors.primaryDark
                              : context.tema.texto)),
                ],
              ),
            ),
        CasaSeccao('Trabalhos'.tr),
        if (g.lista.isEmpty)
          Text('Ainda não tens trabalhos pagos.'.tr,
              style: TextStyle(color: context.tema.textoSecundario))
        else
          for (final t in g.lista)
            CasaCaixa(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.servicoNome.isEmpty ? 'Trabalho'.tr : t.servicoNome,
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: context.tema.texto)),
                        Text(
                          [
                            if (t.confirmadoEm != null)
                              dataHoraLisboa(
                                  t.confirmadoEm!.toUtc().toIso8601String()),
                            switch (t.metodo) {
                              'cash' => 'em dinheiro'.tr,
                              'card' => 'cartão'.tr,
                              'mbway' => 'MB WAY'.tr,
                              _ => t.metodo,
                            },
                            if (t.comissaoCents > 0)
                              'comissão {0}'.trArgs([casaEuro(t.comissaoCents)]),
                          ].where((s) => s.isNotEmpty).join(' · '),
                          style: TextStyle(
                              color: context.tema.textoSecundario, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  Text(casaEuro(t.ganhoCents),
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: AppColors.primaryDark)),
                ],
              ),
            ),
      ],
    );
  }
}

/// A linha do acerto da semana (C8): `a_receber_cents` do servidor é negativo
/// quando o profissional recebeu em dinheiro e deve a comissão ao Bora. Nunca
/// se mostra o sinal menos: negativo → "A pagar ao Bora: 3,00 €"; zero ou
/// positivo → "A receber no acerto: X".
({String rotulo, String valor, bool aPagar, String frase}) casaAcertoDaSemana(
    int aReceberCents) {
  final aPagar = aReceberCents < 0;
  final rotulo = aPagar ? 'A pagar ao Bora'.tr : 'A receber no acerto'.tr;
  final valor = casaEuro(aReceberCents.abs());
  return (
    rotulo: rotulo,
    valor: valor,
    aPagar: aPagar,
    frase: '$rotulo: $valor',
  );
}

/// Quem paga a quem num acerto semanal fechado (C8).
String casaDirecaoAcertoTexto(CasaAcerto a) {
  if (a.aReceber) return 'o Bora paga-te'.tr;
  if (a.aPagar) return 'tu pagas ao Bora'.tr;
  return 'nada a acertar'.tr;
}

class _Par extends StatelessWidget {
  const _Par(this.rotulo, this.valor, {super.key});
  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Semantics(
        // Lido de uma vez: "A pagar ao Bora: 3,00 €".
        container: true,
        label: '$rotulo: $valor',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Expanded(
                  child: Text(rotulo,
                      style: TextStyle(color: context.tema.textoSecundario))),
              Text(valor,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: context.tema.texto)),
            ],
          ),
        ),
      );
}
