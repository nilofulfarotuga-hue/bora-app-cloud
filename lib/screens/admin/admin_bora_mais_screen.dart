// PAINEL ADMIN (PT-BR) — Bora+ (nota-90 B32, 06/12/2026). DINHEIRO.
// Assinatura do cliente: 4,99 €/mês ou 49,99 €/ano (IVA incluído), entrega grátis (a taxa base
// dos primeiros 4 km) em pedidos de restaurantes, mercados e lojas a partir de 15 €. O
// entregador recebe o mesmo: a entrega grátis é custo do Bora (sai da comissão).
// Aqui o admin:
//   · VÊ o mês (assinantes, receita, IVA, custo das entregas grátis, saldo) em hora de Lisboa;
//   · LIGA/DESLIGA (platform_settings.feature_bora_mais, nasce desligado);
//   · EDITA preços, pedido mínimo e o primeiro mês grátis (nasce desligado);
//   · EXPORTA a lista de assinaturas em CSV (planilha) para a área de transferência.
// Assinaturas e pedidos de TESTE ficam fora das contas do mês (aparecem na lista com "teste").
// RPCs: admin_bora_mais_resumo / admin_bora_mais_lista / admin_bora_mais_configurar
// (supabase/migrations/PROPOSTA_20261206_nota90_b32_parte1_bora_mais.sql).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/hora_lisboa.dart';

String _eurAdmin(Object? cents) {
  final c = cents is num ? cents.toInt() : int.tryParse('${cents ?? ''}') ?? 0;
  final sinal = c < 0 ? '-' : '';
  return '$sinal${c.abs() ~/ 100},${(c.abs() % 100).toString().padLeft(2, '0')} €';
}

/// "4,99" ou "4.99" → 499. Null se não for um valor válido.
int? centsDeTexto(String texto) {
  final t = texto.trim().replaceAll('€', '').trim().replaceAll(',', '.');
  final v = double.tryParse(t);
  if (v == null || v < 0) return null;
  return (v * 100).round();
}

String _estadoPtBr(Object? e) => switch ('$e') {
      'por_pagar' => 'aguardando pagamento',
      'em_teste' => 'período grátis',
      'ativa' => 'ativa',
      'a_terminar' => 'cancelada (até o fim do período)',
      'terminada' => 'terminada',
      'falhou' => 'cobrança falhou',
      'anulada' => 'anulada',
      final x => x,
    };

