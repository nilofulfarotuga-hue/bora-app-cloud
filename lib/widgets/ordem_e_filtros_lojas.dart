import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../models/ordem_lojas.dart';
import '../models/restaurant_model.dart';
import '../services/definicoes_publicas.dart';
import '../services/interruptores_app.dart';
import '../services/lojas_mais_pedidas.dart';
import '../services/ordem_lojas_guardada.dart';
import '../services/promessa_entrega_service.dart';
import '../utils/ordenar_lojas.dart';
import 'filtros_rapidos_lojas.dart';
import 'folha_ordenar_lojas.dart';

/// O que as listas de lojas do cliente (restaurantes, mercados, lojas e
/// farmácias) têm em comum desde a nota-90 B7 (05/12/2026): a fila fixa com o
/// botão "Ordenar" e os filtros rápidos, a ordem escolhida (guardada no
/// aparelho) e os dados para ordenar.
///
/// Cada leitura chega por si e nenhuma lança: sem rede a lista fica como era,
/// sem botão e sem filtros.
mixin OrdemEFiltrosLojas<T extends StatefulWidget> on State<T> {
  /// Filtros que o admin deixou ligados e a ordem por defeito do painel.
  ConfigFiltrosLojas cfgFiltros = ConfigFiltrosLojas.desligada;

  /// Filtros que a pessoa tem ativos agora.
  FiltrosAtivos filtrosAtivos = const FiltrosAtivos();

  Set<String> _lojasComEntregaGratis = const <String>{};

  /// Interruptor `feature_ordenar_lojas`. [carregarOrdemEFiltros] põe-lhe logo
  /// o último valor conhecido (ou o de recurso, ligado), para o ecrã não
  /// abrir com a fila antiga e saltar para a nova; o servidor confirma depois.
  bool ordenarLigado = false;

  OrdemLojas? _escolhaDoCliente;
  Map<String, int> _posicaoPedidos = const <String, int>{};
  bool _modoOcupadoLigado = false;

  /// parceiros-primeiro (23/12/2026): a lista que liga "Recomendadas" (só a
  /// de Restaurantes, fora de "Reservar Mesa") devolve true. As outras ficam
  /// como estavam.
  bool get comRecomendadas => false;

  /// A loja que o painel pôs em primeiro (`restaurante_em_primeiro`); só se
  /// lê nas listas com [comRecomendadas].
  RestauranteEmPrimeiro? _emPrimeiro;

  /// A loja que fica no topo de "Recomendadas" agora, ou null (sem loja no
  /// painel, ou a data já passou).
  String? restauranteEmPrimeiroAgora([DateTime? agora]) =>
      _emPrimeiro?.lojaEm(agora ?? DateTime.now());

  /// nota-90 · B15 (06/12/2026): a morada para a qual já se pediram as
  /// promessas de entrega (TEMPOS JUSTOS), para "Mais rápido" ordenar pelo
  /// MESMO tempo que o cartão mostra.
  LatLng? _clienteDasPromessas;
  bool _ouvePromessas = false;

  void _promessasMudaram() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_ouvePromessas) {
      PromessaEntregaService.instance.removeListener(_promessasMudaram);
    }
    super.dispose();
  }

  /// Chamar uma vez, no `initState` do ecrã.
  void carregarOrdemEFiltros() {
    PromessaEntregaService.instance.addListener(_promessasMudaram);
    _ouvePromessas = true;
    ConfigFiltrosLojas.carregar().then((cfg) async {
      final gratis = cfg.entregaGratis
          ? await carregarLojasComEntregaGratis()
          : <String>{};
      if (!mounted) return;
      setState(() {
        cfgFiltros = cfg;
        _lojasComEntregaGratis = gratis;
      });
    });
    final interruptores = InterruptoresApp.instance;
    // Ainda antes do primeiro desenho (isto corre no initState).
    ordenarLigado = interruptores.ligadoAgora(InterruptoresApp.ordenarLojas);
    interruptores.ligado(InterruptoresApp.ordenarLojas).then((v) {
      if (mounted && v != ordenarLigado) setState(() => ordenarLigado = v);
    });
    interruptores.ligado(InterruptoresApp.modoOcupadoParceiro).then((v) {
      if (mounted && v != _modoOcupadoLigado) {
        setState(() => _modoOcupadoLigado = v);
      }
    });
    OrdemLojasGuardada.ler().then((o) {
      if (mounted && o != null) setState(() => _escolhaDoCliente = o);
    });
    LojasMaisPedidas.carregar().then((m) {
      if (mounted && m.isNotEmpty) setState(() => _posicaoPedidos = m);
    });
    if (comRecomendadas) {
      lerDefinicoesPublicas(const ['restaurante_em_primeiro']).then((m) {
        final v = RestauranteEmPrimeiro.fromJson(m['restaurante_em_primeiro']);
        if (mounted && v != null) setState(() => _emPrimeiro = v);
      });
    }
  }

  /// A ordem em uso: escolha do cliente, senão a do painel, senão "mais perto".
  OrdemLojas get ordemAtual => ordemEfetiva(
        escolha: _escolhaDoCliente,
        padrao: cfgFiltros.ordemPadrao,
        temPedidos: _posicaoPedidos.isNotEmpty,
        comRecomendadas: comRecomendadas,
      );

  /// Há algum filtro ativo que o admin mantém ligado?
  bool get filtrosEmUso => filtrosAtivos.algum && cfgFiltros.algumLigado;

  /// A fila fixa: botão "Ordenar" (com [comOrdenar] e o interruptor ligado) e
  /// os filtros rápidos que o admin deixou ligados.
  Widget barraOrdemEFiltros({bool comOrdenar = true}) => FiltrosRapidosLojas(
        config: cfgFiltros,
        ativos: filtrosAtivos,
        onChanged: (f) => setState(() => filtrosAtivos = f),
        onOrdenar: comOrdenar && ordenarLigado ? _escolherOrdem : null,
      );

  Future<void> _escolherOrdem() async {
    final escolhida = await mostrarFolhaOrdenarLojas(
      context,
      atual: ordemAtual,
      opcoes: opcoesDeOrdem(
        temPedidos: _posicaoPedidos.isNotEmpty,
        comRecomendadas: comRecomendadas,
      ),
    );
    if (escolhida == null || !mounted) return;
    setState(() => _escolhaDoCliente = escolhida);
    await OrdemLojasGuardada.guardar(escolhida);
  }

  /// Tira as lojas que os filtros ativos escondem.
  List<RestaurantModel> filtrarLojas(List<RestaurantModel> lojas) =>
      aplicarFiltrosRapidos(
        lojas,
        ativos: filtrosAtivos,
        config: cfgFiltros,
        comEntregaGratis: _lojasComEntregaGratis,
      );

  /// Os dados de [loja] para ordenar. [nota] é a média que a lista carregou à
  /// parte, quando existe. Com os TEMPOS JUSTOS ligados o tempo é a promessa do
  /// servidor (a mesma do cartão); desligados, a conta de antes.
  DadosOrdenacao dadosDeOrdenacao(
    RestaurantModel loja, {
    required LatLng? cliente,
    double? nota,
  }) {
    final promessas = PromessaEntregaService.instance;
    if (cliente != null && cliente != _clienteDasPromessas) {
      _clienteDasPromessas = cliente;
      // Uma ida ao servidor por morada (com memória); nunca lança. Quando
      // chega, o ouvinte acima redesenha a lista já ordenada.
      unawaited(promessas.garantir(cliente));
    }
    return dadosDaLoja(
      loja,
      cliente: cliente,
      nota: nota,
      posicaoPedidos: _posicaoPedidos[loja.id],
      ocupadoLigado: _modoOcupadoLigado,
      promessa: promessas.daLoja(loja.id),
    );
  }
}
