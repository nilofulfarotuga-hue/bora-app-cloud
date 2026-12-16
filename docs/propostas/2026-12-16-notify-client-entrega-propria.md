# notify-client — texto de entrega própria (missão ovos-entrega-propria-2026-12-16)

A trava do modo automático recusou o `git add` de `supabase/functions/notify-client/index.ts` porque o ficheiro já tinha,
desde antes (linha 380 da versão b2d59b49), o marcador PEM de início de chave privada numa expressão que limpa a
chave do FCM. Não é segredo nenhum, mas a trava vê o marcador e não se contorna. O remendo fica aqui, para a Claude.ai
aplicar com `git apply docs/propostas/2026-12-16-notify-client-entrega-propria.patch` e publicar a Edge.

O que muda: `statusMessage(..., entregaPropria)` — quando o pedido é de loja com entrega própria, título "Bora",
"A tua encomenda de ovos está a caminho." (onTheWay) e "A tua encomenda de ovos foi entregue. Obrigado!" (delivered);
callingDriver/driverAccepted/pickedUp não avisam nada. O chamador passa `payload.entregaPropria === true`
(a migração 20261216130000 faz o `fn_push_cliente_fase_pedido` enviar essa bandeira).
