// PAINEL ADMIN (PT-BR) — Pedidos à espera do estafeta (nota-90 B26, 06/12/2026).
// Na app do estafeta aparece a lista dos pedidos perto que estão procurando entregador, com o
// ganho, a distância e as paradas, e o botão "Fico com este". O servidor tem trinco (tranca da
// linha do pedido): dois estafetas apertando ao mesmo tempo, só um fica. Aqui o admin:
//   · VÊ os pedidos procurando entregador agora e cada "Fico com este" (quem pegou, quem chegou
//     tarde, quem foi recusado e porquê);
//   · LIGA/DESLIGA (platform_settings.feature_pedidos_a_espera, nasce desligado);
//   · CONFIGURA o raio em km (pedidos_a_espera_raio_km, 1 a 20);
//   · EXPORTA as tentativas em CSV (planilha) para a área de transferência.
// RPCs: admin_pedidos_a_espera_painel / admin_pedidos_a_espera_configurar
// (supabase/migrations/PROPOSTA_20261206_nota90_b26_pedidos_a_espera.sql). Horas em Lisboa.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

/// O que cada resultado quer dizer, em PT-BR.
const Map<String, String> kResultadosPedidosAEspera = {
  'ficou': 'pegou o pedido',
  'ja_tem_estafeta': 'chegou tarde (outro pegou antes)',
  'oferecido_a_outro': 'recusado: oferta em curso para outro',
  'estafeta_ocupado': 'recusado: já tem entregas demais',
  'estafeta_offline': 'recusado: estava offline',
  'precisa_carro': 'recusado: pedido precisa de carro',
  'longe_demais': 'recusado: fora do raio',
  'pedido_indisponivel': 'recusado: pedido de demonstração',
  'estafeta_sem_nif_atividade': 'recusado: sem NIF/atividade aberta',
};

String resultadoPedidosAEspera(String? r) => kResultadosPedidosAEspera[r] ?? (r ?? '—');

/// CSV (planilha) das tentativas, separador ';' (o Excel em português abre direto).
String csvPedidosAEspera(List<Map<String, dynamic>> ultimas) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  final b = StringBuffer('quando_lisboa;pedido;estafeta;resultado;km;ganho\n');
  for (final u in ultimas) {
    b.writeln([
      c(u['quando']), c(u['pedido']), c(u['estafeta']),
      c(resultadoPedidosAEspera(u['resultado'] as String?)), c(u['km']), c(u['ganho']),
    ].join(';'));
  }
  return b.toString();
}

class AdminPedidosAEsperaScreen extends StatefulWidget {
  const AdminPedidosAEsperaScreen({super.key, this.ler, this.configurar});

  /// Para testes: lê o painel sem servidor.
  final Future<Object?> Function(int dias)? ler;

  /// Para testes: grava sem servidor.
  final Future<Object?> Function({bool? ligado, num? raioKm})? configurar;

  @override
  State<AdminPedidosAEsperaScreen> createState() => _AdminPedidosAEsperaScreenState();
}

class _AdminPedidosAEsperaScreenState extends State<AdminPedidosAEsperaScreen> {
  bool _carregando = true;
  String? _erro;
  int _dias = 7;
  Map<String, dynamic> _r = const {};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Object?> _lerServidor(int dias) => Supabase.instance.client
      .rpc('admin_pedidos_a_espera_painel', params: {'p_dias': dias});

