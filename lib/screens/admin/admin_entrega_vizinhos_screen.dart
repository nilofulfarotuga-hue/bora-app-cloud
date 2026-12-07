// PAINEL ADMIN (PT-BR) — Entrega de vizinhos (nota-90 B35, 06/12/2026). DINHEIRO.
// Regra: se um segundo cliente pedir na MESMA loja nos 10 minutos seguintes para um endereço a
// menos de 400 m pela estrada, os dois pagam metade da taxa de entrega (o segundo no checkout,
// o primeiro com a diferença devolvida à carteira quando os pedidos saem juntos) e o mesmo
// entregador leva os dois. O entregador continua recebendo por cada pedido. O cliente nunca vê
// quem é o vizinho; aqui no painel o admin vê os pedidos.
// Aqui o admin:
//   · VÊ os pares dos últimos dias (juntos, separados, cancelados, em curso) e quanto custou;
//   · LIGA/DESLIGA (platform_settings.feature_entrega_vizinhos, nasce desligado);
//   · EDITA janela (min), raio pela estrada (m), fator reta→estrada e diferença entre prontos;
//   · EDITA os TETOS do custo para o Bora (por dia e por mês, hora de Lisboa) e o máximo de pares
//     por cliente por dia; vê quanto já se gastou hoje e no mês. Toda mudança fica na auditoria.
//     Quando o teto acaba, os pares param e não se devolve mais nada até o dia/mês virar;
//   · EXPORTA os pares em CSV (planilha) para a área de transferência.
// RPCs: admin_vizinhos_painel / admin_vizinhos_configurar
// (supabase/migrations/PROPOSTA_20261206_nota90_b35_parte1_vizinhos_base.sql). Horas de Lisboa.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

String _eur(Object? cents) {
  final c = cents is num ? cents.toInt() : int.tryParse('${cents ?? ''}') ?? 0;
  return '${c ~/ 100},${(c.abs() % 100).toString().padLeft(2, '0')} €';
}

/// Nome do estado em PT-BR para o painel.
String estadoVizinhosPtBr(Object? estado) {
  switch ('$estado') {
    case 'juntos':
      return 'Saíram juntos';
    case 'separados':
      return 'Saíram separados';
    case 'cancelado':
      return 'Cancelado';
    case 'proposto':
      return 'Em curso';
    default:
      return '$estado';
  }
}

/// Limites aceitos pelo servidor (admin_vizinhos_configurar), para a mensagem do painel.
const String limitesVizinhosPtBr = 'janela 1–60 min, raio 50–2000 m, fator 1–3, prontos 0–30 min, '
    'teto do dia 0–1000 €, teto do mês 0–10000 € (dia ≤ mês), pares por cliente por dia 0–10';

/// Lê "12,50" (euros) para cêntimos. Null se não for número ou tiver mais de 2 casas.
int? _centimos(String t) {
  final v = t.trim().replaceAll('€', '').trim().replaceAll(',', '.');
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(v)) return null;
  return (double.parse(v) * 100).round();
}

/// Lê os valores editáveis. Null se algum estiver fora dos limites que o servidor aceita
/// ([limitesVizinhosPtBr]). Os tetos entram em euros e saem em cêntimos.
Map<String, num>? lerConfigVizinhos({
  required String janela,
  required String raio,
  required String fator,
  required String prontos,
  String tetoDiaEur = '10',
  String tetoMesEur = '150',
  String maxParesCliente = '1',
}) {
  num? n(String t) => num.tryParse(t.trim().replaceAll(',', '.'));
  final j = n(janela), r = n(raio), f = n(fator), p = n(prontos);
  final td = _centimos(tetoDiaEur), tm = _centimos(tetoMesEur), mp = int.tryParse(maxParesCliente.trim());
  if (j == null || r == null || f == null || p == null || td == null || tm == null || mp == null) return null;
  if (j < 1 || j > 60 || r < 50 || r > 2000 || f < 1 || f > 3 || p < 0 || p > 30) return null;
  if (td > 100000 || tm > 1000000 || td > tm || mp < 0 || mp > 10) return null;
  return {
    'janela_min': j,
    'raio_estrada_m': r,
    'fator_estrada': f,
    'prontos_diferenca_min': p,
    'teto_dia_cents': td,
    'teto_mes_cents': tm,
    'max_pares_cliente_dia': mp,
  };
}

