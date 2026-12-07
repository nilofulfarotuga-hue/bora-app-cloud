// PAINEL ADMIN (PT-BR) — Destaque Bora: anúncios dos parceiros (nota-90 B18, 06/12/2026).
//
// Ver todos os pedidos de destaque (topo da categoria, faixa da página inicial,
// topo da pesquisa), com a foto escolhida (só fotos reais da loja), o valor, o
// que fica a cobrar no acerto (repasse semanal) e as métricas (vistas, cliques
// e pedidos vindos do destaque). Aprovar, recusar ou suspender (com motivo,
// fica no histórico do painel). Ligar/desligar o Destaque Bora, mudar preços e
// o máximo por lugar (com motivo), exportar para planilha (CSV).
//
// A cobrança no acerto é outra chave (`destaque_cobrar_no_acerto`) e MEXE EM
// DINHEIRO: esta tela só mostra o estado; liga-se em Configurações da
// plataforma, com motivo, depois do "autorizo" do Danilo.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/destaque_bora.dart';
import '../../services/destaque_bora_service.dart';
import '../../utils/euros.dart';

/// O que a tela usa do servidor (trocável nos testes).
abstract class AdminDestaqueFonte {
  Future<Map<String, dynamic>> lista({String? estado});
  Future<void> decidir(String id, String decisao, {String? motivo});
  Future<void> gravarPrecos({
    required double categoria,
    required double pesquisa,
    required double inicio,
    required int maximo,
    required String motivo,
  });
  Future<void> ligar(bool ligado);
}

class _FonteServidor implements AdminDestaqueFonte {
  const _FonteServidor();
  DestaqueBoraService get _s => DestaqueBoraService.instance;

  @override
  Future<Map<String, dynamic>> lista({String? estado}) => _s.adminLista(estado: estado);

  @override
  Future<void> decidir(String id, String decisao, {String? motivo}) =>
      _s.adminDecidir(id, decisao, motivo: motivo);

  @override
  Future<void> gravarPrecos({
    required double categoria,
    required double pesquisa,
    required double inicio,
    required int maximo,
    required String motivo,
  }) =>
      _s.adminGravarPrecos(
          categoria: categoria, pesquisa: pesquisa, inicio: inicio, maximo: maximo, motivo: motivo);

  @override
  Future<void> ligar(bool ligado) => Supabase.instance.client.rpc('admin_update_setting',
      params: {'p_key': 'feature_destaque_bora', 'p_value': ligado}).timeout(const Duration(seconds: 15));
}

String nomeLugarAdmin(DestaqueLugar l, String? categoria) => switch (l) {
      DestaqueLugar.categoria => 'Topo da categoria ${categoria ?? ''}'.trim(),
      DestaqueLugar.inicio => 'Faixa da página inicial',
      DestaqueLugar.pesquisa => 'Topo da pesquisa',
    };

String nomeEstadoAdmin(DestaqueEstado e) => switch (e) {
      DestaqueEstado.pendente => 'Aguardando aprovação',
      DestaqueEstado.aprovado => 'Aprovado',
      DestaqueEstado.recusado => 'Recusado',
      DestaqueEstado.cancelado => 'Cancelado pela loja',
      DestaqueEstado.suspenso => 'Suspenso',
    };

