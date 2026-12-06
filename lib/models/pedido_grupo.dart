import '../config/auth_links.dart';
import '../l10n/tr.dart';
import '../utils/euros.dart';
import 'product_option.dart';

/// Pedido em grupo (nota-90-2026-12-05 · B13).
///
/// Quem abre o grupo (o anfitrião) escolhe a loja e partilha um link; cada
/// convidado junta o que quer no telemóvel dele; no fim o anfitrião fecha,
/// revê tudo no carrinho normal, com cada prato identificado pelo nome de
/// quem o pediu, e paga pelo caminho de sempre. Aqui estão só os dados: quem
/// fala com o servidor é o `PedidoGrupoService`.

/// Estado do grupo tal como o servidor o diz. `expirado` não se grava: é um
/// grupo aberto há mais horas do que a validade, ou um grupo fechado que
/// ninguém pagou nas 2 horas a seguir ao fecho.
enum EstadoPedidoGrupo {
  aberto,
  fechado,
  pago,
  cancelado,
  expirado;

  static EstadoPedidoGrupo daChave(Object? chave) {
    for (final e in values) {
      if (e.name == chave) return e;
    }
    // Estado que a app ainda não conhece: trata-se como fechado (ninguém
    // junta pratos), que é o lado seguro.
    return fechado;
  }

  /// Já não há nada a fazer neste grupo.
  bool get acabou => this == pago || this == cancelado || this == expirado;
}

/// Porque é que o servidor recusou. Cada valor tem a sua frase em
/// [FalhaPedidoGrupo.mensagem]; a [chave] é a do servidor.
enum RecusaPedidoGrupo {
  sessaoNecessaria('SESSAO_NECESSARIA'),
  contaNecessaria('CONTA_NECESSARIA'),
  desligado('DESLIGADO'),
  naoEncontrado('NAO_ENCONTRADO'),
  naoEsDoGrupo('NAO_ES_DO_GRUPO'),
  grupoFechado('GRUPO_FECHADO'),
  grupoCancelado('GRUPO_CANCELADO'),
  grupoExpirado('GRUPO_EXPIRADO'),
  grupoPago('GRUPO_PAGO'),
  grupoNaoFechado('GRUPO_NAO_FECHADO'),
  prazoPassado('PRAZO_PASSADO'),
  grupoCheio('GRUPO_CHEIO'),
  nomeEmFalta('NOME_EM_FALTA'),
  prazoInvalido('PRAZO_INVALIDO'),
  limiteInvalido('LIMITE_INVALIDO'),
  lojaIndisponivel('LOJA_INDISPONIVEL'),
  jaTensGrupo('JA_TENS_GRUPO'),
  quantidadeInvalida('QUANTIDADE_INVALIDA'),
  produtoDeOutraLoja('PRODUTO_DE_OUTRA_LOJA'),
  produtoIndisponivel('PRODUTO_INDISPONIVEL'),
  opcaoInvalida('OPCAO_INVALIDA'),
  opcoesEmFalta('OPCOES_EM_FALTA'),
  opcoesAMais('OPCOES_A_MAIS'),
  limiteExcedido('LIMITE_EXCEDIDO'),
  itensAMais('ITENS_A_MAIS'),
  itemNaoETeu('ITEM_NAO_E_TEU'),
  anfitriaoNaoSai('ANFITRIAO_NAO_SAI'),
  soOAnfitriao('SO_O_ANFITRIAO'),
  semItens('SEM_ITENS'),
  pedidoNaoEncontrado('PEDIDO_NAO_ENCONTRADO'),

  /// O servidor não respondeu a tempo.
  tempoEsgotado('tempo_esgotado'),

  /// Sem rede, resposta estranha ou razão que a app ainda não conhece.
  outra('outra');

  const RecusaPedidoGrupo(this.chave);
  final String chave;

  static RecusaPedidoGrupo daChave(Object? chave) {
    for (final r in values) {
      if (r.chave == chave) return r;
    }
    return outra;
  }

  /// O grupo já não está a decorrer para esta pessoa (acabou, ou ela já não
  /// está nele): o telemóvel deve esquecê-lo. Falta de rede não conta.
  bool get grupoAcabou =>
      this == naoEncontrado ||
      this == naoEsDoGrupo ||
      this == grupoCancelado ||
      this == grupoExpirado ||
      this == grupoPago;
}

