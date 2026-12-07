// nota-90 B19 (06/12/2026) — Talão de cozinha (impressão automática).
//
// Dart PURO (sem Flutter): monta o talão de um pedido em texto (pré-visualização
// e impressão pelo navegador) e em bytes ESC/POS (a língua das impressoras
// térmicas de talões, 58 mm e 80 mm). O talão de cozinha NÃO leva preços: é
// para quem cozinha (pratos, opções, nota do cliente, hora de pronto).
//
// Acentos: as térmicas não falam UTF-8. Escolhe-se a página de código PC858
// (ESC t 19, a PC850 com o €) e cada letra portuguesa vai pelo número dela
// nessa página; o que não existir lá sai como '?'.
import 'dart:typed_data';

import '../utils/hora_lisboa.dart';

/// Largura do papel do rolo: quantos caracteres cabem numa linha.
enum LarguraPapel {
  mm58(58, 32),
  mm80(80, 48);

  const LarguraPapel(this.milimetros, this.colunas);
  final int milimetros;
  final int colunas;

  static LarguraPapel deMilimetros(int? mm) =>
      mm == 80 ? LarguraPapel.mm80 : LarguraPapel.mm58;
}

/// Uma linha do talão: "2x Hambúrguer" e, por baixo, as opções escolhidas.
class LinhaTalao {
  const LinhaTalao({
    required this.quantidade,
    required this.nome,
    this.opcoes = const <String>[],
  });

  final int quantidade;
  final String nome;

  /// Já em texto ("Ponto: Bem passado").
  final List<String> opcoes;
}

/// Tudo o que vai no talão, já em texto. Sem preços.
class TalaoCozinha {
  const TalaoCozinha({
    required this.loja,
    required this.codigo,
    required this.criadoEm,
    required this.tipo,
    required this.linhas,
    this.cliente,
    this.prontoAs,
    this.nota,
    this.rodape,
    this.teste = false,
  });

  final String loja;

  /// Código curto do pedido (6 primeiros, maiúsculas), o mesmo dos cartões.
  final String codigo;
  final DateTime criadoEm;

  /// "ENTREGA", "TAKE-AWAY" ou "AGENDADO 13:30".
  final String tipo;
  final List<LinhaTalao> linhas;
  final String? cliente;

  /// "HH:MM" em hora de Lisboa.
  final String? prontoAs;
  final String? nota;
  final String? rodape;

  /// Talão de teste: leva "TESTE" no topo.
  final bool teste;

  int get artigos => linhas.fold<int>(0, (s, l) => s + l.quantidade);

  /// O talão de teste do painel e da app (dados fixos, sempre iguais, para a
  /// prova comparar byte a byte).
  factory TalaoCozinha.deTeste({String loja = 'Loja de teste', String? rodape}) =>
      TalaoCozinha(
        loja: loja,
        codigo: 'TESTE1',
        criadoEm: DateTime.utc(2026, 12, 6, 12, 30),
        tipo: 'ENTREGA',
        cliente: 'Maria',
        prontoAs: '12:50',
        linhas: const [
          LinhaTalao(
            quantidade: 2,
            nome: 'Hambúrguer da casa',
            opcoes: ['Ponto: Bem passado', 'Extras: Queijo, Bacon'],
          ),
          LinhaTalao(quantidade: 1, nome: 'Batata frita grande'),
          LinhaTalao(
            quantidade: 1,
            nome: 'Açaí com granola, banana e mel de rosmaninho',
          ),
        ],
        nota: 'Sem cebola, por favor. Tocar à campainha do 2.º esq.',
        rodape: rodape,
        teste: true,
      );
}

String _dd(int n) => n.toString().padLeft(2, '0');

/// "06/12 12:30" em hora de Lisboa.
String dataHoraTalao(DateTime d) {
  final l = horaLisboa(d);
  return '${_dd(l.day)}/${_dd(l.month)} ${_dd(l.hour)}:${_dd(l.minute)}';
}

/// Parte [texto] em linhas de no máximo [largura] caracteres, pelas palavras.
/// Uma palavra maior que a linha é cortada. [recuo] vai no início das linhas
/// a seguir à primeira.
List<String> partirTexto(String texto, int largura, {String recuo = ''}) {
  final out = <String>[];
  var atual = '';
  for (final palavra in texto.trim().split(RegExp(r'\s+'))) {
    var p = palavra;
    while (p.isNotEmpty) {
      if (atual.isEmpty) {
        final pre = out.isEmpty ? '' : recuo;
        var cabe = largura - pre.length;
        if (cabe < 1) cabe = 1;
        if (p.length <= cabe) {
          atual = '$pre$p';
          p = '';
        } else {
          // palavra sozinha não cabe na linha: corta
          out.add('$pre${p.substring(0, cabe)}');
          p = p.substring(cabe);
        }
      } else if (atual.length + 1 + p.length <= largura) {
        atual = '$atual $p';
        p = '';
      } else {
        out.add(atual);
        atual = '';
      }
    }
  }
  if (atual.isNotEmpty) out.add(atual);
  return out;
}

