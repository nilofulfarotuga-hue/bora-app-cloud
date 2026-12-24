/// SERVIÇOS (casa, limpeza, lavagem) — posição ao vivo do profissional.
///
/// Pedido do Danilo de 23/12/2026: no painel não se via onde estava o
/// profissional nem se ainda estava em casa do cliente. Entre "A caminho" e o
/// fim do trabalho — nunca antes nem depois — a app envia a posição a cada
/// ~30 s (`servico_posicao_enviar`), que guarda só a última. Quem vê é a
/// equipa Bora, no mapa "Pedidos ao Vivo". Recusar não impede de trabalhar.
/// O GPS e o serviço em primeiro plano são os mesmos do estafeta.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import 'localizacao_online.dart';
import 'location_service.dart';

class ServicoLocalizacao {
  ServicoLocalizacao._();

  static final ServicoLocalizacao instance = ServicoLocalizacao._();

  static const Duration intervalo = Duration(seconds: 30);
  static const Duration _entreTentativas = Duration(minutes: 1);
  /// null = nunca perguntado; true/false = o que a pessoa respondeu.
  static const String _kAceitou = 'bora_app.servico_localizacao_aceite_v1';

  final Set<String> _categorias = {};
  StreamSubscription<Position>? _gps;
  Timer? _timer;
  Position? _ultima;
  bool _aLigar = false;
  bool _aEnviar = false;
  bool _semServico = false;
  DateTime? _tentativa;

  bool get aPartilhar => _timer != null;

  /// Os stores dizem, a cada mudança, se têm trabalho a decorrer.
  void atualizar(String categoria, {required bool aDecorrer}) {
    if (aDecorrer) {
      _categorias.add(categoria);
      unawaited(_ligar());
    } else if (_categorias.remove(categoria) && _categorias.isEmpty) {
      _parar();
    }
  }

  void _parar() {
    _timer?.cancel();
    _timer = null;
    unawaited(_gps?.cancel());
    _gps = null;
    _ultima = null;
    _semServico = false;
    _tentativa = null;
  }

  Future<void> _ligar({bool jaPediu = false}) async {
    // Ligado em fundo fica sem serviço: religa-se com a app à frente.
    final religar = _semServico &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_aLigar || (_timer != null && !religar)) return;
    final agora = DateTime.now();
    final t = _tentativa;
    if (!jaPediu && t != null && agora.difference(t) < _entreTentativas) return;
    _tentativa = agora;
    _aLigar = true;
    try {
      if (LocationService.isConsentBlocked) return;
      // Ter dado o GPS à app para outra coisa não é ter aceitado isto.
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_kAceitou) != true) return;
      // Aqui nunca se pede a permissão: isso é do [pedir], com explicação.
      final p = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 5));
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) {
        return;
      }
      final definicoes = await LocalizacaoOnline.definicoes(
        titulo: 'Trabalho a decorrer'.tr,
        texto: 'A equipa Bora vê a tua posição até acabares o trabalho.'.tr,
      );
      if (_categorias.isEmpty) return; // acabou entretanto
      _semServico = gpsLigadoSemServicoPorEstarEmFundo(definicoes);
      await _gps?.cancel();
      _gps = Geolocator.getPositionStream(locationSettings: definicoes).listen(
        (pos) {
          final primeira = _ultima == null;
          _ultima = pos;
          if (primeira) unawaited(_enviar());
        },
        onError: (Object e) => debugPrint('[ServicoLocalizacao] gps: $e'),
      );
      _timer ??= Timer.periodic(intervalo, (_) => unawaited(_enviar()));
    } catch (e) {
      debugPrint('[ServicoLocalizacao] ligar: $e');
    } finally {
      _aLigar = false;
    }
  }

  Future<void> _enviar() async {
    final p = _ultima;
    // Posição velha não se reenvia: no painel pareceria recente.
    if (_aEnviar ||
        p == null ||
        DateTime.now().difference(p.timestamp) > const Duration(minutes: 2)) {
      return;
    }
    _aEnviar = true;
    try {
      final r = await Supabase.instance.client.rpc('servico_posicao_enviar',
          params: {
            'p_lat': p.latitude,
            'p_lng': p.longitude,
          }).timeout(const Duration(seconds: 15));
      if (r is Map && r['error'] == 'sem_trabalho') {
        _categorias.clear();
        _parar();
      }
    } catch (e) {
      debugPrint('[ServicoLocalizacao] enviar: $e');
    } finally {
      _aEnviar = false;
    }
  }

  /// Ao carregar em "A caminho" (ou ao abrir um trabalho já a decorrer):
  /// explica uma vez para que serve e pede a permissão. Nunca bloqueia.
  Future<void> pedir(BuildContext context) async {
    try {
      if (LocationService.isConsentBlocked) return;
      var p = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 5));
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_kAceitou) == null) {
        if (!context.mounted) return;
        final aceitou = await showDialog<bool>(
          context: context,
          builder: (_) => const ServicoLocalizacaoExplicacao(),
        );
        if (aceitou == null) return; // fechou sem responder: volta a perguntar
        await prefs.setBool(_kAceitou, aceitou);
        if (!aceitou) return;
        if (p == LocationPermission.denied) {
          p = await Geolocator.requestPermission()
              .timeout(const Duration(seconds: 30));
        }
      }
      if (_categorias.isNotEmpty) await _ligar(jaPediu: true);
    } catch (e) {
      debugPrint('[ServicoLocalizacao] pedir: $e');
    }
  }
}

class ServicoLocalizacaoExplicacao extends StatelessWidget {
  const ServicoLocalizacaoExplicacao({super.key});

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.location_on, size: 40),
        title: Text('A tua localização durante o trabalho'.tr,
            textAlign: TextAlign.center),
        content: Text(
            'Desde que carregas em "A caminho" até acabares o trabalho, a equipa Bora vê onde estás, mesmo com a app minimizada ou o ecrã desligado. Serve para te ajudar e para acompanhar o pedido. Quando acabas, para. Se recusares, podes trabalhar na mesma.'
                .tr),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Agora não'.tr)),
          FilledButton(
              key: const Key('servico_localizacao_aceitar'),
              onPressed: () => Navigator.pop(context, true),
              child: Text('Aceitar e continuar'.tr)),
        ],
      );
}
