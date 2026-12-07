// lib/models/lista_barata.dart
//
// "Lista mais barata da Guarda" (nota-90 B33, 06/12/2026).
//
// O cliente escreve (ou fotografa) a lista; o servidor (`lista_mais_barata`)
// compara os supermercados e devolve a loja mais barata para a lista toda, ou
// a lista dividida por duas lojas na mesma volta (+1,50 € por loja a mais).
// Aqui só se LÊ o texto do cliente e a resposta do servidor: nenhuma conta de
// dinheiro se faz na app (os totais e a poupança vêm do servidor, em cêntimos).
library;

/// Um produto da lista, como o cliente o escreveu.
class ItemListaBarata {
  const ItemListaBarata({required this.nome, this.unidades = 1});

  final String nome;
  final int unidades;

  Map<String, dynamic> toJson() => {'nome': nome, 'unidades': unidades};

  @override
  bool operator ==(Object other) =>
      other is ItemListaBarata &&
      other.nome == nome &&
      other.unidades == unidades;

  @override
  int get hashCode => Object.hash(nome, unidades);

  @override
  String toString() => '$unidades× $nome';
}

/// Máximo de produtos numa lista (igual a `lista_barata_max_itens` do servidor).
const int kListaBarataMaxItens = 40;

final RegExp _marcador = RegExp(r'^\s*(?:[-–—•*·]+|\d+[.)])\s+');
final RegExp _qtdFrente = RegExp(r'^(\d{1,2})\s*[x×]\s*(.+)$', caseSensitive: false);
final RegExp _qtdFim = RegExp(r'^(.+?)\s*[x×]\s*(\d{1,2})$', caseSensitive: false);

/// Lê a lista escrita: um produto por linha (ou separados por ";").
///
/// Quantidade só quando está escrita como "2x leite", "2 x leite" ou
/// "leite x2". Um número sem "x" faz parte do produto ("12 ovos",
/// "água 1,5l"), para não se levar 12 caixas de ovos por engano.
/// Linhas repetidas juntam-se (somam as unidades). Unidades entre 1 e 20.
List<ItemListaBarata> lerListaEscrita(String texto) {
  final ordem = <String>[];
  final unidades = <String, int>{};
  final nomes = <String, String>{};
  for (final bruta in texto.split(RegExp(r'[\n;]'))) {
    var linha = bruta.replaceFirst(_marcador, '').trim();
    linha = linha.replaceAll(RegExp(r'\s+'), ' ');
    if (linha.length < 2) continue;
    var qtd = 1;
    final f = _qtdFrente.firstMatch(linha);
    final t = _qtdFim.firstMatch(linha);
    if (f != null) {
      qtd = int.parse(f.group(1)!);
      linha = f.group(2)!.trim();
    } else if (t != null) {
      qtd = int.parse(t.group(2)!);
      linha = t.group(1)!.trim();
    }
    if (linha.length < 2) continue;
    if (linha.length > 80) linha = linha.substring(0, 80).trim();
    final chave = linha.toLowerCase();
    if (!unidades.containsKey(chave)) {
      if (ordem.length >= kListaBarataMaxItens) continue;
      ordem.add(chave);
      nomes[chave] = linha;
      unidades[chave] = 0;
    }
    unidades[chave] = unidades[chave]! + qtd;
  }
  return [
    for (final c in ordem)
      ItemListaBarata(nome: nomes[c]!, unidades: unidades[c]!.clamp(1, 20)),
  ];
}

/// Volta a escrever a lista no formato que [lerListaEscrita] lê (para a caixa
/// de texto, depois de ler uma foto).
String escreverLista(List<ItemListaBarata> itens) => itens
    .map((e) => e.unidades > 1 ? '${e.unidades}x ${e.nome}' : e.nome)
    .join('\n');

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
int? _intOuNull(Object? v) =>
    v == null ? null : (v is num ? v.toInt() : int.tryParse('$v'));

/// Um produto da lista resolvido numa loja.
class LinhaLojaBarata {
  const LinhaLojaBarata({
    required this.i,
    required this.unidades,
    required this.precoCents,
    required this.linhaCents,
    required this.produto,
  });

