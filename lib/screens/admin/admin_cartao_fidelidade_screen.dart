// PAINEL ADMIN (PT-BR) — Cartão de fidelidade das lojas (missão
// parceiros-fidelidade-relatorio-2026-12-05, BLOCO B3).
// Ver quais lojas ligaram o cartão, a regra de cada uma, os carimbos (selos) e os
// prêmios (ganhos, usados no pagamento, oferecidos à mão); ligar/desligar e mudar a
// regra por loja (RPC cartao_fidelidade_guardar, com auditoria em admin_audit_log).
// Desconto no pagamento (B4, AUTORIZO do Danilo 05/12/2026 09:18): o prêmio sai do
// total do cliente e do acerto (repasse semanal) da loja.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/cartao_fidelidade.dart';
import '../../services/cartao_fidelidade_service.dart';
import '../../widgets/cartao_fidelidade.dart';

/// Os textos do editor do cartão no painel (PT-BR). Vivem aqui, na pasta admin,
/// porque o widget é partilhado com o parceiro (PT-PT).
const CartaoFidelidadeTextos textosCartaoAdmin = CartaoFidelidadeTextos(
  titulo: 'Cartão de fidelidade',
  novidade: 'Novidade',
  explicacao:
      'Cada pedido entregue dá um carimbo (selo) ao cliente. Ao completar o cartão, o pedido seguinte dele tem o prêmio escolhido pela loja, descontado no acerto (repasse semanal) da loja.',
  ligado: 'Ligado: os clientes veem o cartão nesta loja.',
  desligado: 'Desligado: a loja fica como está.',
  aCompra: 'Na {0}ª compra',
  prato: 'Prato à escolha até',
  desconto: 'Desconto',
  valor: 'Valor',
  resumo: '{0} clientes com carimbos · {1} prêmios ganhos · {2} oferecidos',
  erro: 'Não deu para salvar. Tente de novo.',
  escolher: 'Escolher regras e ligar',
  ligarBotao: 'Ligar o cartão',
  cancelar: 'Cancelar',
  regras: 'Regra da loja',
  exemplo: 'ASSIM O CLIENTE VÊ O CARTÃO',
  premioNa: 'Na {0}ª compra: {1}',
);

class AdminCartaoFidelidadeScreen extends StatefulWidget {
  const AdminCartaoFidelidadeScreen({super.key});

  @override
  State<AdminCartaoFidelidadeScreen> createState() =>
      _AdminCartaoFidelidadeScreenState();
}

class _AdminCartaoFidelidadeScreenState
    extends State<AdminCartaoFidelidadeScreen> {
  final _svc = CartaoFidelidadeService.instance;
  bool _carregando = true;
  String? _erro;
  bool? _descontoNoPagamento;
  List<Map<String, dynamic>> _lojas = const [];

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
      final lojas = await _svc.adminLojas();
      bool? b4;
      try {
        final s = await Supabase.instance.client
            .from('platform_settings')
            .select('value')
            .eq('key', 'cartao_fidelidade_desconto_no_pagamento')
            .maybeSingle();
        final v = s?['value'];
        b4 = v == true || v == 'true';
      } catch (_) {}
      setState(() {
        _lojas = lojas;
        _descontoNoPagamento = b4;
        _carregando = false;
      });
    } catch (e) {
      setState(() {
        _erro = 'Não deu para carregar (o servidor ainda não tem o cartão?): $e';
        _carregando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ligadas = _lojas.where((l) => l['ligado'] == true).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cartão de fidelidade'),
        actions: [
          IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(24), child: Text(_erro!)))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        '$ligadas de ${_lojas.length} lojas parceiras ligaram o cartão. '
                        'Desconto no pagamento (cartao_fidelidade_desconto_no_pagamento): '
                        '${_descontoNoPagamento == null ? '—' : _descontoNoPagamento! ? 'LIGADO — o prêmio sai do total do cliente e do acerto da loja' : 'DESLIGADO — a loja dá o prêmio à mão'}.',
                      ),
                      const SizedBox(height: 12),
                      for (final l in _lojas) _LojaCartao(loja: l, onMudou: _carregar),
                    ],
                  ),
                ),
    );
  }
}