String _d(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// CSV (planilha) dos destaques, separado por ponto e vírgula (abre certo no Excel em PT).
String destaquesParaCsv(List<DestaqueBora> lista) {
  String c(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
  final linhas = <String>[
    'loja;lugar;categoria;inicio;fim;dias;preco_semana;valor_total;a_cobrar;cobrado;estado;vistas;cliques;pedidos;motivo',
    for (final d in lista)
      [
        c(d.loja ?? d.restaurantId),
        c(d.lugar.chave),
        c(d.categoria),
        c(_d(d.inicio)),
        c(_d(d.fim)),
        d.dias,
        d.precoSemana.toStringAsFixed(2).replaceAll('.', ','),
        d.valorTotal.toStringAsFixed(2).replaceAll('.', ','),
        (d.aCobrar ?? 0).toStringAsFixed(2).replaceAll('.', ','),
        d.cobrado.toStringAsFixed(2).replaceAll('.', ','),
        c(d.estado.chave),
        d.metricas.vistas,
        d.metricas.cliques,
        d.metricas.pedidos,
        c(d.motivo),
      ].join(';'),
  ];
  return linhas.join('\n');
}

class AdminDestaqueBoraScreen extends StatefulWidget {
  const AdminDestaqueBoraScreen({super.key, this.fonte});

  final AdminDestaqueFonte? fonte;

  /// Erro do servidor ao decidir, em texto para o admin (PT-BR).
  static String avisoDoErro(Object e) {
    final s = '$e';
    if (s.contains('lugar_cheio')) return 'Esse lugar já tem o máximo de destaques nessas datas.';
    if (s.contains('foto_nao_e_da_loja')) return 'A foto não é mais uma foto da loja. Recuse e peça outra.';
    if (s.contains('pedido_expirado')) {
      return 'O período desse pedido já acabou: não dá para aprovar (nunca esteve no ar). Recuse com motivo.';
    }
    if (s.contains('ja_tem_destaque_nestas_datas')) {
      return 'O início já passou e o pedido passaria a começar hoje, mas a loja já tem outro destaque '
          'nesse lugar nessas datas. Recuse um dos dois.';
    }
    return 'Não deu para salvar: $e';
  }

  @override
  State<AdminDestaqueBoraScreen> createState() => _AdminDestaqueBoraScreenState();
}

class _AdminDestaqueBoraScreenState extends State<AdminDestaqueBoraScreen> {
  AdminDestaqueFonte get _fonte => widget.fonte ?? const _FonteServidor();

  bool _carregando = true;
  String? _erro;
  String? _filtro = 'pendente';
  bool _ligado = false;
  bool _cobrarNoAcerto = false;
  DestaquePrecos _precos = DestaquePrecos.inicial;
  List<DestaqueBora> _lista = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await _fonte.lista(estado: _filtro);
      final p = r['precos'];
      if (!mounted) return;
      setState(() {
        _ligado = r['ligado'] == true;
        _cobrarNoAcerto = r['cobrar_no_acerto'] == true;
        if (p is Map) {
          _precos = DestaquePrecos.fromJson({
            'ligado': r['ligado'],
            'preco_semana_categoria': p['categoria'],
            'preco_semana_pesquisa': p['pesquisa'],
            'preco_semana_inicio': p['inicio'],
            'max_por_lugar': p['max_por_lugar'],
          });
        }
        _lista = DestaqueBora.lista(r['destaques']);
        _carregando = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _carregando = false;
          _erro = 'Não deu para carregar (a função do servidor ainda não existe se a PROPOSTA não foi aplicada): $e';
        });
      }
    }
  }

  void _aviso(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<String?> _pedirMotivo(String titulo) async {
    final ctrl = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Motivo (a loja vê este texto)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Confirmar')),
        ],
      ),
    );
    ctrl.dispose();
    return (r == null || r.isEmpty) ? null : r;
  }

  Future<void> _decidir(DestaqueBora d, String decisao) async {
    String? motivo;
    if (decisao != 'aprovar') {
      motivo = await _pedirMotivo(decisao == 'recusar' ? 'Recusar o destaque' : 'Suspender o destaque');
      if (motivo == null) return;
    }
    try {
      await _fonte.decidir(d.id, decisao, motivo: motivo);
      _aviso(decisao == 'aprovar'
          ? 'Aprovado. As cobranças por semana foram criadas (a contar de hoje, se o início já tinha passado).'
          : decisao == 'recusar'
              ? 'Recusado.'
              : 'Suspenso: saiu do ar e as semanas que ainda não começaram não são cobradas.');
      await _carregar();
    } catch (e) {
      _aviso(AdminDestaqueBoraScreen.avisoDoErro(e));
    }
  }

  Future<void> _mudarPrecos() async {
    final cat = TextEditingController(text: _precos.semanaCategoria.toStringAsFixed(2));
    final pes = TextEditingController(text: _precos.semanaPesquisa.toStringAsFixed(2));
    final ini = TextEditingController(text: _precos.semanaInicio.toStringAsFixed(2));
    final max = TextEditingController(text: '${_precos.maxPorLugar}');
    final mot = TextEditingController();
    double? n(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.').trim());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Preços do Destaque Bora'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
                'ISSO MEXE EM DINHEIRO (o que a loja paga). Vale só para pedidos novos; os já feitos ficam com o preço antigo.'),
            TextField(controller: cat, decoration: const InputDecoration(labelText: 'Topo da categoria (€ por semana)')),
            TextField(controller: pes, decoration: const InputDecoration(labelText: 'Topo da pesquisa (€ por semana)')),
            TextField(controller: ini, decoration: const InputDecoration(labelText: 'Faixa da página inicial (€ por semana)')),
            TextField(controller: max, decoration: const InputDecoration(labelText: 'Máximo ao mesmo tempo em cada lugar')),
            TextField(controller: mot, decoration: const InputDecoration(labelText: 'Motivo (obrigatório)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
        ],
      ),
    );
    final valores = (n(cat), n(pes), n(ini), int.tryParse(max.text.trim()), mot.text.trim());
    for (final c in [cat, pes, ini, max, mot]) {
      c.dispose();
    }
    if (ok != true) return;
    final (c, p, i, m, motivo) = valores;
    if (c == null || p == null || i == null || m == null || motivo.isEmpty) {
      _aviso('Preencha todos os campos e o motivo.');
      return;
    }
    try {
      await _fonte.gravarPrecos(categoria: c, pesquisa: p, inicio: i, maximo: m, motivo: motivo);
      _aviso('Preços salvos (ficam no histórico do painel).');
      await _carregar();
    } catch (e) {
      _aviso('Não deu para salvar: $e');
    }
  }

  Future<void> _ligar(bool v) async {
    try {
      await _fonte.ligar(v);
      await _carregar();
    } catch (e) {
      _aviso('Não deu para salvar: $e');
    }
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: destaquesParaCsv(_lista)));
    _aviso('CSV (planilha) copiado: ${_lista.length} destaques. Cole no Excel ou no Google Sheets.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Destaque Bora (anúncios)'),
        actions: [
          IconButton(
            tooltip: 'Exportar (CSV, planilha)',
            icon: const Icon(Icons.download_outlined),
            onPressed: _lista.isEmpty ? null : _exportar,
          ),
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _carregar),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Padding(padding: const EdgeInsets.all(16), child: Text(_erro!))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'A loja compra destaque no topo de uma categoria, na faixa da página inicial ou no topo da pesquisa, '
                      'por 7, 14 ou 30 dias. Aparece sempre com a etiqueta "Patrocinado" e com uma foto real da loja. '
                      'Você aprova antes de ir ao ar. Paga-se no acerto (repasse semanal), numa linha própria.',
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      key: const Key('admin_destaque_ligado'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Destaque Bora ligado'),
                      subtitle: const Text(
                          'Desligado: as lojas não pedem e os clientes não veem nada (interruptor feature_destaque_bora).'),
                      value: _ligado,
                      onChanged: _ligar,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(_cobrarNoAcerto ? Icons.payments : Icons.money_off,
                          color: _cobrarNoAcerto ? Colors.green.shade700 : Colors.grey),
                      title: Text(_cobrarNoAcerto
                          ? 'Cobrança no acerto: LIGADA'
                          : 'Cobrança no acerto: desligada'),
                      subtitle: const Text(
                          'MEXE EM DINHEIRO. Liga-se em Configurações da plataforma (destaque_cobrar_no_acerto), com motivo, '
                          'só com o "autorizo" do Danilo. Desligada, nenhuma loja paga nada.'),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Preços por semana'),
                      subtitle: Text(
                          'Categoria ${eur(_precos.semanaCategoria)} · Pesquisa ${eur(_precos.semanaPesquisa)} · '
                          'Página inicial ${eur(_precos.semanaInicio)} · no máximo ${_precos.maxPorLugar} por lugar'),
                      trailing: TextButton(onPressed: _mudarPrecos, child: const Text('Mudar')),
                    ),
                    const Divider(),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final f in const <(String?, String)>[
                          ('pendente', 'Aguardando'),
                          ('aprovado', 'Aprovados'),
                          ('suspenso', 'Suspensos'),
                          ('recusado', 'Recusados'),
                          (null, 'Todos'),
                        ])
                          ChoiceChip(
                            label: Text(f.$2),
                            selected: _filtro == f.$1,
                            onSelected: (_) {
                              _filtro = f.$1;
                              _carregar();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_lista.isEmpty) const Text('Nenhum destaque aqui.'),
                    for (final d in _lista) _CartaoAdmin(destaque: d, aoDecidir: (x) => _decidir(d, x)),
                  ],
                ),
    );
  }
}

