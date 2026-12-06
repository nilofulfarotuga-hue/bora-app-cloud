// PAINEL ADMIN (PT-BR) — Depois da entrega (missão nota-90-2026-12-05, bloco B22).
// A loja agradece ao cliente de um pedido entregue e cria cupões pagos por ela
// para quem já comprou (o valor usado sai do acerto semanal da loja numa linha
// própria, 'cupao_loja'). Aqui o admin:
//   · VÊ todos os cupões de todas as lojas (enviados, usados, quanto a loja pagou)
//     e quantos agradecimentos houve em 30 dias;
//   · LIGA/DESLIGA as duas funções (feature_agradecer_cliente, feature_cupoes_loja);
//   · CONFIGURA os limites (valor máximo, % máxima, cupões ativos por loja,
//     mensagens por dia, prazo para agradecer);
//   · DESLIGA um cupão de qualquer loja;
//   · EXPORTA a lista em CSV (planilha, copiada para a área de transferência).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../models/depois_entrega.dart';
import '../../utils/euros.dart' as euros;

/// As chaves que este ecrã lê e grava em platform_settings.
const kChavesDepoisEntrega = <String>[
  'feature_agradecer_cliente',
  'feature_cupoes_loja',
  'cupoes_loja_desconto_no_pagamento',
  'cupoes_loja_max_valor_cents',
  'cupoes_loja_max_pct',
  'cupoes_loja_max_ativos',
  'agradecer_max_por_dia',
  'agradecer_prazo_dias',
];

/// O que o ecrã lê da base (trocável nos testes).
class DadosDepoisEntregaAdmin {
  const DadosDepoisEntregaAdmin({
    required this.definicoes,
    required this.cupoes,
    this.agradecimentos30d = 0,
  });

  /// Valor de cada chave de [kChavesDepoisEntrega] que existe (texto).
  final Map<String, String> definicoes;
  final List<CupaoLoja> cupoes;
  final int agradecimentos30d;

  bool ligado(String chave) => definicoes[chave] == 'true';
}

Future<DadosDepoisEntregaAdmin> _lerDaBase() async {
  final sb = Supabase.instance.client;
  final cfg = await sb
      .from('platform_settings')
      .select('key, value')
      .inFilter('key', kChavesDepoisEntrega);
  final defs = <String, String>{
    for (final l in (cfg as List))
      '${l['key']}': '${l['value']}'.replaceAll('"', ''),
  };
  final r = await sb.rpc('admin_cupoes_loja_resumo');
  final m = r is Map ? r : const {};
  return DadosDepoisEntregaAdmin(
    definicoes: defs,
    agradecimentos30d:
        m['agradecimentos_30d'] is num ? (m['agradecimentos_30d'] as num).toInt() : 0,
    cupoes: [
      if (m['cupoes'] is List)
        for (final l in m['cupoes'] as List)
          if (l is Map) CupaoLoja.fromMap(l.cast<String, dynamic>()),
    ],
  );
}

Future<void> _gravarNaBase(String chave, Object valor) => Supabase.instance.client
    .rpc('admin_update_setting', params: {'p_key': chave, 'p_value': valor});

Future<bool> _desligarNaBase(String cupaoId) async {
  final r = await Supabase.instance.client
      .rpc('parceiro_desligar_cupao', params: {'p_cupao_id': cupaoId});
  return r is Map && r['ok'] == true;
}

class AdminDepoisEntregaScreen extends StatefulWidget {
  const AdminDepoisEntregaScreen(
      {super.key, this.ler, this.gravar, this.desligar});

  final Future<DadosDepoisEntregaAdmin> Function()? ler;
  final Future<void> Function(String chave, Object valor)? gravar;
  final Future<bool> Function(String cupaoId)? desligar;

  @override
  State<AdminDepoisEntregaScreen> createState() =>
      _AdminDepoisEntregaScreenState();
}

class _AdminDepoisEntregaScreenState extends State<AdminDepoisEntregaScreen> {
  bool _carregando = true;
  String? _erro;
  DadosDepoisEntregaAdmin? _dados;
  final Map<String, TextEditingController> _ctrl = {};

