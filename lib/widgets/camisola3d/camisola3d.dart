/// "Personalizar em 3D" — camisola do Guarda FC (missão loja-semanal-terca, adendo 1 A6).
///
/// Abre a página estática `web/camisola3d/` (cópia do site do clube com os patches
/// da Bora/AVIDA) em ecrã inteiro: WebView no Android/iPhone, iframe na web. A
/// camisola roda com o dedo; nome e número aparecem nas costas em tempo real.
/// "Adicionar ao carrinho" devolve tamanho, nome e número a quem abriu.
library;

import 'package:flutter/material.dart';

import '../../l10n/tr.dart';
import 'camisola3d_vista_io.dart'
    if (dart.library.js_interop) 'camisola3d_vista_web.dart';

/// O que a página devolve ao carregar em "Adicionar ao carrinho".
class Camisola3dEscolha {
  const Camisola3dEscolha({required this.tamanho, this.nome, this.numero});

  final String tamanho;
  final String? nome;
  final int? numero;

  /// Lê a mensagem `camisola3d_adicionar` da página; null se não servir.
  static Camisola3dEscolha? daMensagem(Map<String, dynamic> m) {
    if (m['tipo'] != 'camisola3d_adicionar') return null;
    final t = '${m['tamanho'] ?? ''}'.trim().toUpperCase();
    if (!const ['S', 'M', 'L', 'XL', 'XXL'].contains(t)) return null;
    final nome = '${m['nome'] ?? ''}'.trim().toUpperCase();
    final n = m['numero'] is num ? (m['numero'] as num).toInt() : int.tryParse('${m['numero'] ?? ''}');
    return Camisola3dEscolha(
      tamanho: t,
      nome: nome.isEmpty || nome == 'NULL' ? null : nome,
      numero: n != null && n >= 1 && n <= 99 ? n : null,
    );
  }
}

/// Caminho relativo da página com os valores já escolhidos na ficha.
String caminhoCamisola3d({
  String? tamanho,
  String? nome,
  int? numero,
  double preco = 20,
  double extraNome = 5,
  double extraNumero = 5,
  String kit = 'principal',
}) {
  final q = <String, String>{
    if (tamanho != null) 'tamanho': tamanho,
    if (nome != null && nome.isNotEmpty) 'nome': nome,
    if (numero != null) 'numero': '$numero',
    'preco': preco.toStringAsFixed(2),
    'extra_nome': extraNome.toStringAsFixed(2),
    'extra_numero': extraNumero.toStringAsFixed(2),
    'kit': kit,
  };
  return Uri(path: 'camisola3d/index.html', queryParameters: q).toString();
}

/// Abre a camisola 3D em ecrã inteiro e devolve a escolha (ou null se fechar).
Future<Camisola3dEscolha?> abrirCamisola3d(BuildContext context, {required String caminho}) {
  return Navigator.of(context).push<Camisola3dEscolha>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (ctx) => Scaffold(
      appBar: AppBar(title: Text('Personalizar em 3D'.tr)),
      body: SafeArea(
        child: Camisola3dVista(
          key: const Key('camisola3d_vista'),
          caminho: caminho,
          aoReceber: (m) {
            if (m['tipo'] == 'camisola3d_fechar') {
              Navigator.of(ctx).maybePop();
              return;
            }
            final e = Camisola3dEscolha.daMensagem(m);
            if (e != null) Navigator.of(ctx).pop(e);
          },
        ),
      ),
    ),
  ));
}
