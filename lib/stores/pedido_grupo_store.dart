import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/cart_item.dart';
import '../models/pedido_grupo.dart';
import '../models/product_option.dart';
import '../services/checkin_premios_service.dart' show ehArtigoPremio;
import '../services/pedido_grupo_service.dart';
import '../services/pricing_service.dart';
import 'cart_store.dart';

enum EstadoEcraPedidoGrupo { aCarregar, pronto, erro }

/// O que aconteceu ao juntar os artigos do carrinho ao grupo.
class ResultadoJuntarAoGrupo {
  const ResultadoJuntarAoGrupo({required this.enviados, this.falha, this.produtoDaFalha});

  /// Linhas do carrinho que entraram no grupo (e saíram do carrinho).
  final int enviados;

  /// A primeira recusa: as linhas a partir dela ficaram no carrinho.
  final FalhaPedidoGrupo? falha;
  final String? produtoDaFalha;
}

enum DesfechoFechoPedidoGrupo {
  /// Fechado; os pratos estão no carrinho do anfitrião.
  feito,

  /// A loja fechou entretanto: o grupo fica aberto, à espera.
  lojaFechada,

  /// O carrinho está noutra loja: abre-se primeiro a loja do grupo.
  lojaErrada,

  /// O servidor recusou (a frase está em [PedidoGrupoStore.aviso]).
  recusado,
}

class ResultadoFechoPedidoGrupo {
  const ResultadoFechoPedidoGrupo(
    this.desfecho, {
    this.entraram = 0,
    this.deFora = const [],
  });

  final DesfechoFechoPedidoGrupo desfecho;

  /// Linhas que entraram no carrinho.
  final int entraram;

  /// Pratos que ficaram de fora porque entretanto deixaram de estar
  /// disponíveis: o ecrã diz quais e de quem.
  final List<LinhaFechoPedidoGrupo> deFora;
}

/// Pedido em grupo (nota-90-2026-12-05 · B13): estado do ecrã do grupo.
///
/// A lista atualiza-se relendo o servidor de [intervalo] em [intervalo]
/// enquanto o ecrã está à frente ([comecarAReler] / [pararDeReler]). Não se
/// usa Realtime: as tabelas do grupo só se leem pelas funções com guarda, e
/// uma leitura curta com limite de tempo chega para um grupo de amigos.
class PedidoGrupoStore extends ChangeNotifier {
  PedidoGrupoStore({
    PedidoGrupoApi? api,
    this.intervalo = const Duration(seconds: 5),
    PedidoGrupoAtivo? ativo,
  })  : _api = api ?? const PedidoGrupoService(),
        _ativo = ativo ?? PedidoGrupoAtivo.instance;

  final PedidoGrupoApi _api;
  final PedidoGrupoAtivo _ativo;
  final Duration intervalo;

  EstadoEcraPedidoGrupo _estado = EstadoEcraPedidoGrupo.aCarregar;
  PedidoGrupo? _grupo;
  FalhaPedidoGrupo? _falha;
  String? _aviso;
  bool _ocupado = false;
  bool _semLigacao = false;
  bool _aLer = false;
  bool _fechado = false;
  Timer? _relogio;
  DateTime? _ultimaTentativaDeLigar;
  bool _jaTentouLigarExpirado = false;

  EstadoEcraPedidoGrupo get estado => _estado;
  PedidoGrupo? get grupo => _grupo;

  /// Porque é que o grupo não abriu (ecrã inteiro de erro).
  FalhaPedidoGrupo? get falha => _falha;

  /// Frase a mostrar dentro do ecrã depois de uma ação recusada.
  String? get aviso => _aviso;

  /// Há uma ação a caminho: os botões esperam por ela.
  bool get ocupado => _ocupado;

  /// A última releitura falhou: a lista pode estar desatualizada.
  bool get semLigacao => _semLigacao;