  /// Posição na lista (1 = o primeiro).
  final int i;
  final int unidades;

  /// Preço por unidade que a app mostra (o do cartão do produto).
  final int precoCents;
  final int linhaCents;

  /// O produto no formato do catálogo (`loja_produto_json`).
  final Map<String, dynamic> produto;

  String get nomeProduto => '${produto['name'] ?? ''}';

  static LinhaLojaBarata? fromJson(Map<String, dynamic> m) {
    final p = m['produto'];
    if (p is! Map) return null;
    return LinhaLojaBarata(
      i: _int(m['i']),
      unidades: _int(m['unidades']).clamp(1, 20),
      precoCents: _int(m['preco_cents']),
      linhaCents: _int(m['linha_cents']),
      produto: p.cast<String, dynamic>(),
    );
  }
}

/// Uma loja comparada: quantos produtos da lista tem e quanto custam.
class LojaBarata {
  const LojaBarata({
    required this.id,
    required this.nome,
    required this.cobertura,
    required this.totalCents,
    required this.linhas,
  });

  final String id;
  final String nome;
  final int cobertura;
  final int totalCents;
  final List<LinhaLojaBarata> linhas;

  static LojaBarata fromJson(Map<String, dynamic> m) => LojaBarata(
        id: '${m['id'] ?? ''}',
        nome: '${m['nome'] ?? ''}',
        cobertura: _int(m['cobertura']),
        totalCents: _int(m['total_cents']),
        linhas: [
          for (final e in (m['itens'] as List? ?? const []).whereType<Map>())
            if (LinhaLojaBarata.fromJson(e.cast<String, dynamic>()) case final l?)
              l,
        ],
      );
}

/// A lista dividida por duas lojas na mesma volta.
class DuasLojasBarata {
  const DuasLojasBarata({
    required this.lojas,
    required this.km,
    required this.cobertura,
    required this.subtotalCents,
    required this.taxaExtraCents,
    required this.totalCents,
    required this.partes,
  });

  final List<String> lojas;
  final double km;
  final int cobertura;
  final int subtotalCents;
  final int taxaExtraCents;
  final int totalCents;

  /// Loja → posições da lista que vão a essa loja.
  final Map<String, List<int>> partes;

  static DuasLojasBarata? fromJson(Object? v) {
    if (v is! Map) return null;
    final m = v.cast<String, dynamic>();
    final lojas = [for (final e in (m['lojas'] as List? ?? const [])) '$e'];
    if (lojas.length != 2) return null;
    final partes = <String, List<int>>{};
    for (final p in (m['partes'] as List? ?? const []).whereType<Map>()) {
      partes['${p['loja']}'] = [
        for (final i in (p['itens'] as List? ?? const [])) _int(i),
      ];
    }
    return DuasLojasBarata(
      lojas: lojas,
      km: (m['km'] as num?)?.toDouble() ?? 0,
      cobertura: _int(m['cobertura']),
      subtotalCents: _int(m['subtotal_cents']),
      taxaExtraCents: _int(m['taxa_extra_cents']),
      totalCents: _int(m['total_cents']),
      partes: partes,
    );
  }
}

/// A resposta de `lista_mais_barata`.
class ResultadoListaBarata {
  const ResultadoListaBarata({
    required this.ok,
    this.erro,
    this.recomendacao = 'sem_resultado',
    this.totalCents,
    this.cobertura = 0,
    this.nItens = 0,
    this.umaLoja,
    this.umaLojaTotalCents,
    this.duasLojas,
    this.maisCara,
    this.maisCaraTotalCents,
    this.poupancaCents,
    this.poupancaVsUmaLojaCents,
    this.maisCaraUmaLoja,
    this.poupancaUmaLojaCents,
    this.taxaLojaExtraCents = 150,
    this.naoEncontrados = const [],
    this.itens = const [],
    this.lojas = const [],
  });

  final bool ok;
  final String? erro;