String _centro(String s, int largura) {
  if (s.length >= largura) return s.substring(0, largura);
  final esq = (largura - s.length) ~/ 2;
  return '${' ' * esq}$s';
}

String _lados(String esq, String dir, int largura) {
  final espaco = largura - esq.length - dir.length;
  if (espaco < 1) return '$esq $dir';
  return '$esq${' ' * espaco}$dir';
}

/// Um bocado do talão: texto e o estilo com que a impressora o escreve.
class _Bloco {
  const _Bloco(this.texto, {this.centro = false, this.negrito = false, this.grande = false});
  final String texto;
  final bool centro;
  final bool negrito;

  /// Letra a dobrar (altura e largura): ocupa metade das colunas.
  final bool grande;
}

List<_Bloco> _blocos(TalaoCozinha t, int col) {
  final traco = '-' * col;
  final b = <_Bloco>[];
  if (t.teste) b.add(const _Bloco('*** TESTE ***', centro: true, negrito: true));
  b.add(const _Bloco('COZINHA', centro: true, grande: true));
  for (final l in partirTexto(t.loja, col)) {
    b.add(_Bloco(l, centro: true));
  }
  b.add(_Bloco(traco));
  b.add(_Bloco('Pedido #${t.codigo}', grande: true));
  b.add(_Bloco(_lados(t.tipo, dataHoraTalao(t.criadoEm), col), negrito: true));
  if (t.prontoAs != null && t.prontoAs!.isNotEmpty) {
    b.add(_Bloco('Pronto às ${t.prontoAs}', negrito: true));
  }
  if (t.cliente != null && t.cliente!.trim().isNotEmpty) {
    for (final l in partirTexto('Cliente: ${t.cliente!.trim()}', col)) {
      b.add(_Bloco(l));
    }
  }
  b.add(_Bloco(traco));
  for (final linha in t.linhas) {
    final cab = '${linha.quantidade}x ';
    for (final l in partirTexto('$cab${linha.nome}', col, recuo: ' ' * cab.length)) {
      b.add(_Bloco(l, negrito: true));
    }
    for (final o in linha.opcoes) {
      for (final l in partirTexto('- $o', col - 3, recuo: '  ')) {
        b.add(_Bloco('   $l'));
      }
    }
  }
  b.add(_Bloco(traco));
  final nota = t.nota?.trim() ?? '';
  if (nota.isNotEmpty) {
    for (final l in partirTexto('NOTA: $nota', col)) {
      b.add(_Bloco(l, negrito: true));
    }
    b.add(_Bloco(traco));
  }
  b.add(_Bloco(t.artigos == 1 ? '1 artigo' : '${t.artigos} artigos'));
  final rod = t.rodape?.trim() ?? '';
  if (rod.isNotEmpty) {
    for (final l in partirTexto(rod, col)) {
      b.add(_Bloco(l, centro: true));
    }
  }
  return b;
}

/// O talão em texto simples, linha a linha, tal como sai no papel (a letra
/// grande aparece só centrada/normal). É a pré-visualização e o que a
/// impressão pelo navegador desenha.
String talaoEmTexto(TalaoCozinha t, {LarguraPapel largura = LarguraPapel.mm58}) {
  final col = largura.colunas;
  return _blocos(t, col)
      .map((b) => b.centro ? _centro(b.texto, col) : b.texto)
      .join('\n');
}

// ─────────────────────────────── ESC/POS ───────────────────────────────

/// Comandos ESC/POS usados (os de base, que todas as térmicas conhecem).
class EscPos {
  EscPos._();
  static const iniciar = [0x1B, 0x40]; // ESC @
  static const paginaPc858 = [0x1B, 0x74, 19]; // ESC t 19
  static const alinharEsquerda = [0x1B, 0x61, 0];
  static const alinharCentro = [0x1B, 0x61, 1];
  static const negritoSim = [0x1B, 0x45, 1];
  static const negritoNao = [0x1B, 0x45, 0];
  static const tamanhoNormal = [0x1D, 0x21, 0x00];
  static const tamanhoDuplo = [0x1D, 0x21, 0x11]; // dobro em largura e altura
  static const avancar4 = [0x1B, 0x64, 4]; // ESC d 4
  static const cortarParcial = [0x1D, 0x56, 66, 0]; // GS V B 0
  static const novaLinha = 0x0A;
}

