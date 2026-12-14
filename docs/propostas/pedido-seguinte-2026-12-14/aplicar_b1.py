#!/usr/bin/env python3
"""Remendo B1 (missão pedido-seguinte-aparece-2026-12-14) em lib/stores/order_store.dart.

Correr na raiz do repo. Recusa (assert) se o ficheiro já não estiver como a 14/12/2026.
"""
p = 'lib/stores/order_store.dart'
s = open(p, encoding='utf-8').read()

# 1) stream 3: emissão completa com o seu próprio conjunto + leitura à base
old = """            debugPrint(
                '[OrderStore] orders received=${rows.length} (active stream, driverId=$driverId)');
            _mergeDriverRows(rows, _driverActiveIds);
          },"""
new = """            debugPrint(
                '[OrderStore] orders received=${rows.length} (active stream, driverId=$driverId)');
            aoEmitirAtivosDoStream(rows);
          },"""
assert s.count(old) == 1, 'stream 3 mudou'
s = s.replace(old, new)

# 2) canal 4: o corpo passa para aoMudarPedidoAtribuido (upsert de uma linha)
start = s.index("              callback: (payload) {\n                final rec = payload.newRecord;\n"
                "                if (rec.isEmpty) return;\n                final assignedId")
end = s.index("            )..subscribe();\n  }\n\n  void _scheduleDriverReconnect()")
s = s[:start] + """              callback: (payload) =>
                  aoMudarPedidoAtribuido(payload.newRecord, driverId),
""" + s[end:]

# 3) ao ligar os canais do estafeta: lê os ativos da base
old = """    _religarGeral.cancelar();
    debugPrint('[OrderStore] driverId=$driverId');
"""
new = """    _religarGeral.cancelar();
    _versaoPedido.clear();
    debugPrint('[OrderStore] driverId=$driverId');
    // [14/12/2026 pedido-seguinte] Os streams podem não trazer um pedido
    // atribuído pelo admin (NULL → estafeta): a base diz quais são os ativos.
    pedirLeituraAtivos();
"""
assert s.count(old) == 1, 'arranque dos canais mudou'
s = s.replace(old, new)

# 4) os métodos novos
anchor = "  void _scheduleDriverReconnect() {"
methods = open(__file__.replace('aplicar_b1.py', 'metodos_novos.dart.txt'), encoding='utf-8').read()
assert s.count(anchor) == 1
s = s.replace(anchor, methods + anchor)

# 5) depois de cada entrega, a base diz qual é o seguinte
old = """      _driverLocationService.stopTracking();
      order.pickupWarningIssued = false;
    }
    return advanced;
  }"""
new = """      _driverLocationService.stopTracking();
      order.pickupWarningIssued = false;
    }
    // [14/12/2026] Entregou: o seguinte vem da base, nunca da memória só.
    if (advanced) pedirLeituraAtivos();
    return advanced;
  }"""
assert s.count(old) == 1, 'finishOrder mudou'
s = s.replace(old, new)
old = """      _lastDeliveredAt = DateTime.now();
      notifyListeners();
      return const DeliveryPinResult(ok: true);"""
new = """      _lastDeliveredAt = DateTime.now();
      notifyListeners();
      // [14/12/2026] Entregou: o seguinte vem da base, nunca da memória só.
      pedirLeituraAtivos();
      return const DeliveryPinResult(ok: true);"""
assert s.count(old) == 1, 'finishOrderWithPin mudou'
s = s.replace(old, new)

# 6) dispose
old = """  void dispose() {
    _religarGeral.cancelar();"""
new = """  void dispose() {
    _religarGeral.cancelar();
    _leituraAtivosTimer?.cancel();
    _leituraAtivosTimer = null;"""
assert s.count(old) == 1, 'dispose mudou'
s = s.replace(old, new)

open(p, 'w', encoding='utf-8').write(s)
print('B1 aplicado em', p)
