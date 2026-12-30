// Opções do produto em texto que se percebe ao balcão (Danilo, 29/12/2026,
// missão opcoes-claras-estafeta, pedido real 1fdc75fd — McDonald's).
//
// O estafeta lia "Extra McFlurry Snickers: Extra Cobertura Caramelo" e
// "Sem Big Mac®: Sem Cebola": os grupos vêm do Glovo com o nome do produto lá
// dentro. As missões anteriores (04/12, 14/12, 20/12) trataram do corte, da
// ordem e das cores, nunca do texto — por isso voltou.
//
// Fonte única do TEXTO das opções para o estafeta, o painel (que mostra a mesma
// lista), o parceiro e o talão de cozinha. Só apresentação: o que está gravado
// no pedido não muda (o talão, os preços e o Glovo casam pelos nomes originais).
//
//   "Extra McFlurry Snickers: Extra Cobertura Caramelo" → "Extra: Cobertura Caramelo"
//   "Sem Big Mac®: Sem Cebola"                          → "Sem cebola"
//   "Selecione a sua bebida: Compal Pêssego"            → "Bebida: Compal Pêssego"
//   "Deseja adicionar um molho?: Sem molho"             → "Não quer: molho"
//
// Regra de segurança: na dúvida entre "remoção" e "não quer", é REMOÇÃO (a
// vermelho) — pode ser uma alergia. E nada do que o cliente escolheu desaparece.
import '../models/product_option.dart';

enum TipoOpcao { tamanho, escolha, extra, remocao, naoQuer }

/// Uma linha pronta a mostrar.
class LinhaOpcao {
  const LinhaOpcao(this.tipo, this.rotulo, this.escolhas,
      {this.texto, this.peca});

  final TipoOpcao tipo;

  /// "Bebida", "Extra", "Tamanho", "Não quer"; `null` = a escolha diz tudo
  /// ("Sem cebola", "Ketchup").
  final String? rotulo;
  final List<String> escolhas;

  /// Texto escrito pelo cliente (nome/número da camisola).
  final String? texto;

  /// De que peça do menu é ("Whopper®"), só quando há mais de uma.
  final String? peca;

  /// O que vem a seguir às escolhas: a peça e o texto do cliente.
  String get fim {
    final t = (texto ?? '').trim();
    return '${peca == null ? '' : ' ($peca)'}${t.isEmpty ? '' : ' «$t»'}';
  }

  /// A linha em texto corrido. [traduzir] aplica-se só ao rótulo.
  String frase([String Function(String)? traduzir]) {
    final r = rotulo;
    return '${r == null ? '' : '${traduzir?.call(r) ?? r}: '}'
        '${escolhas.join(', ')}$fim';
  }
}

RegExp _re(String s) => RegExp(s, caseSensitive: false);

/// O grupo do tamanho ("Tamanho", "Selecione o Tamanho").
bool ehGrupoTamanho(String grupo) => grupo.toLowerCase().contains('tamanho');

final RegExp _sem = _re(r'^\s*sem\b\s*');

/// "Sem pickles", "Sem cebola".
bool ehRemocao(String escolha) => _sem.hasMatch(escolha);

final RegExp _respostaNao = _re(r'^\s*n[aã]o(\s*,?\s*obrigad[oa])?\s*[.!]?\s*$');

/// "Não", "Não, obrigado!".
bool ehRespostaNao(String escolha) => _respostaNao.hasMatch(escolha);

final RegExp _semOpcao = _re(r'^\s*sem\s+op[cç][aã]o\s*$');
final RegExp _grupoRemocao = _re(r'^\s*sem\b|\bremover\b|\bretirar\b|\btirar\b');
final RegExp _grupoExtra = _re(r'^\s*extras?\b|^\s*adiciona[rs]?\s+extras?\b|'
    r'^\s*desejas?\s+extras?\b|\bingredientes?\s+extras?\b|'
    r'\bsabor\s+extra\b|^\s*ainda\s+tem\s+espa');
final RegExp _prefixoExtra = _re(r'^\s*(extra\s+|\+\s*)');
final RegExp _perguntaAdicionar = _re(r'^\s*(desejas?|pretendes?|quer(es)?)\s+'
    r'(adicionar|juntar|acrescentar|um|uma)\b');
final RegExp _mergulha = _re(r'^\s*mergulha\b.*\bnovo\s+(molho\b.*)$');
final RegExp _verboInicial = _re(r'^\s*(sele(c)?cion[ae]|escolh[ae]|'
    r'(desejas?|pretendes?|quer(es)?)(\s+(adicionar|juntar|acrescentar))?|'
    r'adiciona[rs]?)\s+');