/// O servidor recusou, ou não respondeu. O ecrã mostra [mensagem] dentro de
/// si próprio; [dados] traz o resto da resposta (ex.: quanto falta do limite).
class FalhaPedidoGrupo implements Exception {
  const FalhaPedidoGrupo(this.recusa, {this.dados = const {}, this.detalhe});

  final RecusaPedidoGrupo recusa;
  final Map<String, dynamic> dados;

  /// Razão técnica, só para o registo.
  final String? detalhe;

  /// A frase para a pessoa, em português de Portugal.
  String get mensagem {
    switch (recusa) {
      case RecusaPedidoGrupo.sessaoNecessaria:
      case RecusaPedidoGrupo.contaNecessaria:
        return 'Entra na tua conta para participares no pedido em grupo.'.tr;
      case RecusaPedidoGrupo.desligado:
        return 'O pedido em grupo não está disponível de momento.'.tr;
      case RecusaPedidoGrupo.naoEncontrado:
        return 'Não encontrámos este grupo. Confirma o link com quem to enviou.'.tr;
      case RecusaPedidoGrupo.naoEsDoGrupo:
        return 'Já não fazes parte deste grupo.'.tr;
      case RecusaPedidoGrupo.grupoFechado:
        return 'Este grupo já foi fechado. Já não dá para mexer nos pratos.'.tr;
      case RecusaPedidoGrupo.grupoCancelado:
        return 'Este grupo foi cancelado por quem o abriu.'.tr;
      case RecusaPedidoGrupo.grupoExpirado:
        return 'Este grupo já expirou.'.tr;
      case RecusaPedidoGrupo.grupoPago:
        return 'Este grupo já foi pago.'.tr;
      case RecusaPedidoGrupo.grupoNaoFechado:
        return 'O grupo ainda não foi fechado.'.tr;
      case RecusaPedidoGrupo.prazoPassado:
        return 'O prazo para juntar pratos já passou.'.tr;
      case RecusaPedidoGrupo.grupoCheio:
        return 'Este grupo já está cheio.'.tr;
      case RecusaPedidoGrupo.nomeEmFalta:
        return 'Escreve o teu nome para os outros saberem quem és.'.tr;
      case RecusaPedidoGrupo.prazoInvalido:
        return 'Escolhe um prazo entre 5 minutos e 12 horas.'.tr;
      case RecusaPedidoGrupo.limiteInvalido:
        return 'Escolhe um limite entre 1 € e 200 € por pessoa.'.tr;
      case RecusaPedidoGrupo.lojaIndisponivel:
        return 'Esta loja não aceita pedidos em grupo de momento.'.tr;
      case RecusaPedidoGrupo.jaTensGrupo:
        final loja = '${dados['loja_nome'] ?? ''}'.trim();
        return loja.isEmpty
            ? 'Já tens um pedido em grupo aberto. Fecha-o ou cancela-o primeiro.'.tr
            : 'Já tens um pedido em grupo aberto em {0}. Fecha-o ou cancela-o primeiro.'
                .trArgs([loja]);
      case RecusaPedidoGrupo.quantidadeInvalida:
        return 'A quantidade tem de ser entre 1 e 20.'.tr;
      case RecusaPedidoGrupo.produtoDeOutraLoja:
        return 'Este artigo não é da loja do grupo.'.tr;
      case RecusaPedidoGrupo.produtoIndisponivel:
        return 'Este artigo já não está disponível.'.tr;
      case RecusaPedidoGrupo.opcaoInvalida:
        return 'Uma das opções escolhidas já não está disponível. Escolhe outra vez na loja.'.tr;
      case RecusaPedidoGrupo.opcoesEmFalta:
        return 'Faltam escolhas obrigatórias neste artigo. Abre-o na loja e escolhe as opções.'.tr;
      case RecusaPedidoGrupo.opcoesAMais:
        return 'Escolheste opções a mais neste artigo. Abre-o na loja e escolhe outra vez.'.tr;
      case RecusaPedidoGrupo.limiteExcedido:
        final limite = dados['limite_cents'];
        final falta = dados['falta_cents'];
        return limite is num && falta is num
            ? 'Passa o limite de {0} por pessoa. Ainda podes juntar até {1}.'
                .trArgs([eurCents(limite), eurCents(falta)])
            : 'Passa o limite por pessoa deste grupo.'.tr;
      case RecusaPedidoGrupo.itensAMais:
        return 'Já tens demasiados artigos diferentes neste grupo.'.tr;
      case RecusaPedidoGrupo.itemNaoETeu:
        return 'Só podes tirar os teus próprios pratos.'.tr;
      case RecusaPedidoGrupo.anfitriaoNaoSai:
        return 'Abriste este grupo: para o terminar, cancela-o.'.tr;
      case RecusaPedidoGrupo.soOAnfitriao:
        return 'Só quem abriu o grupo pode fazer isto.'.tr;
      case RecusaPedidoGrupo.semItens:
        return 'Ainda ninguém juntou pratos a este grupo.'.tr;
      case RecusaPedidoGrupo.pedidoNaoEncontrado:
        return 'Ainda não encontrámos o pedido deste grupo.'.tr;
      case RecusaPedidoGrupo.tempoEsgotado:
        return 'O servidor demorou a responder. Verifica a ligação e tenta outra vez.'.tr;
      case RecusaPedidoGrupo.outra:
        return 'Não foi possível falar com o servidor. Verifica a ligação e tenta outra vez.'.tr;
    }
  }

