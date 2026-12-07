// APP DO PARCEIRO (PT-PT) — Destaque Bora (nota-90 B18, 06/12/2026).
//
// O parceiro escolhe onde quer aparecer (topo de uma categoria, faixa da página
// inicial ou topo da pesquisa), por quanto tempo (7, 14 ou 30 dias), a partir
// de quando e com que foto da loja (só as fotos reais que a loja já tem). O
// valor é o do servidor e paga-se no acerto semanal, numa linha própria. O
// admin aprova antes de aparecer; aparece sempre com a etiqueta "Patrocinado".
// Em baixo, os destaques da loja com vistas, cliques e pedidos vindos dele.
//
// O cartão [ParceiroDestaqueBoraCard] (separador "Loja") só aparece com o
// interruptor `feature_destaque_bora` ligado.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/destaque_bora.dart';
import '../../services/destaque_bora_service.dart';
import '../../services/interruptores_app.dart';
import '../../utils/euros.dart';

String _nomeLugar(DestaqueLugar l) => switch (l) {
      DestaqueLugar.categoria => 'Topo da categoria'.tr,
      DestaqueLugar.inicio => 'Página inicial'.tr,
      DestaqueLugar.pesquisa => 'Topo da pesquisa'.tr,
    };

String _nomeCategoria(String? c) => switch (c) {
      'restaurantes' => 'Restaurantes'.tr,
      'supermercados' => 'Supermercados'.tr,
      'farmacia' => 'Farmácia'.tr,
      'lojas' => 'Lojas'.tr,
      _ => c ?? '',
    };

String _nomeEstado(DestaqueEstado e) => switch (e) {
      DestaqueEstado.pendente => 'À espera de aprovação'.tr,
      DestaqueEstado.aprovado => 'Aprovado'.tr,
      DestaqueEstado.recusado => 'Recusado'.tr,
      DestaqueEstado.cancelado => 'Cancelado'.tr,
      DestaqueEstado.suspenso => 'Suspenso'.tr,
    };

String _data(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Cartão do separador "Loja" que abre o ecrã. Some com o interruptor desligado.
class ParceiroDestaqueBoraCard extends StatefulWidget {
  const ParceiroDestaqueBoraCard({
    super.key,
    required this.restaurantId,
    this.ligadoParaTeste,
  });

  final String restaurantId;
  final bool? ligadoParaTeste;

  @override
  State<ParceiroDestaqueBoraCard> createState() => _ParceiroDestaqueBoraCardState();
}

class _ParceiroDestaqueBoraCardState extends State<ParceiroDestaqueBoraCard> {
  bool _ligado = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ver());
  }

  Future<void> _ver() async {
    final v = widget.ligadoParaTeste ??
        await InterruptoresApp.instance.ligado(InterruptoresApp.destaqueBora);
    if (mounted && v != _ligado) setState(() => _ligado = v);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return Card(
      key: const Key('parceiro_destaque_bora_card'),
      margin: const EdgeInsets.only(bottom: Spacing.md),
      child: ListTile(
        leading: Icon(Icons.campaign_outlined, color: context.tema.marcaTexto),
        title: Text('Destaque Bora'.tr,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
            'Aparece no topo da categoria, na página inicial ou na pesquisa. Vê vistas, cliques e pedidos.'
                .tr),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PartnerDestaqueBoraScreen(restaurantId: widget.restaurantId),
        )),
      ),
    );
  }
}

class PartnerDestaqueBoraScreen extends StatefulWidget {
  const PartnerDestaqueBoraScreen({
    super.key,
    required this.restaurantId,
    this.fonte,
    this.hoje,
  });

  final String restaurantId;

  /// Para testes; por omissão o servidor.
  final DestaqueParceiroFonte? fonte;

  /// Para testes: o dia de hoje.
  final DateTime? hoje;

  @override
  State<PartnerDestaqueBoraScreen> createState() => _PartnerDestaqueBoraScreenState();
}

class _PartnerDestaqueBoraScreenState extends State<PartnerDestaqueBoraScreen> {
  DestaqueParceiroFonte get _fonte => widget.fonte ?? DestaqueBoraService.instance;

  bool _aCarregar = true;
  bool _falhou = false;
  bool _aEnviar = false;
  DestaquePrecos _precos = DestaquePrecos.inicial;
  List<String> _fotos = const [];
  List<DestaqueBora> _meus = const [];

  DestaqueLugar _lugar = DestaqueLugar.categoria;
  String _categoria = kDestaqueCategorias.first;
  int _dias = 7;
  late DateTime _inicio;
  String? _foto;
  final _titulo = TextEditingController();

  DateTime get _hoje {
    final h = widget.hoje ?? DateTime.now();
    return DateTime(h.year, h.month, h.day);
  }

