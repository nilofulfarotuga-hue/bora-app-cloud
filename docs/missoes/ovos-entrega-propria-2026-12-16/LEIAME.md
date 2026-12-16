# ovos-entrega-propria (16/12/2026)

O Danilo (16/12/2026): a loja Ovos Fulfaro (`restaurants.id = 'ovos-frescos-guarda'`) é entregue por ele
próprio, nunca se chama estafeta. Três horários de entrega: manhã 10h–12h, tarde 14h–16h, noite 18h–20h.
Quando chega a altura de cada horário quer um aviso com quantas entregas tem e as ruas, e no painel um
ecrã com as entregas e botões "A caminho" e "Entregue".

## Servidor

- `20261216110500_ovos_entrega_propria_sem_estafeta_2026_12_16.sql` — espelho do que a Claude.ai APLICOU a
  16/12 ~11:05: coluna `restaurants.entrega_propria` (só os Ovos a true) e `partner_auto_dispatch_ready_orders`
  a ignorar essas lojas. Confirmado por SELECT nesta missão (pedido 9feddd0d em `preparing`, cópia em
  `bkp_fn_partner_auto_dispatch_ready_orders_20261216`).
- `20261216130000_entrega_propria_fluxo_avisos_2026_12_16.sql` — POR APLICAR (Claude.ai, fora das horas dos pedidos):
  - gatilho `a00_entrega_propria_guarda` em `orders`: qualquer caminho que ponha um pedido dessas lojas em
    `callingDriver` ou lhe dê estafeta é desfeito e registado em `order_lifecycle_errors`;
  - `partner_mark_ready`, `partner_chamar_estafeta`, `admin_chamar_estafeta_ja`, `agendados_nao_parceiros_despachar`
    respondem com erro claro; `_guard_order_driver_state` deixa `onTheWay`/`delivered` sem estafeta só nestas lojas;
  - `entrega_propria_marcar(pedido, 'a_caminho' | 'entregue')` — dono da loja ou admin; em dinheiro, "entregue"
    marca o pagamento como recebido (gatilho que já existia);
  - `entrega_propria_janelas` (horários por loja, os 3 dos Ovos cadastrados) e `entrega_propria_avisos` (um por
    loja/dia/horário); `entrega_propria_avisos_cron()` de 5 em 5 min: dos 30 min antes até ao início do horário,
    com pedidos, push à loja (notify-partner) e Telegram ao Danilo (fila do porteiro), uma vez só;
  - `admin_entregas_proprias(dias)` para o painel; `fn_push_cliente_fase_pedido` passa `entregaPropria` à Edge.
  - adendo 16/12 11:13: `entrega_propria_posicao(order, lat, lng)` — o aparelho onde se carregou "A caminho"
    envia a posição a cada ~10 s para `orders.driver_lat/driver_lng` (o campo que o mapa do cliente já lê);
    só o dono/admin, só com o pedido `onTheWay`, só até 90 min depois de sair; nunca dá estafeta ao pedido.
- `supabase/functions/notify-client/index.ts` — POR PUBLICAR (a trava recusou o git add por um marcador PEM antigo do
  ficheiro; o remendo está em `docs/propostas/2026-12-16-notify-client-entrega-propria.patch`): com `entregaPropria`, título "Bora" e
  "A tua encomenda de ovos está a caminho." (onTheWay) / "A tua encomenda de ovos foi entregue. Obrigado!"
  (delivered); nunca "estafeta a caminho", nunca o nome de quem entrega.

### Caminhos que podiam chamar estafeta (bloco B0) e o que lhes acontece
| Caminho | Antes | Agora |
|---|---|---|
| `partner_auto_dispatch_ready_orders` (cron 30 s) | chamava | exclui lojas `entrega_propria` (Claude.ai) + gatilho |
| `partner_mark_ready` (loja marca pronto) | callingDriver | erro `entrega_propria` + gatilho |
| `partner_chamar_estafeta` (ecrã da loja) | criava pedido a chamar | erro `entrega_propria` + gatilho |
| `partner_sem_resposta_chamar_estafeta` (cron) | created→preparing (só sem hora marcada) | só muda para preparing; gatilho impede o resto |
| `agendados_nao_parceiros_despachar` (cron) | já excluía parceiros | exclusão explícita + gatilho |
| encomendas por telefone (`encomendas_telefone_relogio`, `admin_chamar_estafeta_ja`) | só lojas `order_by_phone` não parceiras | erro `loja_entrega_propria` + gatilho |
| `admin_forcar_chamada`, `ops/admin_reassign_order`, `driver_accept_offer`, `_es_atribuir_pedido`, pré-atribuição | davam estafeta | gatilho desfaz e regista |
| `on_order_insert_calling_driver` / `fn_dispatch_on_calling_driver` | arrancavam o despacho | nunca veem `callingDriver` (gatilho corre antes) |