  @override
  String toString() => 'FalhaPedidoGrupo(${recusa.chave}${detalhe == null ? '' : ', $detalhe'})';
}

List<SelectedOption> _opcoes(Object? bruto) => bruto is List
    ? bruto
        .whereType<Map>()
        .map((m) => SelectedOption.fromJson(Map<String, dynamic>.from(m)))
        .where((o) => o.items.isNotEmpty)
        .toList()
    : const [];

String? _textoOuNull(Object? v) {
  final t = '${v ?? ''}'.trim();
  return t.isEmpty ? null : t;
}

/// Um prato que alguém pôs no grupo.
class ItemPedidoGrupo {
  const ItemPedidoGrupo({
    required this.id,
    required this.productId,
    required this.produto,
    required this.quantidade,
    this.opcoes = const [],
    this.nota,
    this.precoUnitCents,
  });

  /// Só vem nos pratos da própria pessoa (é com ele que se tira o prato).
  final String? id;
  final String productId;
  final String produto;
  final int quantidade;
  final List<SelectedOption> opcoes;
  final String? nota;

  /// Preço de catálogo de uma unidade; só vem nos pratos da própria pessoa.
  final int? precoUnitCents;

  factory ItemPedidoGrupo.doServidor(Map<String, dynamic> m) => ItemPedidoGrupo(
        id: _textoOuNull(m['id']),
        productId: '${m['product_id'] ?? ''}',
        produto: '${m['produto'] ?? ''}',
        quantidade: (m['quantidade'] as num?)?.toInt() ?? 1,
        opcoes: _opcoes(m['opcoes']),
        nota: _textoOuNull(m['nota']),
        precoUnitCents: (m['preco_unit_cents'] as num?)?.toInt(),
      );
}

/// Uma pessoa do grupo, com os pratos dela.
class PessoaPedidoGrupo {
  const PessoaPedidoGrupo({
    required this.nome,
    required this.eu,
    required this.anfitriao,
    this.itens = const [],
  });

  final String nome;
  final bool eu;
  final bool anfitriao;
  final List<ItemPedidoGrupo> itens;

  factory PessoaPedidoGrupo.doServidor(Map<String, dynamic> m) =>
      PessoaPedidoGrupo(
        nome: '${m['nome'] ?? ''}',
        eu: m['eu'] == true,
        anfitriao: m['anfitriao'] == true,
        itens: ((m['itens'] as List?) ?? const [])
            .whereType<Map>()
            .map((i) => ItemPedidoGrupo.doServidor(Map<String, dynamic>.from(i)))
            .toList(),
      );
}

/// O grupo tal como esta pessoa o vê: os nomes e os pratos de todos.
class PedidoGrupo {
  const PedidoGrupo({
    required this.codigo,
    required this.estado,
    required this.restaurantId,
    required this.lojaNome,
    required this.anfitriaoNome,
    required this.souAnfitriao,
    this.lojaAberta = true,
    this.prazo,
    this.prazoPassado = false,
    this.limitePorPessoaCents,
    this.meuTotalCents = 0,
    this.pedidoId,
    this.pessoas = const [],
  });