  @override
  void initState() {
    super.initState();
    _inicio = _hoje;
    unawaited(_carregar());
  }

  @override
  void dispose() {
    _titulo.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _aCarregar = true;
      _falhou = false;
    });
    try {
      final precos = await _fonte.precos();
      final fotos = await _fonte.fotosDaLoja(widget.restaurantId);
      final meus = await _fonte.meus(widget.restaurantId);
      if (!mounted) return;
      setState(() {
        _precos = precos;
        _fotos = fotos;
        _foto ??= fotos.isEmpty ? null : fotos.first;
        _meus = meus;
        _aCarregar = false;
      });
    } catch (e) {
      debugPrint('[DestaqueBora] carregar falhou: $e');
      if (mounted) {
        setState(() {
          _aCarregar = false;
          _falhou = true;
        });
      }
    }
  }

  Future<void> _escolherInicio() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _inicio,
      firstDate: _hoje,
      lastDate: _hoje.add(const Duration(days: 60)),
    );
    if (d != null && mounted) setState(() => _inicio = d);
  }

  Future<void> _pedir() async {
    final foto = _foto;
    if (foto == null || _aEnviar) return;
    setState(() => _aEnviar = true);
    final msg = ScaffoldMessenger.of(context);
    try {
      final total = await _fonte.pedir(
        restaurantId: widget.restaurantId,
        lugar: _lugar,
        categoria: _lugar == DestaqueLugar.categoria ? _categoria : null,
        dias: _dias,
        inicio: _inicio,
        fotoUrl: foto,
        titulo: _titulo.text,
        valorVisto: _precos.valorEstimado(_lugar, _dias),
      );
      msg.showSnackBar(SnackBar(
        content: Text('Pedido enviado ({0}). Aparece depois de o Bora aprovar.'
            .trArgs([eur(total)])),
      ));
      _titulo.clear();
      await _carregar();
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text(DestaqueBoraService.motivoDoErro(e))));
      // Preço mudado: recarrega para o total no ecrã passar a ser o do servidor.
      if ('$e'.contains('preco_mudou') && mounted) await _carregar();
    } finally {
      if (mounted) setState(() => _aEnviar = false);
    }
  }

  Future<void> _cancelar(DestaqueBora d) async {
    try {
      await _fonte.cancelar(d.id);
      await _carregar();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível cancelar. Tenta outra vez.'.tr)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(title: Text('Destaque Bora'.tr)),
      body: _aCarregar
          ? const Center(child: CircularProgressIndicator())
          : _falhou
              ? Center(
                  child: TextButton(
                    onPressed: _carregar,
                    child: Text('Não foi possível carregar. Tentar outra vez'.tr),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(Spacing.lg),
                    children: [
                      Text(
                        'A tua loja no topo, com a etiqueta "Patrocinado". O Bora aprova antes de aparecer. Paga-se no acerto semanal, numa linha própria.'
                            .tr,
                        style: TextStyle(color: context.tema.textoSecundario),
                      ),
                      const SizedBox(height: Spacing.lg),
                      if (!_precos.ligado)
                        Text('O Destaque Bora ainda não está disponível.'.tr)
                      else
                        _formulario(),
                      const SizedBox(height: Spacing.xxl),
                      Text('Os teus destaques'.tr,
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: Spacing.sm),
                      if (_meus.isEmpty)
                        Text('Ainda não pediste nenhum destaque.'.tr,
                            style: TextStyle(color: context.tema.textoSecundario)),
                      for (final d in _meus) _CartaoMeu(destaque: d, aoCancelar: () => _cancelar(d)),
                    ],
                  ),
                ),
    );
  }

  Widget _formulario() {
    final total = _precos.valorEstimado(_lugar, _dias);
    final fim = _inicio.add(Duration(days: _dias - 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Onde'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: Spacing.sm),
        Wrap(
          spacing: Spacing.sm,
          runSpacing: Spacing.sm,
          children: [
            for (final l in DestaqueLugar.values)
              ChoiceChip(
                key: Key('destaque_lugar_${l.chave}'),
                label: Text('{0} · {1}/semana'
                    .trArgs([_nomeLugar(l), eur(_precos.porSemana(l))])),
                selected: _lugar == l,
                onSelected: (_) => setState(() => _lugar = l),
              ),
          ],
        ),
        if (_lugar == DestaqueLugar.categoria) ...[
          const SizedBox(height: Spacing.md),
          DropdownButtonFormField<String>(
            initialValue: _categoria,
            decoration: InputDecoration(labelText: 'Categoria'.tr),
            items: [
              for (final c in kDestaqueCategorias)
                DropdownMenuItem(value: c, child: Text(_nomeCategoria(c))),
            ],
            onChanged: (v) => setState(() => _categoria = v ?? _categoria),
          ),
        ],
        const SizedBox(height: Spacing.lg),
        Text('Quanto tempo'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: Spacing.sm),
        Wrap(
          spacing: Spacing.sm,
          children: [
            for (final d in kDestaqueDias)
              ChoiceChip(
                key: Key('destaque_dias_$d'),
                label: Text('{0} dias'.trArgs([d])),
                selected: _dias == d,
                onSelected: (_) => setState(() => _dias = d),
              ),
          ],
        ),
        const SizedBox(height: Spacing.md),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: Text('De {0} a {1}'.trArgs([_data(_inicio), _data(fim)])),
          trailing: TextButton(onPressed: _escolherInicio, child: Text('Mudar'.tr)),
        ),
        const SizedBox(height: Spacing.sm),
        Text('Foto da loja'.tr, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: Spacing.xs),
        Text('Só as fotos reais da tua loja.'.tr,
            style: TextStyle(color: context.tema.textoSecundario, fontSize: 13)),
        const SizedBox(height: Spacing.sm),
        if (_fotos.isEmpty)
          Text('A tua loja ainda não tem fotos. Junta uma foto da loja antes de pedir destaque.'.tr)
        else
          SizedBox(
            height: 90,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _fotos.length,
              separatorBuilder: (_, __) => const SizedBox(width: Spacing.sm),
              itemBuilder: (_, i) {
                final u = _fotos[i];
                final escolhida = u == _foto;
                return GestureDetector(
                  onTap: () => setState(() => _foto = u),
                  child: Container(
                    width: 130,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(context.tema.raioSm),
                      border: Border.all(
                        color: escolhida ? context.tema.marca : context.tema.divisor,
                        width: escolhida ? 3 : 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.network(u, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(color: context.tema.superficie2)),
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: Spacing.md),
        TextField(
          controller: _titulo,
          maxLength: 60,
          decoration: InputDecoration(
            labelText: 'Frase curta (opcional)'.tr,
            hintText: 'Ex.: Hambúrguer da casa'.tr,
          ),
        ),
        const SizedBox(height: Spacing.sm),
        Text(
          'Total: {0} · pago no acerto semanal'.trArgs([eur(total)]),
          key: const Key('destaque_total'),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: Spacing.md),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('destaque_pedir'),
            style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
            onPressed: _foto == null || _aEnviar ? null : _pedir,
            child: Text(_aEnviar ? 'A enviar…'.tr : 'Pedir destaque'.tr),
          ),
        ),
      ],
    );
  }
}

