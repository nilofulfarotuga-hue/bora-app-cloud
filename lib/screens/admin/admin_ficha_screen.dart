// Missão vigias-painel-2026-12-23 (bloco 3) — FICHA do estafeta e FICHA da loja (PT-BR), num ecrã só o que hoje está
// espalhado: entregas por semana, tempo médio, recusas, cancelamentos com motivo, avaliação, ganhos ou vendas e acertos
// (só leitura), documentos, casos ligados e o botão para a ficha completa que já existe (falar, suspender, editar).
// Gráficos com fl_chart por semana. Com menos de 5 entregas no período: números e "poucos dados", sem percentagens nem
// rankings. Lê admin_ficha_estafeta / admin_ficha_loja.
// Polimento 24/12: semanas sem entregas não desenham linha de tempo médio (era uma reta falsa a zero); cartões com borda
// cinzenta fina; verde e laranja Bora; PT-BR.

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/painel_novo_model.dart';
import '../../stores/painel_novo_store.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';
import '_hermes_widgets.dart';
import 'admin_casos_screen.dart' show cartaoPainel, corDaPrioridade;
import 'admin_driver_detail_screen.dart';
import 'admin_partner_detail_screen.dart';

class AdminFichaScreen extends StatefulWidget {
  const AdminFichaScreen.estafeta({super.key, required this.id, this.nomeInicial, this.store}) : tipo = 'estafeta';
  const AdminFichaScreen.loja({super.key, required this.id, this.nomeInicial, this.store}) : tipo = 'loja';

  final String tipo, id;
  final String? nomeInicial;
  final PainelNovoStore? store;

  @override
  State<AdminFichaScreen> createState() => _AdminFichaScreenState();
}

class _AdminFichaScreenState extends State<AdminFichaScreen> {
  late final PainelNovoStore _store = widget.store ?? PainelNovoStore();
  late Future<Ficha> _futuro = _carregar();

  Future<Ficha> _carregar() async {
    final raw = widget.tipo == 'estafeta' ? await _store.fonte.fichaEstafeta(widget.id) : await _store.fonte.fichaLoja(widget.id);
    return Ficha.deJson(raw, tipo: widget.tipo);
  }

  @override
  void dispose() {
    if (widget.store == null) _store.dispose();
    super.dispose();
  }

  bool get _estafeta => widget.tipo == 'estafeta';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: _estafeta ? 'Ficha do estafeta' : 'Ficha da loja', actions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: () => setState(() => _futuro = _carregar())),
      ]),
      body: FutureBuilder<Ficha>(
        future: _futuro,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            final e = snap.error!;
            return ListView(padding: const EdgeInsets.all(12), children: [
              if (funcaoAindaNaoInstalada(e)) const FaixaNaoLigado(detalhe: 'A função da ficha ainda não está no servidor (PROPOSTA b3). Abre a ficha completa em baixo.') else ErroLeitura(humanizeAdminRpcError(e)),
              const SizedBox(height: 12),
              _botaoFichaCompleta(widget.nomeInicial ?? widget.id),
            ]);
          }
          return FichaCorpo(ficha: snap.data!, botaoFichaCompleta: _botaoFichaCompleta(snap.data!.nome));
        },
      ),
    );
  }

  Widget _botaoFichaCompleta(String nome) => FilledButton.tonalIcon(
        key: const Key('ficha-completa'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => _estafeta ? AdminDriverDetailScreen(driverId: widget.id) : AdminPartnerDetailScreen(restaurantId: widget.id, initialName: nome))),
        icon: const Icon(Icons.open_in_new, size: 18),
        label: const Text('Ficha completa (falar, suspender, editar)'),
        style: FilledButton.styleFrom(backgroundColor: AppColors.primary.withValues(alpha: 0.12), foregroundColor: AppColors.primaryDark),
      );
}

/// O corpo da ficha (widget puro, para testar sem rede).
class FichaCorpo extends StatelessWidget {
  const FichaCorpo({super.key, required this.ficha, this.botaoFichaCompleta});
  final Ficha ficha;
  final Widget? botaoFichaCompleta;

