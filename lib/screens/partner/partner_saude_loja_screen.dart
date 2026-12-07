import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/saude_loja.dart';
import '../../services/admin_export_service.dart';
import '../../services/interruptores_app.dart';
import '../../services/saude_loja_service.dart';

/// nota-90 B16 (06/12/2026) · "Saúde da loja": os números da loja num só
/// sítio, comparados com o período anterior, com 3 conselhos tirados dos
/// números (regras, sem IA) e exportação em CSV e PDF.
///
/// Só leitura (RPC `loja_saude`). Interruptor `feature_saude_loja`, nasce
/// desligado.
typedef CarregarSaudeLoja = Future<SaudeLoja?> Function(int dias);

String _eur(num v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';
String _min(double? v) =>
    v == null ? '—' : '{0} min'.trArgs([v.toStringAsFixed(1).replaceAll('.', ',')]);

/// Cartão de entrada no separador "Loja" do painel do parceiro. Só aparece
/// com o interruptor ligado.
class SaudeLojaEntradaCard extends StatefulWidget {
  const SaudeLojaEntradaCard({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<SaudeLojaEntradaCard> createState() => _SaudeLojaEntradaCardState();
}

class _SaudeLojaEntradaCardState extends State<SaudeLojaEntradaCard> {
  bool _ligado = InterruptoresApp.instance.ligadoAgora(InterruptoresApp.saudeLoja);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance.ligado(InterruptoresApp.saudeLoja).then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return Card(
      key: const Key('saude_loja_entrada'),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(Icons.monitor_heart_outlined, color: context.tema.marcaTexto),
        title: Text('Saúde da loja'.tr,
            style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
            'Pedidos, faturação, clientes, tempos e conselhos para vender mais.'.tr),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PartnerSaudeLojaScreen(restaurantId: widget.restaurantId),
        )),
      ),
    );
  }
}

class PartnerSaudeLojaScreen extends StatefulWidget {
  const PartnerSaudeLojaScreen({
    super.key,
    required this.restaurantId,
    this.carregar,
  });

  final String restaurantId;

  /// Só para testes: troca a leitura do servidor.
  final CarregarSaudeLoja? carregar;

  @override
  State<PartnerSaudeLojaScreen> createState() => _PartnerSaudeLojaScreenState();
}