class _CartaoAdmin extends StatelessWidget {
  const _CartaoAdmin({required this.destaque, required this.aoDecidir});

  final DestaqueBora destaque;
  final void Function(String decisao) aoDecidir;

  @override
  Widget build(BuildContext context) {
    final d = destaque;
    final m = d.metricas;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 110,
                height: 80,
                child: Image.network(d.fotoUrl, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(color: Colors.grey.shade200)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.loja ?? d.restaurantId ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(nomeLugarAdmin(d.lugar, d.categoria)),
                  Text('${_d(d.inicio)} a ${_d(d.fim)} · ${d.dias} dias · ${eur(d.valorTotal)} '
                      '(${eur(d.precoSemana)}/semana)'),
                  if (d.aCobrar != null) Text('Falta cobrar no acerto: ${eur(d.aCobrar!)}'),
                  if (d.cobrado > 0) Text('Já cobrado (acerto pago): ${eur(d.cobrado)}'),
                  Text('${nomeEstadoAdmin(d.estado)} · ${m.vistas} vistas · ${m.cliques} cliques · '
                      '${m.pedidos} pedidos vindos do destaque'),
                  if (!d.fotoDaLoja)
                    Text('A foto já não é uma das fotos da loja.',
                        style: TextStyle(color: Colors.red.shade700)),
                  if ((d.titulo ?? '').isNotEmpty) Text('Frase: "${d.titulo}"'),
                  if ((d.motivo ?? '').isNotEmpty) Text('Motivo: ${d.motivo}'),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (d.estado == DestaqueEstado.pendente) ...[
                        FilledButton(onPressed: () => aoDecidir('aprovar'), child: const Text('Aprovar')),
                        OutlinedButton(onPressed: () => aoDecidir('recusar'), child: const Text('Recusar')),
                      ],
                      if (d.estado == DestaqueEstado.aprovado)
                        OutlinedButton(onPressed: () => aoDecidir('suspender'), child: const Text('Suspender')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
