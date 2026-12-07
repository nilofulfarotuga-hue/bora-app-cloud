// lib/screens/client/checkin_premios_screen.dart
//
// "Os meus prémios" (Bloco D, 21/10/2026): os vales dos marcos do check-in.
// Por usar → "Usar" (produto: abre a loja certa com o prémio no carrinho) ou
// "Escolher" (30 dias: limpeza de 2 h ou lavagem exterior). Guardado (tecto do
// mês) e "Falta 1 pedido" dizem o que falta. Usados/expirados ficam por baixo.
// Escada de prémios (29/10/2026): com a escada ligada, o texto da regra em
// destaque, o prémio guardado com "Levantar" e os degraus (10, 15, 30) a dizer
// qual está guardado e qual é o próximo.
import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../services/checkin_premios_service.dart';
import '../../utils/checkin_regras.dart';
import '../../utils/premio_checkin_fluxo.dart';
import '../../widgets/checkin/checkin_caminho.dart';
import '../../widgets/checkin/checkin_mes_sheet.dart';
import '../../widgets/checkin/premio_foto.dart';
import 'checkin_premio_servico_screen.dart';

class CheckinPremiosScreen extends StatefulWidget {
  const CheckinPremiosScreen({
    super.key,
    this.carregar,
    this.usarProduto,
    this.escolherServico,
    this.usarDesconto,
    this.levantarEscada,
  });

  final Future<CheckinPremiosEstado?> Function()? carregar;
  final Future<void> Function(BuildContext context, CheckinVale vale)? usarProduto;
  final Future<void> Function(BuildContext context, CheckinVale vale)? escolherServico;

  /// Prémio de desconto: abre a loja. Por omissão, [usarPremioDesconto].
  final Future<void> Function(BuildContext context, CheckinVale vale)? usarDesconto;

  /// Escada: "Levantar". Por omissão, `CheckinPremiosService.instance.levantar`.
  final Future<CheckinEscadaResultado> Function()? levantarEscada;

  @override
  State<CheckinPremiosScreen> createState() => _CheckinPremiosScreenState();
}