class _PartnerSaudeLojaScreenState extends State<PartnerSaudeLojaScreen> {
  int _dias = 7;
  bool _aCarregar = true;
  bool _erro = false;
  SaudeLoja? _s;
  // Só a resposta do último pedido conta: trocar 7 → 30 → 7 depressa não
  // deixa os números de 30 dias por baixo do chip "7 dias".
  int _pedido = 0;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    final pedido = ++_pedido;
    setState(() {
      _aCarregar = true;
      _erro = false;
    });
    SaudeLoja? s;
    var erro = false;
    try {
      s = await (widget.carregar?.call(_dias) ??
          SaudeLojaService.ler(widget.restaurantId, dias: _dias));
    } catch (e) {
      debugPrint('[SaudeLoja] $e');
      erro = true;
    }
    if (!mounted || pedido != _pedido) return;
    setState(() {
      _s = s;
      _erro = erro;
      _aCarregar = false;
    });
  }

  Future<void> _exportarCsv() async {
    final s = _s;
    if (s == null) return;
    await AdminExportService.instance.exportCsvText(
      filename: 'saude-loja-${s.lojaId}-${s.dias}d.csv',
      csv: saudeLojaParaCsv(s),
      subject: 'Saúde da loja'.tr,
    );
  }

  Future<void> _exportarPdf() async {
    final s = _s;
    if (s == null) return;
    final a = s.atual, b = s.anterior;
    await AdminExportService.instance.exportPdfTable(
      title: '{0} · Saúde da loja'.trArgs([s.lojaNome]),
      subtitle: 'Últimos {0} dias, comparados com os {0} dias anteriores'.trArgs([s.dias]),
      filename: 'saude-loja-${s.lojaId}-${s.dias}d.pdf',
      headers: ['Indicador'.tr, 'Atual'.tr, 'Período anterior'.tr],
      rows: [
        ['Pedidos'.tr, '${a.pedidos}', '${b.pedidos}'],
        ['Faturação'.tr, _eur(a.faturacao), _eur(b.faturacao)],
        ['Ticket médio'.tr, _eur(a.ticketMedio), _eur(b.ticketMedio)],
        ['Clientes novos'.tr, '${a.clientesNovos}', '${b.clientesNovos}'],
        ['Clientes que voltaram'.tr, '${a.clientesRepetidos}', '${b.clientesRepetidos}'],
        ['Cancelados'.tr, '${a.cancelados}', '${b.cancelados}'],
        ['Aceitação'.tr, _min(a.aceitacaoMin), _min(b.aceitacaoMin)],
        ['Preparação'.tr, _min(a.preparacaoMin), _min(b.preparacaoMin)],
        for (final c in conselhosSaudeLoja(s)) ['Conselho'.tr, c, ''],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Saúde da loja'.tr)),
      body: RefreshIndicator(
        onRefresh: _ler,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final d in const [7, 30])
                  ChoiceChip(
                    key: Key('saude_dias_$d'),
                    label: Text(d == 7 ? 'Últimos 7 dias'.tr : 'Últimos 30 dias'.tr),
                    selected: _dias == d,
                    selectedColor: context.tema.marcaSuave,
                    onSelected: (_) {
                      if (_dias == d) return;
                      _dias = d;
                      _ler();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_aCarregar)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_erro)
              Text('Não foi possível carregar os números. Puxa para baixo para tentar outra vez.'.tr,
                  key: const Key('saude_erro'), style: const TextStyle(fontSize: 16))
            else if (_s == null)
              Text('Esta página ainda não está disponível para a tua loja.'.tr,
                  key: const Key('saude_indisponivel'), style: const TextStyle(fontSize: 16))
            else
              ..._conteudo(_s!),
          ],
        ),
      ),
    );
  }

  List<Widget> _conteudo(SaudeLoja s) {
    final a = s.atual, b = s.anterior;
    return [
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('saude_exportar_csv'),
              onPressed: _exportarCsv,
              icon: const Icon(Icons.table_view_outlined),
              label: Text('Exportar CSV'.tr),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('saude_exportar_pdf'),
              onPressed: _exportarPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text('Exportar PDF'.tr),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _Conselhos(conselhosSaudeLoja(s)),
      _Titulo('Resumo'.tr,
          'Comparado com os {0} dias anteriores'.trArgs([s.dias])),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.7,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          _Numero('Pedidos'.tr, '${a.pedidos}', variacaoPct(a.pedidos, b.pedidos),
              chave: 'saude_pedidos'),
          _Numero('Faturação'.tr, _eur(a.faturacao), variacaoPct(a.faturacao, b.faturacao),
              chave: 'saude_faturacao'),
          _Numero('Ticket médio'.tr, _eur(a.ticketMedio),
              variacaoPct(a.ticketMedio, b.ticketMedio)),
          _Numero('Cancelados'.tr, '${a.cancelados}', variacaoPct(a.cancelados, b.cancelados),
              maisEPior: true),
          _Numero('Clientes novos'.tr, '${a.clientesNovos}',
              variacaoPct(a.clientesNovos, b.clientesNovos)),
          _Numero('Clientes que voltaram'.tr, '${a.clientesRepetidos}',
              variacaoPct(a.clientesRepetidos, b.clientesRepetidos)),
          _Numero('Aceitação'.tr, _min(a.aceitacaoMin), null),
          _Numero('Preparação'.tr, _min(a.preparacaoMin), null),
        ],
      ),
      _Titulo('Vendas por hora'.tr, 'Pedidos entregues, hora de Portugal'.tr),
      _Barras(
        valores: s.porHora,
        rotulo: (i) => i % 3 == 0 ? '$i' : '',
        chave: 'saude_por_hora',
      ),
      _Titulo('Vendas por dia da semana'.tr, null),
      _Barras(
        valores: s.porDia,
        rotulo: (i) => i < 7 ? diasDaSemana()[i] : '',
        chave: 'saude_por_dia',
      ),
      _Titulo('Cancelamentos e motivos'.tr, null),
      if (s.cancelamentos.isEmpty)
        Text('Nenhum pedido cancelado neste período.'.tr)
      else
        for (final c in s.cancelamentos)
          _Linha(motivoCancelamentoTexto(c.key), '${c.value}'),
      _Titulo('Pratos vistos e pouco pedidos'.tr,
          'Fichas abertas muitas vezes e quase nunca pedidas'.tr),
      if (s.pratos.isEmpty)
        Text('Nenhum prato nesta situação.'.tr)
      else
        for (final p in s.pratos)
          _Linha(p.nome, '{0} vistas · {1} pedidos'.trArgs([p.vistas, p.pedidos])),
      _Titulo('Avaliações'.tr, null),
      if (a.avaliacoes == 0)
        Text('Ainda sem avaliações neste período.'.tr)
      else ...[
        _Linha('Nota média'.tr,
            '{0} ★ ({1})'.trArgs([
              (a.avaliacaoMedia ?? 0).toStringAsFixed(1).replaceAll('.', ','),
              a.avaliacoes,
            ])),
        for (final e in [5, 4, 3, 2, 1])
          _Linha('$e ★', '${s.estrelas[e] ?? 0}'),
      ],
      const SizedBox(height: 24),
    ];
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.titulo, this.sub);
  final String titulo;
  final String? sub;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            if (sub != null)
              Text(sub!,
                  style: TextStyle(fontSize: 13, color: context.tema.textoSecundario)),
          ],
        ),
      );
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor, this.variacao,
      {this.maisEPior = false, this.chave});
  final String rotulo;
  final String valor;
  final int? variacao;
  final bool maisEPior;
  final String? chave;

  @override
  Widget build(BuildContext context) {
    final v = variacao;
    Color cor = context.tema.textoSecundario;
    if (v != null && v != 0) {
      final bom = maisEPior ? v < 0 : v > 0;
      cor = bom ? context.tema.sucesso : context.tema.erro;
    }
    return Container(
      key: chave == null ? null : Key(chave!),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(rotulo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: context.tema.textoSecundario)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(valor,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          ),
          if (v != null)
            Text(v > 0 ? '+$v%' : '$v%',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cor)),
        ],
      ),
    );
  }
}

