import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/l10n/strings_en.dart';
import 'package:bora_app/l10n/tr.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart'
    show kInterruptoresApp;
import 'package:bora_app/screens/driver_main_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/driver/estafeta_idioma.dart';
import 'package:bora_app/widgets/language_toggle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// nota-90 B24 (06/12/2026): a app do estafeta em inglês.
///
/// "Pronto" do bloco: todos os ecrãs do estafeta em inglês, sem texto
/// português a sobrar. Este teste varre os ficheiros do estafeta e chumba se
/// aparecer uma frase de ecrã sem `.tr` (ou sem inglês no dicionário).
///
/// FORA da varredura, de propósito:
/// - `lib/screens/driver_map_screen.dart` — estava a ser mexido por outra
///   sessão (06/12) e não se podia tocar; fica escrito em "falta" no relatório.
/// - TVDE (`lib/screens/driver/tvde/`) — arquivado, não aparece.
const List<String> kFicheirosEstafeta = [
  'lib/screens/driver_main_screen.dart',
  'lib/screens/driver_home_screen.dart',
  'lib/screens/driver_login_screen.dart',
  'lib/screens/driver_signup_screen.dart',
  'lib/screens/driver_pending_screen.dart',
  'lib/screens/driver_rejected_screen.dart',
  'lib/screens/driver_permissions_screen.dart',
  'lib/screens/driver_order_action_helper.dart',
  'lib/screens/driver/minha_conta_screen.dart',
  'lib/screens/driver/driver_role_apply_screen.dart',
  'lib/screens/driver/mapa_procura_estafeta_screen.dart',
  'lib/screens/ganhos_screen.dart',
  'lib/widgets/order_edit/driver_order_edit_notice.dart',
  'lib/widgets/fila_estafeta_widgets.dart',
  'lib/widgets/background_location_disclosure.dart',
  'lib/widgets/cancel_blocked_pickup_sheet.dart',
  'lib/widgets/favor_passos_card.dart',
  'lib/widgets/driver_web_cards.dart',
  'lib/widgets/driver_push_warning_card.dart',
  'lib/widgets/ganho_de_hoje_card.dart',
  'lib/widgets/oferta_resumo_estafeta.dart',
  'lib/widgets/entrega_marcada_estafeta.dart',
  'lib/widgets/driver_fiscal_card.dart',
  'lib/widgets/estafeta_documentos_em_falta.dart',
  'lib/widgets/atalho_trabalho_em_curso.dart',
  'lib/widgets/ganhos_semana_resumo.dart',
  'lib/widgets/gorjetas_recebidas_section.dart',
  'lib/widgets/extrato_prestador_section.dart',
  'lib/widgets/recibo_verde_secao.dart',
  'lib/widgets/driver_item_options.dart',
  'lib/widgets/driver_linha_compra.dart',
  'lib/widgets/driver_chat_fab.dart',
  'lib/widgets/driver_order_overlay.dart',
  'lib/widgets/driver_invoice_nif_card.dart',
  'lib/widgets/aviso_estafeta_noutro_pedido.dart',
  'lib/widgets/foto_prova_entrega.dart',
  'lib/widgets/loja_contacto_estafeta.dart',
  'lib/widgets/payments/loja_pagamento.dart',
  'lib/widgets/payments/conta_curta_dinheiro_texto.dart',
  'lib/widgets/trocar_de_papel.dart',
  'lib/widgets/barra_falta_conta.dart',
  'lib/widgets/driver/estafeta_idioma.dart',
];

