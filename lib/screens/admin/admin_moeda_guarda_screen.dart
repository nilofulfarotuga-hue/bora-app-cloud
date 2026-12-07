// Moeda da Guarda (06/12/2026, missão nota-90, B36) — painel admin, PT-BR.
//
// Os tokens do Bora também no balcão das lojas parceiras que aderirem. Aqui o Danilo:
//   * liga/desliga a função (feature_moeda_guarda, nasce DESLIGADA) — pede confirmação;
//   * vê os totais do período: compras, quanto o Bora devolve às lojas (descontos pagos com
//     tokens) e quanto as lojas pagam ao Bora (tokens ganhos pelos clientes);
//   * vê as lojas que aderiram, liga/desliga/bloqueia cada uma e muda os limites dela;
//   * muda os limites gerais (valores moeda_*), cada mudança auditada;
//   * vê cada compra no balcão, anula uma compra registada errada e exporta CSV;
//   * vê as recusas por motivo (código errado, conta da própria loja, limites…).
//
// Fonte: RPCs admin_moeda_painel / admin_moeda_loja / admin_moeda_anular (só admin) e
// admin_update_setting (a de sempre, que audita). ATENÇÃO: mexe em dinheiro.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../services/admin_export_service.dart';
import '../../services/fatura_nif_service.dart' show ChamadaRpc;
import '../../utils/euros.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// Os limites gerais editáveis neste ecrã: (chave, rótulo PT-BR, é em cêntimos?).
const List<(String, String, bool)> kMoedaGuardaLimites = [
  ('moeda_max_compra_cents', 'Valor máximo de uma compra no balcão', true),
  ('moeda_max_compras_cliente_loja_dia', 'Compras por cliente, por loja e por dia', false),
  ('moeda_max_tokens_ganhos_cliente_dia', 'Tokens que um cliente pode ganhar por dia', false),
  ('moeda_max_desconto_cliente_dia_cents', 'Desconto máximo com tokens por cliente e por dia', true),
  ('moeda_max_desconto_loja_dia_cents', 'Desconto máximo com tokens por loja e por dia', true),
  ('moeda_max_codigos_errados_hora', 'Códigos errados por pessoa da loja por hora (antes de bloquear)', false),
  ('moeda_codigo_validade_seg', 'Segundos que vale cada código (QR) do cliente', false),
];

/// O motivo de uma recusa, em PT-BR simples.
String moedaGuardaMotivoAdmin(String motivo) {
  switch (motivo) {
    case 'nao_existe':
      return 'Código inventado ou digitado errado';
    case 'ja_usado':
      return 'Código já usado';
    case 'expirado':
      return 'Código vencido (o cliente tinha um novo)';
    case 'conta_da_propria_loja':
      return 'Loja tentou registrar na conta de alguém da própria loja';
    case 'loja_nao_aderiu':
      return 'Loja não aderiu (ela precisa aceitar os termos no app de parceiro)';
    case 'valor_invalido':
      return 'Valor inválido (zero ou acima do máximo)';
    case 'limite_compras_dia':
      return 'Cliente no limite de compras do dia';
    case 'demasiados_codigos_errados':
      return 'Pessoa da loja bloqueada por códigos errados';
    case 'saldo_mudou':
      return 'Saldo do cliente mudou no meio';
    default:
      return motivo;
  }
}

class AdminMoedaGuardaScreen extends StatefulWidget {
  const AdminMoedaGuardaScreen({super.key, this.rpc});

  /// Só para testes: servidor a fingir.
  final ChamadaRpc? rpc;

  @override
  State<AdminMoedaGuardaScreen> createState() => _AdminMoedaGuardaScreenState();
}

class _AdminMoedaGuardaScreenState extends State<AdminMoedaGuardaScreen> {
  Map<String, dynamic>? _p;
  String? _erro;
  bool _aCarregar = true;

  Future<dynamic> _rpc(String f, Map<String, dynamic> p) =>
      (widget.rpc ?? (f, p) => Supabase.instance.client.rpc(f, params: p))(f, p);

  @override
  void initState() {
    super.initState();
    _recarregar();
  }