class _Barras extends StatelessWidget {
  const _Barras({required this.valores, required this.rotulo, required this.chave});
  final List<int> valores;
  final String Function(int) rotulo;
  final String chave;

  @override
  Widget build(BuildContext context) {
    final maximo = valores.fold<int>(0, (m, v) => v > m ? v : m);
    if (maximo == 0) {
      return Text('Sem pedidos entregues neste período.'.tr, key: Key(chave));
    }
    return SizedBox(
      key: Key(chave),
      height: 110,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < valores.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (valores[i] > 0)
                      Text('${valores[i]}', style: const TextStyle(fontSize: 10)),
                    Container(
                      height: 70 * valores[i] / maximo,
                      decoration: BoxDecoration(
                        color: context.tema.marca,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(rotulo(i),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(fontSize: 10, color: context.tema.textoSecundario)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.esquerda, this.direita);
  final String esquerda;
  final String direita;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(esquerda, style: const TextStyle(fontSize: 15))),
            Text(direita,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

/// O único laranja do ecrã: o cartão dos conselhos.
class _Conselhos extends StatelessWidget {
  const _Conselhos(this.lista);
  final List<String> lista;

  @override
  Widget build(BuildContext context) => Card(
        key: const Key('saude_conselhos'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.lightbulb_outline, color: context.tema.nota),
                  const SizedBox(width: 8),
                  Text('3 conselhos para este período'.tr,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < lista.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('${i + 1}. ${lista[i]}',
                      key: Key('saude_conselho_$i'),
                      style: const TextStyle(fontSize: 15)),
                ),
            ],
          ),
        ),
      );
}