/// Frases que ficam escritas em português NO CÓDIGO e porquê. As que vão ao
/// ecrã são traduzidas onde se desenham (ver [kTraduzidasAoDesenhar]).
const Map<String, String> kFicamEmPortugues = {
  // Guardadas numa lista/const e traduzidas ao desenhar.
  'Início': 'separador (rótulo lido pelos testes); .tr em BoraBarraSeparadores',
  'Ganhos': 'separador; .tr em BoraBarraSeparadores',
  'Pedidos': 'separador; .tr em BoraBarraSeparadores',
  'Conta': 'separador; .tr em BoraBarraSeparadores',
  'Perfil': 'linha da Conta; .tr em BoraListaLigacoes',
  'Nome, telemóvel, veículo e terminar sessão': 'linha da Conta',
  'A minha conta': 'linha da Conta',
  'Documentos, NIF, IBAN e o que falta tratar': 'linha da Conta',
  'Trabalhar noutra coisa': 'linha da Conta',
  'Limpeza, lavagem ou casa, se também fazes': 'linha da Conta',
  'Mudar modo': 'linha da Conta',
  'Voltar a escolher: cliente, estafeta ou parceiro': 'linha da Conta',
  'Cartão Cidadão': 'valor gravado em drivers.document_type; .tr no menu',
  'Bilhete de Identidade': 'valor gravado; .tr no menu',
  'Título de Residência': 'valor gravado; .tr no menu',
  'Passaporte': 'valor gravado; .tr no menu',
  'Mota / Scooter': 'mapa const de veículos; .tr no menu',
  'Carro (entregas)': 'mapa const de veículos; .tr no menu',
  'Carro (viagens / TVDE)': 'mapa const de veículos; .tr no menu',
  'Abrir': 'parâmetro de um construtor const; .tr ao desenhar',
  'Activar': 'valor por defeito de um construtor const; .tr ao desenhar',
  'Sem notificações: não vais receber pedidos.':
      'const lida por um teste; .tr ao desenhar',
  'Ativar notificações': 'const lida por um teste; .tr ao desenhar',
  'Outro': 'motivo gravado na caixa do NIF (lido pelo admin); .tr no botão',
  'A loja não aceitou': 'motivo gravado; .tr no botão',
  'Esqueci-me': 'motivo gravado; .tr no botão',
  'Outro: ': 'motivo gravado (lido pelo admin)',
  'Responde à caixa do NIF: marca "Dei este NIF na caixa" ou "Não consegui" com o motivo.':
      'const; .tr em motivoBloqueio',
  'Limpeza': 'destino const da troca de papel; .tr ao desenhar',
  'Lavagem de carros': 'destino const; .tr ao desenhar',
  'Casa e manutenção': 'destino const; .tr ao desenhar',
  // Não são texto da app para o estafeta ler.
  'Corrida · ': 'prefixo comparado com a descrição que vem da base',
  'Preciso cancelar o pedido # (já recolhido). Motivo: ':
      'mensagem para o Suporte (lida pela equipa, em português)',
  'id, amount_cents, liquido_prestador_cents, method, target, paid_at, status':
      'lista de colunas SQL',
  ', NIF ': 'só a sigla e o número',
  ' •  km': 'só valores (data, km) à volta da unidade',
  ' tokens': '"tokens" é igual em inglês (lido tal e qual por app_15_11)',
  'Ser estafeta / motorista':
      '(TvdeVisibilidade.aberto ? … : …).tr — a forma que o m10_b2 lê',
  // Lidos tal e qual pelo m10_b2_textos_test: o português fica escrito como
  // estava e o inglês entra pelo ramo BoraLang.isEnglish (com .trArgs).
  ' sacola ×  = ': 'ramo português; o inglês vem do .trArgs ao lado',
  '↳ inclui  de dívida anterior': 'ramo português; inglês no .trArgs',
  'Pagar ao balcão: ': 'ramo português; inglês no .trArgs',
};

