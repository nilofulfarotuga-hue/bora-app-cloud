/// Cartão "Link de demonstração" na ficha da loja do painel (PT-BR) —
/// 13/12/2026 (Guarda FC). Uma loja escondida (só a lista de permissão) pode
/// ser mostrada por link a quem não tem conta: quem abre o link vê a loja e o
/// carrinho, mas não consegue finalizar enquanto a loja estiver "Abre em breve".
/// Funções: admin_loja_vitrine_ver / _gerar / _desligar (migração 20261214002000).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '_admin_rpc_errors.dart';

/// O link que se manda (a loja + a chave). Os produtos para o carrinho
/// juntam-se depois com `&add=<produto>&tam=M…` (formato em link_carrinho.dart).
String linkDemonstracao(String restaurantId, String chave) =>
    'https://app.boraguarda.com/#/loja/${Uri.encodeComponent(restaurantId)}?demo=$chave';

class AdminVitrineDemoCard extends StatefulWidget {
  const AdminVitrineDemoCard({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<AdminVitrineDemoCard> createState() => _AdminVitrineDemoCardState();
}

class _AdminVitrineDemoCardState extends State<AdminVitrineDemoCard> {
  Map<String, dynamic>? _estado;
  bool _carregou = false;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final res = await Supabase.instance.client
          .rpc('admin_loja_vitrine_ver', params: {'p_restaurant_id': widget.restaurantId});
      if (mounted) {
        setState(() {
          _estado = res is Map ? Map<String, dynamic>.from(res) : null;
          _carregou = true;
        });
      }
    } catch (_) {
      // Função ainda não instalada: o cartão diz que não está disponível.
      if (mounted) setState(() => _carregou = true);
    }
  }

  Future<void> _chamar(String funcao) async {
    setState(() => _ocupado = true);
    try {
      final res = await Supabase.instance.client
          .rpc(funcao, params: {'p_restaurant_id': widget.restaurantId});
      if (res is Map && res['ok'] == false) throw Exception('${res['error']}');
      await _carregar();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(humanizeAdminRpcError(e))));
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    final ativa = e?['ativa'] == true;
    final chave = e?['chave']?.toString();
    final link = ativa && chave != null ? linkDemonstracao(widget.restaurantId, chave) : null;
    final expira = DateTime.tryParse('${e?['expira_em'] ?? ''}')?.toLocal();
    return Card(
      key: const Key('admin_vitrine_demo_card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Link de demonstração', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Text(
              'Para mostrar uma loja escondida (só a lista de permissão) a quem não tem conta. '
              'Quem abre o link vê a loja e o carrinho, mas não consegue finalizar enquanto a loja '
              'estiver "Abre em breve".',
              style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 8),
          if (!_carregou)
            const LinearProgressIndicator()
          else if (e == null)
            const Text('Indisponível (a função do servidor ainda não foi instalada).')
          else ...[
            if (link != null) ...[
              SelectableText(link, key: const Key('admin_vitrine_link')),
              if (expira != null)
                Text('Válido até ${expira.day.toString().padLeft(2, '0')}/'
                    '${expira.month.toString().padLeft(2, '0')}/${expira.year}',
                    style: const TextStyle(color: Colors.black54)),
            ] else
              const Text('Sem link ativo.'),
            Wrap(spacing: 8, children: [
              if (link != null)
                TextButton.icon(
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('Copiar link'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: link));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(const SnackBar(content: Text('Link copiado')));
                    }
                  },
                ),
              TextButton.icon(
                key: const Key('admin_vitrine_gerar'),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(link == null ? 'Gerar link (30 dias)' : 'Gerar link novo (o antigo deixa de funcionar)'),
                onPressed: _ocupado ? null : () => _chamar('admin_loja_vitrine_gerar'),
              ),
              if (link != null)
                TextButton.icon(
                  key: const Key('admin_vitrine_desligar'),
                  icon: const Icon(Icons.link_off, size: 18),
                  label: const Text('Desligar link'),
                  onPressed: _ocupado ? null : () => _chamar('admin_loja_vitrine_desligar'),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