  Future<void> _recarregar() async {
    setState(() => _aCarregar = true);
    try {
      final r = await _rpc('admin_moeda_painel', {'p_desde': null, 'p_ate': null});
      if (!mounted) return;
      setState(() {
        _p = r is Map ? Map<String, dynamic>.from(r) : null;
        _erro = _p == null ? 'Resposta vazia do servidor.' : null;
        _aCarregar = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não foi possível carregar (a migração do B36 já foi aplicada?): $e';
        _aCarregar = false;
      });
    }
  }

  void _aviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _gravarDefinicao(String chave, Object valor) async {
    try {
      await _rpc('admin_update_setting', {'p_key': chave, 'p_value': valor});
      await _recarregar();
    } catch (e) {
      _aviso('Não foi possível salvar: $e');
    }
  }

  Future<void> _ligarFuncao(bool ligar) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ligar ? 'Ligar a Moeda da Guarda?' : 'Desligar a Moeda da Guarda?'),
        content: Text(ligar
            ? 'ISTO MEXE EM DINHEIRO. Ligado, as lojas que aderirem passam a registrar compras no balcão: '
                'o cliente ganha tokens (a loja paga no acerto semanal) e pode usar tokens '
                '(o Bora devolve o desconto à loja no acerto). Confirma?'
            : 'Desligado, ninguém registra compras novas no balcão. O que já foi registrado continua no acerto.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ligar ? 'Ligar' : 'Desligar')),
        ],
      ),
    );
    if (ok == true) await _gravarDefinicao('feature_moeda_guarda', ligar);
  }

  Future<int?> _pedirNumero(String titulo, num? atual, {bool euros = false}) async {
    final c = TextEditingController(
        text: atual == null ? '' : (euros ? (atual / 100).toStringAsFixed(2).replaceAll('.', ',') : '$atual'));
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
              helperText: euros ? 'Em euros (ex.: 50,00). Vazio = usar o valor geral.' : 'Número inteiro.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (v == null) return null;
    final t = v.trim().replaceAll(',', '.');
    if (t.isEmpty) return -1; // vazio = valor geral
    final n = double.tryParse(t);
    if (n == null || n < 0) {
      _aviso('Valor inválido.');
      return null;
    }
    return euros ? (n * 100).round() : n.round();
  }

  Future<void> _editarLimiteGeral(String chave, String rotulo, bool euros) async {
    final atual = (_p?['definicoes'] as Map?)?[chave];
    final v = await _pedirNumero(rotulo, atual is num ? atual : num.tryParse('$atual'), euros: euros);
    if (v == null || v < 0) return;
    await _gravarDefinicao(chave, v);
  }

  Future<void> _loja(Map l, {bool? ativo, bool? bloqueada, bool editar = false}) async {
    int? maxCompra = (l['max_compra_cents'] as num?)?.toInt();
    int? maxDesc = (l['max_desconto_dia_cents'] as num?)?.toInt();
    if (editar) {
      final a = await _pedirNumero('Valor máximo de uma compra nesta loja', maxCompra, euros: true);
      if (a == null) return;
      final b = await _pedirNumero('Desconto máximo com tokens por dia nesta loja', maxDesc, euros: true);
      if (b == null) return;
      maxCompra = a < 0 ? null : a;
      maxDesc = b < 0 ? null : b;
    }
    try {
      final r = await _rpc('admin_moeda_loja', {
        'p_restaurant_id': l['restaurant_id'],
        'p_ativo': ativo ?? l['ativo'],
        'p_bloqueada': bloqueada ?? l['bloqueada_admin'],
        'p_max_compra_cents': maxCompra,
        'p_max_desconto_dia_cents': maxDesc,
      });
      if (r is Map && r['ok'] != true) _aviso('Recusado: ${moedaGuardaMotivoAdmin('${r['motivo']}')}');
      await _recarregar();
    } catch (e) {
      _aviso('Não foi possível salvar: $e');
    }
  }

  Future<void> _anular(Map m) async {
    final c = TextEditingController();
    final motivo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Anular esta compra?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Devolve ao cliente os ${m['tokens_usados']} tokens usados e retira os ${m['tokens_ganhos']} '
              'tokens ganhos. Sai do acerto da loja (se a semana ainda não foi paga).'),
          TextField(controller: c, decoration: const InputDecoration(labelText: 'Motivo (obrigatório)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Anular')),
        ],
      ),
    );
    if (motivo == null) return;
    try {
      final r = await _rpc('admin_moeda_anular', {'p_movimento_id': m['id'], 'p_motivo': motivo});
      if (r is Map && r['ok'] != true) {
        _aviso(switch (r['motivo']) {
          'tokens_ganhos_ja_gastos' => 'Não dá: o cliente já gastou os tokens que ganhou nesta compra.',
          'acerto_ja_pago' => 'Não dá: o acerto dessa semana já foi pago.',
          'motivo_obrigatorio' => 'Escreva o motivo (3 letras ou mais).',
          _ => 'Recusado: ${r['motivo']}',
        });
      }
      await _recarregar();
    } catch (e) {
      _aviso('Não foi possível anular: $e');
    }
  }

  Future<void> _exportar() async {
    final movs = ((_p?['movimentos'] as List?) ?? const []).cast<Map>();
    if (movs.isEmpty) {
      _aviso('Nada para exportar.');
      return;
    }
    await AdminExportService.instance.exportCsv(
      filename: 'moeda_guarda_${DateTime.now().millisecondsSinceEpoch}.csv',
      headers: const ['quando (Lisboa)', 'loja', 'cliente', 'valor compra €', 'desconto €', 'tokens usados',
                      'pago €', 'tokens ganhos', 'loja paga €', 'estado', 'motivo anulação'],
      rows: [
        for (final m in movs)
          [
            dataHoraLisboa('${m['criado_em']}'), m['loja'], m['user_id'],
            ((m['valor_compra_cents'] as num? ?? 0) / 100).toStringAsFixed(2),
            ((m['desconto_cents'] as num? ?? 0) / 100).toStringAsFixed(2), m['tokens_usados'],
            ((m['valor_pago_cents'] as num? ?? 0) / 100).toStringAsFixed(2), m['tokens_ganhos'],
            m['custo_tokens_ganhos_eur'], m['estado'], m['motivo_anulacao'] ?? '',
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Moeda da Guarda', actions: [
        IconButton(
            key: const Key('admin_moeda_exportar'),
            tooltip: 'Exportar CSV',
            onPressed: _exportar,
            icon: const Icon(Icons.download)),
        IconButton(tooltip: 'Atualizar', onPressed: _recarregar, icon: const Icon(Icons.refresh)),
      ]),
      body: _aCarregar
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Padding(padding: const EdgeInsets.all(Spacing.xxl), child: Text(_erro!)))
              : _corpo(),
    );
  }

  Widget _corpo() {
    final p = _p!;
    final t = (p['totais'] as Map?) ?? const {};
    final lojas = ((p['lojas'] as List?) ?? const []).cast<Map>();
    final movs = ((p['movimentos'] as List?) ?? const []).cast<Map>();
    final recusas = ((p['recusas'] as Map?) ?? const {});
    final defs = ((p['definicoes'] as Map?) ?? const {});
    num n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
    return RefreshIndicator(
      onRefresh: _recarregar,
      child: ListView(
        padding: const EdgeInsets.all(Spacing.lg),
        children: [
          SwitchListTile.adaptive(
            key: const Key('admin_moeda_interruptor'),
            value: p['ligado'] == true,
            onChanged: _ligarFuncao,
            title: const Text('Moeda da Guarda ligada', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Tokens do Bora no balcão das lojas parceiras que aderirem. Mexe em dinheiro.'),
          ),
          const Divider(),
          Text('Últimos 7 dias (${p['desde']} a ${p['ate']})',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Spacing.sm),
          Wrap(spacing: Spacing.md, runSpacing: Spacing.md, children: [
            _Numero('Compras no balcão', '${t['compras'] ?? 0}'),
            _Numero('Vendas registradas', eurCents(n(t['vendas_cents']))),
            _Numero('Bora devolve às lojas (descontos)', eur(n(t['bora_paga_lojas_eur']))),
            _Numero('Lojas pagam ao Bora (tokens ganhos)', eur(n(t['lojas_pagam_bora_eur']))),
            _Numero('Tokens ganhos', '${t['tokens_ganhos'] ?? 0}'),
            _Numero('Tokens usados', '${t['tokens_usados'] ?? 0}'),
          ]),
          if (recusas.isNotEmpty) ...[
            const SizedBox(height: Spacing.lg),
            Text('Recusas (auditoria)', style: Theme.of(context).textTheme.titleSmall),
            for (final e in recusas.entries)
              Text('• ${moedaGuardaMotivoAdmin('${e.key}')}: ${e.value}'),
          ],
          const Divider(height: Spacing.xxxl),
          Text('Lojas (${lojas.length})', style: Theme.of(context).textTheme.titleMedium),
          if (lojas.isEmpty) const Text('Nenhuma loja aderiu ainda. A loja adere na app de parceiro (separador Loja).'),
          for (final l in lojas)
            Card(
              child: ListTile(
                title: Text('${l['nome']}'),
                subtitle: Text([
                  l['bloqueada_admin'] == true ? 'BLOQUEADA pelo admin' : (l['ativo'] == true ? 'Ativa' : 'Saiu'),
                  '${l['compras']} compras no período',
                  'máx. compra: ${l['max_compra_cents'] == null ? 'geral' : eurCents(n(l['max_compra_cents']))}',
                  'máx. desconto/dia: ${l['max_desconto_dia_cents'] == null ? 'geral' : eurCents(n(l['max_desconto_dia_cents']))}',
                ].join(' · ')),
                trailing: PopupMenuButton<String>(
                  onSelected: (o) => switch (o) {
                    'ligar' => _loja(l, ativo: true, bloqueada: false),
                    'desligar' => _loja(l, ativo: false),
                    'bloquear' => _loja(l, ativo: false, bloqueada: true),
                    _ => _loja(l, editar: true),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'ligar', child: Text('Ligar (e desbloquear)')),
                    PopupMenuItem(value: 'desligar', child: Text('Desligar')),
                    PopupMenuItem(value: 'bloquear', child: Text('Bloquear (a loja não volta sozinha)')),
                    PopupMenuItem(value: 'limites', child: Text('Editar limites desta loja')),
                  ],
                ),
              ),
            ),
          const Divider(height: Spacing.xxxl),
          Text('Limites gerais', style: Theme.of(context).textTheme.titleMedium),
          for (final (chave, rotulo, euros) in kMoedaGuardaLimites)
            ListTile(
              dense: true,
              title: Text(rotulo),
              subtitle: Text(chave),
              trailing: Text(euros ? eurCents(n(defs[chave])) : '${defs[chave] ?? '—'}'),
              onTap: () => _editarLimiteGeral(chave, rotulo, euros),
            ),
          const Text('Ganho: ROUND(valor pago em dinheiro × client_token_award_pct). Uso: no máximo '
              'token_balance_max_use_pct do valor dos tokens do cliente. Valor do token: token_value_cents_x100.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
          const Divider(height: Spacing.xxxl),
          Text('Compras no balcão (${movs.length})', style: Theme.of(context).textTheme.titleMedium),
          for (final m in movs)
            ListTile(
              dense: true,
              title: Text('${m['loja']} · ${eurCents(n(m['valor_compra_cents']))}'
                  '${m['estado'] == 'anulado' ? ' · ANULADA' : ''}'),
              subtitle: Text('${dataHoraLisboa('${m['criado_em']}')} · desconto ${eurCents(n(m['desconto_cents']))} '
                  '(${m['tokens_usados']} tokens) · ganhou ${m['tokens_ganhos']} tokens'
                  '${m['motivo_anulacao'] != null ? ' · motivo: ${m['motivo_anulacao']}' : ''}'),
              trailing: m['estado'] == 'registado'
                  ? TextButton(onPressed: () => _anular(m), child: const Text('Anular'))
                  : null,
            ),
        ],
      ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor);
  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Container(
        width: 170,
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(valor, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(rotulo, style: const TextStyle(fontSize: 12)),
        ]),
      );
}