/// Frases guardadas em listas/const que têm de ter inglês (são traduzidas
/// por variável no sítio onde se desenham — a varredura de `.tr` não as vê).
const List<String> kTraduzidasAoDesenhar = [
  'Início', 'Ganhos', 'Pedidos', 'Conta', 'Perfil',
  'Nome, telemóvel, veículo e terminar sessão', 'A minha conta',
  'Documentos, NIF, IBAN e o que falta tratar', 'Trabalhar noutra coisa',
  'Limpeza, lavagem ou casa, se também fazes', 'Mudar modo',
  'Voltar a escolher: cliente, estafeta ou parceiro',
  'Cartão Cidadão', 'Bilhete de Identidade', 'Título de Residência',
  'Passaporte', 'Mota / Scooter', 'Carro (entregas)', 'Carro (viagens / TVDE)',
  'Abrir', 'Activar', 'Sem notificações: não vais receber pedidos.',
  'Ativar notificações', 'Outro', 'A loja não aceitou', 'Esqueci-me',
  'Responde à caixa do NIF: marca "Dei este NIF na caixa" ou "Não consegui" com o motivo.',
  'Limpeza', 'Lavagem de carros', 'Casa e manutenção',
  // Rótulos dos modelos (serviceType/paymentMethod/status/vehicleType.label),
  // traduzidos com `.label.tr` nos ecrãs do estafeta.
  'Restaurantes', 'Compras em loja', 'Levar Compras', 'Enviar pacote',
  'Para levantar', 'Favores', 'Cartão', 'MBWay', 'Dinheiro',
  'Pedido criado', 'A preparar o pedido', 'Pronto para levantar',
  'À procura de estafeta', 'Estafeta a caminho', 'Encomenda recolhida',
  'Em entrega', 'Entregue', 'Pedido rejeitado', 'Pedido cancelado',
  'Motociclo', 'Carro', 'Bicicleta',
];

