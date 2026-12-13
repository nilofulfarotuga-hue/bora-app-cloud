// Android / iPhone: a página web/camisola3d/ numa WebView, com o canal
// JavaScript `BoraCamisola` (a página chama BoraCamisola.postMessage(JSON)).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Endereço base da página nas apps (servida com a app web).
const kCamisola3dBaseNativa = 'https://app.boraguarda.com/';

class Camisola3dVista extends StatefulWidget {
  const Camisola3dVista({super.key, required this.caminho, required this.aoReceber, this.estado});

  /// Caminho relativo com os parâmetros (ex.: camisola3d/index.html?tamanho=M).
  final String caminho;
  final void Function(Map<String, dynamic> mensagem) aoReceber;

  /// Estado a mostrar no palco (kit, nome, número); enviado sempre que muda.
  final Map<String, Object?>? estado;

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
        if (d is! Map) return;
        if (d['tipo'] == 'camisola3d_pronta') {
          _pronta = true;
          _enviarEstado();
        }
        widget.aoReceber(Map<String, dynamic>.from(d));
      } catch (_) {}
    })
    ..loadRequest(Uri.parse('$kCamisola3dBaseNativa${widget.caminho}'));

  bool _pronta = false;

  void _enviarEstado() {
    final e = widget.estado;
    if (!_pronta || e == null) return;
    _ctl.runJavaScript('window.boraAtualizar && window.boraAtualizar(${jsonEncode(e)});');
  }

  @override
  void didUpdateWidget(covariant Camisola3dVista old) {
    super.didUpdateWidget(old);
    if (jsonEncode(old.estado) != jsonEncode(widget.estado)) _enviarEstado();
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _ctl);
}