  /// 'uma_loja', 'duas_lojas' ou 'sem_resultado'.
  final String recomendacao;
  final int? totalCents;
  final int cobertura;
  final int nItens;
  final String? umaLoja;
  final int? umaLojaTotalCents;

  /// O melhor par de lojas (mesmo quando a recomendação é uma loja só).
  final DuasLojasBarata? duasLojas;
  final String? maisCara;
  final int? maisCaraTotalCents;
  final int? poupancaCents;
  final int? poupancaVsUmaLojaCents;

  /// A loja mais cara com os mesmos produtos que a opção de UMA loja.
  final String? maisCaraUmaLoja;

  /// Poupança da opção de UMA loja (a que hoje se pode encomendar).
  final int? poupancaUmaLojaCents;
  final int taxaLojaExtraCents;
  final List<String> naoEncontrados;
  final List<ItemListaBarata> itens;
  final List<LojaBarata> lojas;

  bool get dividir => recomendacao == 'duas_lojas' && duasLojas != null;

  /// Quantos produtos da lista tem a opção de uma loja só.
  int get umaLojaCobertura => loja(umaLoja)?.cobertura ?? cobertura;

  LojaBarata? loja(String? id) {
    for (final l in lojas) {
      if (l.id == id) return l;
    }
    return null;
  }

  String nomeDaLoja(String? id) => loja(id)?.nome ?? (id ?? '');

  /// O nome do produto na posição [i] da lista (1 = o primeiro).
  String nomeDoItem(int i) =>
      i >= 1 && i <= itens.length ? itens[i - 1].nome : '';

  static ResultadoListaBarata fromJson(Map<String, dynamic> m) {
    if (m['ok'] != true) {
      return ResultadoListaBarata(ok: false, erro: '${m['erro'] ?? 'erro'}');
    }
    final uma = m['uma_loja'];
    final cara = m['mais_cara'];
    final caraUma = m['mais_cara_uma_loja'];
    final rec = '${m['recomendacao'] ?? 'sem_resultado'}';
    return ResultadoListaBarata(
      ok: true,
      recomendacao: rec,
      totalCents: _intOuNull(m['total_cents']),
      cobertura: _int(m['cobertura']),
      nItens: _int(m['n_itens']),
      umaLoja: uma is Map ? '${uma['loja']}' : null,
      umaLojaTotalCents: uma is Map ? _intOuNull(uma['total_cents']) : null,
      duasLojas: DuasLojasBarata.fromJson(m['duas_lojas']),
      maisCara: cara is Map ? '${cara['loja']}' : null,
      maisCaraTotalCents: cara is Map ? _intOuNull(cara['total_cents']) : null,
      poupancaCents: _intOuNull(m['poupanca_cents']),
      poupancaVsUmaLojaCents: _intOuNull(m['poupanca_vs_uma_loja_cents']),
      // Servidor antigo (sem estes campos): com recomendação de uma loja são iguais.
      maisCaraUmaLoja: caraUma is Map
          ? '${caraUma['loja']}'
          : (rec == 'uma_loja' && cara is Map ? '${cara['loja']}' : null),
      poupancaUmaLojaCents: m.containsKey('poupanca_uma_loja_cents')
          ? _intOuNull(m['poupanca_uma_loja_cents'])
          : (rec == 'uma_loja' ? _intOuNull(m['poupanca_cents']) : null),
      taxaLojaExtraCents: _intOuNull(m['taxa_loja_extra_cents']) ?? 150,
      naoEncontrados: [
        for (final e in (m['nao_encontrados'] as List? ?? const [])) '$e',
      ],
      itens: [
        for (final e in (m['itens'] as List? ?? const []).whereType<Map>())
          ItemListaBarata(
            nome: '${e['nome'] ?? ''}',
            unidades: _int(e['unidades']).clamp(1, 20),
          ),
      ],
      lojas: [
        for (final e in (m['lojas'] as List? ?? const []).whereType<Map>())
          LojaBarata.fromJson(e.cast<String, dynamic>()),
      ],
    );
  }
}