/// CSV (planilha) dos pares, separador ';' (o Excel em português abre direto).
String csvVizinhos(List<Map<String, dynamic>> pares) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  String e(Object? v) {
    final x = v is num ? v.toInt() : 0;
    return '${x ~/ 100},${(x % 100).toString().padLeft(2, '0')}';
  }

  final b = StringBuffer(
      'criado_em_lisboa;loja;pedido_a;pedido_b;distancia_m;estado;taxa_a_eur;taxa_b_eur;desconto_checkout_b_eur;devolvido_a_eur;devolvido_b_eur;motivo\n');
  for (final p in pares) {
    b.writeln([
      c(p['criado_em']), c(p['loja']), c(p['pedido_a']), c(p['pedido_b']), c(p['distancia_m']),
      c(estadoVizinhosPtBr(p['estado'])), c(e(p['taxa_a_cents'])), c(e(p['taxa_b_cents'])),
      c(e(p['desconto_b_checkout_cents'])), c(e(p['devolvido_a_cents'])), c(e(p['devolvido_b_cents'])),
      c(p['motivo']),
    ].join(';'));
  }
  return b.toString();
}

class AdminEntregaVizinhosScreen extends StatefulWidget {
  const AdminEntregaVizinhosScreen({super.key, this.ler, this.configurar});

  /// Para testes: lê o painel sem servidor.
  final Future<Object?> Function(int dias)? ler;

  /// Para testes: grava sem servidor.
  final Future<Object?> Function({bool? ligado, Map<String, dynamic>? config})? configurar;

  @override
  State<AdminEntregaVizinhosScreen> createState() => _AdminEntregaVizinhosScreenState();
}

class _AdminEntregaVizinhosScreenState extends State<AdminEntregaVizinhosScreen> {
  bool _carregando = true;
  String? _erro;
  int _dias = 7;
  Map<String, dynamic> _r = const {};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Object?> _lerServidor(int dias) =>
      Supabase.instance.client.rpc('admin_vizinhos_painel', params: {'p_dias': dias});