  Future<Object?> _gravarServidor({bool? ligado, num? raioKm}) => Supabase.instance.client
      .rpc('admin_pedidos_a_espera_configurar', params: {'p_ligado': ligado, 'p_raio_km': raioKm});

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await (widget.ler ?? _lerServidor)(_dias);
      if (!mounted) return;
      setState(() {
        _r = r is Map ? Map<String, dynamic>.from(r) : const {};
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração dos pedidos à espera já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  Future<void> _configurar({bool? ligado, num? raioKm}) async {
    try {
      final r = await (widget.configurar ?? _gravarServidor)(ligado: ligado, raioKm: raioKm);
      if (r is Map && r['ok'] == false) {
        _aviso('Não foi salvo: ${r['error']}');
        return;
      }
      await _carregar();
    } catch (e) {
      _aviso('Erro ao salvar: $e');
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));
  }

  List<Map<String, dynamic>> _lista(String chave) => [
        for (final x in (_r[chave] is List ? _r[chave] as List : const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];

  Future<void> _editarRaio() async {
    final ctrl = TextEditingController(text: '${_r['raio_km'] ?? 5}');
    final v = await showDialog<num>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Raio dos pedidos à espera'),
        content: TextField(
          key: const Key('admin_pedidos_espera_raio_campo'),
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            helperText: 'Distância máxima (km) do entregador até a loja de coleta (1 a 20).',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(num.tryParse(ctrl.text.trim().replaceAll(',', '.'))),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null || !mounted) return;
    if (v < 1 || v > 20) {
      _aviso('Use um número entre 1 e 20 km.');
      return;
    }
    await _configurar(raioKm: v);
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvPedidosAEspera(_lista('ultimas'))));
    _aviso('CSV (planilha) copiado para a área de transferência.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    final totais = _r['totais'] is Map ? Map<String, dynamic>.from(_r['totais'] as Map) : const {};
    final agora = _lista('a_espera_agora');
    return Scaffold(
      appBar: AppBar(
        // topo-estafeta-uber (08/12/2026): mesmo nome que o estafeta vê no app.
        title: const Text('Pedidos livres perto (estafeta)'),
        actions: [
          IconButton(
              key: const Key('admin_pedidos_espera_exportar'),
              tooltip: 'Exportar CSV',
              onPressed: _carregando ? null : _exportar,
              icon: const Icon(Icons.download_outlined)),
          IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_erro!)))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'No app o atalho se chama "Pedidos livres perto" (antes "Pedidos à espera"). '
                            'O estafeta online vê os pedidos perto que estão procurando entregador (ganho, '
                            'distância e paradas) e aperta "Fico com este". O servidor tranca o pedido '
                            '(trinco): se dois apertarem ao mesmo tempo, só um fica; o outro vê "outro estafeta '
                            'ficou com este pedido primeiro". Pedido que o despacho está oferecendo a outro '
                            'entregador não pode ser pego até a oferta acabar. Não muda preços nem ganhos.',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('admin_pedidos_espera_interruptor'),
                        title: const Text('Pedidos livres perto ligado'),
                        subtitle: const Text(
                            'Interruptor feature_pedidos_a_espera. Desligado = o atalho some da app do estafeta e o servidor recusa.'),
                        value: ligado,
                        onChanged: (v) => _configurar(ligado: v),
                      ),
                      ListTile(
                        key: const Key('admin_pedidos_espera_raio'),
                        title: Text('Raio: ${_r['raio_km'] ?? 5} km'),
                        subtitle: const Text('Distância máxima do entregador até a loja. Toque para mudar.'),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _editarRaio,
                      ),
                      const Divider(),
                      Text('Procurando entregador agora: ${agora.length}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      for (final a in agora)
                        ListTile(
                          dense: true,
                          title: Text('${a['loja'] ?? 'Pedido'} · ${a['order_id']}'),
                          subtitle: Text('Esperando há ${a['a_espera_min'] ?? 0} min · ganho ${a['ganho'] ?? '—'} €'
                              '${a['oferecido_a'] != null ? ' · oferta em curso' : ''}'),
                        ),
                      const Divider(),
                      Row(
                        children: [
                          const Text('Período: '),
                          for (final d in const [1, 7, 30])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(d == 1 ? 'hoje' : '$d dias'),
                                selected: _dias == d,
                                onSelected: (_) {
                                  setState(() => _dias = d);
                                  _carregar();
                                },
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Pegaram: ${totais['ficou'] ?? 0} · chegaram tarde: ${totais['ja_tem_estafeta'] ?? 0} · '
                        'outras recusas: ${totais.entries.where((e) => e.key != 'ficou' && e.key != 'ja_tem_estafeta').fold<num>(0, (s, e) => s + (e.value is num ? e.value as num : 0))}',
                        key: const Key('admin_pedidos_espera_totais'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const Divider(),
                      const Text('Últimos "Fico com este" (hora de Lisboa)',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      for (final u in _lista('ultimas'))
                        ListTile(
                          dense: true,
                          title: Text('${u['quando'] ?? ''} · ${u['estafeta'] ?? '—'}'),
                          subtitle: Text('${u['pedido'] ?? ''}: ${resultadoPedidosAEspera(u['resultado'] as String?)}'
                              '${u['km'] != null ? ' · ${u['km']} km' : ''}'),
                        ),
                      if (_lista('ultimas').isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Ainda ninguém apertou "Fico com este" neste período.'),
                        ),
                    ],
                  ),
                ),
    );
  }
}
