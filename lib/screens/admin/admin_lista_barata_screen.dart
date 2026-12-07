// lib/screens/admin/admin_lista_barata_screen.dart
//
// Painel admin (PT-BR) da "Lista mais barata da Guarda" (nota-90 B33,
// 06/12/2026): ver as comparações dos clientes e a economia, ligar/desligar,
// editar as lojas comparadas, a taxa por loja a mais (DINHEIRO), a distância
// entre lojas e as cotas do dia, e baixar a planilha (CSV).
//
// Tudo pelo servidor: admin_lista_barata_resumo / _lista / _definir (só
// admin; cada mudança fica no admin_audit_log). Datas na hora de Lisboa.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/admin_export_service.dart';
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// De onde a tela lê e onde grava. Existe para os testes trocarem o servidor.
abstract class AdminListaBarataFonte {
  Future<Map<String, dynamic>> resumo(int dias);
  Future<List<Map<String, dynamic>>> lista(int dias);
  Future<void> definir({
    bool? ligado,
    List<String>? lojas,
    int? taxaCents,
    double? maxKm,
    int? fotosPorDia,
    int? comparacoesPorDia,
  });
  Future<void> exportar(List<List<dynamic>> linhas);
}

class AdminListaBarataServidor implements AdminListaBarataFonte {
  const AdminListaBarataServidor();

  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<Map<String, dynamic>> resumo(int dias) async {
    final r = await _db.rpc('admin_lista_barata_resumo', params: {'p_dias': dias});
    return r is Map ? r.cast<String, dynamic>() : <String, dynamic>{};
  }

  @override
  Future<List<Map<String, dynamic>>> lista(int dias) async {
    final r = await _db.rpc('admin_lista_barata_lista',
        params: {'p_dias': dias, 'p_limite': 2000});
    return [
      for (final e in (r as List? ?? const []).whereType<Map>())
        e.cast<String, dynamic>(),
    ];
  }

  @override
  Future<void> definir({
    bool? ligado,
    List<String>? lojas,
    int? taxaCents,
    double? maxKm,
    int? fotosPorDia,
    int? comparacoesPorDia,
  }) async {
    await _db.rpc('admin_lista_barata_definir', params: {
      'p_ligado': ligado,
      'p_lojas': lojas,
      'p_taxa_cents': taxaCents,
      'p_max_km': maxKm,
      'p_fotos_por_dia': fotosPorDia,
      'p_comparacoes_por_dia': comparacoesPorDia,
    });
  }

  @override
  Future<void> exportar(List<List<dynamic>> linhas) =>
      AdminExportService.instance.exportCsv(
        filename: 'lista-mais-barata.csv',
        headers: kCabecalhoCsvListaBarata,
        rows: linhas,
        subject: 'Bora — Lista mais barata',
      );
}

const List<String> kCabecalhoCsvListaBarata = [
  'Quando (Lisboa)',
  'Cliente (início do id)',
  'Origem',
  'Produtos na lista',
  'Produtos encontrados',
  'Recomendação',
  'Lojas',
  'Total (€)',
  'Taxa loja a mais (€)',
  'Loja mais cara (€)',
  'Economia (€)',
  'Economia 1 loja (€)',
];

String _euros(Object? cents) =>
    cents is num ? (cents / 100).toStringAsFixed(2).replaceAll('.', ',') : '';

/// Uma linha da planilha (mesma ordem de [kCabecalhoCsvListaBarata]).
List<dynamic> linhaCsvListaBarata(Map<String, dynamic> l) => [
      dataHoraLisboa(l['criado_em']),
      '${l['cliente'] ?? ''}',
      l['origem'] == 'foto' ? 'foto' : 'escrita',
      l['n_itens'] ?? 0,
      l['n_encontrados'] ?? 0,
      switch (l['recomendacao']) {
        'duas_lojas' => 'duas lojas',
        'uma_loja' => 'uma loja',
        _ => 'sem resultado',
      },
      [for (final x in (l['lojas'] as List? ?? const [])) '$x'].join(' + '),
      _euros(l['total_cents']),
      _euros(l['taxa_extra_cents']),
      _euros(l['mais_cara_cents']),
      _euros(l['poupanca_cents']),
      _euros(l['poupanca_uma_loja_cents']),
    ];

class AdminListaBarataScreen extends StatefulWidget {
  const AdminListaBarataScreen({
    super.key,
    this.fonte = const AdminListaBarataServidor(),
  });

  final AdminListaBarataFonte fonte;

  @override
  State<AdminListaBarataScreen> createState() => _AdminListaBarataScreenState();
}

class _AdminListaBarataScreenState extends State<AdminListaBarataScreen> {
  int _dias = 30;
  bool _carregando = true;
  String? _erro;
  Map<String, dynamic> _resumo = const {};
  List<Map<String, dynamic>> _linhas = const [];