### Dinheiro (bloco B1) — nada mudou; o que vi
Sem estafeta, `post_order_to_ledger`, `apply_driver_cash_settlement` e `fn_credit_driver_on_delivery` saltam
os lançamentos do estafeta sozinhos (já tratavam `assigned_driver_id` nulo). A parte da loja e a comissão da
Bora ficam como hoje (`partner_store_share`). **Conta que dá diferente (só reportada, não mexi):** no acerto
semanal da loja (`compute_partner_weekly_settlement`) um pedido a dinheiro conta como se um estafeta tivesse
recebido o dinheiro e o entregasse à Bora; nos Ovos é a própria loja que fica com o dinheiro todo (incluindo a
taxa de serviço 0,99 € e a comissão), por isso o acerto mostrará a Bora a dever à loja a parte dela quando na
verdade é a loja que deve à Bora a comissão e a taxa. Hoje loja e Bora são as duas do Danilo, mas a regra
pede para parar e reportar: decisão para a Claude.ai/Danilo.

## App e painel
- Cliente (PT-PT): página da loja com a faixa "Entregas pela própria loja: 10h–12h · 14h–16h · 18h–20h";
  seguimento com "Entrega entre as 14h e as 16h" (nunca hora exata) e, a caminho, "O teu pedido saiu para entrega"
  com o mapa a mostrar a posição de quem entrega (lida de `orders.driver_lat/lng`, que chega em tempo real).
- Posição ao vivo (adendo): `lib/services/entrega_propria_localizacao.dart` — começa no "A caminho" de CADA
  pedido (só esse), pede a permissão de localização aí pela primeira vez, envia de 10 em 10 s, pára no
  "Entregue", aos 90 min ou quando o servidor responde que o pedido já não está a caminho. Sem GPS a entrega
  segue na mesma (o aviso diz que o cliente não vê o mapa a mexer). Ligado no parceiro e no painel.
- Parceiro: nos Ovos, em vez de "Chamar estafeta já", botões "A caminho" e "Entregue"; a ação rápida
  "Chamar estafeta" desaparece.
- Painel (PT-BR): ecrã "Entregas próprias" (menu Sistema, ao lado de Pedidos agendados): hoje e amanhã por
  horário, cliente e telefone (ligar), morada (Google Maps), itens, valor, "Cobrar X € em dinheiro", "Abrir rota"
  (Google Maps a partir da loja com todas as moradas do horário), "A caminho", "Entregue", avisos enviados.
  Na ficha da loja, interruptor "Entrega própria (sem estafeta)".

## Provas
- `prova_pglite.mjs` + `base_de_prova.sql` (definições de produção de 16/12) → `prova_pglite_saida.txt`.
  PGlite 0.2.17 (a 0.3.x estoira nas exceções): `node prova_pglite.mjs <node_modules> base_de_prova.sql ../../../supabase/migrations/20261216130000_entrega_propria_fluxo_avisos_2026_12_16.sql`
- `test/entrega_propria_test.dart`: horários e textos, modelo, cartão do seguimento, faixa da loja, ecrã do painel,
  posição ao vivo (só o pedido carregado, 10 s, pára no Entregue/90 min/estado inválido, sem GPS segue).
- Dois pedidos na mesma janela (ovo-14 e ovo-15, Tarde): na prova PGlite, "A caminho" no primeiro → só esse
  passa a onTheWay e só esse cliente recebe o push; o segundo fica em preparing, sem push, e a posição para ele
  é recusada (`estado_invalido`).
- Falta (depende de aplicar a migração e publicar): aviso real às 13:30, pedido real das 14h no painel publicado,
  push ao cliente, publicação nas 3.