  static const _limites = <String, (String, int, int, int)>{
    // chave: (rótulo, mínimo, máximo, valor de recurso)
    'cupoes_loja_max_valor_cents': ('Valor máximo de um cupom (em centavos: 1000 = 10 €)', 50, 5000, 1000),
    'cupoes_loja_max_pct': ('Porcentagem máxima de um cupom (%)', 5, 50, 30),
    'cupoes_loja_max_ativos': ('Cupons ativos por loja ao mesmo tempo', 1, 10, 3),
    'agradecer_max_por_dia': ('Mensagens de agradecimento por loja em 24 h', 1, 500, 50),
    'agradecer_prazo_dias': ('Prazo para agradecer depois da entrega (dias)', 1, 30, 7),
  };

  Future<DadosDepoisEntregaAdmin> Function() get _ler => widget.ler ?? _lerDaBase;
  Future<void> Function(String, Object) get _gravar =>
      widget.gravar ?? _gravarNaBase;
  Future<bool> Function(String) get _desligar =>
      widget.desligar ?? _desligarNaBase;

  @override
  void initState() {
    super.initState();
    for (final k in _limites.keys) {
      _ctrl[k] = TextEditingController();
    }
    _carregar();
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final d = await _ler();
      if (!mounted) return;
      setState(() {
        _dados = d;
        _limites.forEach((k, v) {
          _ctrl[k]!.text = d.definicoes[k] ?? '${v.$4}';
        });
      });
    } catch (e) {
      if (mounted) {
        setState(() => _erro =
            'Não deu para ler. Se a migração do B22 ainda não foi aplicada, as funções de cupons não existem. ($e)');
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _aviso(String t, {bool erro = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t),
      backgroundColor: erro ? AppColors.error : AppColors.primary,
    ));
  }

  Future<void> _ligar(String chave, bool v) async {
    try {
      await _gravar(chave, v);
      _aviso(v ? '$chave ligado.' : '$chave desligado.');
      await _carregar();
    } catch (e) {
      _aviso('Erro ao gravar: $e', erro: true);
    }
  }

  Future<void> _gravarLimite(String chave) async {
    final (_, min, max, _) = _limites[chave]!;
    final n = int.tryParse(_ctrl[chave]!.text.trim());
    if (n == null || n < min || n > max) {
      _aviso('Use um número inteiro entre $min e $max.', erro: true);
      return;
    }
    try {
      await _gravar(chave, n);
      _aviso('Gravado: $chave = $n.');
      await _carregar();
    } catch (e) {
      _aviso('Erro ao gravar: $e', erro: true);
    }
  }

  Future<void> _desligarCupao(CupaoLoja c) async {
    try {
      final ok = await _desligar(c.id);
      _aviso(ok ? 'Cupom desligado.' : 'A base recusou desligar.', erro: !ok);
      if (ok) await _carregar();
    } catch (e) {
      _aviso('Erro ao desligar: $e', erro: true);
    }
  }

  Future<void> _exportar() async {
    final cupoes = _dados?.cupoes ?? const <CupaoLoja>[];
    await Clipboard.setData(ClipboardData(text: csvCupoesLoja(cupoes)));
    if (mounted) {
      _aviso('CSV copiado (${cupoes.length} cupons). Cole numa planilha.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Depois da entrega'),
        actions: [
          IconButton(
            key: const Key('admin_depois_entrega_exportar'),
            tooltip: 'Exportar CSV (planilha)',
            icon: const Icon(Icons.download_outlined),
            onPressed: _dados == null ? null : _exportar,
          ),
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _carregar,
          ),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Padding(padding: const EdgeInsets.all(16), child: Text(_erro!))
              : _corpo(),
    );
  }

