// nota-90 B37 (06/12/2026) — Casa no automático: estado do ecrã.
import 'package:flutter/foundation.dart';

import '../l10n/tr.dart';
import '../models/plano_casa.dart';
import '../services/plano_casa_service.dart';

enum EstadoPlanoCasa { aCarregar, erro, pronto }

class PlanoCasaStore extends ChangeNotifier {
  PlanoCasaStore({PlanoCasaApi? api}) : _api = api ?? PlanoCasaSupabase();
  final PlanoCasaApi _api;

  EstadoPlanoCasa estado = EstadoPlanoCasa.aCarregar;
  List<EventoCasa> eventos = const [];
  List<CabazCasa> cabazes = const [];
  bool resumoDomingo = false;

  /// Ação em curso (para desligar os botões e não carregar duas vezes).
  bool ocupado = false;

  /// [aVista] = false volta a ler sem trocar o ecrã pelo indicador (depois
  /// de uma ação).
  Future<void> carregar({bool aVista = true}) async {
    if (aVista) {
      estado = EstadoPlanoCasa.aCarregar;
      notifyListeners();
    }
    try {
      final r = await Future.wait<Object>([
        _api.calendario(),
        _api.cabazes(),
        _api.resumoLigado(),
      ]);
      eventos = r[0] as List<EventoCasa>;
      cabazes = r[1] as List<CabazCasa>;
      resumoDomingo = r[2] as bool;
      estado = EstadoPlanoCasa.pronto;
    } catch (e) {
      debugPrint('[PlanoCasaStore] carregar falhou: $e');
      estado = EstadoPlanoCasa.erro;
    }
    notifyListeners();
  }

  CabazCasa? cabaz(String id) =>
      cabazes.where((c) => c.id == id).firstOrNull;

  /// Corre [acao] e volta a ler tudo. Devolve a mensagem de erro (ou null).
  Future<String?> _fazer(Future<void> Function() acao) async {
    if (ocupado) return null;
    ocupado = true;
    notifyListeners();
    try {
      await acao();
      await carregar(aVista: false);
      return null;
    } on PlanoCasaErro catch (e) {
      return e.mensagem;
    } catch (e) {
      debugPrint('[PlanoCasaStore] ação falhou: $e');
      return 'Não foi possível. Verifica a ligação e tenta outra vez.'.tr;
    } finally {
      ocupado = false;
      notifyListeners();
    }
  }

  Future<String?> definirResumo(bool ligado) async {
    final antes = resumoDomingo;
    resumoDomingo = ligado;
    notifyListeners();
    final erro = await _fazer(() => _api.definirResumo(ligado));
    if (erro != null) {
      resumoDomingo = antes;
      notifyListeners();
    }
    return erro;
  }

  Future<String?> criarCabaz(
          {required String orderId, required int diaSemana, String? nome}) =>
      _fazer(() => _api.criarCabaz(
          orderId: orderId, diaSemana: diaSemana, nome: nome));

  Future<String?> mudarDia(String cabazId, int diaSemana) =>
      _fazer(() => _api.mudarDia(cabazId, diaSemana));

  Future<String?> desligar(String cabazId) =>
      _fazer(() => _api.desligar(cabazId));

  Future<String?> saltar(String cabazId) => _fazer(() => _api.saltar(cabazId));

  /// Confirma e devolve o pedido antigo a pôr no carrinho; erro em [erro].
  Future<({String? orderId, String? erro})> confirmar(String cabazId) async {
    String? orderId;
    final erro = await _fazer(() async {
      orderId = await _api.confirmar(cabazId);
    });
    return (orderId: orderId, erro: erro);
  }
}
