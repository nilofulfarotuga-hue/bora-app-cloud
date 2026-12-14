// PAINEL ADMIN (PT-BR) — Trocas de tamanho (missão estafeta-nao-se-engana, 14/12/2026, B4).
//
// Caso real: pedido be861155 (Intermarché). O cliente pediu Pantene 225 ml e o
// talão veio com o de 500 ml. Agora a leitura do talão (Edge Function
// `ocr-receipt`) compara o tamanho do pedido com o do talão e o estafeta vê o
// aviso antes de fechar a compra: "Vou trocar" ou "Fica assim".
//
// Esta tela só MOSTRA (RPC `admin_trocas_tamanho(p_dias)`): pedido, loja,
// estafeta, o tamanho pedido e o do talão, o que o estafeta escolheu e a
// diferença de preço (talão menos o preço do produto). Não cobra nem devolve.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../utils/hora_lisboa.dart';
import '../../widgets/admin/admin_csv_button.dart';
import '../../widgets/bora/bora_empty_placeholder.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import '_admin_rpc_errors.dart';
import 'admin_order_detail_screen.dart';

/// O que o estafeta escolheu, em PT-BR.
String textoEscolhaTamanho(Object? escolha) {
  switch (escolha?.toString() ?? '') {
    case 'trocar':
      return 'Vai trocar na caixa';
    case 'fica':
      return 'Ficou assim (não trocou)';
    case '':
      return 'Ainda não respondeu';
    default:
      return escolha.toString();
  }
}

/// Cêntimos → "4,72 €" (com sinal se for negativo).
String eurosTrocaTamanho(Object? centimos) {
  final c = centimos is num ? centimos.toInt() : int.tryParse('${centimos ?? ''}');
  if (c == null) return '—';
  final s = (c.abs() / 100).toStringAsFixed(2).replaceAll('.', ',');
  return '${c < 0 ? '-' : ''}$s €';
}

/// "Pantene: pediu 225 ml, talão 500 ml" para cada alerta.
List<String> linhasAlertasTamanho(Object? alertas) {
  if (alertas is! List) return const [];
  return [
    for (final a in alertas)
      if (a is Map)
        '${a['item'] ?? 'Produto'}: pediu ${a['pedido'] ?? '—'}, talão ${a['talao'] ?? '—'}',
  ];
}

class AdminTrocasTamanhoScreen extends StatefulWidget {
  const AdminTrocasTamanhoScreen({super.key});

  @override
  State<AdminTrocasTamanhoScreen> createState() => _AdminTrocasTamanhoScreenState();
}

class _AdminTrocasTamanhoScreenState extends State<AdminTrocasTamanhoScreen> {
  static const _opcoesDias = <int>[7, 30, 90];

  int _dias = 30;
  List<Map<String, dynamic>> _linhas = const [];
  bool _carregando = true;
  String? _erro;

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
      final res = await Supabase.instance.client
          .rpc('admin_trocas_tamanho', params: {'p_dias': _dias});
      final lista = res is List ? res : const [];
      if (!mounted) return;
      setState(() {
        _linhas = [
          for (final r in lista)
            if (r is Map) Map<String, dynamic>.from(r),
        ];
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

  List<Map<String, dynamic>> _linhasCsv() => [
        for (final r in _linhas)
          {
            ...r,
            'quando_lisboa': dataHoraLisboa(r['quando']),
            'pedido_x_talao': linhasAlertasTamanho(r['alertas']).join(' | '),
            'escolha_txt': textoEscolhaTamanho(r['escolha']),
            'diferenca_eur': eurosTrocaTamanho(r['diferenca_cents']),
          },
      ];

  static const _colunasCsv = <(String, String)>[
    ('quando_lisboa', 'Quando (Lisboa)'),
    ('order_id', 'Pedido'),
    ('loja', 'Loja'),
    ('estafeta', 'Estafeta'),
    ('pedido_x_talao', 'Pedido x talão'),
    ('escolha_txt', 'Escolha do estafeta'),
    ('diferenca_eur', 'Diferença (€)'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Trocas de tamanho',
        actions: [
          AdminCsvButton(
            nome: 'trocas_tamanho_${_dias}d',
            colunas: _colunasCsv,
            linhas: _linhasCsv,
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
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(Spacing.md),
                children: [
                  const Text(
                    'Quando a foto do talão mostra outro tamanho do que o cliente '
                    'pediu (ex.: pediu 225 ml e veio 500 ml), o estafeta vê um aviso '
                    'vermelho antes de fechar a compra e escolhe "Vou trocar" ou '
                    '"Fica assim". Produtos ao peso não entram. Diferença = preço no '
                    'talão menos o preço do produto pedido. Toque para abrir o pedido.',
                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: Spacing.sm),
                  Wrap(
                    spacing: Spacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Período:', style: TextStyle(fontWeight: FontWeight.w600)),
                      for (final d in _opcoesDias)
                        ChoiceChip(
                          label: Text('$d dias'),
                          selected: _dias == d,
                          onSelected: (_) {
                            if (_dias == d) return;
                            setState(() => _dias = d);
                            _carregar();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: Spacing.sm),
                  if (_erro != null)
                    Text(_erro!, style: const TextStyle(color: AppColors.error))
                  else if (_linhas.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: Spacing.xxl),
                      child: BoraEmptyPlaceholder(
                        icon: Icons.straighten,
                        title: 'Nenhuma troca de tamanho',
                        message: 'Nos últimos $_dias dias nenhum talão veio com '
                            'outro tamanho do que o cliente pediu.',
                      ),
                    )
                  else
                    for (final r in _linhas) _cartao(r),
                ],
              ),
            ),
    );
  }

  Widget _cartao(Map<String, dynamic> r) {
    final id = r['order_id']?.toString() ?? '';
    final curto = id.length > 8 ? id.substring(0, 8) : id;
    final escolha = r['escolha']?.toString() ?? '';
    final corEscolha = escolha == 'fica'
        ? AppColors.error
        : (escolha == 'trocar' ? AppColors.success : AppColors.textSecondary);
    return Card(
      key: Key('troca_tamanho_$id'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.lg),
        onTap: id.isEmpty
            ? null
            : () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AdminOrderDetailScreen(orderId: id)),
                ).then((_) {
                  if (mounted) _carregar();
                }),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('#$curto · ${r['loja'] ?? '—'}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${dataHoraLisboa(r['quando'])} · Estafeta: ${r['estafeta'] ?? '—'}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 6),
              for (final l in linhasAlertasTamanho(r['alertas']))
                Text(l, style: const TextStyle(fontSize: 14)),
              const SizedBox(height: 6),
              Text(textoEscolhaTamanho(escolha),
                  style: TextStyle(fontWeight: FontWeight.w700, color: corEscolha)),
              Text('Diferença: ${eurosTrocaTamanho(r['diferenca_cents'])}',
                  style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}
