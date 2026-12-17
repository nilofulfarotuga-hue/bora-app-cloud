// Missão equipa-reforco-2026-12-17, bloco 7 — painel admin: ecrã Contabilidade e notas de voz do WhatsApp.
import 'package:bora_app/screens/admin/admin_contabilidade_screen.dart';
import 'package:bora_app/widgets/admin/audio_mensagem_whatsapp.dart';
import 'package:bora_app/models/organograma_agentes_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api implements ContabilidadeApi {
  _Api(this.paginas);
  final List<PaginaContabilidade> paginas;
  int chamadas = 0;
  @override
  Future<List<PaginaContabilidade>> carregar() async {
    chamadas++;
    return paginas;
  }
}

const _caderno = '''CADERNO VIVO DA CONTABILIDADE — começado a 17/12/2026.

1. A EMPRESA
Danilo Fulfaro da Silva - Unipessoal Lda.

2. DECISÕES JÁ TOMADAS (com data)
- 28/10 (Hugo): regime normal trimestral.

3. PEDIDOS DO HUGO AINDA POR RESPONDER / POR FECHAR
- 17/11: apólice de seguro de acidentes de trabalho para o recibo de gerente.
- 15/11 16:10: referência da Segurança Social pedida ao Hugo.
- 10/11: email do Hugo para o fecho automático.

4. DOCUMENTOS JÁ ENVIADOS AO HUGO
- 10/11 15:02: fecho de outubro no grupo.
''';

void main() {
  group('organograma', () {
    test('o financeiro e o apoio-estafeta têm cargo, chefe e motor', () {
      expect(kOrganograma['financeiro']!.chefe, 'Emerson');
      expect(kOrganograma['financeiro']!.cargo, contains('contabilista'));
      expect(kOrganograma['apoio-estafeta']!.chefe, 'Emerson');
    });
  });

  group('nota de voz no painel', () {
    test('storageDeMediaUrl separa bucket e caminho; caminho do PC não é do Storage', () {
      expect(storageDeMediaUrl('storage:whatsapp-audios/2026-12/nota.ogg'), ('whatsapp-audios', '2026-12/nota.ogg'));
      expect(storageDeMediaUrl(r'C:\loja\audios\x.ogg'), isNull);
      expect(storageDeMediaUrl(null), isNull);
      expect(storageDeMediaUrl('storage:semcaminho'), isNull);
    });

    testWidgets('áudio recebido no Storage: botão de ouvir e transcrição ao lado', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: AudioMensagemWhatsapp(
            mediaUrl: 'storage:whatsapp-audios/2026-12/nota.ogg',
            saida: false,
            transcricao: 'Qual é o pedido que eu tenho ativo agora?',
          ),
        ),
      ));
      expect(find.byKey(const ValueKey('wa_audio_tocar')), findsOneWidget);
      expect(find.text('Nota de voz do cliente'), findsOneWidget);
      expect(find.textContaining('Transcrição (o que o robô ouviu): Qual é o pedido'), findsOneWidget);
    });

    testWidgets('resposta em áudio mostra o selo; áudio antigo só no PC não tem botão', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Column(children: [
            AudioMensagemWhatsapp(mediaUrl: 'storage:whatsapp-audios/2026-12/r.ogg', saida: true),
            AudioMensagemWhatsapp(mediaUrl: r'C:\loja\audios\antigo.ogg', saida: false, transcricao: 'olá'),
          ]),
        ),
      ));
      expect(find.text('Resposta em áudio (nota de voz gerada pelo robô)'), findsOneWidget);
      expect(find.textContaining('guardada só no computador da loja'), findsOneWidget);
      expect(find.byKey(const ValueKey('wa_audio_tocar')), findsOneWidget); // só a do Storage
    });
  });

  group('ecrã Contabilidade', () {
    test('pedidosDoHugo lê a secção 3 do caderno', () {
      final p = pedidosDoHugo(_caderno);
      expect(p.length, 3);
      expect(p.first, startsWith('17/11: apólice'));
    });

    test('mesAtualLisboa', () {
      expect(mesAtualLisboa(DateTime.utc(2026, 12, 17, 9)), '2026-12');
    });

    testWidgets('abre com o caderno, conta os pedidos do Hugo e mostra o rascunho dos ovos', (tester) async {
      tester.view.physicalSize = const Size(1100, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final api = _Api([
        const PaginaContabilidade(pagina: 'contabilidade-caderno', titulo: 'Caderno', conteudo: _caderno),
        const PaginaContabilidade(pagina: 'contabilidade-ovos-rascunho', titulo: 'Ovos', conteudo: 'Rascunho: a empresa passou a vender ovos.'),
        const PaginaContabilidade(pagina: 'regras-fiscais-bora', titulo: 'Regras', conteudo: 'IVA trimestral até dia 20.'),
      ]);
      await tester.pumpWidget(MaterialApp(
        home: AdminContabilidadeScreen(api: api, relogio: () => DateTime.utc(2026, 12, 17, 9)),
      ));
      await tester.pumpAndSettle();
      expect(api.chamadas, 1);
      expect(find.text('Pedidos do Hugo (3)'), findsOneWidget);
      expect(find.textContaining('CADERNO VIVO DA CONTABILIDADE'), findsOneWidget);
      await tester.tap(find.text('Pedidos do Hugo (3)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('contab-pedido-0')), findsOneWidget);
      await tester.tap(find.text('Próximo fecho'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('contab-fecho-vazio')), findsOneWidget);
      expect(find.byKey(const ValueKey('contab-ovos')), findsOneWidget);
      await tester.tap(find.text('Faturas de compra do mês'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ainda não há faturas de compra registadas para 2026-12'), findsOneWidget);
    });
  });
}