  /// Nome do grupo de opções que leva o nome da pessoa até à loja, em cada
  /// prato ("Para: Ana"). Fica gravado no pedido; não se traduz.
  static const String grupoPara = 'Para';

  /// Nome do grupo de opções que leva a nota da pessoa para a cozinha.
  static const String grupoNota = 'Nota';

  final String codigo;
  final EstadoPedidoGrupo estado;
  final String restaurantId;
  final String lojaNome;
  final bool lojaAberta;
  final String anfitriaoNome;
  final bool souAnfitriao;
  final DateTime? prazo;
  final bool prazoPassado;
  final int? limitePorPessoaCents;
  final int meuTotalCents;

  /// O pedido que o grupo gerou (só o anfitrião o recebe).
  final String? pedidoId;
  final List<PessoaPedidoGrupo> pessoas;

  /// Ainda se podem juntar e tirar pratos.
  bool get aceitaPratos => estado == EstadoPedidoGrupo.aberto && !prazoPassado;

  int get totalArtigos => pessoas.fold(
      0, (s, p) => s + p.itens.fold(0, (s2, i) => s2 + i.quantidade));

  PessoaPedidoGrupo? get eu {
    for (final p in pessoas) {
      if (p.eu) return p;
    }
    return null;
  }

  /// Quanto esta pessoa ainda pode juntar; `null` quando não há limite.
  int? get faltaDoLimiteCents => limitePorPessoaCents == null
      ? null
      : (limitePorPessoaCents! - meuTotalCents).clamp(0, limitePorPessoaCents!);

  factory PedidoGrupo.doServidor(Map<String, dynamic> m) => PedidoGrupo(
        codigo: '${m['codigo'] ?? ''}',
        estado: EstadoPedidoGrupo.daChave(m['estado']),
        restaurantId: '${m['restaurant_id'] ?? ''}',
        lojaNome: '${m['loja_nome'] ?? ''}',
        lojaAberta: m['loja_aberta'] != false,
        anfitriaoNome: '${m['anfitriao_nome'] ?? ''}',
        souAnfitriao: m['sou_anfitriao'] == true,
        prazo: DateTime.tryParse('${m['prazo'] ?? ''}'),
        prazoPassado: m['prazo_passado'] == true,
        limitePorPessoaCents: (m['limite_por_pessoa_cents'] as num?)?.toInt(),
        meuTotalCents: (m['meu_total_cents'] as num?)?.toInt() ?? 0,
        pedidoId: _textoOuNull(m['pedido_id']),
        pessoas: ((m['pessoas'] as List?) ?? const [])
            .whereType<Map>()
            .map((p) => PessoaPedidoGrupo.doServidor(Map<String, dynamic>.from(p)))
            .toList(),
      );
}

/// O que se vê do link antes de entrar (mesmo sem sessão): só a loja, o
/// primeiro nome de quem convidou e o estado.
class EspreitaPedidoGrupo {
  const EspreitaPedidoGrupo({
    required this.codigo,
    required this.estado,
    required this.lojaNome,
    required this.anfitriaoNome,
    this.prazo,
    this.prazoPassado = false,
    this.limitePorPessoaCents,
  });

  final String codigo;
  final EstadoPedidoGrupo estado;
  final String lojaNome;
  final String anfitriaoNome;
  final DateTime? prazo;
  final bool prazoPassado;
  final int? limitePorPessoaCents;

  bool get aceitaPessoas => estado == EstadoPedidoGrupo.aberto && !prazoPassado;

  factory EspreitaPedidoGrupo.doServidor(Map<String, dynamic> m) =>
      EspreitaPedidoGrupo(
        codigo: '${m['codigo'] ?? ''}',
        estado: EstadoPedidoGrupo.daChave(m['estado']),
        lojaNome: '${m['loja_nome'] ?? ''}',
        anfitriaoNome: '${m['anfitriao_nome'] ?? ''}',
        prazo: DateTime.tryParse('${m['prazo'] ?? ''}'),
        prazoPassado: m['prazo_passado'] == true,
        limitePorPessoaCents: (m['limite_por_pessoa_cents'] as num?)?.toInt(),
      );
}

