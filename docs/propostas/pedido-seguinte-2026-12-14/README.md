# Pedido seguinte aparece — remendo B1 do `order_store.dart` (14/12/2026)

> **Aplicado a 15/12/2026** no ramo `ai/2026-12-15-order-store-ativos` (com autorização do Danilo). Testes de unidade 5/5 verdes; 63 ficheiros de testes do estafeta (1083 testes) verdes.


Missão `pedido-seguinte-aparece-2026-12-14`. A rede de segurança (B2) já está no ramo
`ai/2026-12-14-pedido-seguinte`: o mapa e o início perguntam à base antes de mostrarem
"À espera de pedidos". Falta a correção da raiz (B1), dentro de `lib/stores/order_store.dart`,
que o classificador do modo automático negou nesta sessão (ver `docs/TRANCAS.md`, 14/12).

## A causa (confirmada no código)

1. Canal 4 (`driver_active_notify_<id>`): em cada UPDATE de um pedido deste estafeta chama
   `_mergeDriverRows([rec], _driverActiveIds)` com UMA linha. `_mergeDriverRows` foi feita para
   emissões completas: tira do `_orders` todos os pedidos do conjunto e deixa só essa linha.
   Cada UPDATE de um pedido apaga da memória da app os outros pedidos ativos.
2. O stream 3 (`.stream().eq('assigned_driver_id', id)`) não apanha a passagem NULL → estafeta
   e partilha o mesmo `_driverActiveIds`: quando emite, apaga o que o canal 4 juntou.

## O remendo (o que `aplicar_b1.py` faz)

- Canal 4 → `aoMudarPedidoAtribuido(rec, driverId)`: `_upsertDriverRow` (atualiza ou junta SÓ
  aquele pedido; nunca apaga os outros). A retirada (assigned_driver_id mudou) vê também os
  pedidos que estão no `_orders` com este estafeta, não só os do conjunto do stream.
- Stream 3 → `aoEmitirAtivosDoStream(rows)`: continua com o seu conjunto (`_driverActiveIds`),
  que o canal 4 já não usa.
- A verdade dos ativos é uma leitura à base: `recarregarAtivosDoEstafeta()` faz
  `select` em `orders` com `assigned_driver_id = estafeta` e `status in (driverAccepted,
  pickedUp, onTheWay)`. `pedirLeituraAtivos()` pede-a com intervalo de 500 ms; chamada ao
  ligar os canais do estafeta, depois de cada evento do canal 4, de cada emissão do stream 3 e
  de cada entrega (`finishOrder`, `finishOrderWithPin`).
- A leitura nunca anda para trás: um pedido que a app já tem mais à frente (ex.: entregue há
  instantes) não volta a ativo; e um pedido mexido pelo tempo real depois de a leitura começar
  não é apagado por ela.

## Como aplicar (quem tiver a janela da tranca aberta)

```bash
python3 docs/propostas/pedido-seguinte-2026-12-14/aplicar_b1.py
cp docs/propostas/pedido-seguinte-2026-12-14/order_store_ativos_estafeta_test.dart.txt test/order_store_ativos_estafeta_test.dart
flutter analyze && flutter test test/order_store_ativos_estafeta_test.dart test/pedido_seguinte_aparece_test.dart test/ecra_preto_depois_do_codigo_test.dart
```

Os 3 testes de unidade pedidos pelo Danilo estão em `order_store_ativos_estafeta_test.dart.txt` (com .txt para a análise não os ler antes do remendo; ainda NÃO foram corridos, porque precisam do remendo aplicado):
(a) 2 pedidos ativos, chega UPDATE de um, ficam os 2; (b) pedido atribuído por UPDATE
NULL → estafeta e depois emissão do stream sem ele, continua lá; (c) entrega do 1.º, `myOrders`
fica com o 2.º (lido da base).

Não toca em dinheiro, preços, RLS, despacho do servidor nem TVDE.
