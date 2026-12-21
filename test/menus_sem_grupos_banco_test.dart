// Falha se existir produto DISPONÍVEL com nome menu/McMenu/combo SEM nenhum
// grupo de escolhas (20/12/2026, caso do Menu McCrispy sem bebida).
//
// Corre contra a base real. Só liga com as variáveis de ambiente
//   BORA_SUPABASE_URL e BORA_SUPABASE_SERVICE_KEY
// (o CI e o Claude Code definem-nas); sem elas fica saltado e diz porquê.
// A lista vem da função `admin_menus_sem_grupos()` (a mesma do painel admin).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final url = Platform.environment['BORA_SUPABASE_URL'];
  final chave = Platform.environment['BORA_SUPABASE_SERVICE_KEY'];
  final sem = url == null || url.isEmpty || chave == null || chave.isEmpty;

  test('nenhum menu/combo disponível sem grupos de escolha', () async {
    final cliente = HttpClient();
    final req = await cliente
        .postUrl(Uri.parse('$url/rest/v1/rpc/admin_menus_sem_grupos'));
    req.headers
      ..set('apikey', chave!)
      ..set('Authorization', 'Bearer $chave')
      ..set('Content-Type', 'application/json');
    req.write('{}');
    final res = await req.close();
    final corpo = await res.transform(utf8.decoder).join();
    cliente.close();
    expect(res.statusCode, 200, reason: corpo);
    final lista = (jsonDecode(corpo) as List).cast<Map>();
    expect(
      lista,
      isEmpty,
      reason: 'Menus/combos disponíveis sem grupos (esconde-os ou copia os '
          'grupos no painel: Opções de produto):\n'
          '${lista.map((m) => '- ${m['loja']}: ${m['produto']} (${m['product_id']})').join('\n')}',
    );
  }, skip: sem
      ? 'sem BORA_SUPABASE_URL / BORA_SUPABASE_SERVICE_KEY no ambiente'
      : false);
}
