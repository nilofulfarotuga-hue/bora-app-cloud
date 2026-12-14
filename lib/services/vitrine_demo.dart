// Demonstração de uma loja escondida por link (13/12/2026, Guarda FC).
//
// O link da loja com `&demo=<chave>` liga a chave aqui; a partir daí cada
// pedido à base leva o cabeçalho `x-bora-vitrine` e o servidor
// (`lojas_escondidas_para_mim`, migração 20261214002000) deixa ver essa loja.
// Só serve para VER: encomendar continua bloqueado enquanto a loja estiver
// "Abre em breve". A chave não se guarda em disco: vale enquanto a página/app
// estiver aberta (na web o link volta a trazê-la ao recarregar).
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class VitrineDemo {
  VitrineDemo._();

  static const String cabecalho = 'x-bora-vitrine';

  static String? _chave;
  static String? get chave => _chave;

  /// Só letras e números (a chave do servidor é hexadecimal), até 64.
  static bool chaveValida(String c) => RegExp(r'^[A-Za-z0-9]{8,64}$').hasMatch(c);

  /// Liga a chave. Devolve false (e não liga nada) se a chave for inválida.
  static bool ligar(String chave) {
    if (!chaveValida(chave)) return false;
    _chave = chave;
    try {
      Supabase.instance.client.rest.headers[cabecalho] = chave;
    } catch (e) {
      debugPrint('VitrineDemo.ligar: $e');
    }
    return true;
  }
}
