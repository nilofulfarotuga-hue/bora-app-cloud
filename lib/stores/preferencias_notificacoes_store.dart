import 'package:flutter/foundation.dart';

import '../models/preferencias_notificacoes.dart';
import '../services/preferencias_notificacoes_service.dart';

enum EstadoPreferenciasNotificacoes { aCarregar, pronto, erro }

/// O que o ecrã tem de dizer à pessoa depois de uma tentativa de gravar.
enum AvisoPreferenciasNotificacoes {
  nenhum,

  /// O servidor não gravou: a escolha voltou ao que estava.
  naoGuardou,

  /// Gravou, mas o aviso continua desligado porque depende das Promoções.
  precisaDePromocoes,
}

typedef LerPreferenciasNotificacoes = Future<PreferenciasNotificacoes> Function();
typedef DefinirPreferenciaNotificacao = Future<PreferenciasNotificacoes> Function(
    CategoriaNotificacao categoria, bool ligado);

/// Notificações à escolha (nota-90-2026-12-05 · B12): estado do ecrã
/// Perfil → Notificações. Cada mudança grava na hora; se o servidor falhar, o
/// interruptor volta ao que estava e fica um aviso visível no próprio ecrã.
class PreferenciasNotificacoesStore extends ChangeNotifier {
  PreferenciasNotificacoesStore({
    LerPreferenciasNotificacoes? ler,
    DefinirPreferenciaNotificacao? definir,
  })  : _ler = ler ?? const PreferenciasNotificacoesService().ler,
        _definir = definir ?? const PreferenciasNotificacoesService().definir;

  final LerPreferenciasNotificacoes _ler;
  final DefinirPreferenciaNotificacao _definir;

  EstadoPreferenciasNotificacoes _estado = EstadoPreferenciasNotificacoes.aCarregar;
  PreferenciasNotificacoes? _preferencias;
  AvisoPreferenciasNotificacoes _aviso = AvisoPreferenciasNotificacoes.nenhum;
  bool _aGravar = false;
  bool _fechado = false;

  EstadoPreferenciasNotificacoes get estado => _estado;
  PreferenciasNotificacoes? get preferencias => _preferencias;
  AvisoPreferenciasNotificacoes get aviso => _aviso;

  /// Há uma gravação a caminho: os interruptores esperam por ela.
  bool get aGravar => _aGravar;

  bool ligada(CategoriaNotificacao c) => _preferencias?.ligada(c) ?? c.sempreLigada;

  Future<void> carregar() async {
    _estado = EstadoPreferenciasNotificacoes.aCarregar;
    _aviso = AvisoPreferenciasNotificacoes.nenhum;
    _avisar();
    try {
      _preferencias = await _ler();
      _estado = EstadoPreferenciasNotificacoes.pronto;
    } catch (e) {
      debugPrint('[PreferenciasNotificacoes] ler falhou: $e');
      _estado = EstadoPreferenciasNotificacoes.erro;
    }
    _avisar();
  }

  Future<void> mudar(CategoriaNotificacao categoria, bool ligado) async {
    final antes = _preferencias;
    if (categoria.sempreLigada || antes == null || _aGravar) return;
    if (antes.ligada(categoria) == ligado) return;

    _aGravar = true;
    _aviso = AvisoPreferenciasNotificacoes.nenhum;
    _preferencias = antes.com(categoria, ligado);
    _avisar();
    try {
      final gravado = await _definir(categoria, ligado);
      _preferencias = gravado;
      if (gravado.ligada(categoria) != ligado) {
        _aviso = ligado
            ? AvisoPreferenciasNotificacoes.precisaDePromocoes
            : AvisoPreferenciasNotificacoes.naoGuardou;
      }
    } catch (e) {
      debugPrint('[PreferenciasNotificacoes] gravar ${categoria.chave} falhou: $e');
      _preferencias = antes;
      _aviso = AvisoPreferenciasNotificacoes.naoGuardou;
    } finally {
      _aGravar = false;
      _avisar();
    }
  }

  void _avisar() {
    if (!_fechado) notifyListeners();
  }

  @override
  void dispose() {
    _fechado = true;
    super.dispose();
  }
}