  @override
  Widget build(BuildContext context) {
    final f = ficha;
    final estafeta = f.tipo == 'estafeta';
    final cancel = f.semanas.fold(0, (a, s) => a + s.cancelados);
    final recusas = f.semanas.fold(0, (a, s) => a + s.recusas);
    final dinheiro = f.semanas.fold(0, (a, s) => a + s.dinheiroCents);
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
      Text(f.nome, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      if ((f.subtitulo ?? '').isNotEmpty) Text(f.subtitulo!, style: const TextStyle(fontSize: 12, color: AppColors.textSubtle)),
      const SizedBox(height: 10),
      if (f.poucosDados)
        Container(
          key: const Key('ficha-poucos-dados'),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.accent.withValues(alpha: 0.3))),
          child: Text('Poucos dados: ${f.totalPeriodo} ${estafeta ? 'entrega(s)' : 'pedido(s)'} em ${f.periodoSemanas} semanas. Mostro os números sem percentagens nem comparações.', style: const TextStyle(fontSize: 12)),
        ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _Numero(estafeta ? 'Entregas' : 'Pedidos', '${f.totalPeriodo}', 'em ${f.periodoSemanas} semanas'),
        _Numero(estafeta ? 'Tempo médio' : 'Aceita em', f.tempoMedioMin == 0 ? '—' : '${f.tempoMedioMin.toStringAsFixed(0)} min', estafeta ? 'da aceitação à entrega' : 'minutos até aceitar'),
        _Numero('Cancelamentos', '$cancel', estafeta ? 'com ele atribuído' : 'cancelados ou recusados'),
        _Numero('Recusas', '$recusas', estafeta ? 'chamadas sem aceitar' : 'pedidos recusados'),
        _Numero('Avaliação', f.avaliacao == null ? '—' : f.avaliacao!.toStringAsFixed(1), '${f.avaliacoes} avaliação(ões)'),
        _Numero(estafeta ? 'Ganhos' : 'Vendas', eurosDeCents(dinheiro), 'no período, somente leitura'),
      ]),
      const SizedBox(height: 14),
      _GraficoSemanas(titulo: estafeta ? 'Entregas por semana' : 'Pedidos entregues por semana', semanas: f.semanas, valor: (s) => s.quantos.toDouble(), unidade: ''),
      _GraficoSemanas(titulo: estafeta ? 'Tempo médio por semana (min)' : 'Minutos até aceitar, por semana', semanas: f.semanas, valor: (s) => s.tempoMin, unidade: ' min', linha: true, semDados: (s) => s.quantos == 0),
      if (botaoFichaCompleta != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: botaoFichaCompleta),
      _Secao('Cancelamentos com motivo (90 dias)', [
        if (f.cancelamentos.isEmpty) const Text('Nenhum.', style: TextStyle(color: AppColors.textSubtle, fontSize: 13)),
        for (final c in f.cancelamentos) Text('• ${dataHoraLisboa(c['quando'])} — ${c['motivo']}${c['quem'] != null ? ' (${c['quem']})' : ''}', style: const TextStyle(fontSize: 13)),
      ]),
      _Secao('Acertos (somente leitura)', [
        if (f.acertos.isEmpty) const Text('Sem acertos registados.', style: TextStyle(color: AppColors.textSubtle, fontSize: 13)),
        for (final a in f.acertos)
          Text('• semana de ${a['semana']}: ${eurosDeCents(a['saldo_cents'])} ${a['direcao'] ?? ''} · ${a['estado'] ?? ''}${a['pago_em'] != null ? ' · pago ${dataHoraLisboa(a['pago_em'])}' : ''}', style: const TextStyle(fontSize: 13)),
      ]),
      _Secao('Documentos', [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final d in f.documentos.entries)
            if (d.value is bool) EtiquetaHermes('${d.key}: ${d.value == true ? 'tem' : 'falta'}', cor: d.value == true ? AppColors.success : AppColors.error)
            else EtiquetaHermes('${d.key}: ${d.value}', cor: AppColors.textSecondary),
        ]),
      ]),
      _Secao('Casos ligados', [
        if (f.casos.isEmpty) const Text('Nenhum caso aberto ligado.', style: TextStyle(color: AppColors.textSubtle, fontSize: 13)),
        for (final c in f.casos)
          Row(children: [
            EtiquetaHermes('${c['prioridade']}', cor: corDaPrioridade('${c['prioridade']}')),
            const SizedBox(width: 6),
            Expanded(child: Text('#${c['id']} ${c['titulo']} · ${c['estado']}', style: const TextStyle(fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis)),
          ]),
      ]),
      if (f.extra.isNotEmpty)
        _Secao('Mais', [for (final e in f.extra.entries) Text('• ${e.key}: ${e.value ?? '—'}', style: const TextStyle(fontSize: 13))]),
    ]);
  }
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor, this.nota);
  final String rotulo, valor, nota;
  @override
  Widget build(BuildContext context) => Container(
        width: 160,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.divider)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rotulo, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text(valor, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(nota, style: const TextStyle(fontSize: 10, color: AppColors.textSubtle)),
        ]),
      );
}

