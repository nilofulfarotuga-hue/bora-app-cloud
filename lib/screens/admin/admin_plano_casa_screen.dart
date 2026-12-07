// nota-90 B37 (06/12/2026) — painel "Casa no automático" (PT-BR, só o Danilo
// usa).
//
// No app do cliente: Perfil → Casa no automático, um calendário com as
// limpezas dos planos, o cabaz semanal do mercado (um pedido antigo que se
// repete num dia da semana, com confirmação na véspera; sem confirmação não
// compra nada) e os lembretes da farmácia. Resumo da semana no domingo.
// Aqui o admin:
//   - LIGA/DESLIGA a função (platform_settings.feature_plano_casa, pela RPC
//     admin_update_setting, a mesma da tela Definições);
//   - EDITA a hora do aviso da véspera, a hora do resumo de domingo e o
//     máximo de cabazes por cliente;
//   - VÊ os números (cabazes ativos, confirmados, pulados, avisos, resumos)
//     e a lista de cabazes (plano_casa_admin_resumo / _listar, só admin);
//   - EXPORTA a lista em CSV.
// Nada disto muda valor cobrado ou pago: o cabaz confirmado vai para o
// carrinho e o cliente paga no checkout de sempre.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '_admin_rpc_errors.dart';

const String kPlanoCasaChave = 'feature_plano_casa';
const String kPlanoCasaVesperaHora = 'plano_casa_vespera_hora';
const String kPlanoCasaResumoHora = 'plano_casa_resumo_hora';
const String kPlanoCasaMaxCabazes = 'plano_casa_max_cabazes';

/// Nome PT-BR do dia da semana (1 = segunda … 7 = domingo).
String diaSemanaPtBr(int d) => switch (d) {
      1 => 'Segunda',
      2 => 'Terça',
      3 => 'Quarta',
      4 => 'Quinta',
      5 => 'Sexta',
      6 => 'Sábado',
      _ => 'Domingo',
    };

/// Números do painel (vem de plano_casa_admin_resumo).
class PlanoCasaResumoAdmin {
  const PlanoCasaResumoAdmin({
    this.ligado = false,
    this.vesperaHora = 18,
    this.resumoHora = 19,
    this.maxCabazes = 3,
    this.cabazesAtivos = 0,
    this.clientesComCabaz = 0,
    this.clientesResumo = 0,
    this.confirmados30d = 0,
    this.saltados30d = 0,
    this.avisos30d = 0,
    this.resumos30d = 0,
  });
  final bool ligado;
  final int vesperaHora;
  final int resumoHora;
  final int maxCabazes;
  final int cabazesAtivos;
  final int clientesComCabaz;
  final int clientesResumo;
  final int confirmados30d;
  final int saltados30d;
  final int avisos30d;
  final int resumos30d;

  static int _i(Object? v, int r) => v is num ? v.toInt() : r;

  factory PlanoCasaResumoAdmin.deMapa(Map<String, dynamic> m) =>
      PlanoCasaResumoAdmin(
        ligado: m['ligado'] == true,
        vesperaHora: _i(m['vespera_hora'], 18),
        resumoHora: _i(m['resumo_hora'], 19),
        maxCabazes: _i(m['max_cabazes'], 3),
        cabazesAtivos: _i(m['cabazes_ativos'], 0),
        clientesComCabaz: _i(m['clientes_com_cabaz'], 0),
        clientesResumo: _i(m['clientes_resumo'], 0),
        confirmados30d: _i(m['confirmados_30d'], 0),
        saltados30d: _i(m['saltados_30d'], 0),
        avisos30d: _i(m['avisos_30d'], 0),
        resumos30d: _i(m['resumos_30d'], 0),
      );
}

/// Um cabaz na lista do painel (sem dados pessoais: só 8 letras do cliente).
class PlanoCasaCabazAdmin {
  const PlanoCasaCabazAdmin({
    required this.id,
    required this.nome,
    this.loja,
    required this.itens,
    required this.diaSemana,
    required this.ativo,
    this.proximaEntrega,
    this.confirmadoPara,
    required this.cliente,
    required this.confirmados,
    required this.saltados,
    this.criadoEm,
  });
  final String id;
  final String nome;
  final String? loja;
  final int itens;
  final int diaSemana;
  final bool ativo;
  final String? proximaEntrega;
  final String? confirmadoPara;
  final String cliente;
  final int confirmados;
  final int saltados;
  final String? criadoEm;

  factory PlanoCasaCabazAdmin.deMapa(Map<String, dynamic> m) =>
      PlanoCasaCabazAdmin(
        id: '${m['id'] ?? ''}',
        nome: '${m['nome'] ?? ''}',
        loja: m['loja'] as String?,
        itens: (m['itens'] as num?)?.toInt() ?? 0,
        diaSemana: (m['dia_semana'] as num?)?.toInt() ?? 1,
        ativo: m['ativo'] != false,
        proximaEntrega: m['proxima_entrega']?.toString(),
        confirmadoPara: m['confirmado_para']?.toString(),
        cliente: '${m['cliente'] ?? ''}',
        confirmados: (m['confirmados'] as num?)?.toInt() ?? 0,
        saltados: (m['saltados'] as num?)?.toInt() ?? 0,
        criadoEm: m['criado_em']?.toString(),
      );
}