/// Letras fora do ASCII → número na página PC858.
const Map<String, int> _pc858 = <String, int>{
  'Ç': 0x80, 'ü': 0x81, 'é': 0x82, 'â': 0x83, 'ä': 0x84, 'à': 0x85, 'ç': 0x87,
  'ê': 0x88, 'ë': 0x89, 'è': 0x8A, 'ï': 0x8B, 'î': 0x8C, 'ì': 0x8D, 'Ä': 0x8E,
  'É': 0x90, 'ô': 0x93, 'ö': 0x94, 'ò': 0x95, 'û': 0x96, 'ù': 0x97, 'Ö': 0x99,
  'Ü': 0x9A, 'á': 0xA0, 'í': 0xA1, 'ó': 0xA2, 'ú': 0xA3, 'ñ': 0xA4, 'Ñ': 0xA5,
  'ª': 0xA6, 'º': 0xA7, 'Á': 0xB5, 'Â': 0xB6, 'À': 0xB7, 'ã': 0xC6, 'Ã': 0xC7,
  '€': 0xD5, 'Ê': 0xD2, 'Í': 0xD6, 'Ó': 0xE0, 'Ô': 0xE2, 'õ': 0xE4, 'Õ': 0xE5,
  'Ú': 0xE9, '·': 0xFA, '°': 0xF8,
};

/// Troca as aspas curvas, travessões e afins pelo equivalente simples.
const Map<String, String> _simples = <String, String>{
  '—': '-', '–': '-', '‘': "'", '’': "'", '“': '"', '”': '"', '…': '...',
  ' ': ' ',
};

/// Texto para a letra do PDF (Courier, que só tem Latin-1): aspas curvas,
/// travessões e afins passam ao equivalente simples; o resto fora do Latin-1
/// (emojis, outros alfabetos) sai como '?', tal como no ESC/POS.
String textoLatin1(String s) {
  final out = StringBuffer();
  for (final rune in s.runes) {
    final c = String.fromCharCode(rune);
    for (final r in (_simples[c] ?? c).runes) {
      if (r == 0x0A || (r >= 0x20 && r < 0x7F) || (r >= 0xA0 && r <= 0xFF)) {
        out.writeCharCode(r);
      } else {
        out.write('?');
      }
    }
  }
  return out.toString();
}

/// Texto → bytes da página PC858. O que não houver lá sai '?'.
List<int> codificarPc858(String s) {
  final out = <int>[];
  for (final rune in s.runes) {
    final c = String.fromCharCode(rune);
    // Um carácter (mesmo um emoji de 2 unidades) dá no máximo um '?'.
    for (final r in (_simples[c] ?? c).runes) {
      final ch = String.fromCharCode(r);
      if (r >= 0x20 && r < 0x7F) {
        out.add(r);
      } else {
        out.add(_pc858[ch] ?? 0x3F); // '?'
      }
    }
  }
  return out;
}

/// O talão em bytes ESC/POS, pronto para mandar à impressora (Bluetooth,
/// rede ou uma app de impressão como a RawBT). [copias] repete o talão com
/// um corte entre cada.
Uint8List talaoEscPos(
  TalaoCozinha t, {
  LarguraPapel largura = LarguraPapel.mm58,
  int copias = 1,
  bool cortar = true,
}) {
  final col = largura.colunas;
  final b = BytesBuilder();
  for (var i = 0; i < copias.clamp(1, 3); i++) {
    b
      ..add(EscPos.iniciar)
      ..add(EscPos.paginaPc858);
    for (final bloco in _blocos(t, col)) {
      b.add(bloco.centro ? EscPos.alinharCentro : EscPos.alinharEsquerda);
      if (bloco.grande) b.add(EscPos.tamanhoDuplo);
      if (bloco.negrito) b.add(EscPos.negritoSim);
      b.add(codificarPc858(bloco.texto));
      b.addByte(EscPos.novaLinha);
      if (bloco.negrito) b.add(EscPos.negritoNao);
      if (bloco.grande) b.add(EscPos.tamanhoNormal);
    }
    b.add(EscPos.alinharEsquerda);
    b.add(EscPos.avancar4);
    if (cortar) b.add(EscPos.cortarParcial);
  }
  return b.toBytes();
}

/// Bytes em hexadecimal, 16 por linha (pré-visualização e prova).
String hexDosBytes(List<int> bytes) {
  final linhas = <String>[];
  for (var i = 0; i < bytes.length; i += 16) {
    final fim = i + 16 > bytes.length ? bytes.length : i + 16;
    linhas.add(bytes
        .sublist(i, fim)
        .map((x) => x.toRadixString(16).padLeft(2, '0'))
        .join(' '));
  }
  return linhas.join('\n');
}
