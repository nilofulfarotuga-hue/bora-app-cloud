// SONS DO BORA (missão sons-bora-2026-12-05).
//
// Pedido do Danilo (05/12/2026): cada tipo de aviso com o seu som, nas 3
// plataformas. Este teste guarda a TABELA (tipo de aviso → som) e os gémeos:
// o enum SomBora (Dart), os 8 canais do MainActivity.kt, os ficheiros nas três
// pastas (mp3 / ogg / caf) e a lista do servidor (`_shared/sons.ts`).
//
// Cicatriz que isto evita: o som de um canal Android não muda depois de
// criado. Se o Kotlin e o Dart criarem o mesmo id com sons diferentes, manda
// quem chegar primeiro e o aparelho fica com o som errado para sempre.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/services/incoming_job_alert.dart';
import 'package:bora_app/services/notification_service.dart'
    show kTiposAvisoNovoEstafeta, toqueDoAvisoPersistente;
import 'package:bora_app/services/push_token_service.dart';
import 'package:bora_app/services/sound_service.dart';

String _ler(String caminho) =>
    File(caminho).readAsStringSync().replaceAll('\r\n', '\n');

const _chaves = <String>[
  'chamada',
  'chamada_parceiro',
  'cancelado',
  'mensagem',
  'pronto',
  'gorjeta',
  'aviso',
  'ja_esta',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('os 8 sons', () {
    test('a lista é a do pedido, com os nomes de ficheiro e de canal certos',
        () {
      expect(SomBora.values.map((s) => s.chave).toList(), _chaves);
      for (final s in SomBora.values) {
        expect(s.recurso, 'bora_${s.chave}');
        expect(s.canalId, 'bora_${s.chave}_v1');
        expect(s.caf, 'bora_${s.chave}.caf');
        expect(s.mp3, 'toque/bora_${s.chave}.mp3');
        expect(s.somAndroid.sound, s.recurso);
      }
    });

    test('só as duas chamadas tocam pelo volume do ALARME', () {
      final alarmes = SomBora.values.where((s) => s.alarme).toList();
      expect(alarmes, <SomBora>[SomBora.chamada, SomBora.chamadaParceiro]);
      for (final s in SomBora.values) {
        final canal = s.canal;
        expect(canal.id, s.canalId);
        expect(canal.playSound, isTrue);
        expect((canal.sound as RawResourceAndroidNotificationSound).sound,
            s.recurso);
        expect(canal.audioAttributesUsage,
            s.alarme ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification);
        expect(canal.importance, s.alarme ? Importance.max : Importance.high);
      }
    });

    test('o iPhone toca o .caf do som', () {
      for (final s in SomBora.values) {
        expect(s.detalhesIos.sound, s.caf);
        expect(s.detalhesIos.presentSound, isTrue);
      }
    });

    test('daChave aceita o nome curto, o do ficheiro e o do canal', () {
      expect(SomBora.daChave('gorjeta'), SomBora.gorjeta);
      expect(SomBora.daChave('bora_ja_esta'), SomBora.jaEsta);
      expect(SomBora.daChave('bora_chamada_parceiro_v1'), SomBora.chamadaParceiro);
      expect(SomBora.daChave('BORA_AVISO'), SomBora.aviso);
      expect(SomBora.daChave(null), isNull);
      expect(SomBora.daChave(''), isNull);
      expect(SomBora.daChave('bora_alert'), isNull);
    });
  });

  group('os ficheiros vão nas 3 plataformas', () {
    test('mp3 (app aberta e web), ogg (Android) e caf (iPhone) existem', () {
      for (final c in _chaves) {
        for (final f in <String>[
          'assets/toque/bora_$c.mp3',
          'android/app/src/main/res/raw/bora_$c.ogg',
          'ios/Runner/bora_$c.caf',
        ]) {
          final ficheiro = File(f);
          expect(ficheiro.existsSync(), isTrue, reason: '$f não existe');
          expect(ficheiro.lengthSync(), greaterThan(1000), reason: '$f vazio');
        }
      }
    });

    test('o pubspec empacota os 8 mp3', () {
      final pubspec = _ler('pubspec.yaml');
      for (final c in _chaves) {
        expect(pubspec, contains('    - assets/toque/bora_$c.mp3'));
      }
    });

    test('os 8 .caf estão na fase Resources do alvo Runner', () {
      final pbx = _ler('ios/Runner.xcodeproj/project.pbxproj');
      for (final c in _chaves) {
        // PBXBuildFile + lista da fase Resources.
        expect('bora_$c.caf in Resources'.allMatches(pbx).length,
            greaterThanOrEqualTo(2),
            reason: 'bora_$c.caf fora do bundle: o iPhone tocava o som do sistema');
        expect(pbx, contains('path = bora_$c.caf;'));
      }
    });

    test('o Android não deita os sons fora ao encolher os recursos', () {
      final keep = _ler('android/app/src/main/res/raw/keep.xml');
      expect(keep, contains('tools:keep="@raw/bora_*"'));
    });
  });

  group('Android nativo', () {
    final kt =
        _ler('android/app/src/main/kotlin/pt/boraapp/bora/MainActivity.kt');

    test('o MainActivity cria os MESMOS 8 canais, com o ficheiro certo', () {
      expect(kt, contains('createBoraSoundChannels()'));
      final arranque = kt.substring(
          kt.indexOf('override fun onCreate'), kt.indexOf('}', kt.indexOf('override fun onCreate')));
      expect(arranque, contains('createBoraSoundChannels()'));
      for (final s in SomBora.values) {
        expect(kt, contains('= "${s.canalId}"'), reason: s.canalId);
        expect(kt, contains('"${s.recurso}",'), reason: s.recurso);
        expect(kt, contains('"${s.canalNome}"'), reason: s.canalNome);
      }
    });

    test('as chamadas são iguais ao canal v4: alarme, passam o Não incomodar',
        () {
      final chamada = kt.substring(kt.indexOf('private fun createChamadaChannel'),
          kt.indexOf('private fun createAvisoChannel'));
      expect(chamada, contains('AudioAttributes.USAGE_ALARM'));
      expect(chamada, contains('setBypassDnd(true)'));
      expect(chamada, contains('NotificationManager.IMPORTANCE_HIGH'));
      expect(chamada, contains('VISIBILITY_PUBLIC'));
      expect(chamada, contains('enableVibration(true)'));
      expect(chamada, contains(r'android.resource://$packageName/raw/$som'));
      final criar = kt.substring(kt.indexOf('private fun createBoraSoundChannels'),
          kt.indexOf('private fun createChamadaChannel'));
      expect('createChamadaChannel('.allMatches(criar).length, 2);
      expect('createAvisoChannel('.allMatches(criar).length, 6);
    });

    test('os avisos curtos são notificação normal, de importância alta', () {
      final aviso = kt.substring(kt.indexOf('private fun createAvisoChannel'),
          kt.indexOf('private fun registerReservationsChannel'));
      expect(aviso, contains('AudioAttributes.USAGE_NOTIFICATION'));
      expect(aviso, contains('NotificationManager.IMPORTANCE_HIGH'));
      expect(aviso, isNot(contains('USAGE_ALARM')));
      expect(aviso, isNot(contains('setBypassDnd')));
    });

    test('o TVDE (fechado) fica com os canais antigos', () {
      expect(kt, contains('CHANNEL_OFFERS_ALARM_V4 = "bora_offers_alarm_v4"'));
      expect(kt, contains('CHANNEL_ORDERS_V3 = "bora_orders_urgent_v3"'));
      expect(kt, contains('createOffersAlarmChannelV4()'));
      expect(kt, contains('createDriverOfferChannelV3()'));
    });

    test('um aviso sem canal cai nos AVISOS, não no bip das ofertas', () {
      final manifesto = _ler('android/app/src/main/AndroidManifest.xml');
      final i = manifesto.indexOf(
          'com.google.firebase.messaging.default_notification_channel_id');
      expect(i, isNonNegative);
      expect(manifesto.substring(i, i + 160),
          contains('android:value="${SomBora.aviso.canalId}"'));
    });

    test('o arranque em Dart cria os 8 canais pela definição única', () {
      expect(_ler('lib/main.dart'),
          contains('await garantirCanaisDosSons(localPlugin);'));
      // Ninguém escreve o id de um canal novo à mão fora do enum.
      for (final f in <String>[
        'lib/main.dart',
        'lib/services/notification_service.dart',
        'lib/services/oferta_trabalho_aviso.dart',
      ]) {
        final codigo = _ler(f);
        for (final s in SomBora.values) {
          expect(codigo.contains("'${s.canalId}'"), isFalse,
              reason: '$f escreve ${s.canalId} à mão');
        }
      }
    });
  });

  group('a tabela: tipo de aviso → som', () {
    test('chamada: ofertas a estafetas e prestadores', () {
      for (final t in <String>[
        'new_order_offer',
        'cleaning_offer',
        'carwash_offer',
        'casa_offer',
        'order_preassigned',
        'order_reassigned',
        'teste_toque_oferta',
        'errand_budget_request',
      ]) {
        expect(somDoAviso(t), SomBora.chamada, reason: t);
      }
    });

    test('chamada do parceiro: pedido, reserva, marcação e receita novos', () {
      for (final t in <String>[
        'new_order',
        'scheduled_prep_reminder',
        'reservation_new_pending',
        'reservation_pending_alert',
        'appointment_new',
        'prescricao_nova',
        'prescricao_lembrete',
      ]) {
        expect(somDoAviso(t), SomBora.chamadaParceiro, reason: t);
      }
    });

    test('cancelado: pedido retirado e cancelamentos', () {
      for (final t in <String>[
        'order_unassigned',
        'appointment_cancelled',
        'reservation_cancelled',
        'reservation_late_cancel',
      ]) {
        expect(somDoAviso(t), SomBora.cancelado, reason: t);
      }
      expect(somDoAviso('cleaning_status', kind: 'cancelled'), SomBora.cancelado);
      expect(somDoAviso('carwash_status', status: 'cancelled'), SomBora.cancelado);
      expect(somDoAviso('casa_status', kind: 'booking_cancelled'), SomBora.cancelado);
      expect(somDoAviso('order_status', status: 'cancelled'), SomBora.cancelado);
    });

    test('mensagem: chat e mensagens do admin', () {
      expect(somDoAviso('chat'), SomBora.mensagem);
      expect(somDoAviso('chat_message'), SomBora.mensagem);
      expect(somDoAviso('admin_message'), SomBora.mensagem);
      expect(somDoAviso('admin_message', kind: 'free_text'), SomBora.mensagem);
    });

    test('pronto: pedido pronto na loja e estafeta a chegar', () {
      expect(somDoAviso('order_ready'), SomBora.pronto);
      expect(somDoAviso('admin_message', kind: 'order_ready'), SomBora.pronto);
      expect(somDoAviso('driver_arriving'), SomBora.pronto);
      expect(somDoAviso('driver_arrived'), SomBora.pronto);
    });

    test('gorjeta: gorjeta, recibo da semana e extrato do parceiro', () {
      expect(somDoAviso('tip_received'), SomBora.gorjeta);
      expect(somDoAviso('admin_message', kind: 'tip_received'), SomBora.gorjeta);
      expect(somDoAviso('settlement_receipt'), SomBora.gorjeta);
      expect(somDoAviso('partner_statement'), SomBora.gorjeta);
    });

    test('já está: o pedido chegou ao cliente', () {
      expect(somDoAviso('order_status', status: 'delivered'), SomBora.jaEsta);
      expect(somDoAviso(null, status: 'delivered'), SomBora.jaEsta);
    });

    test('aviso: tudo o resto', () {
      for (final t in <String>[
        'settlement_reminder',
        'driver_offline',
        'driver_wake',
        'low_rating',
        'purchase_finalized',
        'restaurante_do_dia',
        'status_change',
        'appointment_rescheduled',
        'cleaning_status',
      ]) {
        expect(somDoAviso(t), SomBora.aviso, reason: t);
      }
      expect(somDoAviso('order_status', status: 'onTheWay'), SomBora.aviso);
      expect(somDoAviso('order_status', status: 'preparing'), SomBora.aviso);
    });

    test('o TVDE está fechado: não muda de som', () {
      for (final t in <String>[
        'new_tvde_ride_offer',
        'tvde_ride_cancelled',
        'tvde_ride_status',
        'tvde_queue_update',
        'tvde_reservation_offer',
        'tvde_reservation_start_now',
        'tvde_chat',
      ]) {
        expect(somDoAviso(t), isNull, reason: t);
        expect(somDoPush(<String, dynamic>{'type': t, 'som': 'bora_aviso'}), isNull,
            reason: t);
      }
      expect(somDoAviso('admin_message', kind: 'tvde_cancel_compensation'), isNull);
      expect(
          somDoPush(<String, dynamic>{
            'type': 'admin_message',
            'kind': 'tvde_cancel_compensation',
            'som': 'bora_mensagem',
          }),
          isNull);
    });

    test('o som que o servidor manda no push ganha à tabela da app', () {
      expect(somDoPush(<String, dynamic>{'type': 'order_status', 'som': 'bora_ja_esta'}),
          SomBora.jaEsta);
      expect(somDoPush(<String, dynamic>{'type': 'qualquer_novo', 'som': 'gorjeta'}),
          SomBora.gorjeta);
      // Sem `som` (servidor antigo) decide a tabela da app.
      expect(somDoPush(<String, dynamic>{'type': 'order_status', 'status': 'delivered'}),
          SomBora.jaEsta);
      expect(somDoPush(<String, dynamic>{'type': 'order_unassigned'}), SomBora.cancelado);
      // O tipo pode vir de fora (aviso persistente).
      expect(somDoPush(const <String, dynamic>{}, tipo: 'low_rating'), SomBora.aviso);
    });
  });

  group('como toca', () {
    test('aviso persistente: só o trabalho a chegar toca em ciclo', () {
      // Trabalho a chegar: sempre uma das duas chamadas.
      expect(toqueDoAvisoPersistente(SomBora.chamada, urgent: true), SomBora.chamada);
      expect(toqueDoAvisoPersistente(SomBora.chamadaParceiro, urgent: true),
          SomBora.chamadaParceiro);
      expect(toqueDoAvisoPersistente(SomBora.aviso, urgent: true), SomBora.chamada);
      // Informação: o som curto. Uma chamada nunca toca 24 s sem ser urgente.
      expect(toqueDoAvisoPersistente(SomBora.cancelado, urgent: false), SomBora.cancelado);
      expect(toqueDoAvisoPersistente(SomBora.gorjeta, urgent: false), SomBora.gorjeta);
      expect(toqueDoAvisoPersistente(SomBora.chamada, urgent: false), SomBora.aviso);
      expect(toqueDoAvisoPersistente(SomBora.chamadaParceiro, urgent: false), SomBora.aviso);
    });

    test('o serviço de notificações usa a tabela e deixa o TVDE como estava', () {
      final ns = _ler('lib/services/notification_service.dart');
      // Chat em fundo: canal das mensagens (saiu do v3).
      final chat = ns.substring(ns.indexOf("if (data['type'] == 'chat' ||"),
          ns.indexOf("if (data['type'] == 'new_order') {"));
      expect(chat, contains('const somChat = SomBora.mensagem;'));
      expect(chat, contains('iOS: somChat.detalhesIos'));
      expect(chat, isNot(contains('bora_orders_urgent_v3')));
      expect(chat, isNot(contains('bora_alert')));
      // Pedido novo da loja em fundo: chamada do parceiro, ainda em ciclo.
      final loja = ns.substring(ns.indexOf("if (data['type'] == 'new_order') {"),
          ns.indexOf("if (data['type'] == 'tvde_ride_cancelled') {"));
      expect(loja, contains('const somLoja = SomBora.chamadaParceiro;'));
      expect(loja, contains('additionalFlags: Int32List.fromList(<int>[4])'));
      expect(loja, isNot(contains('kCanalOfertasAlarme')));
      // Os avisos persistentes passam os dados do push para escolher o som.
      expect('dados: data,'.allMatches(ns).length, greaterThanOrEqualTo(19));
      expect(ns, contains('somDoPush(dados ?? const <String, dynamic>{}, tipo: type)'));
      // Teste do toque: toca o som que o painel pedir.
      final teste = ns.substring(ns.indexOf('Future<void> mostrarTesteDoToque('));
      expect(teste.substring(0, 600), contains("SomBora.daChave(data['som']) ?? SomBora.chamada"));
      // Com a app aberta: som curto pela tabela; o chat deixou o clique do sistema.
      expect(ns, contains('void _tocarCurto(Map<String, dynamic> dados)'));
      expect(ns, contains('_sound.playOnce(som: SomBora.mensagem)'));
      expect(ns, isNot(contains('SystemSound.play(SystemSoundType.click)')));
      // TVDE: os avisos de corrida continuam no canal v4 com o bora_alert.
      final tvde = ns.substring(ns.indexOf("if (data['type'] == 'new_tvde_ride_offer') {"));
      expect(tvde.substring(0, 2500), contains('kCanalOfertasAlarme,'));
      expect(tvde.substring(0, 2500),
          contains("RawResourceAndroidNotificationSound('bora_alert')"));
    });

    test('os ecrãs do TVDE não mudam de som', () {
      final tvde = _ler('lib/screens/driver/tvde/tvde_offer_screen.dart');
      expect(tvde, contains('SoundService'));
      expect(tvde, isNot(contains('SomBora.')));
    });

    test('os ecrãs que tocam em ciclo pedem a chamada certa', () {
      expect(_ler('lib/screens/driver_home_screen.dart'),
          contains('playLoop(som: SomBora.chamada)'));
      expect(_ler('lib/widgets/trabalho_oferta_overlay_host.dart'),
          contains('playLoop(som: SomBora.chamada)'));
      for (final f in <String>[
        'lib/screens/partner_dashboard_screen.dart',
        'lib/screens/partner/farmacia/parceiro_prescricoes_screen.dart',
        'lib/screens/partner/impressao/parceiro_impressoes_screen.dart',
      ]) {
        expect(_ler(f), contains('playLoop(som: SomBora.chamadaParceiro)'), reason: f);
      }
    });
  });

  group('SoundService: que ficheiro toca', () {
    // Sem aparelho não há leitor de áudio nativo: responde-se "ok" ao plugin.
    setUpAll(() {
      final mensageiro =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final canal in <String>[
        'xyz.luan/audioplayers',
        'xyz.luan/audioplayers.global',
      ]) {
        mensageiro.setMockMethodCallHandler(
            MethodChannel(canal), (MethodCall chamada) async => null);
      }
    });
    tearDown(SoundService.esquecerSonsWeb);

    test('telemóvel: o mp3 do som; sem som pedido, o alerta de sempre', () {
      final s = SoundService(partilharLeitor: false);
      for (final som in SomBora.values) {
        expect(s.ficheiroPara(som), 'toque/bora_${som.chave}.mp3');
      }
      expect(s.ficheiroPara(null), 'sounds/bora_alert.wav');
    });

    test('web: um som por desbloquear cai no alerta antigo (nunca mudo)', () {
      final s = SoundService(partilharLeitor: true);
      expect(s.usaLeitorPartilhado, isTrue);
      expect(s.ficheiroPara(SomBora.chamada), 'sounds/bora_alert.wav');
      expect(s.ficheiroPara(null), 'sounds/bora_alert.wav');
    });
  });

  group('o servidor só manda os sons novos a quem tem a app nova', () {
    test('a app grava o build no registo do aparelho (menos web e build local)',
        () {
      expect(PushTokenService.buildParaGravar(web: false, versionCode: 788), 788);
      expect(PushTokenService.buildParaGravar(web: true, versionCode: 788), isNull,
          reason: 'a web não tem canais nem .caf');
      expect(PushTokenService.buildParaGravar(web: false, versionCode: 0), isNull,
          reason: 'build local, sem número');
      final codigo = _ler('lib/services/push_token_service.dart');
      expect(codigo, contains("'push_token_gravar_build'"));
      expect(codigo, contains('await _gravarBuild(token);'));
      // O registo antigo não mudou de assinatura.
      expect(codigo, contains("'register_push_token'"));
    });

    test('a migração só ACRESCENTA a coluna e nasce fechada a anon', () {
      final sql = _ler('supabase/migrations/20261205124213_sons_bora_app_build.sql');
      for (final t in <String>[
        'driver_push_tokens',
        'client_push_tokens',
        'partner_push_tokens',
        'provider_push_tokens',
      ]) {
        expect(sql, contains(t), reason: t);
      }
      expect('ADD COLUMN IF NOT EXISTS app_build'.allMatches(sql).length, 4);
      // Sem contar os comentários (que explicam como reverter), nada se apaga.
      final semComentarios = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
      expect(RegExp(r'\bDROP\s+(TABLE|COLUMN)\b', caseSensitive: false)
              .hasMatch(semComentarios),
          isFalse);
      expect(sql, contains('push_token_gravar_build'));
      expect(RegExp(r'REVOKE ALL[^;]*FROM[^;]*anon', caseSensitive: false).hasMatch(sql),
          isTrue);
      expect(sql, contains('ios_alerta_critico_ativo'));
    });

    test('o servidor e a app têm a mesma lista de sons', () {
      final ts = _ler('supabase/functions/_shared/sons.ts');
      final lista = RegExp(r"export const SONS: readonly Som\[\] = \[([^\]]+)\]")
          .firstMatch(ts)!
          .group(1)!;
      final doServidor = RegExp(r"'([a-z_]+)'")
          .allMatches(lista)
          .map((m) => m.group(1)!)
          .toList();
      expect(doServidor, SomBora.values.map((s) => s.chave).toList());
      expect(ts, contains(r'`bora_${som}_v1`'));
      expect(ts, contains(r'`bora_${som}.caf`'));
      // Sem `app_build`, o aparelho recebe o aviso antigo.
      expect(ts, contains('if (!temSonsNovos(t)) return legado'));
    });
  });

  group('avisos novos ao estafeta: pedido pronto e gorjeta (B6)', () {
    test('a app conhece os dois tipos e dá-lhes o som certo', () {
      expect(kTiposAvisoNovoEstafeta, <String>{'order_ready', 'tip_received'});
      expect(somDoPush(<String, dynamic>{'type': 'order_ready'}), SomBora.pronto);
      expect(somDoPush(<String, dynamic>{'type': 'tip_received'}),
          SomBora.gorjeta);
      // A app nova recebe o nome do som em `data.som` (servidor: nomeDoSom).
      expect(
          somDoPush(<String, dynamic>{'type': 'tip_received', 'som': 'bora_gorjeta'}),
          SomBora.gorjeta);
      // Informação, não chamada: nunca tocam em ciclo.
      expect(toqueDoAvisoPersistente(SomBora.pronto, urgent: false),
          SomBora.pronto);
      expect(toqueDoAvisoPersistente(SomBora.gorjeta, urgent: false),
          SomBora.gorjeta);
    });

    test('com a app aberta desenham-se; em segundo plano é o sistema (sem dobrar)',
        () {
      final ns = _ler('lib/services/notification_service.dart');
      // Têm desenho no mesmo sítio dos outros avisos ao estafeta.
      expect(ns, contains("case 'order_ready':\n    case 'tip_received':"));
      // App aberta (telemóvel) e web: os dois caminhos olham para o conjunto.
      expect(
          'kTiposAvisoNovoEstafeta.contains(type)'.allMatches(ns).length,
          greaterThanOrEqualTo(2));
      // Vêm com bloco `notification`: se entrassem na lista do segundo plano o
      // aviso aparecia duas vezes (o do sistema e o local).
      final persistentes = RegExp(
              r'const Set<String> _kPersistentCategoryTypes = <String>\{(.*?)\n\};',
              dotAll: true)
          .firstMatch(ns)!
          .group(1)!;
      expect(persistentes.contains("'order_ready'"), isFalse);
      expect(persistentes.contains("'tip_received'"), isFalse);
    });

    test('o servidor: gatilhos só de aviso, que nunca partem o pedido nem a gorjeta',
        () {
      String sql(String f) => _ler('supabase/migrations/$f')
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
      final pronto = sql('20261205132504_sons_bora_pedido_pronto.sql');
      expect(pronto, contains("'order_ready'"));
      expect(pronto, contains('after update of status on public.orders'));
      expect(pronto, contains('exception when others then'));
      expect(pronto, contains('raise warning'));
      final gorjeta = sql('20261205132529_sons_bora_gorjeta_aviso.sql');
      expect(gorjeta, contains("'tip_received'"));
      expect(gorjeta, contains('Recebeste uma gorjeta de '));
      expect(gorjeta, contains('exception when others then'));
      // Só lê: nenhuma escrita em tabelas, nenhum valor mudado.
      for (final m in <String>[pronto, gorjeta]) {
        expect(RegExp(r'\b(insert into|update public\.|delete from)\b',
                caseSensitive: false)
            .hasMatch(m), isFalse);
        expect(m, contains('from public, anon, authenticated'));
      }
      // TVDE fica de fora; o marcador "sem prestador" não é ninguém.
      expect(gorjeta, contains("new.target is distinct from 'order'"));
      expect(gorjeta, contains("'00000000-0000-0000-0000-000000000000'::uuid"));
      // O servidor conhece os dois tipos.
      final fn = _ler('supabase/functions/notify-driver-assigned/index.ts');
      expect(fn, contains("'order_ready', 'tip_received'"));
    });
  });
}