final RegExp _artigo = _re(r'^(os?|as?|uns|umas?|um)\s+');
final RegExp _posse = _re(r'^(seus?|suas?|teus?|tuas?)\s+');
final RegExp _sufixos =
    _re(r'\s+(ao\s+pedido|d[oa]\s+teu\s+menu\s+infantil|[aà]\s+escolha)$');
/// "Sim", "Nenhum", "Pão sem glúten": num grupo de remoções não são ingredientes.
final RegExp _naoEhIngrediente = _re(r'^\s*(sim|nenhum|nenhuma|nada)\b|\bsem\b');
final RegExp _nenhuma = _re(r'^\s*(nenhuma?|nada)\b');
final RegExp _tamanhoEmIngles = _re(r'\s*\((small|medium|large)\)');

String _maiuscula(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// "Cebola" → "cebola"; "Molho big king" → "molho big king"; "McFlurry",
/// "M&M's" e "BBQ" ficam como estão (marca ou sigla).
String _minuscula(String s) {
  final i = s.indexOf(' ');
  final primeira = i < 0 ? s : s.substring(0, i);
  return RegExp(r'^[A-ZÀ-Ý][a-zà-ÿ]+$').hasMatch(primeira)
      ? primeira.toLowerCase() + s.substring(primeira.length)
      : s;
}

/// O nome curto de um grupo: "Selecione o seu acompanhamento" →
/// "Acompanhamento"; "Deseja adicionar talheres ao pedido?" → "Talheres".
/// Um nome que a regra não conhece fica como está ("Trocar o pão").
String rotuloDoGrupo(String grupo) {
  final original = grupo.trim();
  var s = original.replaceFirst(RegExp(r'\s*[?:]+\s*$'), '');
  final m = _mergulha.firstMatch(s);
  if (m != null) return _maiuscula(m.group(1)!.trim());
  if (_re(r'^ainda\s+tem\s+espa').hasMatch(s)) return 'Extras'; // KFC
  s = s.replaceFirst(_re(r'^salsas?\b'), 'Molho'); // Burger King, em espanhol
  final semVerbo = s.replaceFirst(_verboInicial, '');
  if (semVerbo != s) {
    s = semVerbo.replaceFirst(_artigo, '').replaceFirst(_posse, '');
  }
  s = s.replaceFirst(_sufixos, '').trim();
  return s.isEmpty ? original : _maiuscula(s);
}

/// Coisas que se servem à parte: só estas podem ser recusadas com "Sem …".
/// Um ingrediente (cebola, glúten, amendoim) nunca é uma recusa.
const Set<String> _aParte = {
  'molho', 'ketchup', 'mostarda', 'maionese', 'bebida', 'sobremesa', //
  'brinquedo', 'complemento', 'acompanhamento', 'talher', 'oferta',
};
final RegExp _alergia = _re(r'alerg|intoler');

String _singular(String s) => s.endsWith('talheres')
    ? 'talher'
    : (s.endsWith('s') ? s.substring(0, s.length - 1) : s);

/// "Sem molho" num grupo que PERGUNTA pelo molho é uma recusa, não uma remoção.
/// Num grupo de remoções ("Sem Big Mac®") "Sem Molho" é mesmo tirar o molho.
bool _ehRecusa(String grupo, String escolha) {
  if (_grupoRemocao.hasMatch(grupo) || _alergia.hasMatch(grupo)) return false;
  final coisa = _singular(escolha.replaceFirst(_sem, '').trim().toLowerCase());
  if (!_aParte.contains(coisa)) return false;
  final palavras = rotuloDoGrupo(grupo)
      .toLowerCase()
      .split(RegExp(r'[^a-zà-ÿ0-9]+'))
      .where((p) => p.isNotEmpty)
      .map(_singular)
      .toList();
  if (palavras.isEmpty) return false;
  if (palavras.first == coisa) return true; // "Molhos 2", "Brinquedo"
  // "Deseja um cachorro com mostarda?" + "Sem mostarda" é uma remoção.
  if (!_perguntaAdicionar.hasMatch(grupo) ||
      _grupoExtra.hasMatch(grupo) ||
      palavras.contains('com')) {
    return false;
  }
  // McDonald's: "Deseja adicionar a oferta de Mostarda?" → "Sem molho".
  return palavras.contains(coisa) ||
      (coisa == 'molho' &&
          palavras.any(const {'ketchup', 'mostarda', 'maionese'}.contains));
}

/// A peça de que o grupo fala: "Remover ingredientes Whopper®" → "Whopper®".
/// Só se mostra quando o menu tem mais de uma peça com remoções (ou extras).
String? _pecaDoGrupo(String grupo) {
  final m = _comPeca.firstMatch(grupo);
  final p = m?.group(2)?.trim() ?? '';
  return p.isEmpty || p.toLowerCase().startsWith('e ') ? null : p;
}

final RegExp _comPeca =
    _re(r'^\s*(sem|remover\s+ingredientes|adiciona[rs]?\s+extras?|extras?)\s+(.+)$');

/// As opções como linhas prontas, pela ordem recebida. As recusas vão todas
/// juntas numa só linha no fim ("Não quer: molho, ketchup").
List<LinhaOpcao> linhasDasOpcoes(Iterable<SelectedOption> opcoes) {
  final linhas = <LinhaOpcao>[];
  final naoQuer = <String>[];
  final lista = opcoes.toList(growable: false);
  bool variasPecas(RegExp tipo) =>
      lista
          .map((o) => o.group.trim())
          .where((g) => tipo.hasMatch(g) && _pecaDoGrupo(g) != null)
          .toSet()
          .length >
      1;
  final pecaNasRemocoes = variasPecas(_grupoRemocao);
  final pecaNosExtras = variasPecas(_grupoExtra);
  for (final o in lista) {
    final grupo = o.group.trim();
    final rotulo = rotuloDoGrupo(grupo);
    final escolhas = <String>[], extras = <String>[], remocoes = <String>[];
    if (ehGrupoTamanho(grupo)) {
      linhas.add(LinhaOpcao(
        TipoOpcao.tamanho,
        rotulo,
        [for (final e in o.items) e.replaceFirst(_tamanhoEmIngles, '').trim()],
        texto: o.texto,
      ));
      continue;
    }
    for (final crua in o.items) {
      final e = crua.trim();
      if (e.isEmpty) continue;
      if (rotulo.isNotEmpty && (ehRespostaNao(e) || _semOpcao.hasMatch(e))) {
        naoQuer.add(_minuscula(rotulo));
      } else if (ehRemocao(e)) {
        final coisa = _minuscula(e.replaceFirst(_sem, '').trim());
        _ehRecusa(grupo, e) ? naoQuer.add(coisa) : remocoes.add('Sem $coisa');
      } else if (_grupoRemocao.hasMatch(grupo) &&
          !grupo.endsWith('?') &&
          !_naoEhIngrediente.hasMatch(e)) {
        remocoes.add('Sem ${_minuscula(e)}');
      } else if (_grupoExtra.hasMatch(grupo)) {
        extras.add(_maiuscula(e.replaceFirst(_prefixoExtra, '')));
      } else {
        escolhas.add(e);
      }
    }
    // O texto escrito pelo cliente fica na primeira linha do grupo.
    var texto = o.texto;
    void junta(TipoOpcao tipo, String? r, List<String> es, [String? peca]) {
      if (es.isEmpty) return;
      linhas.add(LinhaOpcao(tipo, r, es, texto: texto, peca: peca));
      texto = null;
    }

    // "Molho: Molho Batatas" e "Ketchup: Ketchup" diziam o mesmo duas vezes.
    final repete = escolhas.isNotEmpty &&
        escolhas.every((e) => e.toLowerCase().startsWith(rotulo.toLowerCase()));
    // "Deseja retirar ingredientes?" + "Amendoim": também a vermelho.
    final retira = _grupoRemocao.hasMatch(grupo) &&
        !escolhas.any(_nenhuma.hasMatch);
    junta(retira ? TipoOpcao.remocao : TipoOpcao.escolha, repete || rotulo.isEmpty ? null : rotulo, escolhas);
    junta(TipoOpcao.extra, 'Extra', extras,
        pecaNosExtras ? _pecaDoGrupo(grupo) : null);
    // Cada remoção na sua frase: "Sem cebola, sem pickles".
    junta(TipoOpcao.remocao, null, [
      for (var i = 0; i < remocoes.length; i++)
        i == 0 ? remocoes[i] : 's${remocoes[i].substring(1)}',
    ], pecaNasRemocoes ? _pecaDoGrupo(grupo) : null);
  }
  if (naoQuer.isNotEmpty) {
    linhas.add(LinhaOpcao(
        TipoOpcao.naoQuer, 'Não quer', naoQuer.toSet().toList(growable: false)));
  }
  return linhas;
}