  void limparAviso() {
    if (_aviso == null) return;
    _aviso = null;
    _avisar();
  }

  // ── Abrir ────────────────────────────────────────────────

  Future<void> abrir(String codigo) async {
    _estado = EstadoEcraPedidoGrupo.aCarregar;
    _falha = null;
    _aviso = null;
    _avisar();
    try {
      _aceitar(await _ler(codigo));
      _estado = EstadoEcraPedidoGrupo.pronto;
    } on FalhaPedidoGrupo catch (f) {
      debugPrint('[PedidoGrupo] abrir falhou: $f');
      _falha = f;
      _estado = EstadoEcraPedidoGrupo.erro;
      if (f.recusa.grupoAcabou) {
        unawaited(_ativo.limpar(so: codigo));
      }
    }
    _avisar();
  }

  // ── Releitura ────────────────────────────────────────────────────────────

  void comecarAReler() {
    _relogio?.cancel();
    _relogio = Timer.periodic(intervalo, (_) => atualizar());
  }

  void pararDeReler() {
    _relogio?.cancel();
    _relogio = null;
  }

  /// Relê a lista sem mexer no que está no ecrã se falhar.
  Future<void> atualizar() async {
    final g = _grupo;
    if (g == null || _aLer || _ocupado || _fechado) return;
    _aLer = true;
    try {
      _aceitar(await _ler(g.codigo));
      _semLigacao = false;
      await _ligarPedidoSeDer();
    } on FalhaPedidoGrupo catch (f) {
      if (f.recusa == RecusaPedidoGrupo.naoEsDoGrupo ||
          f.recusa == RecusaPedidoGrupo.naoEncontrado) {
        _falha = f;
        _estado = EstadoEcraPedidoGrupo.erro;
        pararDeReler();
        unawaited(_ativo.limpar(so: g.codigo));
      } else {
        _semLigacao = true;
      }
    } finally {
      _aLer = false;
    }
    _avisar();
  }

  /// Grupo fechado do anfitrião: pergunta ao servidor (no máximo de 30 em 30
  /// segundos) se o pedido já foi feito, para o grupo passar a "pago".
  Future<void> _ligarPedidoSeDer() async {
    final g = _grupo;
    if (g == null || !g.souAnfitriao || g.estado != EstadoPedidoGrupo.fechado) {
      return;
    }
    final agora = DateTime.now();
    final antes = _ultimaTentativaDeLigar;
    if (antes != null && agora.difference(antes).inSeconds < 30) return;
    _ultimaTentativaDeLigar = agora;
    try {
      if (await _api.ligarPedido(g.codigo) != null) {
        _aceitar(await _api.ler(g.codigo));
      }
    } on FalhaPedidoGrupo catch (f) {
      if (f.recusa != RecusaPedidoGrupo.pedidoNaoEncontrado) {
        debugPrint('[PedidoGrupo] ligar pedido falhou: $f');
      }
    }
  }

  // ── Pratos ───────────────────────────────────────────────────────────────

  /// As linhas do carrinho que esta pessoa pode juntar ao grupo: só com o
  /// carrinho na loja do grupo, e nunca os pratos que já vieram de um grupo
  /// (levam o nome de alguém) nem os prémios do check-in.
  static List<CartItem> linhasParaJuntar(CartStore cart, String restaurantId) {
    if (cart.vendorRestaurantId != restaurantId) return const [];
    return cart.items
        .where((i) =>
            !i.selectedOptions.any((o) => o.group == PedidoGrupo.grupoPara) &&
            !ehArtigoPremio(i.productId))
        .toList();
  }