  Future<Object?> _gravarServidor({bool? ligado, Map<String, dynamic>? config}) => Supabase.instance.client
      .rpc('admin_vizinhos_configurar', params: {'p_ligado': ligado, 'p_config': config});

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
        if (_r['ok'] == false) _erro = 'Sem acesso: ${_r['error']}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração da entrega de vizinhos já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  Future<void> _configurar({bool? ligado, Map<String, dynamic>? config}) async {
    try {
      final r = await (widget.configurar ?? _gravarServidor)(ligado: ligado, config: config);
      if (r is Map && r['ok'] == false) {
        _aviso(r['error'] == 'config_invalida'
            ? 'Não foi salvo: valores fora dos limites ($limitesVizinhosPtBr).'
            : 'Não foi salvo: ${r['error']}');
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

  List<Map<String, dynamic>> get _pares => [
        for (final x in (_r['pares'] is List ? _r['pares'] as List : const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];

  Map<String, dynamic> get _cfg => _r['config'] is Map ? Map<String, dynamic>.from(_r['config'] as Map) : const {};

  Future<void> _editar() async {
    final cfg = _cfg;
    String t(String k, Object d) => '${cfg[k] ?? d}'.replaceAll('.', ',');
    String eur(String k, int d) => _eur(cfg[k] ?? d).replaceAll(' €', '');
    final r = await showDialog<List<String>>(
      context: context,
      builder: (_) => _DialogoValores(valores: [
        t('janela_min', 10),
        t('raio_estrada_m', 400),
        t('fator_estrada', 1.3),
        t('prontos_diferenca_min', 5),
        eur('teto_dia_cents', 1000),
        eur('teto_mes_cents', 15000),
        t('max_pares_cliente_dia', 1),
      ]),
    );
    if (r == null || !mounted) return;
    final cfgNova = lerConfigVizinhos(
        janela: r[0], raio: r[1], fator: r[2], prontos: r[3], tetoDiaEur: r[4], tetoMesEur: r[5], maxParesCliente: r[6]);
    if (cfgNova == null) {
      _aviso('Valores inválidos: $limitesVizinhosPtBr.');
      return;
    }
    await _configurar(config: cfgNova);
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvVizinhos(_pares)));
    _aviso('CSV (planilha) copiado para a área de transferência.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    final tot = _r['totais'] is Map ? Map<String, dynamic>.from(_r['totais'] as Map) : const <String, dynamic>{};
    final cfg = _cfg;
    final custo = ((tot['devolvido_cents'] as num?) ?? 0) + ((tot['desconto_checkout_cents'] as num?) ?? 0);
    final gasto = _r['gasto'] is Map ? Map<String, dynamic>.from(_r['gasto'] as Map) : const <String, dynamic>{};
    return Scaffold(
      appBar: AppBar(
        title: const Text('Entrega de vizinhos'),
        actions: [
          IconButton(
              key: const Key('admin_vizinhos_exportar'),
              tooltip: 'Exportar CSV',
              onPressed: _carregando ? null : _exportar,
              icon: const Icon(Icons.download_outlined)),
          IconButton(tooltip: 'Atualizar', onPressed: _carregar, icon: const Icon(Icons.refresh)),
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
                        child: SwitchListTile(
                          key: const Key('admin_vizinhos_interruptor'),
                          value: ligado,
                          activeThumbColor: AppColors.primary,
                          title: Text(ligado ? 'Ligado' : 'Desligado'),
                          subtitle: const Text(
                              'Desligado = nenhum par novo. Pares que já se formaram cumprem o combinado (metade da taxa para cada um).'),
                          onChanged: (v) => _configurar(ligado: v),
                        ),
                      ),
                      Card(
                        child: ListTile(
                          key: const Key('admin_vizinhos_valores'),
                          leading: const Icon(Icons.tune),
                          title: const Text('Valores'),
                          subtitle: Text('Janela ${cfg['janela_min'] ?? 10} min · raio ${cfg['raio_estrada_m'] ?? 400} m pela estrada '
                              '(linha reta × ${'${cfg['fator_estrada'] ?? 1.3}'.replaceAll('.', ',')}) · '
                              'prontos com até ${cfg['prontos_diferenca_min'] ?? 5} min de diferença\n'
                              'Teto: ${_eur(cfg['teto_dia_cents'] ?? 1000)} por dia · ${_eur(cfg['teto_mes_cents'] ?? 15000)} por mês · '
                              'até ${cfg['max_pares_cliente_dia'] ?? 1} par(es) por cliente por dia'),
                          isThreeLine: true,
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: _editar,
                        ),
                      ),
                      Card(
                        child: ListTile(
                          key: const Key('admin_vizinhos_teto'),
                          leading: const Icon(Icons.savings_outlined),
                          title: const Text('Teto do custo (devolvido + desconto no checkout)'),
                          subtitle: Text('Hoje: ${_eur(gasto['dia_cents'])} de ${_eur(cfg['teto_dia_cents'] ?? 1000)} · '
                              'mês: ${_eur(gasto['mes_cents'])} de ${_eur(cfg['teto_mes_cents'] ?? 15000)} · '
                              'ainda dá: ${_eur(gasto['restante_cents'])}. Acabou o teto = sem pares novos e sem devolução.'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        const Text('Período: '),
                        for (final d in const [1, 7, 30])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(d == 1 ? 'Hoje' : '$d dias'),
                              selected: _dias == d,
                              onSelected: (_) {
                                setState(() => _dias = d);
                                _carregar();
                              },
                            ),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Wrap(spacing: 16, runSpacing: 8, children: [
                            _Numero('Pares', '${tot['pares'] ?? 0}'),
                            _Numero('Saíram juntos', '${tot['juntos'] ?? 0}'),
                            _Numero('Separados', '${tot['separados'] ?? 0}'),
                            _Numero('Cancelados', '${tot['cancelados'] ?? 0}'),
                            _Numero('Em curso', '${tot['em_curso'] ?? 0}'),
                            _Numero('Devolvido à carteira', _eur(tot['devolvido_cents'])),
                            _Numero('Desconto no checkout', _eur(tot['desconto_checkout_cents'])),
                            _Numero('Custo para o Bora', _eur(custo)),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_pares.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: Text('Nenhum par neste período.')),
                        ),
                      for (final p in _pares)
                        Card(
                          child: ListTile(
                            title: Text('${p['loja']} · ${estadoVizinhosPtBr(p['estado'])}'),
                            subtitle: Text('${p['criado_em']} · ${p['distancia_m']} m pela estrada\n'
                                'Pedidos ${p['pedido_a']} e ${p['pedido_b']}\n'
                                'Devolvido: ${_eur(p['devolvido_a_cents'])} + ${_eur(p['devolvido_b_cents'])} · '
                                'desconto no checkout: ${_eur(p['desconto_b_checkout_cents'])}'
                                '${p['motivo'] == null ? '' : '\n${p['motivo']}'}'),
                            isThreeLine: true,
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor);
  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(valor, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text(rotulo, style: const TextStyle(fontSize: 12)),
        ],
      );
}

class _DialogoValores extends StatefulWidget {
  const _DialogoValores({required this.valores});
  final List<String> valores;

  @override
  State<_DialogoValores> createState() => _DialogoValoresState();
}

class _DialogoValoresState extends State<_DialogoValores> {
  static const _rotulos = [
    'Janela (minutos depois do 1.º pedido)',
    'Raio pela estrada (metros)',
    'Fator linha reta → estrada',
    'Diferença máxima entre ficarem prontos (min)',
    'Teto por dia (€, hora de Lisboa)',
    'Teto por mês (€)',
    'Máximo de pares por cliente por dia',
  ];
  late final List<TextEditingController> _c = [for (final v in widget.valores) TextEditingController(text: v)];

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Valores da entrega de vizinhos'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _c.length; i++)
                TextField(
                  key: Key('admin_vizinhos_campo_$i'),
                  controller: _c[i],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: _rotulos[i]),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('admin_vizinhos_salvar'),
            onPressed: () => Navigator.pop(context, [for (final c in _c) c.text]),
            child: const Text('Salvar'),
          ),
        ],
      );
}