class _CheckinPremiosScreenState extends State<CheckinPremiosScreen> {
  CheckinPremiosEstado? _estado;
  bool _aCarregar = true;
  String? _aUsar;
  bool _aLevantar = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    final e = await (widget.carregar ?? CheckinPremiosService.instance.estado)();
    if (!mounted) return;
    setState(() {
      _estado = e;
      _aCarregar = false;
    });
    if (e != null && e.novos.isNotEmpty) {
      await CheckinPremiosService.instance.marcarVistos(e.novos);
    }
  }

  Future<void> _usar(CheckinVale v) async {
    if (_aUsar != null) return;
    setState(() => _aUsar = v.id);
    try {
      if (v.ehProduto) {
        await (widget.usarProduto ?? usarPremioProduto)(context, v);
      } else if (v.ehDesconto) {
        await (widget.usarDesconto ?? usarPremioDesconto)(context, v);
      } else {
        await (widget.escolherServico ??
            (ctx, vale) => Navigator.of(ctx).push(MaterialPageRoute<void>(
                  builder: (_) => CheckinPremioServicoScreen(vale: vale),
                )))(context, v);
      }
    } finally {
      if (mounted) setState(() => _aUsar = null);
      await _ler();
    }
  }

  Future<void> _levantar() async {
    if (_aLevantar) return;
    setState(() => _aLevantar = true);
    final r = await (widget.levantarEscada ?? CheckinPremiosService.instance.levantar)();
    if (!mounted) return;
    setState(() => _aLevantar = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(r.ok ? 'Prémio levantado! Já está em "Por usar".'.tr : mensagemErroEscada(r.reason, proximoPremioEm: r.proximoPremioEm)),
    ));
    await _ler();
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(title: Text('Os meus prémios'.tr)),
      body: _aCarregar
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _ler,
              child: ListView(
                key: const Key('lista_premios'),
                padding: const EdgeInsets.all(16),
                children: [
                  if (e == null)
                    _vazio('Não foi possível ver os teus prémios. Puxa para tentar de novo.'.tr)
                  else ...[
                    if (e.marcos.isNotEmpty)
                      OutlinedButton.icon(
                        key: const Key('btn_ver_marcos'),
                        onPressed: () => mostrarCheckinMes(context, e),
                        icon: const Icon(Icons.calendar_month_outlined, size: 18),
                        label: Text(e.diasSeguidos > 0
                            ? 'Os marcos do check-in · dia {0}'.trArgs([e.diaMarco])
                            : 'Os marcos do check-in'.tr),
                      ),
                    const SizedBox(height: 12),
                    // Bloco G (10/11/2026): a melhor sugestão (R4) e o caminho dos 30 dias.
                    if (e.sugestao != null) ...[
                      _SugestaoCartao(marco: e.sugestao!, precisaPedido: e.precisaPedido),
                      const SizedBox(height: 12),
                    ],
                    if (e.perdao != null && e.marcos.isNotEmpty) ...[
                      _titulo('O teu caminho'.tr),
                      CheckinCaminho(
                        key: const Key('premios_caminho'),
                        dias: diasDoCaminho(
                          e,
                          feitoAte: e.diasSeguidos > 0 ? e.diaMarco : 0,
                          hoje: e.hojeFeito ? -1 : e.diaDeHoje,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (e.escadaAtiva) ...[
                      _EscadaCartao(estado: e, aLevantar: _aLevantar, onLevantar: _levantar),
                      const SizedBox(height: 12),
                    ],
                    if (e.porUsar.isEmpty && e.historico.isEmpty)
                      _vazio(e.marcos.any(ehPremio)
                          // 10/11/2026: o primeiro prémio já não é ao dia 10 (escada de 04/11).
                          ? 'Ainda não tens prémios. Faz o check-in todos os dias: no dia {0} ganhas o primeiro.'
                              .trArgs([(e.marcos.where(ehPremio).map((m) => m.dia).toList()..sort()).first])
                          : 'Ainda não tens prémios. Faz o check-in todos os dias: aos 10 dias seguidos ganhas o primeiro.'.tr),
                    if (e.porUsar.isNotEmpty) ...[
                      _titulo('Por usar'.tr),
                      for (final v in e.porUsar) _ValeCartao(vale: v, aUsar: _aUsar == v.id, onUsar: () => _usar(v)),
                    ],
                    if (e.historico.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _titulo('Usados e expirados'.tr),
                      for (final v in e.historico) _ValeCartao(vale: v, aUsar: false, onUsar: null),
                    ],
                  ],
                ],
              ),
            ),
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      );

  Widget _vazio(String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(t, textAlign: TextAlign.center, style: TextStyle(color: context.tema.textoSecundario)),
      );
}

String _data(DateTime? d) {
  if (d == null) return '';
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(d.day)}/${dois(d.month)}';
}

class _ValeCartao extends StatelessWidget {
  const _ValeCartao({required this.vale, required this.aUsar, required this.onUsar});

  final CheckinVale vale;
  final bool aUsar;
  final VoidCallback? onUsar;

