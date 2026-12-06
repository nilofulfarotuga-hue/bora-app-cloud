// nota-90 B19: gera os ficheiros de pré-visualização do talão de teste.
//   dart run tool/talao/gerar_talao_teste.dart <pasta>
// Escreve talao_teste_58mm.txt, talao_teste_80mm.txt, talao_teste_58mm.bin e
// talao_teste_58mm.hex (os bytes ESC/POS em hexadecimal).
import 'dart:io';

import 'package:bora_app/services/talao_cozinha.dart';

void main(List<String> args) {
  final pasta = Directory(args.isEmpty ? '.' : args.first)
    ..createSync(recursive: true);
  final t = TalaoCozinha.deTeste(rodape: 'Obrigado! Bora');
  File('${pasta.path}/talao_teste_58mm.txt')
      .writeAsStringSync('${talaoEmTexto(t)}\n');
  File('${pasta.path}/talao_teste_80mm.txt')
      .writeAsStringSync('${talaoEmTexto(t, largura: LarguraPapel.mm80)}\n');
  final bytes = talaoEscPos(t);
  File('${pasta.path}/talao_teste_58mm.bin').writeAsBytesSync(bytes);
  File('${pasta.path}/talao_teste_58mm.hex')
      .writeAsStringSync('${hexDosBytes(bytes)}\n');
  stdout.writeln('${bytes.length} bytes ESC/POS escritos em ${pasta.path}');
}