/// CSV (separador ';') da lista de cabazes.
String csvCabazesPlanoCasa(List<PlanoCasaCabazAdmin> cs) {
  final linhas = <String>[
    AdminExportService.linhaCsv([
      'cabaz', 'loja', 'artigos', 'dia', 'ativo', 'proxima_entrega',
      'confirmado_para', 'cliente', 'confirmados', 'pulados', 'criado_em',
    ]),
    for (final c in cs)
      AdminExportService.linhaCsv([
        c.nome, c.loja ?? '', c.itens, diaSemanaPtBr(c.diaSemana),
        c.ativo ? 'sim' : 'não', c.proximaEntrega ?? '',
        c.confirmadoPara ?? '', c.cliente, c.confirmados, c.saltados,
        c.criadoEm ?? '',
      ]),
  ];
  return linhas.join('\n');
}

/// A porta do painel. Em teste troca-se por uma de mentira.
abstract class PlanoCasaAdminApi {
  Future<PlanoCasaResumoAdmin> resumo();
  Future<List<PlanoCasaCabazAdmin>> cabazes();
  Future<void> gravarDefinicao(String chave, Object valor);

  /// Desliga o cabaz de um cliente (RPC plano_casa_cabaz_desligar, que
  /// aceita admin). Não apaga nada: o cabaz fica na lista como DESLIGADO.
  Future<void> desligarCabaz(String cabazId);
}

class PlanoCasaAdminSupabase implements PlanoCasaAdminApi {
  PlanoCasaAdminSupabase([SupabaseClient? c]) : _c = c;
  final SupabaseClient? _c;
  SupabaseClient get _sb => _c ?? Supabase.instance.client;
  static const _tempo = Duration(seconds: 15);

  @override
  Future<PlanoCasaResumoAdmin> resumo() async {
    final r = await _sb.rpc('plano_casa_admin_resumo').timeout(_tempo);
    return PlanoCasaResumoAdmin.deMapa(
        r is Map ? Map<String, dynamic>.from(r) : const {});
  }

  @override
  Future<List<PlanoCasaCabazAdmin>> cabazes() async {
    final r = await _sb
        .rpc('plano_casa_admin_listar', params: {'p_limite': 500})
        .timeout(_tempo);
    return [
      if (r is List)
        for (final x in r)
          if (x is Map) PlanoCasaCabazAdmin.deMapa(Map<String, dynamic>.from(x)),
    ];
  }

  @override
  Future<void> gravarDefinicao(String chave, Object valor) async {
    await _sb.rpc('admin_update_setting',
        params: {'p_key': chave, 'p_value': valor}).timeout(_tempo);
  }

  @override
  Future<void> desligarCabaz(String cabazId) async {
    await _sb.rpc('plano_casa_cabaz_desligar',
        params: {'p_id': cabazId}).timeout(_tempo);
  }
}

class AdminPlanoCasaScreen extends StatefulWidget {
  const AdminPlanoCasaScreen({super.key, this.api, this.exportar});

  /// Só para testes.
  final PlanoCasaAdminApi? api;

  /// Só para testes: recebe o CSV em vez de descarregar.
  final Future<void> Function(String csv)? exportar;

  @override
  State<AdminPlanoCasaScreen> createState() => _AdminPlanoCasaScreenState();
}