  Widget _corpo() {
    final d = _dados!;
    final pagoPelasLojas =
        d.cupoes.fold<int>(0, (s, c) => s + c.descontadoCents);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'A loja pode agradecer ao cliente de um pedido entregue (a mensagem chega às notificações '
          'da app) e criar cupons pagos por ela para quem já comprou. O valor usado sai do acerto '
          'semanal da loja numa linha própria (cupao_loja, no razão — o livro de lançamentos). '
          'A loja nunca vê quem recebeu o cupom, só quantos.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        Text(
          'Agradecimentos nos últimos 30 dias: ${d.agradecimentos30d} · '
          'Cupons: ${d.cupoes.length} · Pago pelas lojas: ${euros.eurCents(pagoPelasLojas)}',
          key: const Key('admin_depois_entrega_resumo'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        SwitchListTile.adaptive(
          key: const Key('admin_agradecer_interruptor'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Agradecer ao cliente ligado'),
          subtitle: const Text(
              'feature_agradecer_cliente (interruptor em platform_settings). Desligado: o parceiro não vê o botão e a função recusa.'),
          value: d.ligado('feature_agradecer_cliente'),
          onChanged: (v) => _ligar('feature_agradecer_cliente', v),
        ),
        SwitchListTile.adaptive(
          key: const Key('admin_cupoes_interruptor'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Cupons da loja ligados'),
          subtitle: const Text(
              'feature_cupoes_loja. Mexe em dinheiro da loja (acerto semanal): só ligar com o "autorizo" do Danilo. '
              'Sozinho não basta: a loja só consegue criar cupons quando o desconto no pagamento (abaixo) também estiver LIGADO.'),
          value: d.ligado('feature_cupoes_loja'),
          onChanged: (v) => _ligar('feature_cupoes_loja', v),
        ),
        ListTile(
          key: const Key('admin_cupoes_no_pagamento'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            d.ligado('cupoes_loja_desconto_no_pagamento')
                ? Icons.check_circle
                : Icons.pause_circle_outline,
            color: d.ligado('cupoes_loja_desconto_no_pagamento')
                ? AppColors.primary
                : AppColors.textSecondary,
          ),
          title: Text(
              'Desconto no pagamento (checkout — a hora de pagar): ${d.ligado('cupoes_loja_desconto_no_pagamento') ? 'LIGADO' : 'DESLIGADO'}'),
          subtitle: const Text(
              'cupoes_loja_desconto_no_pagamento. Só se liga junto com a ligação do cupom ao create_order '
              '(ver POR-DECIDIR do B22). Até lá a criação de cupons é recusada (motivo pagamento_desligado) e nenhum cliente recebe aviso.'),
        ),
        const Divider(height: 24),
        const Text('Limites', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final e in _limites.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: Key('admin_limite_${e.key}'),
                  controller: _ctrl[e.key],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: e.value.$1,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                  onPressed: () => _gravarLimite(e.key),
                  child: const Text('Gravar')),
            ]),
          ),
        const Divider(height: 24),
        const Text('Cupons de todas as lojas',
            style: TextStyle(fontWeight: FontWeight.w700)),
        if (d.cupoes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('Nenhum cupom criado ainda.')),
          ),
        for (final c in d.cupoes) _linha(c),
      ],
    );
  }

  Widget _linha(CupaoLoja c) {
    final vale = c.valeAgora();
    return Card(
      child: ListTile(
        title: Text('${c.loja ?? c.restaurantId ?? ''} · ${c.valorTexto}'
            '${c.titulo == null ? '' : ' · ${c.titulo}'}'),
        subtitle: Text(
            'Enviado a ${c.enviados} · usado ${c.usados} · pago pela loja ${euros.eurCents(c.descontadoCents)}\n'
            '${vale ? 'Ativo' : (c.ativo ? 'Expirado' : 'Desligado')}'
            '${c.minPedidoCents > 0 ? ' · pedido mínimo ${euros.eurCents(c.minPedidoCents)}' : ''}'),
        isThreeLine: true,
        trailing: vale
            ? IconButton(
                key: Key('admin_cupao_desligar_${c.id}'),
                tooltip: 'Desligar o cupom',
                icon: const Icon(Icons.block),
                onPressed: () => _desligarCupao(c),
              )
            : null,
      ),
    );
  }
}