  /// Junta ao grupo o que a pessoa escolheu na loja (o carrinho dela) e tira
  /// do carrinho cada linha que o servidor aceitou. [notas] leva a nota para a
  /// cozinha de cada linha, pela `lineKey`. Pára na primeira recusa: o resto
  /// fica no carrinho e a frase fica em [aviso].
  Future<ResultadoJuntarAoGrupo> juntarDoCarrinho(
    CartStore cart, {
    Map<String, String> notas = const {},
  }) async {
    final g = _grupo;
    if (g == null || _ocupado) return const ResultadoJuntarAoGrupo(enviados: 0);
    final linhas = linhasParaJuntar(cart, g.restaurantId);
    if (linhas.isEmpty) return const ResultadoJuntarAoGrupo(enviados: 0);
    _ocupado = true;
    _aviso = null;
    _avisar();
    var enviados = 0;
    FalhaPedidoGrupo? falha;
    String? produto;
    for (final linha in linhas) {
      try {
        _aceitar(await _api.porItem(
          g.codigo,
          productId: linha.productId,
          quantidade: linha.quantity,
          opcoes: linha.selectedOptions,
          nota: notas[linha.lineKey],
        ));
        cart.removeItem(linha);
        enviados++;
      } on FalhaPedidoGrupo catch (f) {
        debugPrint('[PedidoGrupo] juntar "${linha.name}" falhou: $f');
        falha = f;
        produto = linha.name;
        _aviso = '${linha.name}: ${f.mensagem}';
        break;
      }
    }
    _ocupado = false;
    _avisar();
    return ResultadoJuntarAoGrupo(
        enviados: enviados, falha: falha, produtoDaFalha: produto);
  }

  Future<bool> tirar(ItemPedidoGrupo item) {
    final g = _grupo;
    final id = item.id;
    if (g == null || id == null) return Future.value(false);
    return _acao(() async => _aceitar(await _api.tirarItem(g.codigo, id)));
  }

  // ── Sair, cancelar, fechar ───────────────────────────────────────────────

  Future<bool> sair() {
    final g = _grupo;
    if (g == null) return Future.value(false);
    return _acao(() async {
      await _api.sair(g.codigo);
      pararDeReler();
      await _ativo.limpar(so: g.codigo);
    });
  }

  Future<bool> cancelar() {
    final g = _grupo;
    if (g == null) return Future.value(false);
    return _acao(() async {
      await _api.cancelar(g.codigo);
      pararDeReler();
      await _ativo.limpar(so: g.codigo);
    });
  }

  /// Um prato do grupo fechado → linha do carrinho do anfitrião, pelos
  /// métodos de sempre: preço mostrado pelo `PricingService` (o mesmo que a
  /// ficha do produto usa), preço puro de catálogo em `basePrice`, e o nome da
  /// pessoa (e a nota dela) como opções do prato, para a loja ensacar por
  /// pessoa. Quem cobra é o checkout, que volta a ler os preços no servidor.
  static CartItem itemDoCarrinho(
    LinhaFechoPedidoGrupo linha, {
    required bool lojaParceira,
  }) =>
      CartItem(
        productId: linha.productId,
        name: linha.produto,
        price: PricingService.applyMarkup(
            linha.precoBase + linha.extras, lojaParceira),
        basePrice: linha.precoBase,
        quantity: linha.quantidade,
        selectedOptions: [
          ...linha.opcoes,
          if (linha.pessoa.isNotEmpty)
            SelectedOption(group: PedidoGrupo.grupoPara, items: [linha.pessoa]),
          if (linha.nota != null)
            SelectedOption(group: PedidoGrupo.grupoNota, items: [linha.nota!]),
        ],
        ageRestricted: linha.ageRestricted,
        variableWeight: linha.variableWeight,
        depositUnits: linha.depositUnits,
      );

