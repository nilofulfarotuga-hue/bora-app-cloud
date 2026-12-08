// lib/widgets/admin/admin_checkin_niveis_card.dart
//
// Painel (PT-BR) — níveis de pedidos dos prêmios do check-in (regra do Danilo,
// 08/12/2026, missão checkin-niveis). Edita o setting `checkin_niveis_pedidos`
// (platform_settings, jsonb) pela RPC `admin_update_setting`, que exige admin e
// grava a mudança no registro de auditoria (admin_audit_log).
//
// A regra (quem decide é o servidor: _checkin_niveis, _checkin_pedidos_validos,
// _checkin_pedidos_precisos):
//  - contam pedidos entregues e pagos nos últimos N dias, cada um com pelo menos
//    X em produtos (orders.subtotal), sem o pedido em que se usou um prêmio;
//  - prêmio pequeno (valor < médio_desde) pede P pedidos; médio (até grande_desde)
//    pede M; grande (>= grande_desde, e sempre limpeza/lavagem) pede G.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';

/// Os valores de `checkin_niveis_pedidos`, com os padrões de 08/12/2026.
class NiveisCheckin {
  const NiveisCheckin({
    this.ativo = true,
    this.dias = 30,
    this.minimoProdutosCents = 1000,
    this.medioDesdeCents = 650,
    this.grandeDesdeCents = 1000,
    this.pedidosPequeno = 1,
    this.pedidosMedio = 2,
    this.pedidosGrande = 3,
  });

  final bool ativo;
  final int dias;
  final int minimoProdutosCents;
  final int medioDesdeCents;
  final int grandeDesdeCents;
  final int pedidosPequeno;
  final int pedidosMedio;
  final int pedidosGrande;

  static int _i(dynamic v, int d) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? d;

  factory NiveisCheckin.fromJson(dynamic v) {
    const p = NiveisCheckin();
    if (v is! Map) return p;
    final m = v.cast<String, dynamic>();
    return NiveisCheckin(
      ativo: m['ativo'] is bool ? m['ativo'] as bool : p.ativo,
      dias: _i(m['dias'], p.dias),
      minimoProdutosCents: _i(m['minimo_produtos_cents'], p.minimoProdutosCents),
      medioDesdeCents: _i(m['medio_desde_cents'], p.medioDesdeCents),
      grandeDesdeCents: _i(m['grande_desde_cents'], p.grandeDesdeCents),
      pedidosPequeno: _i(m['pedidos_pequeno'], p.pedidosPequeno),
      pedidosMedio: _i(m['pedidos_medio'], p.pedidosMedio),
      pedidosGrande: _i(m['pedidos_grande'], p.pedidosGrande),
    );
  }

  Map<String, dynamic> toJson() => {
        'ativo': ativo,
        'dias': dias,
        'minimo_produtos_cents': minimoProdutosCents,
        'medio_desde_cents': medioDesdeCents,
        'grande_desde_cents': grandeDesdeCents,
        'pedidos_pequeno': pedidosPequeno,
        'pedidos_medio': pedidosMedio,
        'pedidos_grande': pedidosGrande,
      };

  /// O que está errado (PT-BR), ou `null` se dá para salvar.
  String? get erro {
    if (dias < 1 || dias > 365) return 'Os dias têm de ficar entre 1 e 365.';
    if (minimoProdutosCents < 0) return 'O mínimo em produtos não pode ser negativo.';
    if (medioDesdeCents <= 0 || grandeDesdeCents <= 0) return 'Os limites dos níveis têm de ser maiores que 0 €.';
    if (medioDesdeCents >= grandeDesdeCents) {
      return 'O prêmio médio tem de começar abaixo do grande (médio desde < grande desde).';
    }
    for (final n in [pedidosPequeno, pedidosMedio, pedidosGrande]) {
      if (n < 1 || n > 20) return 'Cada nível pede de 1 a 20 pedidos.';
    }
    return null;
  }
}

/// "10,00" → 1000; "6,5" → 650; inválido → null.
int? centsDeTexto(String t) {
  final s = t.trim().replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.');
  final v = double.tryParse(s);
  if (v == null || v < 0) return null;
  return (v * 100).round();
}

String textoDeCents(int c) => (c / 100).toStringAsFixed(2).replaceAll('.', ',');

/// Linhas da lista de clientes do check-in (PT-BR): pedidos válidos e, por
/// prêmio esperando pedido, quantos faltam. [v] = a entrada de um cliente em
/// `admin_checkin_pedidos` ({validos, espera: [{titulo, pedidos_precisos, pedidos_faltam}]}).
List<String> linhasPedidosCheckin(dynamic v) {
  if (v is! Map) return const [];
  final validos = v['validos'];
  final linhas = <String>['Pedidos válidos: ${validos ?? 0}'];
  final espera = v['espera'];
  if (espera is List) {
    for (final e in espera.whereType<Map>()) {
      final faltam = e['pedidos_faltam'] ?? 0;
      final precisos = e['pedidos_precisos'] ?? 0;
      linhas.add('Esperando pedido: ${e['titulo'] ?? 'prêmio'} — faltam $faltam de $precisos');
    }
  }
  return linhas;
}

class AdminCheckinNiveisCard extends StatefulWidget {
  const AdminCheckinNiveisCard({super.key, required this.valor, this.salvar, this.aoSalvar});

  /// O valor atual de `checkin_niveis_pedidos` (de admin_list_settings).
  final dynamic valor;

