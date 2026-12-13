// Web: a página web/camisola3d/ (mesma origem) num iframe; as mensagens chegam
// por window.postMessage e só se aceitam as que vêm do próprio iframe.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';

class Camisola3dVista extends StatefulWidget {
  const Camisola3dVista({super.key, required this.caminho, required this.aoReceber, this.estado});

  final String caminho;
  final void Function(Map<String, dynamic> mensagem) aoReceber;

  /// Estado a mostrar no palco (kit, nome, número); enviado sempre que muda.
  final Map<String, Object?>? estado;

  @override
  State<Camisola3dVista> createState() => _Camisola3dVistaState();
}

class _Camisola3dVistaState extends State<Camisola3dVista> {
  JSObject? _iframe;
  JSFunction? _ouvinte;

  @override
  void initState() {
    super.initState();
    _ouvinte = ((JSObject ev) {
      try {
        final janela = _iframe?['contentWindow'];
        if (janela == null || !ev['source'].strictEquals(janela).toDart) return;
        final d = ev['data'].dartify();
        if (d is Map) {
          if (d['tipo'] == 'camisola3d_pronta') {
            _pronta = true;
            _enviarEstado();
          }
          widget.aoReceber({for (final e in d.entries) '${e.key}': e.value});
        }
      } catch (_) {}
    }).toJS;
    globalContext.callMethod('addEventListener'.toJS, 'message'.toJS, _ouvinte);
  }

  bool _pronta = false;

  void _enviarEstado() {
    final e = widget.estado;
    final janela = _iframe?['contentWindow'] as JSObject?;
    if (!_pronta || e == null || janela == null) return;
    janela.callMethod('postMessage'.toJS, <String, Object?>{'tipo': 'camisola3d_estado', ...e}.jsify(), '*'.toJS);
  }

  @override
  void didUpdateWidget(covariant Camisola3dVista old) {
    super.didUpdateWidget(old);
    if ('${old.estado}' != '${widget.estado}') _enviarEstado();
  }

  @override
  void dispose() {
    if (_ouvinte != null) {
      globalContext.callMethod('removeEventListener'.toJS, 'message'.toJS, _ouvinte);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
        tagName: 'iframe',
        onElementCreated: (Object el) {
          final f = el as JSObject;
          _iframe = f;
          final estilo = f['style'] as JSObject;
          estilo['border'] = '0'.toJS;
          estilo['width'] = '100%'.toJS;
          estilo['height'] = '100%'.toJS;
          f['allow'] = 'fullscreen'.toJS;
          f['src'] = widget.caminho.toJS;
        },
      );
}