void main() {
  group('B24 · varredura dos ecrãs do estafeta', () {
    test('a varredura apanha frase sem .tr e ignora a que já tem', () {
      final achados = _semTr("Text('Olá estafeta');\n"
          "Text('Já traduzido'.tr);\n"
          "Text('Com {0}'.trArgs([x]));\n"
          "Key('ligacao_x');\n"
          "Text('Partida em '\n  'duas'.tr);\n"
          "debugPrint('ignora isto');\n"
          "throw Exception('erro interno');\n");
      expect(achados, ['Olá estafeta']);
    });

    test('nenhuma frase portuguesa de ecrã fica sem .tr', () {
      final sobras = <String>[];
      for (final f in kFicheirosEstafeta) {
        final ficheiro = File(f);
        expect(ficheiro.existsSync(), isTrue, reason: f);
        for (final t in _semTr(ficheiro.readAsStringSync())) {
          if (!kFicamEmPortugues.containsKey(t)) sobras.add('$f: $t');
        }
      }
      expect(sobras, isEmpty,
          reason: 'Estas frases aparecem ao estafeta sem tradução:\n'
              '${sobras.take(40).join('\n')}');
    });

    test('toda a frase com .tr nestes ficheiros tem inglês', () {
      final falta = <String>[];
      for (final f in kFicheirosEstafeta) {
        for (final k in _comTr(File(f).readAsStringSync())) {
          if (!kStringsEn.containsKey(k)) falta.add('$f: $k');
        }
      }
      expect(falta, isEmpty, reason: falta.take(40).join('\n'));
    });

    test('as frases traduzidas ao desenhar têm inglês', () {
      final falta =
          kTraduzidasAoDesenhar.where((k) => !kStringsEn.containsKey(k));
      expect(falta, isEmpty);
    });
  });

  group('B24 · interruptor', () {
    test('feature_estafeta_ingles nasce desligado e está no painel', () {
      expect(InterruptoresApp.estafetaIngles, 'feature_estafeta_ingles');
      InterruptoresApp.instance.esquecer();
      expect(
          InterruptoresApp.instance.ligadoAgora(InterruptoresApp.estafetaIngles),
          isFalse);
      expect(kInterruptoresApp, contains('feature_estafeta_ingles'));
    });

    test('a proposta SQL não tem DROP e nasce desligada', () {
      final sql = File(
              'supabase/migrations/PROPOSTA_20261206_nota90_b24_estafeta_ingles.sql')
          .readAsStringSync();
      final semComentarios = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n')
          .toLowerCase();
      expect(semComentarios.contains('drop '), isFalse);
      expect(semComentarios.contains('revoke'), isFalse);
      expect(sql, contains("('feature_estafeta_ingles', 'false'::jsonb"));
      expect(sql, contains('where user_id = auth.uid()'));
    });
  });

  group('B24 · separador Conta', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      BoraLang.notifier.value = AppLang.pt;
      EstafetaIdioma.esquecerParaTeste();
    });
    tearDown(() {
      BoraLang.notifier.value = AppLang.pt;
      InterruptoresApp.instance.esquecer();
    });

    testWidgets('desligado: não aparece a linha do idioma', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.estafetaIngles: false});
      await t.pumpWidget(
          MaterialApp(home: ContaEstafetaScreen(aoMudarModo: () {})));
      await t.pump();
      expect(find.byKey(const Key('estafeta_idioma')), findsNothing);
      expect(find.byType(LanguageToggle), findsNothing);
    });

    testWidgets('ligado: PT | EN muda a Conta para inglês', (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.estafetaIngles: true});
      await t.pumpWidget(ValueListenableBuilder<AppLang>(
        valueListenable: BoraLang.notifier,
        builder: (_, lang, __) => MaterialApp(
          key: ValueKey(lang),
          home: ContaEstafetaScreen(aoMudarModo: () {}),
        ),
      ));
      await t.pump();
      expect(find.byKey(const Key('estafeta_idioma')), findsOneWidget);
      expect(find.text('Idioma da app'), findsOneWidget);
      expect(find.text('Perfil'), findsOneWidget);

      await t.tap(find.byType(LanguageToggle));
      await t.pump();
      await t.pump();

      expect(BoraLang.current, AppLang.en);
      expect(find.text('App language'), findsOneWidget);
      expect(find.text('Account'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('My account'), findsOneWidget);
      expect(find.text('Perfil'), findsNothing);
    });
  });

  // Achado do revisor (07/12/2026): o idioma é um só para a app inteira e
  // fica no aparelho. Com o interruptor DESLIGADO, quem escolheu inglês no
  // lado do cliente não pode ver o estafeta em inglês.
  group('B24 · interruptor desligado manda no modo estafeta', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({BoraLang.prefsKey: 'en'});
      BoraLang.notifier.value = AppLang.en;
      EstafetaIdioma.esquecerParaTeste();
    });
    tearDown(() {
      BoraLang.notifier.value = AppLang.pt;
      EstafetaIdioma.esquecerParaTeste();
      InterruptoresApp.instance.esquecer();
    });

    testWidgets('desligado + inglês no aparelho: Conta fica "Perfil"',
        (t) async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.estafetaIngles: false});
      await EstafetaIdioma.entrarModoEstafeta();
      await t.pumpWidget(ValueListenableBuilder<AppLang>(
        valueListenable: BoraLang.notifier,
        builder: (_, lang, __) => MaterialApp(
          key: ValueKey(lang),
          home: ContaEstafetaScreen(aoMudarModo: () {}),
        ),
      ));
      await t.pump();
      expect(BoraLang.current, AppLang.pt);
      expect(find.text('Perfil'), findsOneWidget);
      expect(find.text('Profile'), findsNothing);
      // A escolha gravada no aparelho (lado do cliente) não se perde.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(BoraLang.prefsKey), 'en');
    });

    test('ao sair do modo estafeta volta o inglês do aparelho', () async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.estafetaIngles: false});
      await EstafetaIdioma.entrarModoEstafeta();
      expect(BoraLang.current, AppLang.pt);
      EstafetaIdioma.sairModoEstafeta();
      expect(BoraLang.current, AppLang.en);
    });

    test('ligado: o inglês do aparelho fica', () async {
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.estafetaIngles: true});
      await EstafetaIdioma.entrarModoEstafeta();
      expect(BoraLang.current, AppLang.en);
      EstafetaIdioma.sairModoEstafeta();
      expect(BoraLang.current, AppLang.en);
    });

    test('desligado e em português: nada muda', () async {
      BoraLang.notifier.value = AppLang.pt;
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.estafetaIngles: false});
      await EstafetaIdioma.entrarModoEstafeta();
      expect(BoraLang.current, AppLang.pt);
      EstafetaIdioma.sairModoEstafeta();
      expect(BoraLang.current, AppLang.pt);
    });

    test('o ecrã principal do estafeta chama entrar e sair', () {
      final src = File('lib/screens/driver_main_screen.dart').readAsStringSync();
      expect(src, contains('EstafetaIdioma.entrarModoEstafeta'));
      expect(src, contains('EstafetaIdioma.sairModoEstafeta'));
    });
  });

  group('B24 · mensagens do envio de fotos', () {
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    test('o rótulo traduzido entra numa frase toda em inglês', () {
      BoraLang.notifier.value = AppLang.en;
      final rotulo = 'foto do documento'.tr;
      expect('A {0} tem mais de 10 MB. Tira outra foto, por favor.'
          .trArgs([rotulo]), isNot(contains('tem mais')));
      expect('Não conseguimos enviar a {0}. Tenta outra vez.'.trArgs([rotulo]),
          startsWith("We couldn't upload the "));
      final src = File('lib/services/driver_foto_upload.dart').readAsStringSync();
      expect(src, contains("'A {0} tem mais de 10 MB. Tira outra foto, por favor.'.trArgs([rotulo])"));
      expect(src, contains("'Não conseguimos enviar a {0}. Tenta outra vez.'.trArgs([rotulo])"));
    });

    test('em português a frase fica igual à de antes', () {
      BoraLang.notifier.value = AppLang.pt;
      expect('A {0} tem mais de 10 MB. Tira outra foto, por favor.'
          .trArgs(['selfie']), 'A selfie tem mais de 10 MB. Tira outra foto, por favor.');
    });
  });

  group('B24 · frases do estafeta em inglês', () {
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    test('exemplos dos ecrãs principais', () {
      BoraLang.notifier.value = AppLang.en;
      expect('À espera de pedidos…'.tr, 'Waiting for orders…');
      expect('Novo pedido!'.tr, 'New order!');
      expect('Concluir entrega'.tr, 'Complete delivery');
      expect('Expira em {0}s'.trArgs([12]), 'Expires in 12s');
      expect('Prioridade nos pedidos'.tr, 'Priority on orders');
      expect('Acerto da semana'.tr, 'Weekly settlement');
    });

    test('em português nada muda', () {
      BoraLang.notifier.value = AppLang.pt;
      expect('À espera de pedidos…'.tr, 'À espera de pedidos…');
    });
  });
}