class _LojaCartao extends StatefulWidget {
  const _LojaCartao({required this.loja, required this.onMudou});

  final Map<String, dynamic> loja;
  final Future<void> Function() onMudou;

  @override
  State<_LojaCartao> createState() => _LojaCartaoState();
}

class _LojaCartaoState extends State<_LojaCartao> {
  Map<String, dynamic>? _detalhe;

  String get _id => (widget.loja['restaurant_id'] ?? '').toString();

  Future<void> _abrir() async {
    try {
      final d = await CartaoFidelidadeService.instance.adminPremios(_id);
      if (mounted) setState(() => _detalhe = d);
    } catch (e) {
      if (mounted) setState(() => _detalhe = {'erro': e.toString()});
    }
  }

  String _quando(Object? iso) {
    final d = DateTime.tryParse(iso?.toString() ?? '')?.toLocal();
    if (d == null) return '—';
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dd(d.day)}/${dd(d.month)}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.loja;
    final regra = RegraCartaoFidelidade.fromJson(l);
    return Card(
      child: ExpansionTile(
        key: PageStorageKey('cartao_$_id'),
        title: Text((l['nome'] ?? _id).toString(),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(regra.ligado
            ? 'LIGADO · na ${regra.comprasNecessarias}ª compra: ${regra.textoPremio} · '
                '${l['clientes'] ?? 0} clientes, ${l['carimbos'] ?? 0} carimbos, '
                '${l['premios_ganhos'] ?? 0} prêmios à espera, ${l['premios_oferecidos'] ?? 0} usados'
            : 'Desligado'),
        onExpansionChanged: (aberto) {
          if (aberto && _detalhe == null) _abrir();
        },
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          EditorCartaoFidelidade(
            inicial: regra,
            textos: textosCartaoAdmin,
            mostrarNovidade: false,
            onGuardar: (nova) async {
              final erro = await CartaoFidelidadeService.instance.guardar(_id, nova);
              if (erro == null) await widget.onMudou();
              return erro;
            },
          ),
          if (_detalhe == null)
            const Padding(
                padding: EdgeInsets.all(8), child: LinearProgressIndicator())
          else if (_detalhe!['erro'] != null)
            Text('Erro: ${_detalhe!['erro']}')
          else ...[
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Clientes com carimbos',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (final c in (_detalhe!['clientes'] as List? ?? const []))
              if (c is Map)
                ListTile(
                  dense: true,
                  title: Text((c['cliente'] ?? c['user_id'] ?? '').toString()),
                  subtitle: Text(
                      '${c['carimbos_abertos'] ?? 0} carimbos no cartão atual · ${c['carimbos_total'] ?? 0} no total · último ${_quando(c['ultimo'])}'),
                ),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Prêmios',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (final p in (_detalhe!['premios'] as List? ?? const []))
              if (p is Map)
                ListTile(
                  dense: true,
                  title: Text('${p['cliente'] ?? ''} — ${p['premio_texto'] ?? ''}'),
                  subtitle: Text(
                    'Estado: ${p['estado']} · ganho ${_quando(p['ganho_em'])}'
                    '${p['desconto_cents'] != null ? ' · descontado ${((p['desconto_cents'] as num) / 100).toStringAsFixed(2).replaceAll('.', ',')} € no pedido ${(p['usado_no_order_id'] ?? '').toString().split('-').first}' : ''}'
                    '${p['oferecido_no_order_id'] != null ? ' · oferecido à mão no pedido ${p['oferecido_no_order_id'].toString().split('-').first}' : ''}',
                  ),
                ),
          ],
        ],
      ),
    );
  }
}
