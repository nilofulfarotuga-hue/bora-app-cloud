// achado-30 (missão nota-90-2026-12-05): um visitante (sem conta) abria uma loja e a app
// perguntava ao servidor se a loja tinha o serviço de impressão. A tabela só se abre a quem
// entrou, por isso a resposta era sempre "não autorizado" (401) — um pedido perdido e um
// erro no registo por cada loja aberta. Sem conta, nem se pergunta.
import 'package:bora_app/services/impressao_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('visitante: não se pergunta ao servidor e a loja fica sem o serviço', () async {
    final pedidos = <String>[];
    final cliente = SupabaseClient(
      'https://exemplo.supabase.co',
      'chave-publica',
      httpClient: MockClient((req) async {
        pedidos.add(req.url.path);
        return http.Response('{"message":"sem permissão"}', 401);
      }),
    );
    expect(cliente.auth.currentUser, isNull, reason: 'o teste é do visitante');

    final loja = await ImpressaoService(client: cliente).loja('continente-guarda');

    expect(loja, isNull);
    expect(pedidos.where((p) => p.contains('impressao_lojas')), isEmpty);
  });
}
