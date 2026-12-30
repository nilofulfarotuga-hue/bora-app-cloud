// PAINEL ADMIN (PT-BR) — "Tamanho detectado" de um produto (missão
// estafeta-nao-se-engana, 14/12/2026, B4).
//
// Só leitura. O tamanho sai do nome do produto (225 ml, 1 kg, 6 x 33 cl,
// PEQUENO…) pela função do servidor `tamanho_do_produto`; os "outros tamanhos"
// são os produtos da mesma loja com o mesmo nome base e outro tamanho. É o que
// o estafeta vê em grande na lista de compras (e a faixa vermelha "ATENÇÃO:
// nesta loja há outros tamanhos"). Para mudar o tamanho, muda-se o nome.
//
// 29/12/2026 (opcoes-claras-estafeta): quando o nome não diz o tamanho mas o
// balcão tem dois (McFlurry normal e Mini), quem manda é a regra em
// Configurações → `tamanhos_balcao_regras`; a resposta traz `pela_regra`.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/tamanho_produto.dart';

class AdminTamanhoProdutoDialog extends StatelessWidget {
  const AdminTamanhoProdutoDialog({
    super.key,
    required this.nome,
    required this.resposta,
  });

  final String nome;

  /// Resposta de `admin_produto_tamanho` (ou `null` se o servidor falhou: aí
  /// mostra só o tamanho calculado na app, com a mesma regra).
  final Map<String, dynamic>? resposta;

  static Future<void> abrir(
      BuildContext context, Map<String, dynamic> produto) async {
    final id = produto['id']?.toString() ?? '';
    final nome = produto['name']?.toString() ?? '';
    Map<String, dynamic>? res;
    try {
      final r = await Supabase.instance.client
          .rpc('admin_produto_tamanho', params: {'p_product_id': id});
      if (r is Map && r['ok'] == true) res = Map<String, dynamic>.from(r);
    } catch (e) {
      debugPrint('[AdminTamanhoProduto] $e');
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AdminTamanhoProdutoDialog(nome: nome, resposta: res),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tamanho = resposta != null
        ? resposta!['tamanho']?.toString()
        : tamanhoDoNome(nome);
    final pelaRegra = resposta?['pela_regra'] == true;
    final outrosBalcao = ((resposta?['outros_balcao'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();
    final outros = ((resposta?['outros'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    return AlertDialog(
      key: const Key('admin_tamanho_produto'),
      title: const Text('Tamanho detectado'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(nome, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(
              tamanho ?? 'Nenhum tamanho no nome',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: tamanho == null ? Colors.grey : Colors.black87,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              pelaRegra
                  ? 'Definido pela regra de tamanhos do balcão. Para mudar: '
                      'Configurações → tamanhos_balcao_regras (não mude o nome, '
                      'o robô do Glovo reconhece o produto por ele).'
                  : 'Lido do nome do produto (só leitura). Para mudar, edite o nome.',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if (outrosBalcao.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('No balcão também existe: ${outrosBalcao.join(', ')} '
                    '(o estafeta vê o aviso vermelho).'),
              ),
            if (resposta == null)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Não consegui falar com o servidor: os outros tamanhos da loja não aparecem.',
                  style: TextStyle(fontSize: 12, color: Colors.orange),
                ),
              ),
            if (outros.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Outros tamanhos na loja (o estafeta vê o aviso vermelho):',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              for (final o in outros)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '• ${o['tamanho'] ?? '—'} — ${o['name'] ?? ''}'
                    '${o['disponivel'] == false ? ' (indisponível)' : ''}',
                  ),
                ),
            ] else if (resposta != null && outrosBalcao.isEmpty) ...[
              const SizedBox(height: 12),
              const Text('Não há outros tamanhos deste produto na loja.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}