  /// Grava o jsonb. Por omissão `admin_update_setting('checkin_niveis_pedidos', …)`.
  final Future<void> Function(Map<String, dynamic> valor)? salvar;
  final VoidCallback? aoSalvar;

  @override
  State<AdminCheckinNiveisCard> createState() => _AdminCheckinNiveisCardState();
}

class _AdminCheckinNiveisCardState extends State<AdminCheckinNiveisCard> {
  late bool _ativo;
  final _dias = TextEditingController();
  final _minimo = TextEditingController();
  final _medio = TextEditingController();
  final _grande = TextEditingController();
  final _pPequeno = TextEditingController();
  final _pMedio = TextEditingController();
  final _pGrande = TextEditingController();
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _preencher(NiveisCheckin.fromJson(widget.valor));
  }

  void _preencher(NiveisCheckin n) {
    _ativo = n.ativo;
    _dias.text = '${n.dias}';
    _minimo.text = textoDeCents(n.minimoProdutosCents);
    _medio.text = textoDeCents(n.medioDesdeCents);
    _grande.text = textoDeCents(n.grandeDesdeCents);
    _pPequeno.text = '${n.pedidosPequeno}';
    _pMedio.text = '${n.pedidosMedio}';
    _pGrande.text = '${n.pedidosGrande}';
  }

  @override
  void dispose() {
    for (final c in [_dias, _minimo, _medio, _grande, _pPequeno, _pMedio, _pGrande]) {
      c.dispose();
    }
    super.dispose();
  }

  NiveisCheckin? _lerCampos() {
    final dias = int.tryParse(_dias.text.trim());
    final minimo = centsDeTexto(_minimo.text);
    final medio = centsDeTexto(_medio.text);
    final grande = centsDeTexto(_grande.text);
    final pp = int.tryParse(_pPequeno.text.trim());
    final pm = int.tryParse(_pMedio.text.trim());
    final pg = int.tryParse(_pGrande.text.trim());
    if ([dias, minimo, medio, grande, pp, pm, pg].contains(null)) return null;
    return NiveisCheckin(
      ativo: _ativo,
      dias: dias!,
      minimoProdutosCents: minimo!,
      medioDesdeCents: medio!,
      grandeDesdeCents: grande!,
      pedidosPequeno: pp!,
      pedidosMedio: pm!,
      pedidosGrande: pg!,
    );
  }

  Future<void> _salvar() async {
    final n = _lerCampos();
    final erro = n == null ? 'Preencha todos os campos com números.' : n.erro;
    setState(() => _erro = erro);
    if (erro != null || _salvando) return;
    setState(() => _salvando = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await (widget.salvar ??
          (v) => Supabase.instance.client
              .rpc('admin_update_setting', params: {'p_key': 'checkin_niveis_pedidos', 'p_value': v}))(n!.toJson());
      messenger?.showSnackBar(const SnackBar(content: Text('Níveis do check-in salvos (fica no registro de auditoria).')));
      widget.aoSalvar?.call();
    } catch (e) {
      setState(() => _erro = 'Não deu para salvar: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Widget _campo(String chave, TextEditingController c, String rotulo, String ajuda, {bool euros = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          key: Key('admin_niveis_$chave'),
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: rotulo,
            helperText: ajuda,
            helperMaxLines: 3,
            suffixText: euros ? '€' : null,
            isDense: true,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('admin_checkin_niveis'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Níveis de pedidos dos prêmios (regra de 08/12/2026)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            const Text(
              'Quantos pedidos o cliente precisa para liberar cada prêmio do check-in. Contam pedidos '
              'entregues e pagos (o pedido em que ele usa um prêmio não conta; limpezas concluídas e pagas contam). '
              'As regras públicas estão em boraguarda.com/regras-checkin.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.3),
            ),
            SwitchListTile(
              key: const Key('admin_niveis_ativo'),
              contentPadding: EdgeInsets.zero,
              value: _ativo,
              onChanged: (v) => setState(() => _ativo = v),
              title: const Text('Regra dos níveis ligada'),
              subtitle: const Text(
                  'Desligada: volta a regra antiga (1 pedido pago de qualquer valor nos últimos dias da janela do pedido pago).'),
            ),
            _campo('dias', _dias, 'Janela (dias)', 'Quantos dias para trás conta um pedido (padrão 30).'),
            _campo('minimo', _minimo, 'Mínimo em produtos por pedido', 'Valor só dos produtos (subtotal), sem entrega nem taxas. Padrão 10,00 €.',
                euros: true),
            _campo('medio', _medio, 'Prêmio médio a partir de', 'Abaixo disto o prêmio é pequeno (valor do prêmio na app). Padrão 6,50 €.',
                euros: true),
            _campo('grande', _grande, 'Prêmio grande a partir de', 'Daqui para cima é grande. Limpeza e lavagem são sempre grandes. Padrão 10,00 €.',
                euros: true),
            _campo('pequeno', _pPequeno, 'Pedidos para prêmio pequeno', 'Padrão 1.'),
            _campo('pmedio', _pMedio, 'Pedidos para prêmio médio', 'Padrão 2.'),
            _campo('pgrande', _pGrande, 'Pedidos para prêmio grande', 'Padrão 3.'),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_erro!, key: const Key('admin_niveis_erro'), style: TextStyle(color: Colors.red.shade800)),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('admin_niveis_salvar'),
                onPressed: _salvando ? null : _salvar,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(_salvando ? 'Salvando…' : 'Salvar níveis'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