class _Secao extends StatelessWidget {
  const _Secao(this.titulo, this.filhos);
  final String titulo;
  final List<Widget> filhos;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          ...filhos,
        ]),
      );
}

/// Gráfico de 12 semanas (barras ou linha), fl_chart.
class _GraficoSemanas extends StatelessWidget {
  const _GraficoSemanas({required this.titulo, required this.semanas, required this.valor, required this.unidade, this.linha = false, this.semDados});
  final String titulo;
  final List<SemanaFicha> semanas;
  final double Function(SemanaFicha) valor;
  final String unidade;
  final bool linha;

  /// Semana sem dados (ex.: sem entregas): na linha não se desenha ponto nem segmento.
  final bool Function(SemanaFicha)? semDados;

  @override
  Widget build(BuildContext context) {
    if (semanas.isEmpty) return const SizedBox.shrink();
    final vals = semanas.map(valor).toList();
    final maxY = vals.fold<double>(0, (a, b) => a > b ? a : b);
    Widget rotulo(double v, TitleMeta meta) {
      final i = v.toInt();
      if (v != v.roundToDouble() || i < 0 || i >= semanas.length) return const SizedBox.shrink();
      if (semanas.length > 6 && i % 2 == 1) return const SizedBox.shrink();
      return Text(semanas[i].rotulo, style: const TextStyle(fontSize: 9, color: AppColors.textSubtle));
    }
    final titulos = FlTitlesData(
      leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 20, interval: 1, getTitlesWidget: rotulo)),
    );
    final grelha = FlGridData(show: true, drawVerticalLine: false, horizontalInterval: maxY <= 0 ? 1 : maxY / 4, getDrawingHorizontalLine: (_) => const FlLine(color: AppColors.divider, strokeWidth: 1));
    final comDados = [for (var i = 0; i < semanas.length; i++) semDados == null || !semDados!(semanas[i])];
    return cartaoPainel(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
          if (linha && comDados.any((c) => !c)) const Text('Semanas sem entregas ficam em branco.', style: TextStyle(fontSize: 11, color: AppColors.textSubtle)),
          const SizedBox(height: 8),
          SizedBox(
            height: 130,
            child: linha
                ? LineChart(LineChartData(
                    minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.3, gridData: grelha, borderData: FlBorderData(show: false), titlesData: titulos,
                    lineTouchData: LineTouchData(touchTooltipData: LineTouchTooltipData(getTooltipColor: (_) => AppColors.textPrimary, getTooltipItems: (s) => [for (final p in s) LineTooltipItem('${p.y.toStringAsFixed(0)}$unidade', const TextStyle(color: Colors.white, fontSize: 11))])),
                    lineBarsData: [LineChartBarData(spots: [for (var i = 0; i < vals.length; i++) comDados[i] ? FlSpot(i.toDouble(), vals[i]) : FlSpot.nullSpot], isCurved: true, preventCurveOverShooting: true, color: AppColors.accent, barWidth: 2.5, dotData: const FlDotData(show: true), belowBarData: BarAreaData(show: true, color: AppColors.accent.withValues(alpha: 0.10)))],
                  ))
                : BarChart(BarChartData(
                    minY: 0, maxY: maxY == 0 ? 1 : maxY * 1.3, gridData: grelha, borderData: FlBorderData(show: false), titlesData: titulos,
                    barTouchData: BarTouchData(enabled: true, handleBuiltInTouches: false, touchTooltipData: BarTouchTooltipData(getTooltipColor: (_) => Colors.transparent, tooltipPadding: EdgeInsets.zero, tooltipMargin: 2, getTooltipItem: (g, gi, r, ri) => BarTooltipItem('${r.toY.toStringAsFixed(0)}$unidade', const TextStyle(color: AppColors.textSecondary, fontSize: 9, fontWeight: FontWeight.w700)))),
                    barGroups: [for (var i = 0; i < vals.length; i++) BarChartGroupData(x: i, showingTooltipIndicators: vals[i] > 0 ? const [0] : const [], barRods: [BarChartRodData(toY: vals[i], color: AppColors.primary, width: 12, borderRadius: BorderRadius.circular(3))])],
                  )),
          ),
        ]),
      ),
    );
  }
}