  final _taxa = TextEditingController();
  final _km = TextEditingController();
  final _fotos = TextEditingController();
  final _comparacoes = TextEditingController();
  final _lojas = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  @override
  void dispose() {
    _taxa.dispose();
    _km.dispose();
    _fotos.dispose();
    _comparacoes.dispose();
    _lojas.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await widget.fonte.resumo(_dias);
      final l = await widget.fonte.lista(_dias);
      if (!mounted) return;
      final d = (r['definicoes'] as Map?)?.cast<String, dynamic>() ?? const {};
      _taxa.text = _euros(d['taxa_loja_extra_cents']);
      _km.text = '${d['max_km_entre_lojas'] ?? ''}'.replaceAll('.', ',');
      _fotos.text = '${d['fotos_por_dia'] ?? ''}';
      _comparacoes.text = '${d['comparacoes_por_dia'] ?? ''}';
      _lojas.text =
          [for (final x in (d['lojas'] as List? ?? const [])) '$x'].join(', ');
      setState(() {
        _resumo = r;
        _linhas = l;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _carregando = false;
        _erro = 'Não deu para carregar: $e';
      });
    }
  }

  void _aviso(String msg, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: erro ? Colors.red.shade700 : null,
      ));
  }

  Future<void> _ligar(bool v) async {
    try {
      await widget.fonte.definir(ligado: v);
      _aviso(v ? 'Lista mais barata LIGADA.' : 'Lista mais barata desligada.');
      await _carregar();
    } catch (e) {
      _aviso('Não deu para mudar: $e', erro: true);
    }
  }

  Future<void> _salvar() async {
    final taxa = double.tryParse(_taxa.text.trim().replaceAll(',', '.'));
    final km = double.tryParse(_km.text.trim().replaceAll(',', '.'));
    final fotos = int.tryParse(_fotos.text.trim());
    final comp = int.tryParse(_comparacoes.text.trim());
    final lojas = [
      for (final x in _lojas.text.split(','))
        if (x.trim().isNotEmpty) x.trim(),
    ];
    if (taxa == null || taxa < 0 || taxa > 5) {
      _aviso('Taxa por loja a mais: de 0,00 a 5,00 €.', erro: true);
      return;
    }
    if (km == null || km < 0 || km > 10) {
      _aviso('Distância entre lojas: de 0 a 10 km.', erro: true);
      return;
    }
    if (fotos == null || fotos < 0 || fotos > 50) {
      _aviso('Fotos por dia: de 0 a 50.', erro: true);
      return;
    }
    if (comp == null || comp < 1 || comp > 500) {
      _aviso('Comparações por dia: de 1 a 500.', erro: true);
      return;
    }
    if (lojas.isEmpty) {
      _aviso('Coloque pelo menos uma loja.', erro: true);
      return;
    }
    final taxaCents = (taxa * 100).round();
    final atual = (_resumo['definicoes'] as Map?)?['taxa_loja_extra_cents'];
    if (taxaCents != atual) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Isto mexe em dinheiro'),
          content: Text(
              'A taxa por loja a mais passa de ${_euros(atual)} € para ${_euros(taxaCents)} €. '
              'É o valor mostrado ao cliente quando a lista é dividida por duas lojas. Confirma?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
                key: const Key('admin_lista_barata_confirmar_taxa'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirmar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await widget.fonte.definir(
        lojas: lojas,
        taxaCents: taxaCents,
        maxKm: km,
        fotosPorDia: fotos,
        comparacoesPorDia: comp,
      );
      _aviso('Valores salvos.');
      await _carregar();
    } catch (e) {
      _aviso('Não deu para salvar: $e', erro: true);
    }
  }

  Future<void> _exportar() async {
    try {
      await widget.fonte.exportar(_linhas.map(linhaCsvListaBarata).toList());
    } catch (e) {
      _aviso('Não deu para baixar a planilha: $e', erro: true);
    }
  }

  Widget _numero(String rotulo, String valor, {Key? key}) => Container(
        key: key,
        width: 160,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.black12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(rotulo,
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 4),
            Text(valor,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          ],
        ),
      );

  Widget _campo(String rotulo, TextEditingController c, String ajuda, {Key? key}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: key,
          controller: c,
          decoration: InputDecoration(
            labelText: rotulo,
            helperText: ajuda,
            helperMaxLines: 3,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ligado = _resumo['ligado'] == true;
    final porLoja = [
      for (final e in (_resumo['por_loja'] as List? ?? const []).whereType<Map>())
        '${e['loja']}: ${e['vezes']}',
    ];
    return Scaffold(
      appBar: const BoraScreenAppBar(title: 'Lista mais barata'),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Text(_erro!))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'O cliente escreve ou fotografa a lista de compras e o app compara os supermercados: '
                        'a loja mais barata para a lista toda, ou a lista dividida por duas lojas na mesma '
                        'entrega (com a taxa por loja a mais). A foto é lida pelo Claude Haiku (custo em '
                        '"Gastos da IA"; cota de fotos por cliente e por dia).',
                        style: TextStyle(fontSize: 13, color: Colors.black54),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        key: const Key('admin_lista_barata_ligado'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Ligado para os clientes'),
                        subtitle: const Text(
                            'Desligado: a entrada some da página inicial e o servidor recusa.'),
                        value: ligado,
                        onChanged: _ligar,
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        const Text('Período: '),
                        DropdownButton<int>(
                          value: _dias,
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('hoje (24 h)')),
                            DropdownMenuItem(value: 7, child: Text('7 dias')),
                            DropdownMenuItem(value: 30, child: Text('30 dias')),
                            DropdownMenuItem(value: 90, child: Text('90 dias')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() => _dias = v);
                            unawaited(_carregar());
                          },
                        ),
                      ]),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        _numero('Comparações', '${_resumo['comparacoes'] ?? 0}',
                            key: const Key('admin_lista_barata_comparacoes')),
                        _numero('Clientes', '${_resumo['clientes'] ?? 0}'),
                        _numero('Divididas em 2 lojas', '${_resumo['duas_lojas'] ?? 0}'),
                        _numero('Por foto', '${_resumo['por_foto'] ?? 0}'),
                        // A divisão por 2 lojas ainda não se encomenda: essa economia é teórica.
                        // A real é a de 1 loja (a que o cliente consegue pagar hoje).
                        _numero('Economia real média (1 loja)',
                            eurCents(_resumo['poupanca_uma_loja_media_cents'] as num? ?? 0)),
                        _numero('Economia real somada (1 loja)',
                            eurCents(_resumo['poupanca_uma_loja_total_cents'] as num? ?? 0)),
                        _numero('Economia média (teórica, 2 lojas)',
                            eurCents(_resumo['poupanca_media_cents'] as num? ?? 0)),
                        _numero('Economia somada (teórica, 2 lojas)',
                            eurCents(_resumo['poupanca_total_cents'] as num? ?? 0)),
                        _numero('Sem resultado', '${_resumo['sem_resultado'] ?? 0}'),
                        _numero('Fotos lidas hoje', '${_resumo['fotos_hoje'] ?? 0}'),
                      ]),
                      if (porLoja.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text('Lojas recomendadas: ${porLoja.join(' · ')}',
                            style: const TextStyle(fontSize: 13)),
                      ],
                      const Divider(height: 32),
                      const Text('Valores',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      _campo('Taxa por loja a mais (€) — DINHEIRO', _taxa,
                          'Somada ao total quando a lista é dividida por duas lojas na mesma entrega. Padrão 1,50 €.',
                          key: const Key('admin_lista_barata_taxa')),
                      _campo('Distância máxima entre as duas lojas (km)', _km,
                          'Em linha reta. Padrão 2 km.'),
                      _campo('Fotos por cliente por dia', _fotos,
                          'Cota de leituras pelo Claude Haiku. Padrão 5.'),
                      _campo('Comparações por cliente por dia', _comparacoes, 'Padrão 30.'),
                      _campo('Lojas comparadas (ids separados por vírgula)', _lojas,
                          'Só entram as que estão abertas para venda. Ex.: continente-guarda, pingodoce-guarda.'),
                      Row(children: [
                        FilledButton.icon(
                          key: const Key('admin_lista_barata_salvar'),
                          onPressed: _salvar,
                          icon: const Icon(Icons.save_outlined),
                          label: const Text('Salvar valores'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          key: const Key('admin_lista_barata_exportar'),
                          onPressed: _linhas.isEmpty ? null : _exportar,
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Planilha (CSV)'),
                        ),
                      ]),
                      const Divider(height: 32),
                      Text('Últimas comparações (${_linhas.length})',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      if (_linhas.isEmpty)
                        const Text('Nenhuma comparação no período.')
                      else
                        for (final l in _linhas.take(100))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                                '${dataHoraLisboa(l['criado_em'])} · ${l['n_itens']} produtos · '
                                '${[for (final x in (l['lojas'] as List? ?? const [])) '$x'].join(' + ')}'),
                            subtitle: Text(
                                'Total ${_euros(l['total_cents'])} € · economia ${_euros(l['poupanca_cents'])} € '
                                '(1 loja: ${_euros(l['poupanca_uma_loja_cents'])} €) · '
                                '${l['origem'] == 'foto' ? 'por foto' : 'escrita'}'),
                          ),
                    ],
                  ),
                ),
    );
  }
}
