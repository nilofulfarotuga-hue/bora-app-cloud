/// Avaliações de uma loja, como o CLIENTE as lê (nota-90 · B6, 05/12/2026).
///
/// Tudo o que aqui chega já vem filtrado pelo servidor
/// (`avaliacoes_loja_cliente`): nunca uma avaliação privada, escondida ou com
/// denúncia por analisar, e do autor só o primeiro nome.
library;

/// Motivo de uma denúncia. [dbName] é o valor que `denunciar_avaliacao` aceita.
enum MotivoDenuncia {
  ofensiva('ofensiva'),
  falsa('falsa'),
  spam('spam'),
  dadosPessoais('dados_pessoais'),
  outro('outro');

  const MotivoDenuncia(this.dbName);
  final String dbName;
}

/// Polegar para cima ou para baixo num prato. [valor] é o que o servidor guarda.
enum VotoPrato {
  gostei(1),
  naoGostei(-1);

  const VotoPrato(this.valor);
  final int valor;

  static VotoPrato? deValor(Object? v) {
    final n = v is num ? v.toInt() : int.tryParse('$v');
    if (n == 1) return VotoPrato.gostei;
    if (n == -1) return VotoPrato.naoGostei;
    return null;
  }
}

String? _texto(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

int _inteiro(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

double? _decimal(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

class AvaliacaoLoja {
  const AvaliacaoLoja({
    required this.id,
    required this.estrelas,
    this.comentario,
    this.etiquetas = const <String>[],
    this.data = '',
    this.autor,
    this.fotoUrl,
    this.resposta,
    this.respostaData,
    this.minha = false,
  });

  final String id;
  final int estrelas;
  final String? comentario;
  final List<String> etiquetas;

  /// Dia em Lisboa, já escrito pelo servidor (`05/12/2026`).
  final String data;

  /// Só o primeiro nome. `null` quando o servidor não o pôde dar (a app
  /// escreve "Cliente").
  final String? autor;

  /// Foto do prato (balde privado `order-photos`; abre com
  /// `PrivateBucketImage`).
  final String? fotoUrl;

  /// Resposta da loja, se houver.
  final String? resposta;
  final String? respostaData;

  /// A avaliação é de quem está a ver (não se denuncia a própria).
  final bool minha;

  factory AvaliacaoLoja.fromMap(Map<String, dynamic> m) => AvaliacaoLoja(
        id: m['id']?.toString() ?? '',
        estrelas: _inteiro(m['estrelas']).clamp(0, 5),
        comentario: _texto(m['comentario']),
        etiquetas: [
          for (final e in (m['etiquetas'] as List?) ?? const [])
            if (_texto(e) != null) _texto(e)!,
        ],
        data: _texto(m['data']) ?? '',
        autor: _texto(m['autor']),
        fotoUrl: _texto(m['foto']),
        resposta: _texto(m['resposta']),
        respostaData: _texto(m['resposta_data']),
        minha: m['minha'] == true,
      );
}

/// Prato com a etiqueta "Mais gostado" (no máximo 3 por loja).
class PratoMaisGostado {
  const PratoMaisGostado({
    required this.productId,
    required this.nome,
    required this.gostos,
    required this.naoGostos,
  });

  final String productId;
  final String nome;
  final int gostos;
  final int naoGostos;

  int get votos => gostos + naoGostos;

  /// Percentagem de polegares para cima (0 a 100).
  int get percentagem => votos == 0 ? 0 : (gostos * 100 / votos).round();

  factory PratoMaisGostado.fromMap(Map<String, dynamic> m) => PratoMaisGostado(
        productId: m['product_id']?.toString() ?? '',
        nome: _texto(m['nome']) ?? '',
        gostos: _inteiro(m['gostos']),
        naoGostos: _inteiro(m['nao_gostos']),
      );
}

/// Uma página da resposta de `avaliacoes_loja_cliente`.
class AvaliacoesLoja {
  const AvaliacoesLoja({
    required this.ligado,
    this.total = 0,
    this.mediaComida,
    this.distribuicao = const <int, int>{},
    this.totalEntrega = 0,
    this.mediaEntrega,
    this.resumoIa,
    this.resumoData,
    this.maisGostados = const <PratoMaisGostado>[],
    this.avaliacoes = const <AvaliacaoLoja>[],
    this.temMais = false,
  });

  /// O interruptor `feature_avaliacoes_cliente` está ligado no servidor.
  final bool ligado;

  /// Avaliações públicas da loja (todas, não só as desta página).
  final int total;

  /// Nota da COMIDA: o que os clientes deram à loja.
  final double? mediaComida;

  /// Quantas avaliações por número de estrelas (5..1).
  final Map<int, int> distribuicao;

  /// Nota da ENTREGA: o que deram ao estafeta nos pedidos desta loja.
  final int totalEntrega;
  final double? mediaEntrega;

  /// Resumo escrito por IA (só vem com o interruptor ligado e se existir).
  final String? resumoIa;
  final String? resumoData;

  final List<PratoMaisGostado> maisGostados;
  final List<AvaliacaoLoja> avaliacoes;
  final bool temMais;

  static const AvaliacoesLoja desligado = AvaliacoesLoja(ligado: false);

  factory AvaliacoesLoja.fromMap(Object? resposta) {
    if (resposta is! Map) return desligado;
    final m = Map<String, dynamic>.from(resposta);
    if (m['ligado'] != true) return desligado;
    final dist = m['distribuicao'];
    final entrega = m['entrega'];
    return AvaliacoesLoja(
      ligado: true,
      total: _inteiro(m['total']),
      mediaComida: _decimal(m['media_comida']),
      distribuicao: {
        for (final s in const [5, 4, 3, 2, 1])
          s: dist is Map ? _inteiro(dist['$s']) : 0,
      },
      totalEntrega: entrega is Map ? _inteiro(entrega['total']) : 0,
      mediaEntrega: entrega is Map ? _decimal(entrega['media']) : null,
      resumoIa: _texto(m['resumo_ia']),
      resumoData: _texto(m['resumo_data']),
      maisGostados: [
        for (final p in (m['mais_gostados'] as List?) ?? const [])
          if (p is Map) PratoMaisGostado.fromMap(Map<String, dynamic>.from(p)),
      ],
      avaliacoes: [
        for (final a in (m['avaliacoes'] as List?) ?? const [])
          if (a is Map) AvaliacaoLoja.fromMap(Map<String, dynamic>.from(a)),
      ],
      temMais: m['tem_mais'] == true,
    );
  }
}