// ─── varredura (mesma ideia de tool/l10n/gerar_dicionario.py) ──────────────

class _Lit {
  _Lit(this.inicio, this.fim, this.texto, this.cru, this.corpo);
  final int inicio;
  final int fim;
  final String texto; // sem as interpolações
  final bool cru;
  final String corpo; // com {n} no lugar das interpolações
}

List<_Lit> _literais(String src) {
  final out = <_Lit>[];
  var i = 0;
  final n = src.length;
  while (i < n) {
    if (src.startsWith('//', i)) {
      final j = src.indexOf('\n', i);
      i = j < 0 ? n : j;
      continue;
    }
    if (src.startsWith('/*', i)) {
      final j = src.indexOf('*/', i + 2);
      i = j < 0 ? n : j + 2;
      continue;
    }
    final inicio = i;
    var c = src[i];
    var cru = false;
    if ((c == 'r' || c == 'R') &&
        i + 1 < n &&
        (src[i + 1] == "'" || src[i + 1] == '"') &&
        (i == 0 || !RegExp(r'[A-Za-z0-9_]').hasMatch(src[i - 1]))) {
      cru = true;
      i++;
      c = src[i];
    }
    if (c == "'" || c == '"') {
      final tres = src.startsWith(c * 3, i);
      final marca = tres ? c * 3 : c;
      var j = i + marca.length;
      final texto = StringBuffer();
      final corpo = StringBuffer();
      var args = 0;
      var ok = true;
      while (j < n) {
        if (!cru && src[j] == r'\') {
          final e = j + 1 < n ? src[j + 1] : '';
          final v = e == 'n' ? '\n' : e;
          texto.write(v);
          corpo.write(v);
          j += 2;
          continue;
        }
        if (!cru && src[j] == r'$' && j + 1 < n && src[j + 1] == '{') {
          var k = j + 2, d = 1;
          while (k < n && d > 0) {
            final ch = src[k];
            if (ch == "'" || ch == '"') {
              k++;
              while (k < n && src[k] != ch) {
                if (src[k] == r'\') k++;
                k++;
              }
              k++;
              continue;
            }
            if (ch == '{') d++;
            if (ch == '}') d--;
            k++;
          }
          corpo.write('{${args++}}');
          j = k;
          continue;
        }
        if (!cru &&
            src[j] == r'$' &&
            j + 1 < n &&
            RegExp(r'[A-Za-z_]').hasMatch(src[j + 1])) {
          final m = RegExp(r'[A-Za-z_][A-Za-z0-9_]*').matchAsPrefix(src, j + 1)!;
          corpo.write('{${args++}}');
          j = m.end;
          continue;
        }
        if (src.startsWith(marca, j)) break;
        if (!tres && src[j] == '\n') {
          ok = false;
          break;
        }
        texto.write(src[j]);
        corpo.write(src[j]);
        j++;
      }
      if (ok && j < n) {
        out.add(_Lit(inicio, j + marca.length, texto.toString(), cru || tres,
            corpo.toString()));
        i = j + marca.length;
        continue;
      }
      i = inicio + 1;
      continue;
    }
    i++;
  }
  return out;
}

/// Grupos de literais colados ('a' 'b') — o `.tr` vem depois do último.
List<List<_Lit>> _grupos(String src) {
  final grupos = <List<_Lit>>[];
  for (final l in _literais(src)) {
    if (grupos.isNotEmpty &&
        src.substring(grupos.last.last.fim, l.inicio).trim().isEmpty) {
      grupos.last.add(l);
    } else {
      grupos.add([l]);
    }
  }
  return grupos;
}

final _trDepois = RegExp(r'^\s*\.tr(?:Args\()?(?![A-Za-z])');
final _linhaIgnorada = RegExp(
    r"debugPrint|\bprint\(|^\s*import |\bKey\(|ValueKey|\.from\(|\.eq\(|"
    r"\.select\(|\.rpc\(|\.order\(|identifier:|prefs\.|RegExp\(|Uri\.|"
    r"\.contains\(|startsWith\(|endsWith\(|\.insert\(|\.update\(|'p_|"
    r"\bthrow |Exception\(");

bool _pareceTexto(String t) {
  final s = t.trim();
  if (!RegExp(r'[A-Za-zÀ-ÿ]{2}').hasMatch(s)) return false;
  if (s.startsWith('http') || s.startsWith('assets/')) return false;
  if (s.contains(' ') || RegExp(r'[À-ÿ]').hasMatch(s)) return true;
  if (RegExp(r'^[A-ZÀ-Ý][a-zà-ÿ]+[.!?:…]?$').hasMatch(s)) return true;
  return RegExp(r'^[A-ZÀ-Ý]{4,}$').hasMatch(s);
}

List<String> _semTr(String src) {
  final out = <String>[];
  for (final g in _grupos(src)) {
    if (g.any((l) => l.cru)) continue;
    final texto = g.map((l) => l.texto).join();
    if (!_pareceTexto(texto)) continue;
    final depois = src.substring(g.last.fim);
    if (_trDepois.hasMatch(depois)) continue;
    // ('a' 'b').tr — frase partida em literais dentro de parênteses.
    if (RegExp(r'^\s*\)\s*\.tr(?![A-Za-z])').hasMatch(depois)) continue;
    final ini = src.lastIndexOf('\n', g.first.inicio) + 1;
    var fimLinha = src.indexOf('\n', g.first.inicio);
    if (fimLinha < 0) fimLinha = src.length;
    final linha = src.substring(ini, fimLinha);
    if (_linhaIgnorada.hasMatch(linha)) continue;
    final antes = src.substring(0, g.first.inicio).trimRight();
    if (antes.endsWith('debugPrint(')) continue;
    final dep = depois.trimLeft();
    if (dep.startsWith('==') || antes.endsWith('==') || antes.endsWith('!=')) {
      continue;
    }
    if (dep.startsWith(':') &&
        (antes.endsWith('{') || antes.endsWith(',') || antes.endsWith('('))) {
      continue; // chave de mapa
    }
    if (antes.endsWith('[')) continue;
    out.add(texto);
  }
  return out;
}

Set<String> _comTr(String src) {
  final out = <String>{};
  for (final g in _grupos(src)) {
    if (g.any((l) => l.cru)) continue;
    if (_trDepois.hasMatch(src.substring(g.last.fim))) {
      out.add(g.map((l) => l.corpo).join());
    }
  }
  return out;
}