  /// Leva os pratos do fecho para o carrinho. O que deixou de estar
  /// disponível fica de fora (e é devolvido para o ecrã avisar). Uma linha
  /// que já lá esteja (o fecho pedido duas vezes) não entra outra vez.
  static ResultadoFechoPedidoGrupo levarParaOCarrinho(
      CartStore cart, FechoPedidoGrupo fecho) {
    final jaLa = cart.items.map((i) => i.lineKey).toSet();
    final deFora = <LinhaFechoPedidoGrupo>[];
    var entraram = 0;
    for (final linha in fecho.linhas) {
      if (!linha.disponivel) {
        deFora.add(linha);
        continue;
      }
      final CartItem item;
      try {
        item = itemDoCarrinho(linha, lojaParceira: fecho.lojaParceira);
      } catch (e) {
        debugPrint('[PedidoGrupo] linha recusada pelo carrinho: $e');
        deFora.add(linha);
        continue;
      }
      if (jaLa.contains(item.lineKey)) continue;
      cart.addItem(item);
      if (cart.items.any((i) => i.lineKey == item.lineKey)) {
        entraram++;
        jaLa.add(item.lineKey);
      } else {
        // O carrinho recusou em silêncio (loja fechada): não se perde o aviso.
        deFora.add(linha);
      }
    }
    return ResultadoFechoPedidoGrupo(
      DesfechoFechoPedidoGrupo.feito,
      entraram: entraram,
      deFora: deFora,
    );
  }

  /// Só o anfitrião: fecha o grupo e leva os pratos de todos para o carrinho
  /// dele, cada um com o nome de quem o pediu. Com a loja fechada não fecha
  /// nada: o grupo fica à espera.
  Future<ResultadoFechoPedidoGrupo> fecharParaOCarrinho(CartStore cart) async {
    final g = _grupo;
    if (g == null || _ocupado) {
      return const ResultadoFechoPedidoGrupo(DesfechoFechoPedidoGrupo.recusado);
    }
    if (cart.vendorRestaurantId != g.restaurantId) {
      return const ResultadoFechoPedidoGrupo(DesfechoFechoPedidoGrupo.lojaErrada);
    }
    if (cart.lojaFechada || (!g.lojaAberta && !cart.agendamentoDisponivel)) {
      return const ResultadoFechoPedidoGrupo(DesfechoFechoPedidoGrupo.lojaFechada);
    }
    _ocupado = true;
    _aviso = null;
    _avisar();
    ResultadoFechoPedidoGrupo resultado;
    try {
      final fecho = await _api.fechar(g.codigo);
      resultado = levarParaOCarrinho(cart, fecho);
      VigiaPedidoGrupoPago.instance.vigiar(cart, g.codigo, _api, ativo: _ativo);
      try {
        _aceitar(await _api.ler(g.codigo));
      } on FalhaPedidoGrupo catch (f) {
        debugPrint('[PedidoGrupo] reler depois do fecho falhou: $f');
      }
    } on FalhaPedidoGrupo catch (f) {
      debugPrint('[PedidoGrupo] fechar falhou: $f');
      _aviso = f.mensagem;
      resultado =
          const ResultadoFechoPedidoGrupo(DesfechoFechoPedidoGrupo.recusado);
    }
    _ocupado = false;
    _avisar();
    return resultado;
  }

  // ── Interno ──────────────────────────────────────────────────────────────

  /// Lê o grupo. Se o servidor o dá como "expirado" a quem o abriu, tenta uma
  /// vez (por ecrã) ligá-lo ao pedido antes de o esquecer: o anfitrião pode
  /// ter pago dentro da janela e a ligação ter ficado por fazer.
  Future<PedidoGrupo> _ler(String codigo) async {
    final g = await _api.ler(codigo);
    if (_jaTentouLigarExpirado ||
        g.estado != EstadoPedidoGrupo.expirado ||
        !g.souAnfitriao) {
      return g;
    }
    _jaTentouLigarExpirado = true;
    try {
      return await ligarSeExpirouDoAnfitriao(_api, g);
    } on FalhaPedidoGrupo catch (f) {
      debugPrint('[PedidoGrupo] ligar o grupo expirado falhou: $f');
      return g;
    }
  }

