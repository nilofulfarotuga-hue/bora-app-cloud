// nota-90 B28 (06/12/2026) — fotos da ajuda por IA do estafeta (fábrica de fotos).
// Grava em test/golden/_fotos/nota90_b28_*.png e falha com qualquer estouro
// (overflow) ou exceção. Sem servidor: as respostas vêm de funções falsas.
import 'package:bora_app/screens/admin/admin_ajuda_estafeta_screen.dart';
import 'package:bora_app/screens/driver/ajuda_estafeta_screen.dart';
import 'package:bora_app/services/ajuda_estafeta_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fabrica_de_fotos.dart';

AjudaEstafetaService _servico() => AjudaEstafetaService(
      perguntar: (p, o) async => {
        'ok': true,
        'conversa_id': 'c-1',
        'resposta': 'Liga-lhe com o botão «Ligar» do pedido e escreve-lhe no chat do pedido. '
            'Espera um pouco à porta. Se continuar sem resposta, toca em «Reportar problema» e escolhe '
            '«O cliente não atende / não está»: a equipa vê logo e diz-te o que fazer.',
        'tema': 'cliente_nao_atende',
        'passar_humano': true,
        'motor': 'claude',
      },
      passarHumano: (c, d) async => {'ok': true, 'complaint_id': 'q-1'},
      avaliar: (c, u) async => {'ok': true},
    );

Future<Object?> _painel(int _) async => {
      'ok': true,
      'ligado': true,
      'max_dia': 40,
      'totais': {
        'perguntas': 14, 'estafetas': 3, 'claude': 11, 'regras': 2, 'sem_regra': 1, 'limite': 0,
        'passou_humano': 3, 'ajudou': 9, 'nao_ajudou': 1, 'custo_usd': 0.0061,
      },
      'regras': [
        {'tema': 'acidente', 'titulo': 'Acidente, assalto ou perigo', 'palavras': ['acidente'],
         'resposta': 'Primeiro a tua segurança: se há feridos ou perigo, liga já para o 112.', 'passa_humano': true,
         'ativa': true, 'ordem': 5},
        {'tema': 'entregar_saco', 'titulo': 'Onde deixar o saco', 'palavras': ['onde deixo'],
         'resposta': 'Se o pedido diz «Deixar à porta», deixa o saco à porta e tira a foto da entrega.',
         'passa_humano': false, 'ativa': true, 'ordem': 10},
        {'tema': 'dinheiro_troco', 'titulo': 'Pagamento em dinheiro e troco', 'palavras': ['troco'],
         'resposta': 'Num pedido a dinheiro, recebe do cliente o valor que aparece no pedido.',
         'passa_humano': false, 'ativa': false, 'ordem': 60},
      ],
      'ultimas': [
        {'quando': '06/12 20:10', 'estafeta': 'Estafeta A', 'pedido': '#PED-A1', 'pergunta': 'o cliente não atende',
         'resposta': 'Liga-lhe com o botão «Ligar» do pedido…', 'tema': 'cliente_nao_atende', 'motor': 'claude',
         'passou_humano': true, 'util': true, 'custo_usd': 0.0004},
        {'quando': '06/12 19:42', 'estafeta': 'Estafeta B', 'pedido': null, 'pergunta': 'quanto ganhei hoje?',
         'resposta': 'Vês tudo em «Ganhos», na barra de baixo…', 'tema': 'ganhos', 'motor': 'regras',
         'passou_humano': false, 'util': null, 'custo_usd': 0},
      ],
    };

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });

  for (final tamanho in [('pequeno', kEcraPequeno), ('medio', kEcraMedio)]) {
    testWidgets('ajuda do estafeta, por abrir — ${tamanho.$1}', (t) async {
      await fotografaTela(t,
          nome: 'nota90_b28_ajuda_inicio',
          tamanho: tamanho,
          tela: AjudaEstafetaScreen(service: _servico()));
    });

    testWidgets('ajuda do estafeta, com resposta — ${tamanho.$1}', (t) async {
      await fotografaTela(t,
          nome: 'nota90_b28_ajuda_resposta',
          tamanho: tamanho,
          tela: AjudaEstafetaScreen(service: _servico()),
          interagir: (t) async {
            await t.tap(find.text('O cliente não atende'));
            await t.pump(const Duration(milliseconds: 400));
          });
      expect(find.text('Falar com uma pessoa'), findsOneWidget);
    });
  }

  testWidgets('ajuda do estafeta, com teclado — pequeno', (t) async {
    await fotografaTela(t,
        nome: 'nota90_b28_ajuda_inicio',
        tamanho: ('pequeno', kEcraPequeno),
        teclado: true,
        tela: AjudaEstafetaScreen(service: _servico()));
  });

  testWidgets('painel admin da ajuda por IA — médio', (t) async {
    await fotografaTela(t,
        nome: 'nota90_b28_admin_ajuda',
        tamanho: ('medio', kEcraMedio),
        tela: const AdminAjudaEstafetaScreen(ler: _painel));
    expect(find.text('Ajuda por IA ligada'), findsOneWidget);
  });
}