/// Um prato do grupo fechado, com os dados de catálogo de agora (lidos pelo
/// servidor no momento do fecho), para entrar no carrinho do anfitrião.
class LinhaFechoPedidoGrupo {
  const LinhaFechoPedidoGrupo({
    required this.pessoa,
    required this.productId,
    required this.produto,
    required this.quantidade,
    required this.disponivel,
    required this.precoBase,
    this.extras = 0,
    this.opcoes = const [],
    this.nota,
    this.depositUnits = 0,
    this.ageRestricted = false,
    this.variableWeight = false,
  });

  final String pessoa;
  final String productId;
  final String produto;
  final int quantidade;

  /// `false` quando o produto (ou uma opção dele) deixou de estar disponível
  /// entre o pedido da pessoa e o fecho: fica de fora do carrinho.
  final bool disponivel;

  /// Preço puro de catálogo de uma unidade, sem opções (promoção incluída).
  final double precoBase;

  /// Soma das opções pagas de uma unidade.
  final double extras;
  final List<SelectedOption> opcoes;
  final String? nota;
  final int depositUnits;
  final bool ageRestricted;
  final bool variableWeight;

  factory LinhaFechoPedidoGrupo.doServidor(Map<String, dynamic> m) =>
      LinhaFechoPedidoGrupo(
        pessoa: '${m['pessoa'] ?? ''}'.trim(),
        productId: '${m['product_id'] ?? ''}',
        produto: '${m['produto'] ?? ''}',
        quantidade: (m['quantidade'] as num?)?.toInt() ?? 1,
        disponivel: m['disponivel'] == true,
        precoBase: (m['preco_base'] as num?)?.toDouble() ?? 0,
        extras: (m['extras'] as num?)?.toDouble() ?? 0,
        opcoes: _opcoes(m['opcoes']),
        nota: _textoOuNull(m['nota']),
        depositUnits: (m['deposit_units'] as num?)?.toInt() ?? 0,
        ageRestricted: m['age_restricted'] == true,
        variableWeight: m['variable_weight'] == true,
      );
}

/// A resposta do fecho: os pratos de todos, prontos para o carrinho.
class FechoPedidoGrupo {
  const FechoPedidoGrupo({
    required this.codigo,
    required this.restaurantId,
    required this.lojaNome,
    required this.lojaParceira,
    required this.linhas,
    this.jaEstavaFechado = false,
  });

  final String codigo;
  final String restaurantId;
  final String lojaNome;
  final bool lojaParceira;
  final List<LinhaFechoPedidoGrupo> linhas;
  final bool jaEstavaFechado;

  factory FechoPedidoGrupo.doServidor(Map<String, dynamic> m) => FechoPedidoGrupo(
        codigo: '${m['codigo'] ?? ''}',
        restaurantId: '${m['restaurant_id'] ?? ''}',
        lojaNome: '${m['loja_nome'] ?? ''}',
        lojaParceira: m['loja_parceira'] == true,
        jaEstavaFechado: m['ja_estava_fechado'] == true,
        linhas: ((m['itens'] as List?) ?? const [])
            .whereType<Map>()
            .map((i) =>
                LinhaFechoPedidoGrupo.doServidor(Map<String, dynamic>.from(i)))
            .toList(),
      );
}

/// O link do grupo. Na web abre a app no browser; a mesma rota existe dentro
/// da app instalada (quem tem a app cola o link em "Tenho um link").
class PedidoGrupoLink {
  PedidoGrupoLink._();

  /// Rota (hash) do convite: `/#/grupo/CODIGO`.
  static const String prefixo = '/grupo/';

  static final RegExp _formato = RegExp(r'^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10}$');

  static String url(String codigo) => '$boraWebBaseUrl/#$prefixo$codigo';

  /// Tira o código de um link colado ou de um código escrito à mão
  /// (minúsculas e espaços aceites). `null` se não tiver o formato certo.
  static String? codigoDe(String? texto) {
    var t = (texto ?? '').trim();
    final corte = t.toLowerCase().lastIndexOf(prefixo);
    if (corte >= 0) t = t.substring(corte + prefixo.length);
    t = t.split(RegExp(r'[?#&/\s]')).first.toUpperCase();
    return _formato.hasMatch(t) ? t : null;
  }

  /// O texto que segue para o WhatsApp.
  static String convite({required String lojaNome, required String codigo}) =>
      'Vamos pedir juntos de {0} no Bora? Junta o que queres aqui: {1}'
          .trArgs([lojaNome, url(codigo)]);
}
