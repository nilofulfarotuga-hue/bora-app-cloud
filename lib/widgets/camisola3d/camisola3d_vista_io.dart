// Android / iPhone: a página web/camisola3d/ numa WebView, com o canal
// JavaScript `BoraCamisola` (a página chama BoraCamisola.postMessage(JSON)).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Endereço base da página nas apps (servida com a app web).
const kCamisola3dBaseNativa = 'https://app.boraguarda.com/';

class Camisola3dVista extends StatefulWidget {
  const Camisola3dVista({super.key, required this.caminho, required this.aoReceber});

  /// Caminho relativo com os parâmetros (ex.: camisola3d/index.html?tamanho=M).
  final String caminho;
  final void Function(Map<String, dynamic> mensagem) aoReceber;

  @override
  State<Camisola3dVista> createState() => _Camisola3dVistaState();
}

class _Camisola3dVistaState extends State<Camisola3dVista> {
  late final WebViewController _ctl = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(const Color(0xFFF6F7F9))
    ..addJavaScriptChannel('BoraCamisola', onMessageReceived: (m) {
      try {
        final d = jsonDecode(m.message);
        if (d is Map) widget.aoReceber(Map<String, dynamic>.from(d));
      } catch (_) {}
    })
    ..loadRequest(Uri.parse('$kCamisola3dBaseNativa${widget.caminho}'));

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _ctl);
}