/// Escolher de quem é a ficha: estafetas (tabela drivers) e lojas parceiras (admin_partners_with_counts), com busca.
class AdminFichasEscolherScreen extends StatefulWidget {
  const AdminFichasEscolherScreen({super.key});
  @override
  State<AdminFichasEscolherScreen> createState() => _AdminFichasEscolherScreenState();
}

class _AdminFichasEscolherScreenState extends State<AdminFichasEscolherScreen> {
  final _busca = TextEditingController();
  List<Map<String, dynamic>> _estafetas = const [];
  List<Map<String, dynamic>> _lojas = const [];
  bool _aCarregar = true;
  Object? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _aCarregar = true;
      _erro = null;
    });
    try {
      final c = Supabase.instance.client;
      final d = await c.from('drivers').select('user_id, name, phone, is_online, approval_status').isFilter('deleted_at', null).order('name').limit(300);
      final l = await c.rpc('admin_partners_with_counts', params: {'p_search': null, 'p_limit': 300, 'p_offset': 0});
      if (!mounted) return;
      setState(() {
        _estafetas = List<Map<String, dynamic>>.from(d);
        _lojas = List<Map<String, dynamic>>.from(l as List);
      });
    } catch (e) {
      if (mounted) setState(() => _erro = e);
    } finally {
      if (mounted) setState(() => _aCarregar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _busca.text.trim().toLowerCase();
    bool bate(String? s) => q.isEmpty || (s ?? '').toLowerCase().contains(q);
    final es = _estafetas.where((e) => bate('${e['name']}') || bate('${e['phone']}')).toList();
    final ls = _lojas.where((l) => bate('${l['name']}')).toList();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BoraScreenAppBar(title: 'Fichas de estafeta e de loja'),
      body: _aCarregar
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(12), children: [
              TextField(controller: _busca, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Buscar pelo nome ou telefone', prefixIcon: Icon(Icons.search), isDense: true, border: OutlineInputBorder())),
              if (_erro != null) Padding(padding: const EdgeInsets.only(top: 8), child: ErroLeitura(humanizeAdminRpcError(_erro!))),
              const Padding(padding: EdgeInsets.only(top: 12, bottom: 4), child: Text('Estafetas', style: TextStyle(fontWeight: FontWeight.w800))),
              for (final e in es)
                ListTile(
                  dense: true,
                  leading: Icon(Icons.delivery_dining, color: e['is_online'] == true ? AppColors.primary : AppColors.textSubtle),
                  title: Text('${e['name'] ?? e['user_id']}'),
                  subtitle: Text('${e['phone'] ?? ''} · ${e['approval_status'] ?? ''}', style: const TextStyle(fontSize: 12)),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminFichaScreen.estafeta(id: '${e['user_id']}', nomeInicial: e['name']?.toString()))),
                ),
              const Padding(padding: EdgeInsets.only(top: 12, bottom: 4), child: Text('Lojas', style: TextStyle(fontWeight: FontWeight.w800))),
              for (final l in ls)
                ListTile(
                  dense: true,
                  leading: Icon(Icons.storefront, color: l['is_online'] == true ? AppColors.primary : AppColors.textSubtle),
                  title: Text('${l['name']}'),
                  subtitle: Text('${l['category'] ?? ''} · ${l['is_partner'] == true ? 'parceira' : 'não parceira'} · ${l['active_products'] ?? 0} produtos', style: const TextStyle(fontSize: 12)),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminFichaScreen.loja(id: '${l['id']}', nomeInicial: l['name']?.toString()))),
                ),
            ]),
    );
  }
}
