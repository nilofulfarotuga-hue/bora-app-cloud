// Web: a cena 3D do prédio (web/predio/index.html, mesma origem) num iframe. O painel manda os dados por
// window.postMessage ({tipo: 'predio_dados', dados: <o jsonb de admin_predio_estado()>}) e a cena responde
// {tipo: 'predio_pronta'} quando está montada e {tipo: 'predio_toque', agente} quando o Danilo toca num robô.
// Só se aceitam mensagens que vêm do próprio iframe. Mesmo padrão da camisola 3D (camisola3d_vista_web.dart).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';

class Predio3dVista extends StatefulWidget {
  const Predio3dVista({super.key, required this.dados, required this.aoTocarAgente, this.caminho = 'predio/index.html?painel=1'});

  /// O jsonb de admin_predio_estado() (ou o equivalente calculado no painel); reenviado sempre que muda.
  final Map<String, Object?>? dados;
  final void Function(String agente) aoTocarAgente;
  final String caminho;

  @override
  State<Predio3dVista> createState() => _Predio3dVistaState();
}

class _Predio3dVistaState extends State<Predio3dVista> {
  JSObject? _iframe;
  JSFunction? _ouvinte;
  bool _pronta = false;

  @override
  void initState() {
    super.initState();
    _ouvinte = ((JSObject ev) {
      try {
        final janela = _iframe?['contentWindow'];
        if (janela == null || !ev['source'].strictEquals(janela).toDart) return;
        final d = ev['data'].dartify();
        if (d is! Map) return;
        if (d['tipo'] == 'predio_pronta') {
          _pronta = true;
          _enviar();
        } else if (d['tipo'] == 'predio_toque' && d['agente'] != null) {
          widget.aoTocarAgente('${d['agente']}');
        }
      } catch (_) {}
    }).toJS;
    globalContext.callMethod('addEventListener'.toJS, 'message'.toJS, _ouvinte);
  }

  void _enviar() {
    final janela = _iframe?['contentWindow'] as JSObject?;
    if (!_pronta || widget.dados == null || janela == null) return;
    janela.callMethod('postMessage'.toJS, <String, Object?>{'tipo': 'predio_dados', 'dados': widget.dados}.jsify(), '*'.toJS);
  }

  @override
  void didUpdateWidget(covariant Predio3dVista old) {
    super.didUpdateWidget(old);
    if (!identical(old.dados, widget.dados)) _enviar();
  }

  @override
  void dispose() {
    if (_ouvinte != null) globalContext.callMethod('removeEventListener'.toJS, 'message'.toJS, _ouvinte);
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
