import 'package:flutter/foundation.dart';

import '../models/descobrir.dart';
import '../services/descobrir_service.dart';

/// Estado da secção "Descobrir" do cliente (nota-90-2026-12-05, bloco B9):
/// o interruptor, as coleções e as listas prontas. Quem desenha é a
/// `DescobrirSecao`; este store só guarda o que o servidor disse.
///
/// Nunca rebenta: com o interruptor desligado, sem sessão ou sem rede fica
/// vazio e a secção não aparece.
class DescobrirStore extends ChangeNotifier {
  DescobrirStore({DescobrirFonte? fonte})
      : _fonte = fonte ?? DescobrirService.instance;

  final DescobrirFonte _fonte;

  bool _ligado = false;
  bool _carregado = false;
  List<ColecaoLojas> _colecoes = const [];
  List<ListaPronta> _listas = const [];
  int _versao = 0;
  bool _fechado = false;

  DescobrirFonte get fonte => _fonte;

  /// O interruptor `feature_descobrir` está ligado.
  bool get ligado => _ligado;

  /// Já houve uma leitura completa (com ou sem resultados).
  bool get carregado => _carregado;
  List<ColecaoLojas> get colecoes => _colecoes;
  List<ListaPronta> get listas => _listas;

  /// Nada para mostrar.
  bool get vazio => !_ligado || (_colecoes.isEmpty && _listas.isEmpty);

  /// Lê o interruptor e, se estiver ligado, as coleções e as listas.
  Future<void> carregar() async {
    final minha = ++_versao;
    var ligado = false;
    var colecoes = const <ColecaoLojas>[];
    var listas = const <ListaPronta>[];
    try {
      ligado = await _fonte.ligado();
      if (ligado) {
        final lidos = await Future.wait<Object>([
          _fonte.colecoes(),
          _fonte.listas(),
        ]);
        colecoes = lidos[0] as List<ColecaoLojas>;
        listas = lidos[1] as List<ListaPronta>;
      }
    } catch (e) {
      debugPrint('[DescobrirStore] carregar: $e');
    }
    // Uma leitura mais nova (ou o ecrã fechado) ganha a esta.
    if (_fechado || minha != _versao) return;
    _ligado = ligado;
    _colecoes = List.unmodifiable(colecoes);
    _listas = List.unmodifiable(listas);
    _carregado = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _fechado = true;
    super.dispose();
  }
}
