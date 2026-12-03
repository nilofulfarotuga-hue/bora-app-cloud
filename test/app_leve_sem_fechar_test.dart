// Missão app-leve-sem-fechar (03/12/2026): a app fechava sozinha num Android
// de 3 GB (loja do Continente inteira na memória), as fotos do Continente
// davam 403 e cada foto falhada ia ao servidor, e os relógios continuavam a
// correr em segundo plano. Estes testes guardam as peças novas.
import 'dart:io';

import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/secao_loja.dart';
import 'package:bora_app/screens/admin/admin_crash_logs_screen.dart';
import 'package:bora_app/services/fotos_falhadas.dart';
import 'package:bora_app/services/memoria_fotos.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:bora_app/utils/relogio_primeiro_plano.dart';
import 'package:bora_app/widgets/bora/foto_rede.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

PartnerProduct _p(String id) => PartnerProduct(
      id: id,
      restaurantId: 'continente-guarda',
      name: 'Produto $id',
      description: '',
      price: 1,
      photoUrl: '',
      isAvailable: true,
      category: 'Mercearia',
    );

String _fonte(String caminho) =>
    File(caminho).readAsStringSync().replaceAll(String.fromCharCode(13), '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Bloco 2 — fotos falhadas juntam-se por domínio', () {
    test('reconhece o erro do NetworkImage e do CachedNetworkImage', () {
      final a = FotosFalhadas.fotoFalhada(Exception(
          'HTTP request failed, statusCode: 403, https://www.continente.pt/dw/image/x.png?sw=280'));
      expect(a?.dominio, 'www.continente.pt');
      expect(a?.codigo, '403');
      final b = FotosFalhadas.fotoFalhada(Exception(
          'HttpException: Invalid statusCode: 404, uri = https://glovo.dhmedia.io/image/a.jpg'));
      expect(b?.dominio, 'glovo.dhmedia.io');
      expect(b?.codigo, '404');
      expect(FotosFalhadas.fotoFalhada(StateError('Bad state: nada')), isNull);
    });

    test('100 fotos falhadas em 1 minuto = 1 envio logo e 1 resumo no fim',
        () {
      var agora = DateTime.utc(2026, 12, 3, 10);
      final enviados = <Map<String, dynamic>>[];
      final f = FotosFalhadas(
        agora: () => agora,
        enviar: (_, r) => enviados.add(r),
      );
      for (var i = 0; i < 100; i++) {
        expect(
            f.registar(Exception(
                'HTTP request failed, statusCode: 403, https://www.continente.pt/f$i.png')),
            isTrue);
        agora = agora.add(const Duration(milliseconds: 600));
      }
      expect(enviados.length, 1, reason: 'só o primeiro sai logo');
      expect(enviados.first['falhadas'], 1);
      expect(f.pendentes('www.continente.pt'), 99);
      // Passados 10 min, o erro seguinte despeja tudo num só resumo.
      agora = agora.add(const Duration(minutes: 10));
      f.registar(Exception(
          'HTTP request failed, statusCode: 403, https://www.continente.pt/z.png'));
      expect(enviados.length, 2);
      expect(enviados.last['falhadas'], 100);
      expect((enviados.last['codigos'] as Map)['403'], 100);
      f.dispose();
    });

    test('erros que não são fotos seguem o caminho normal', () {
      final f = FotosFalhadas(enviar: (_, __) => fail('não devia enviar'));
      expect(f.registar(Exception('Null check operator used on a null value')),
          isFalse);
      f.dispose();
    });
  });

  group('Bloco 3 — secções da loja grande', () {
    test('junta páginas sem repetir e sabe quando acabou', () {
      final s = SecaoLoja(chave: 'mercearia', total: 3, porPagina: 2);
      s.juntar([(produto: _p('a'), sortOrder: 1), (produto: _p('b'), sortOrder: 2)],
          ultimaPagina: false);
      expect(s.carregados, 2);
      expect(s.esgotada, isFalse);
      expect(s.cursor, (sortOrder: 2, id: 'b'));
      s.juntar([(produto: _p('b'), sortOrder: 2), (produto: _p('c'), sortOrder: null)],
          ultimaPagina: true);
      expect(s.produtos.map((p) => p.id), ['a', 'b', 'c']);
      expect(s.esgotada, isTrue);
    });

    test('ao sair da loja fica só a 1.ª página e volta a poder carregar', () {
      final s = SecaoLoja(chave: 'talho e peixaria', total: 50, porPagina: 2);
      s.juntar([
        for (var i = 0; i < 2; i++) (produto: _p('p$i'), sortOrder: i)
      ], ultimaPagina: false);
      s.juntar([
        for (var i = 2; i < 10; i++) (produto: _p('p$i'), sortOrder: i)
      ], ultimaPagina: true);
      expect(s.carregados, 10);
      s.voltarAPrimeiraPagina();
      expect(s.carregados, 2);
      expect(s.esgotada, isFalse);
      expect(s.cursor?.id, 'p1');
      // A página seguinte volta a entrar (os ids cortados saíram do índice).
      expect(
          s.juntar([(produto: _p('p2'), sortOrder: 2)], ultimaPagina: false), 1);
    });

    test('o nome é o mesmo que os ecrãs davam (build 288)', () {
      expect(SecaoLoja.nomeDaChave('talho e peixaria'), 'Talho e peixaria');
      expect(SecaoLoja(chave: 'mercearia', total: 1, porPagina: 12).nome,
          'Mercearia');
    });

    test('pela fonte: os ecrãs das lojas abrem por abrirLoja e saem por sairDaLoja',
        () {
      for (final f in [
        'lib/screens/store_products_screen.dart',
        'lib/screens/market/market_store_screen.dart',
      ]) {
        final s = _fonte(f);
        expect(s.contains('.abrirLoja(widget.restaurantId)'), isTrue, reason: f);
        expect(s.contains('.sairDaLoja(widget.restaurantId)'), isTrue, reason: f);
        expect(s.contains('loadFullStoreProducts('), isFalse,
            reason: '$f já não puxa a loja inteira diretamente');
      }
    });
  });

  group('Bloco 5 — realtime só das lojas abertas', () {
    test('junta lojas abertas e a do parceiro, sem vazios nem repetidas', () {
      expect(RestaurantStore.lojasParaRealtime({'b', 'a'}, {'a', ''}),
          ['a', 'b']);
      expect(RestaurantStore.lojasParaRealtime({}, {}), isEmpty,
          reason: 'sem loja aberta não há canal nenhum');
    });

    test('pela fonte: o canal dos produtos filtra por restaurant_id', () {
      final s = _fonte('lib/stores/restaurant_store.dart');
      expect(s.contains("supabase.channel('products_channel')"), isFalse,
          reason: 'o canal da tabela inteira acabou');
      expect(s.contains('PostgresChangeFilterType.inFilter'), isTrue);
      expect(s.contains("column: 'restaurant_id'"), isTrue);
    });

    testWidgets('o relógio pára com a app em segundo plano e volta ao regressar',
        (tester) async {
      var tiques = 0;
      final r = RelogioPrimeiroPlano(const Duration(seconds: 1), () => tiques++,
          tiqueAoVoltar: true);
      await tester.pump(const Duration(seconds: 3));
      expect(tiques, 3);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(r.aAndar, isFalse);
      await tester.pump(const Duration(seconds: 5));
      expect(tiques, 3, reason: 'em segundo plano não conta');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(tiques, 4, reason: 'ao voltar conta logo uma vez');
      await tester.pump(const Duration(seconds: 2));
      expect(tiques, 6);
      r.cancel();
    });
  });

  group('Bloco 4 — fotos leves', () {
    test('descodifica no tamanho mostrado × densidade, com limites', () {
      expect(FotoRede.larguraEmMemoria(52, 2.0), 104);
      expect(FotoRede.larguraEmMemoria(180, 3.0), 540);
      expect(FotoRede.larguraEmMemoria(10, 1.0), 48);
      expect(FotoRede.larguraEmMemoria(2000, 3.0), 1080);
      expect(FotoRede.larguraEmMemoria(double.infinity, 2.0), 600);
    });

    test('menos memória de fotos abaixo de 4 GB de RAM', () {
      expect(MemoriaFotos.limites(2867), (bytes: 60 << 20, fotos: 150));
      expect(MemoriaFotos.limites(8000), (bytes: 100 << 20, fotos: 300));
      expect(MemoriaFotos.limites(8000, poucaRam: true).fotos, 150);
      expect(MemoriaFotos.limites(null).fotos, 300);
    });
  });

  group('Bloco 1 — fechos da app no painel', () {
    test('agrupa por telemóvel e motivo, o maior grupo primeiro', () {
      Map<String, dynamic> linha(String modelo, String motivo, int pssKb,
              String uid) =>
          {
            'platform': 'android',
            'device_model': modelo,
            'user_id': uid,
            'created_at': '2026-12-03T10:00:00Z',
            'extra': {'reason': motivo, 'pss_kb': pssKb},
          };
      final g = agruparFechos([
        linha('samsung SM-A202F', 'LOW_MEMORY', 400 * 1024, 'u1'),
        linha('samsung SM-A202F', 'LOW_MEMORY', 600 * 1024, 'u1'),
        linha('samsung SM-A202F', 'ANR', 0, 'u1'),
        linha('Xiaomi', 'LOW_MEMORY', 300 * 1024, 'u2'),
      ]);
      expect(g.length, 3);
      expect(g.first.aparelho, 'samsung SM-A202F');
      expect(g.first.motivo, 'LOW_MEMORY');
      expect(g.first.linhas.length, 2);
      expect(g.first.utilizadores, 1);
      expect(g.first.memoriaMediaMb, 500);
      expect(nomeMotivoFecho('LOW_MEMORY'), contains('Falta de memória'));
    });
  });
}