class _CartaoMeu extends StatelessWidget {
  const _CartaoMeu({required this.destaque, required this.aoCancelar});

  final DestaqueBora destaque;
  final VoidCallback aoCancelar;

  @override
  Widget build(BuildContext context) {
    final d = destaque;
    final onde = d.lugar == DestaqueLugar.categoria
        ? '${_nomeLugar(d.lugar)} · ${_nomeCategoria(d.categoria)}'
        : _nomeLugar(d.lugar);
    final m = d.metricas;
    return Card(
      margin: const EdgeInsets.only(bottom: Spacing.md),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(onde, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(d.aCorrer ? 'No ar'.tr : _nomeEstado(d.estado),
                    style: TextStyle(
                      color: d.aCorrer ? context.tema.marcaTexto : context.tema.textoSecundario,
                      fontWeight: FontWeight.w600,
                    )),
              ],
            ),
            const SizedBox(height: Spacing.xs),
            Text('{0} a {1} · {2} dias · {3}'
                .trArgs([_data(d.inicio), _data(d.fim), d.dias, eur(d.valorTotal)])),
            if ((d.motivo ?? '').isNotEmpty &&
                (d.estado == DestaqueEstado.recusado || d.estado == DestaqueEstado.suspenso))
              Text('Motivo: {0}'.trArgs([d.motivo]),
                  style: TextStyle(color: context.tema.textoSecundario)),
            const SizedBox(height: Spacing.sm),
            Row(
              children: [
                _Numero(valor: m.vistas, rotulo: 'vistas'.tr),
                _Numero(valor: m.cliques, rotulo: 'cliques'.tr),
                _Numero(valor: m.pedidos, rotulo: 'pedidos'.tr),
              ],
            ),
            if (d.estado == DestaqueEstado.pendente)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: aoCancelar, child: Text('Cancelar pedido'.tr)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero({required this.valor, required this.rotulo});

  final int valor;
  final String rotulo;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text('$valor', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          Text(rotulo, style: TextStyle(color: context.tema.textoSecundario)),
        ],
      ),
    );
  }
}