class _AdminPlanoCasaScreenState extends State<AdminPlanoCasaScreen> {
  late final PlanoCasaAdminApi _api = widget.api ?? PlanoCasaAdminSupabase();
  PlanoCasaResumoAdmin? _resumo;
  List<PlanoCasaCabazAdmin> _cabazes = const [];
  String? _erro;
  bool _carregando = true;
  bool _gravando = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await _api.resumo();
      final cs = await _api.cabazes();
      if (!mounted) return;
      setState(() {
        _resumo = r;
        _cabazes = cs;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = humanizeAdminRpcError(e);
        _carregando = false;
      });
    }
  }

  Future<void> _gravar(String chave, Object valor, String feito) async {
    setState(() => _gravando = true);
    try {
      await _api.gravarDefinicao(chave, valor);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(feito)));
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(humanizeAdminRpcError(e))));
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  Future<void> _desligarCabaz(PlanoCasaCabazAdmin c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Desligar este cabaz?'),
        content: Text(
            'O cabaz "${c.nome}" do cliente ${c.cliente} para de pedir confirmação e de aparecer no calendário dele. Nada é apagado.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              key: const Key('plano-casa-desligar-confirmar'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Desligar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _gravando = true);
    try {
      await _api.desligarCabaz(c.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cabaz desligado.')));
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(humanizeAdminRpcError(e))));
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  Future<void> _exportar() async {
    final csv = csvCabazesPlanoCasa(_cabazes);
    final f = widget.exportar;
    if (f != null) return f(csv);
    await AdminExportService.instance
        .exportCsvText(filename: 'casa_no_automatico_cabazes.csv', csv: csv);
  }

  Widget _numero(String rotulo, int valor) => SizedBox(
        width: 150,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$valor',
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w800)),
                Text(rotulo, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      );

  Widget _hora(String rotulo, String chave, int atual, {int de = 0, int ate = 23}) =>
      ListTile(
        title: Text(rotulo),
        trailing: DropdownButton<int>(
          key: Key('plano-casa-$chave'),
          value: atual.clamp(de, ate),
          onChanged: _gravando
              ? null
              : (v) {
                  if (v == null || v == atual) return;
                  _gravar(chave, v, 'Salvo: $rotulo = $v.');
                },
          items: [
            for (var h = de; h <= ate; h++)
              DropdownMenuItem(value: h, child: Text(de == 0 ? '${h}h' : '$h')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = _resumo;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Casa no automático'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _carregando ? null : _carregar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null || r == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_erro ?? 'Não foi possível carregar.'),
                      TextButton(
                          onPressed: _carregar,
                          child: const Text('Tentar de novo')),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'Calendário da casa no app do cliente (Perfil > Casa no automático): limpezas dos planos, '
                        'cabaz semanal do mercado (um pedido antigo que se repete num dia da semana) e lembretes da '
                        'farmácia. O cabaz pede confirmação na véspera; sem confirmação NÃO compra nada. Confirmado, '
                        'vai para o carrinho e o cliente paga no checkout de sempre. Não muda nenhum valor cobrado ou pago.',
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: SwitchListTile(
                          key: const Key('plano-casa-ligar'),
                          value: r.ligado,
                          activeThumbColor: AppColors.primary,
                          onChanged: _gravando
                              ? null
                              : (v) => _gravar(kPlanoCasaChave, v,
                                  v ? 'Casa no automático LIGADA.' : 'Casa no automático DESLIGADA.'),
                          title: Text(r.ligado ? 'Ligado' : 'Desligado'),
                          subtitle: const Text(
                              'Desligado: o calendário some do app e os avisos (véspera e domingo) param.'),
                        ),
                      ),
                      Card(
                        child: Column(
                          children: [
                            _hora('Hora do aviso da véspera (Lisboa)', kPlanoCasaVesperaHora, r.vesperaHora),
                            _hora('Hora do resumo de domingo (Lisboa)', kPlanoCasaResumoHora, r.resumoHora),
                            _hora('Máximo de cabazes por cliente', kPlanoCasaMaxCabazes, r.maxCabazes, de: 1, ate: 10),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _numero('cabazes ativos', r.cabazesAtivos),
                          _numero('clientes com cabaz', r.clientesComCabaz),
                          _numero('querem o resumo de domingo', r.clientesResumo),
                          _numero('confirmados (30 dias)', r.confirmados30d),
                          _numero('pulados (30 dias)', r.saltados30d),
                          _numero('avisos da véspera (30 dias)', r.avisos30d),
                          _numero('resumos enviados (30 dias)', r.resumos30d),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const Expanded(
                            child: Text('Cabazes',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          ),
                          TextButton.icon(
                            key: const Key('plano-casa-exportar'),
                            onPressed: _cabazes.isEmpty ? null : _exportar,
                            icon: const Icon(Icons.download),
                            label: const Text('Exportar CSV'),
                          ),
                        ],
                      ),
                      if (_cabazes.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('Nenhum cabaz ainda.'),
                        ),
                      for (final c in _cabazes)
                        Card(
                          child: ListTile(
                            leading: Icon(Icons.shopping_basket_outlined,
                                color: c.ativo ? AppColors.primary : Colors.grey),
                            title: Text('${c.nome}${c.loja == null ? '' : ' · ${c.loja}'}'),
                            subtitle: Text(
                              '${diaSemanaPtBr(c.diaSemana)} · ${c.itens} itens · próxima ${c.proximaEntrega ?? '—'}'
                              '${c.confirmadoPara != null ? ' (confirmada)' : ''} · cliente ${c.cliente} · '
                              '${c.confirmados} confirmados, ${c.saltados} pulados${c.ativo ? '' : ' · DESLIGADO'}',
                            ),
                            trailing: c.ativo
                                ? IconButton(
                                    key: Key('plano-casa-desligar-${c.id}'),
                                    tooltip: 'Desligar este cabaz',
                                    icon: const Icon(Icons.power_settings_new),
                                    onPressed: _gravando
                                        ? null
                                        : () => _desligarCabaz(c),
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}