  String _subtitulo() {
    final v = vale;
    switch (v.estado) {
      case 'por_usar':
      case 'reservado':
        final onde = (v.ehProduto || v.ehDesconto) && (v.lojaNome ?? '').isNotEmpty ? '${v.lojaNome} · ' : '';
        return '$onde${'Vale até {0}'.trArgs([_data(v.validoAte)])}';
      case 'guardado':
        return 'Este mês já não há mais prémios de {0} dias. Fica disponível a {1}.'
            .trArgs([v.marco, _data(v.ativarEm)]);
      case 'a_espera_pedido':
        return 'Falta 1 pedido para desbloquear o prémio. Tens até {0}.'.trArgs([_data(v.esperarAte)]);
      case 'usado':
        return 'Usado a {0}'.trArgs([_data(v.usadoEm)]);
      case 'expirado':
        return 'Expirou a {0}'.trArgs([_data(v.validoAte ?? v.esperarAte)]);
      default:
        return textoEstadoVale(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = vale;
    final podeUsar = onUsar != null && v.usavel;
    return Card(
      key: Key('vale_${v.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: podeUsar ? context.tema.marca : context.tema.divisor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: podeUsar ? context.tema.marcaSuave : const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${v.marco}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v.titulo.tr, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(_subtitulo(), style: TextStyle(fontSize: 12.5, color: context.tema.textoSecundario, height: 1.3)),
                ],
              ),
            ),
            if (podeUsar) ...[
              const SizedBox(width: 8),
              FilledButton(
                key: Key('btn_usar_${v.id}'),
                onPressed: aUsar ? null : onUsar,
                style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
                child: Text(aUsar ? '…' : (v.ehServico ? 'Escolher'.tr : 'Usar'.tr)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Escada de prémios: a regra em destaque, o prémio guardado com "Levantar" e
/// os degraus a dizer qual está guardado e qual é o próximo.
class _EscadaCartao extends StatelessWidget {
  const _EscadaCartao({required this.estado, required this.aLevantar, required this.onLevantar});

  final CheckinPremiosEstado estado;
  final bool aLevantar;
  final VoidCallback onLevantar;

  @override
  Widget build(BuildContext context) {
    final esc = estado.escada!;
    final g = esc.guardado;
    final prox = esc.proximoMaior;
    final degraus = estado.marcos.where((m) => m.tipo != 'tokens').toList()
      ..sort((a, b) => a.dia.compareTo(b.dia));
    return Container(
      key: const Key('premios_escada'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.tema.marca),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (esc.texto.isNotEmpty)
            Text(
              esc.texto.tr,
              key: const Key('premios_escada_texto'),
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, height: 1.35, color: AppColors.primaryDark),
            ),
          if (g != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.bookmark_added_outlined, color: AppColors.primaryDark, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    g.garantidoAte == null
                        ? 'Tens guardado: {0}'.trArgs([g.titulo.tr])
                        : 'Tens guardado: {0} até {1}'.trArgs([g.titulo.tr, _data(g.garantidoAte)]),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('btn_escada_levantar_ecra'),
                  onPressed: aLevantar ? null : onLevantar,
                  style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
                  child: Text(aLevantar ? '…' : 'Levantar'.tr),
                ),
              ],
            ),
          ],
          if (degraus.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final m in degraus)
              _DegrauLinha(
                marco: m,
                guardado: g?.chave == m.chave,
                proximo: prox?.chave == m.chave ? prox : null,
              ),
          ],
        ],
      ),
    );
  }
}

class _DegrauLinha extends StatelessWidget {
  const _DegrauLinha({required this.marco, required this.guardado, this.proximo});

  final CheckinMarco marco;
  final bool guardado;
  final CheckinDegrau? proximo;

  @override
  Widget build(BuildContext context) {
    final p = proximo;
    final String? etiqueta = guardado
        ? 'Guardado'.tr
        : (p == null
            ? null
            : (p.faltam == 1 ? 'Próximo · falta 1 dia'.tr : 'Próximo · faltam {0} dias'.trArgs([p.faltam])));
    return Padding(
      key: Key('degrau_${marco.dia}'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: guardado ? context.tema.marca : context.tema.superficie,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: guardado || p != null ? context.tema.marca : context.tema.divisor),
            ),
            child: Text(
              '${marco.dia}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: guardado ? context.tema.sobreMarca : AppColors.primaryDark,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(marco.titulo.tr, style: const TextStyle(fontSize: 13, height: 1.3)),
          ),
          if (etiqueta != null) ...[
            const SizedBox(width: 8),
            Text(
              etiqueta,
              key: Key('degrau_${marco.dia}_etiqueta'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
            ),
          ],
        ],
      ),
    );
  }
}

/// R4: a melhor sugestão — um prémio só, o mais valioso a que já chegaste.
class _SugestaoCartao extends StatelessWidget {
  const _SugestaoCartao({required this.marco, required this.precisaPedido});

  final CheckinMarco marco;
  final bool precisaPedido;

  @override
  Widget build(BuildContext context) {
    final valor = valorEmEuros(marco.valorCents);
    return Container(
      key: const Key('premios_sugestao'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.tema.marca, width: 1.5),
        boxShadow: context.tema.sombraCartao,
      ),
      child: Row(
        children: [
          PremioFoto(url: marco.fotoUrl ?? marco.lojaFotoUrl, tipo: marco.tipo, tamanho: 64, redonda: false),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('A melhor sugestão para ti'.tr,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
                const SizedBox(height: 2),
                Text(marco.titulo.tr,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: context.tema.texto)),
                if (marco.lojaNome != null || valor.isNotEmpty)
                  Text(
                    [if (marco.lojaNome != null) marco.lojaNome!, if (valor.isNotEmpty) 'vale {0}'.trArgs([valor])]
                        .join(' · '),
                    style: TextStyle(fontSize: 12.5, color: context.tema.textoSecundario),
                  ),
                if (precisaPedido) ...[
                  const SizedBox(height: 4),
                  Text('Falta 1 pedido para desbloquear o prémio'.tr,
                      key: const Key('premios_falta_pedido'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF92400E))),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