  void _aceitar(PedidoGrupo novo) {
    _grupo = novo;
    if (novo.estado.acabou) {
      unawaited(_ativo.limpar(so: novo.codigo));
    } else if (_ativo.codigo.value != novo.codigo) {
      unawaited(_ativo.guardar(novo.codigo));
    }
  }

  Future<bool> _acao(Future<void> Function() corpo) async {
    if (_ocupado) return false;
    _ocupado = true;
    _aviso = null;
    _avisar();
    var ok = true;
    try {
      await corpo();
    } on FalhaPedidoGrupo catch (f) {
      debugPrint('[PedidoGrupo] ação recusada: $f');
      _falha = f;
      _aviso = f.mensagem;
      ok = false;
    }
    _ocupado = false;
    _avisar();
    return ok;
  }

  void _avisar() {
    if (!_fechado) notifyListeners();
  }

  @override
  void dispose() {
    _fechado = true;
    pararDeReler();
    super.dispose();
  }
}

/// Depois de o anfitrião levar os pratos para o carrinho, fica a ver o
/// carrinho: quando ele esvazia (o pedido foi feito pelo checkout normal),
/// pede ao servidor para ligar o grupo ao pedido. O servidor é que confere se
/// há mesmo um pedido; se o carrinho só foi esvaziado à mão, nada muda.
class VigiaPedidoGrupoPago {
  VigiaPedidoGrupoPago._();
  static final VigiaPedidoGrupoPago instance = VigiaPedidoGrupoPago._();

  /// O pedido pago por cartão nasce uns segundos depois do pagamento.
  static const List<Duration> esperas = [
    Duration(seconds: 5),
    Duration(seconds: 20),
    Duration(seconds: 60),
  ];

  CartStore? _carrinho;
  PedidoGrupoApi? _api;
  PedidoGrupoAtivo? _ativo;
  String? _codigo;
  bool _tinhaArtigos = false;
  Timer? _espera;

  void vigiar(CartStore cart, String codigo, PedidoGrupoApi api,
      {PedidoGrupoAtivo? ativo}) {
    parar();
    _carrinho = cart;
    _api = api;
    _ativo = ativo ?? PedidoGrupoAtivo.instance;
    _codigo = codigo;
    _tinhaArtigos = cart.items.isNotEmpty;
    cart.addListener(_aoMudar);
  }

  void parar() {
    _espera?.cancel();
    _espera = null;
    _carrinho?.removeListener(_aoMudar);
    _carrinho = null;
    _codigo = null;
  }

  void _aoMudar() {
    final vazio = _carrinho?.items.isEmpty ?? true;
    if (_tinhaArtigos && vazio) unawaited(tentar(0));
    _tinhaArtigos = !vazio;
  }

  @visibleForTesting
  Future<void> tentar(int tentativa) async {
    final codigo = _codigo;
    final api = _api;
    if (codigo == null || api == null) return;
    try {
      if (await api.ligarPedido(codigo) != null) {
        final ativo = _ativo;
        parar();
        await ativo?.limpar(so: codigo);
      }
    } on FalhaPedidoGrupo catch (f) {
      if (f.recusa == RecusaPedidoGrupo.pedidoNaoEncontrado ||
          f.recusa == RecusaPedidoGrupo.tempoEsgotado ||
          f.recusa == RecusaPedidoGrupo.outra) {
        if (tentativa < esperas.length) {
          _espera?.cancel();
          _espera = Timer(esperas[tentativa], () => tentar(tentativa + 1));
        }
      } else {
        // cancelado, expirado, já pago por outro caminho, etc.: não há mais
        // nada a ligar; se o grupo acabou, o telemóvel esquece-o
        debugPrint('[PedidoGrupo] vigia parou: $f');
        final ativo = _ativo;
        parar();
        if (f.recusa.grupoAcabou) await ativo?.limpar(so: codigo);
      }
    }
  }
}
