import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/avaliacao_loja.dart';
import '../services/avaliacoes_loja_service.dart';
import '../services/interruptores_app.dart';
import '../utils/falha_servidor.dart';

/// Em que ponto está a página de avaliações de uma loja.
///
/// [precisaConta]: o visitante sem conta não lê avaliações (o servidor fecha-as
/// de propósito); o ecrã pede-lhe para entrar em vez de mostrar um erro de rede
/// que nunca passava com "Tentar outra vez" (erros-visitante-2026-12-15).
enum EstadoAvaliacoesLoja { aCarregar, pronto, desligado, erro, precisaConta }

/// Porquê falhou a leitura (o ecrã escolhe a frase).
enum ErroAvaliacoesLoja { tempo, falha }

/// Estado da página de avaliações de UMA loja (nota-90 · B6). Vive enquanto o
/// ecrã está aberto: quem o cria é o ecrã.
class AvaliacoesLojaStore extends ChangeNotifier {
  AvaliacoesLojaStore({
    required this.restaurantId,
    AvaliacoesLojaPorta? porta,
    Future<bool> Function()? interruptor,
  })  : _porta = porta ?? AvaliacoesLojaServidor(),
        _interruptor = interruptor ??
            (() => InterruptoresApp.instance
                .ligado(InterruptoresApp.avaliacoesCliente));

  final String restaurantId;
  final AvaliacoesLojaPorta _porta;
  final Future<bool> Function() _interruptor;

  static const int porPagina = 20;

  EstadoAvaliacoesLoja _estado = EstadoAvaliacoesLoja.aCarregar;
  EstadoAvaliacoesLoja get estado => _estado;

  ErroAvaliacoesLoja? _erro;
  ErroAvaliacoesLoja? get erro => _erro;

  AvaliacoesLoja _resumo = AvaliacoesLoja.desligado;

  /// Notas, resumo por IA e "Mais gostados" (da primeira página).
  AvaliacoesLoja get resumo => _resumo;

  final List<AvaliacaoLoja> _avaliacoes = <AvaliacaoLoja>[];
  List<AvaliacaoLoja> get avaliacoes => List.unmodifiable(_avaliacoes);

  bool _temMais = false;
  bool get temMais => _temMais;

  bool _aCarregarMais = false;
  bool get aCarregarMais => _aCarregarMais;

  /// Falhou a ir buscar a página seguinte (as que já estão ficam).
  bool _erroAoCarregarMais = false;
  bool get erroAoCarregarMais => _erroAoCarregarMais;

  bool _fechada = false;

  /// Sobe a cada [carregar]. Uma resposta que chega de uma leitura anterior
  /// (página seguinte pedida antes de puxar para atualizar, por exemplo) já
  /// não é desta lista e deita-se fora.
  int _geracao = 0;

  @override
  void dispose() {
    _fechada = true;
    super.dispose();
  }

  void _avisar() {
    if (!_fechada) notifyListeners();
  }

  Future<void> carregar() async {
    final geracao = ++_geracao;
    _estado = EstadoAvaliacoesLoja.aCarregar;
    _erro = null;
    _erroAoCarregarMais = false;
    _aCarregarMais = false;
    _avisar();
    try {
      // Interruptor desligado (ou servidor ainda sem a função): não se chama nada.
      final ligado = await _interruptor();
      if (geracao != _geracao) return;
      if (!ligado) {
        _estado = EstadoAvaliacoesLoja.desligado;
        _avisar();
        return;
      }
      final r = await _porta.carregar(restaurantId, limite: porPagina);
      if (geracao != _geracao) return;
      if (!r.ligado) {
        _estado = EstadoAvaliacoesLoja.desligado;
      } else {
        _resumo = r;
        _avaliacoes
          ..clear()
          ..addAll(r.avaliacoes);
        _temMais = r.temMais;
        _estado = EstadoAvaliacoesLoja.pronto;
      }
    } on TimeoutException {
      if (geracao != _geracao) return;
      _erro = ErroAvaliacoesLoja.tempo;
      _estado = EstadoAvaliacoesLoja.erro;
    } catch (e) {
      debugPrint('[AvaliacoesLojaStore] $e');
      if (geracao != _geracao) return;
      if (classificarFalha(e) == FalhaServidor.semPermissao) {
        // `avaliacoes_loja_cliente` está fechada a quem não entrou, de
        // propósito (migração 20261205154249): o servidor responde 401/42501.
        // Isso não é falta de rede — "Tentar outra vez" nunca resultava.
        _estado = EstadoAvaliacoesLoja.precisaConta;
      } else {
        _erro = ErroAvaliacoesLoja.falha;
        _estado = EstadoAvaliacoesLoja.erro;
      }
    }
    _avisar();
  }

  Future<void> carregarMais() async {
    if (_aCarregarMais || !_temMais || _estado != EstadoAvaliacoesLoja.pronto) {
      return;
    }
    final geracao = _geracao;
    _aCarregarMais = true;
    _erroAoCarregarMais = false;
    _avisar();
    try {
      final r = await _porta.carregar(restaurantId,
          limite: porPagina, offset: _avaliacoes.length);
      // A lista foi lida de novo entretanto: esta página era da lista antiga.
      if (geracao != _geracao) return;
      // Compara por ID: uma avaliação nova entretanto empurra a lista e a
      // página seguinte pode repetir a última.
      final jaTenho = {for (final a in _avaliacoes) a.id};
      _avaliacoes.addAll(r.avaliacoes.where((a) => !jaTenho.contains(a.id)));
      _temMais = r.ligado && r.temMais;
    } catch (e) {
      debugPrint('[AvaliacoesLojaStore] mais: $e');
      if (geracao != _geracao) return;
      _erroAoCarregarMais = true;
    }
    _aCarregarMais = false;
    _avisar();
  }

  /// Denuncia e, se o servidor aceitou, tira a avaliação da lista (ela fica
  /// escondida de todos até a equipa a analisar).
  Future<ResultadoAvaliacao> denunciar(
    String ratingId,
    MotivoDenuncia motivo, {
    String? detalhe,
  }) async {
    final r = await _porta.denunciar(ratingId, motivo, detalhe: detalhe);
    if (r.ok) {
      _avaliacoes.removeWhere((a) => a.id == ratingId);
      _avisar();
    }
    return r;
  }
}