/// CSV (planilha) das assinaturas, separador ';' (o Excel em português abre direto).
String csvBoraMais(List<Map<String, dynamic>> linhas) {
  String c(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ')}"';
  String e(Object? cents) {
    final n = cents is num ? cents.toInt() : 0;
    return '${n ~/ 100},${(n % 100).toString().padLeft(2, '0')}';
  }

  final b = StringBuffer(
      'email;user_id;plano;estado;preco_eur;pago_eur;inicio_lisboa;fim_periodo_lisboa;cancelada_em_lisboa;entregas_gratis;poupado_eur;teste;stripe_conta;stripe_assinatura\n');
  for (final l in linhas) {
    final poupado = l['poupado'] is num ? ((l['poupado'] as num) * 100).round() : 0;
    b.writeln([
      c(l['email']), c(l['user_id']), c(l['plano']), c(_estadoPtBr(l['estado'])),
      c(e(l['preco_cents'])), c(e(l['pago_cents'])),
      c(dataHoraLisboa(l['inicio_em'])), c(dataHoraLisboa(l['fim_periodo'])),
      c(l['cancelada_em'] == null ? '' : dataHoraLisboa(l['cancelada_em'])),
      c(l['entregas_gratis']), c(e(poupado)), c(l['teste'] == true ? 'sim' : 'não'),
      c(l['stripe_account']), c(l['stripe_subscription_id']),
    ].join(';'));
  }
  return b.toString();
}

class AdminBoraMaisScreen extends StatefulWidget {
  const AdminBoraMaisScreen({super.key, this.lerResumo, this.lerLista, this.configurar});

  /// Para testes: lê sem servidor.
  final Future<Object?> Function()? lerResumo;
  final Future<Object?> Function()? lerLista;

  /// Para testes: grava sem servidor.
  final Future<Object?> Function({bool? ligado, Map<String, dynamic>? config})? configurar;

  @override
  State<AdminBoraMaisScreen> createState() => _AdminBoraMaisScreenState();
}

class _AdminBoraMaisScreenState extends State<AdminBoraMaisScreen> {
  bool _carregando = true;
  String? _erro;
  Map<String, dynamic> _r = const {};
  List<Map<String, dynamic>> _lista = const [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<Object?> _resumoServidor() => Supabase.instance.client.rpc('admin_bora_mais_resumo');
  Future<Object?> _listaServidor() =>
      Supabase.instance.client.rpc('admin_bora_mais_lista', params: {'p_limite': 2000});
  Future<Object?> _gravarServidor({bool? ligado, Map<String, dynamic>? config}) =>
      Supabase.instance.client
          .rpc('admin_bora_mais_configurar', params: {'p_ligado': ligado, 'p_config': config});

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await (widget.lerResumo ?? _resumoServidor)();
      final l = await (widget.lerLista ?? _listaServidor)();
      if (!mounted) return;
      setState(() {
        _r = r is Map ? Map<String, dynamic>.from(r) : const {};
        _lista = [
          for (final x in (l is List ? l : const []))
            if (x is Map) Map<String, dynamic>.from(x),
        ];
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar (a migração do Bora+ já foi aplicada?): $e';
        _carregando = false;
      });
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _configurar({bool? ligado, Map<String, dynamic>? config}) async {
    try {
      await (widget.configurar ?? _gravarServidor)(ligado: ligado, config: config);
      await _carregar();
      _aviso('Salvo.');
    } catch (e) {
      _aviso('Não foi salvo (valores fora dos limites?): $e');
    }
  }

  Map<String, dynamic> get _cfg =>
      _r['config'] is Map ? Map<String, dynamic>.from(_r['config'] as Map) : const {};

  Future<void> _editar() async {
    final mensal = TextEditingController(text: _eurAdmin(_cfg['preco_mensal_cents']).replaceAll(' €', ''));
    final anual = TextEditingController(text: _eurAdmin(_cfg['preco_anual_cents']).replaceAll(' €', ''));
    final minimo = TextEditingController(text: _eurAdmin(_cfg['pedido_minimo_cents']).replaceAll(' €', ''));
    final dias = TextEditingController(text: '${_cfg['dias_gratis'] ?? 30}');
    var gratis = _cfg['primeiro_mes_gratis'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Valores do Bora+'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                key: const Key('admin_bora_mais_mensal'),
                controller: mensal,
                decoration: const InputDecoration(labelText: 'Preço mensal (€, com IVA)'),
              ),
              TextField(
                key: const Key('admin_bora_mais_anual'),
                controller: anual,
                decoration: const InputDecoration(labelText: 'Preço anual (€, com IVA)'),
              ),
              TextField(
                key: const Key('admin_bora_mais_minimo'),
                controller: minimo,
                decoration: const InputDecoration(labelText: 'Pedido mínimo para entrega grátis (€)'),
              ),
              SwitchListTile(
                key: const Key('admin_bora_mais_gratis'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Primeiro mês grátis'),
                subtitle: const Text('Só para quem nunca teve Bora+'),
                value: gratis,
                onChanged: (v) => setD(() => gratis = v),
              ),
              TextField(
                controller: dias,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Dias grátis (1 a 90)'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Preço novo vale para quem assinar depois; quem já assinou fica com o seu.',
                style: TextStyle(fontSize: 12),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            TextButton(
              key: const Key('admin_bora_mais_salvar'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final m = centsDeTexto(mensal.text);
    final a = centsDeTexto(anual.text);
    final mi = centsDeTexto(minimo.text);
    final d = int.tryParse(dias.text.trim());
    if (m == null || a == null || mi == null || d == null) {
      _aviso('Valores inválidos: use números como 4,99.');
      return;
    }
    await _configurar(config: {
      'preco_mensal_cents': m,
      'preco_anual_cents': a,
      'pedido_minimo_cents': mi,
      'primeiro_mes_gratis': gratis,
      'dias_gratis': d,
    });
  }

  Future<void> _exportar() async {
    await Clipboard.setData(ClipboardData(text: csvBoraMais(_lista)));
    _aviso('CSV copiado (${_lista.length} assinaturas). Cole numa planilha.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = _r['ligado'] == true;
    Widget numero(String titulo, String valor, {Key? key}) => Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 4),
              Text(valor, key: key, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ]),
          ),
        );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bora+ (assinatura)'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            key: const Key('admin_bora_mais_exportar'),
            tooltip: 'Exportar CSV (planilha)',
            icon: const Icon(Icons.download_outlined),
            onPressed: _lista.isEmpty ? null : _exportar,
          ),
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _carregar),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_erro!)))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: SwitchListTile(
                        key: const Key('admin_bora_mais_interruptor'),
                        title: const Text('Bora+ ligado'),
                        subtitle: Text(ligado
                            ? 'Clientes podem assinar e os pedidos de assinantes têm entrega grátis.'
                            : 'Desligado: ninguém assina e nenhum pedido tem desconto (quem já assina ainda pode cancelar no app).'),
                        value: ligado,
                        onChanged: (v) => _configurar(ligado: v),
                      ),
                    ),
                    Card(
                      child: ListTile(
                        title: const Text('Valores'),
                        subtitle: Text(
                          'Mensal ${_eurAdmin(_cfg['preco_mensal_cents'])} · anual ${_eurAdmin(_cfg['preco_anual_cents'])} '
                          '(IVA incluído) · pedido mínimo ${_eurAdmin(_cfg['pedido_minimo_cents'])} · '
                          'primeiro mês grátis: ${_cfg['primeiro_mes_gratis'] == true ? 'ligado (${_cfg['dias_gratis']} dias)' : 'desligado'}',
                        ),
                        trailing: TextButton(
                          key: const Key('admin_bora_mais_editar'),
                          onPressed: _editar,
                          child: const Text('Editar'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Este mês (hora de Lisboa, sem testes)',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    // Dois por linha no telemóvel, mais no ecrã largo; a altura é a do conteúdo.
                    LayoutBuilder(
                      builder: (ctx, c) {
                        final largura = c.maxWidth >= 700 ? (c.maxWidth - 24) / 4 : (c.maxWidth - 8) / 2;
                        Widget caixa(Widget w) => SizedBox(width: largura, child: w);
                        return Wrap(spacing: 8, runSpacing: 8, children: [
                          caixa(numero('Assinantes ativos', '${_r['ativas'] ?? 0}', key: const Key('admin_bora_mais_ativas'))),
                          caixa(numero('Em período grátis', '${_r['em_teste'] ?? 0}')),
                          caixa(numero('Cancelados (até o fim)', '${_r['a_terminar'] ?? 0}')),
                          caixa(numero('Cobrança falhou', '${_r['com_falha'] ?? 0}')),
                          caixa(numero('Receita do mês (já sem reembolsos)', _eurAdmin(_r['receita_mes_cents']),
                              key: const Key('admin_bora_mais_receita'))),
                          caixa(numero('Reembolsos e disputas', _eurAdmin(_r['reembolsos_mes_cents']),
                              key: const Key('admin_bora_mais_reembolsos'))),
                          caixa(numero('IVA dentro da receita', _eurAdmin(_r['iva_mes_cents']))),
                          caixa(numero('Custo das entregas grátis', _eurAdmin(_r['custo_entregas_mes_cents']),
                              key: const Key('admin_bora_mais_custo'))),
                          caixa(numero('Entregas grátis', '${_r['entregas_gratis_mes'] ?? 0}')),
                        ]);
                      },
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: ListTile(
                        title: const Text('Saldo do mês (receita sem IVA − custo das entregas)'),
                        trailing: Text(_eurAdmin(_r['saldo_mes_cents']),
                            key: const Key('admin_bora_mais_saldo'),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Assinaturas (${_lista.length})', style: Theme.of(context).textTheme.titleMedium),
                    if (_lista.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Ainda não há assinaturas.'),
                      ),
                    for (final l in _lista)
                      ListTile(
                        dense: true,
                        title: Text('${l['email'] ?? l['user_id']}${l['teste'] == true ? ' (teste)' : ''}'),
                        subtitle: Text(
                          '${l['plano']} · ${_estadoPtBr(l['estado'])} · até ${dataHoraLisboa(l['fim_periodo'])} · '
                          '${l['entregas_gratis'] ?? 0} entregas grátis',
                        ),
                        trailing: Text(_eurAdmin(l['pago_cents'])),
                      ),
                  ],
                ),
    );
  }
}
