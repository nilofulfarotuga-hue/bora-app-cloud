# Missão cartao-reserva-terminar-2026-12-08 — "cartão que só cobra quando a loja aceita"

> Pedido do Danilo, 08/12/2026 10:55: "cartão que só cobra. Tem que terminar esses cartão aí, cartão que só cobra
> quando a loja aceita." Motor Opus 5.5, porta Claude Code na nuvem. Fluxo no e2e_log: `cartao-reserva-08-12`.
> **O interruptor `cartao_reserva_ligado` continua `false`.** Nada foi publicado nem aplicado em produção a partir
> daqui (regra de 05/12: quem publica é a Claude.ai). Base: o trabalho de 30/11
> (`docs/missoes/cancelar-escolha-reserva-2026-11-30.md`).

## O que estava no ar a 08/12 (lido por MCP)

- `create-payment-intent` publicação 45 = a v30 do repo (`_propostas/stripe-duas-contas/`). Cobra logo.
- `finalize-order-from-intent` publicação 25 = a v17 do repo (`_propostas/stripe-duas-contas/`). Só aceita `succeeded`.
- `capturar-reserva-pedido`: **não existe** no ar.
- `stripe-webhook` (52) e `stripe-webhook-empresa` (11) são **carregadores** que importam o código do GitHub fixo
  nos commits `eb684ed9` e `7417c463`. O núcleo nesses commits é igual ao HEAD de 08/12 antes desta missão e
  **não conhece** `payment_intent.amount_capturable_updated`.
- Migrações de 30/11 (202810, 202908, 202921, 202937, 202953) aplicadas; settings `cartao_reserva_*` existem; a
  ronda `_cron_reserva_cartao_varrer` corre dentro do `lote-par-2min`.

## Dois bloqueadores achados na revisão (ligar hoje partia todos os pedidos de cartão)

1. **`enforce_payment_before_preparing`** (gatilho BEFORE UPDATE em `orders`) recusa tirar de `created` um pedido de
   cartão que não esteja `paid`. O finalize v18 marca o pedido `authorized` e só depois o passa a `callingDriver`:
   o mercado ficava preso em `created`, sem estafeta. No restaurante parceiro, aceitar (`created → preparing`, que é
   onde se cobra) dava `PAYMENT_NOT_CONFIRMED`.
2. **`partner_sem_resposta_chamar_estafeta`** (regra dos 30 minutos: o Bora aceita pela loja) só pegava pedidos
   `paid`: um pedido reservado ficava esquecido. Também `partner_auto_dispatch_ready_orders`, `partner_mark_ready` e
   `admin_loja_marcar_pronto` exigiam `paid` (importa quando a Stripe falha por momentos e o pedido fica reservado).

Correção: `supabase/migrations/20261208120000_cartao_reserva_portoes_que_faltavam.sql`. Muda só a linha do portão de
cada função, pelo texto que está no ar (a linha tem de aparecer exatamente uma vez, senão rebenta sem mudar nada).
Ensaiada na produção dentro de uma transação desfeita (as 5 trocaram, duas voltas; a produção ficou igual,
conferido a seguir) e provada num Postgres local com o texto do ar.

## O fluxo, revisto com olho de dinheiro

- **Reserva só com o interruptor ligado**, só cartão (inclui Apple Pay e Google Pay), só `restaurant` e
  `storeShopping`. Desligado, ler a config a falhar, ou fora do ensaio (`cartao_reserva_piloto`): cobra logo, como hoje.
- **Quando cobra** (gatilho `trg_zz_reserva_cartao_avanca` → `capturar-reserva-pedido`): restaurante parceiro aceita
  (`preparing`); o Bora aceita pela loja aos 30 min (põe `preparing` → mesmo gatilho; prova P5); estafeta aceita nas
  não-parceiras (`driverAccepted`). Também `pickedUp`, `onTheWay`, `readyForPickup`, `delivered` (rede de segurança).
- **Cancelado antes de cobrar**: liberta a reserva (cancela o PaymentIntent), sem reembolso nem taxa; a gorjeta do
  carrinho é cancelada; se foi o sistema a cancelar, o saldo usado volta.
- **Reserva a caducar**: pedido marcado para mais de 4 dias cobra logo (`cartao_reserva_max_dias_marcado`); reserva a
  menos de 12 h de caducar com o pedido vivo é cobrada pela ronda.
- **Falha a cobrar**: passageira → fica reservado, a ronda repete de 2 em 2 min, à 3.ª o admin é avisado; definitiva
  (reserva caiu) → pedido cancelado pelo sistema, cliente/estafeta/loja avisados, alerta urgente ao admin.
- **Produto em falta, peso, acerto do mercado**: cobra-se o valor reservado inteiro no momento em que a loja/estafeta
  aceita (o mesmo valor que hoje se cobra à cabeça, com a folga dos mercados). Antes desse momento o valor não muda
  (o parceiro só pode editar depois de aceitar: `_order_edit_guard`). Depois de cobrado, o acerto para baixo é o
  reembolso da diferença que já existe, e para cima o `cobrar-diferenca-peso`. A função já sabe cobrar MENOS do que
  o reservado (`capturarReservaNaStripe(…, centsACobrar)`, testado), mas não se usa: nenhum caminho de hoje baixa o
  valor antes de cobrar. Ver "decisão do Danilo" no fim.
- **Gorjeta, tokens, carteira**: a gorjeta do carrinho fica `pending` enquanto está só reservada e `succeeded` ao
  cobrar; a parte paga com saldo/tokens não passa pela Stripe e não muda. Nenhuma conta, preço ou taxa mudou.

## Provas (nenhuma cobrança real)

- `deno test --allow-all --no-check _shared/reserva_cartao_test.ts capturar-reserva-pedido/logica_test.ts` →
  **30 passed** (loja/estafeta aceita → cobra; cancelado → liberta; Stripe em baixo → admin avisado à 3.ª;
  reserva caída → cancela e avisa; interruptor desligado → cobra logo; ensaio; caducar).
- Novo: `deno test --allow-env --no-check --import-map=_shared/_simulados/imports.json
  _shared/stripe_webhook_core_reserva_test.ts` → **6 passed** (evento `amount_capturable_updated` → finalize →
  pedido criado; 409/500 do finalize → 500 para a Stripe repetir; limpeza sem `bora_reserva` não mexe; cobrança
  → pedido pago mesmo se a função que cobra cair; pagamento normal igual a hoje). Contra o núcleo antigo: 4 falham.
- Novo: `sudo -u postgres bash supabase/tests/cartao-reserva-terminar-2026-12-08/provar.sh` → antes da migração
  `PAYMENT_NOT_CONFIRMED`; com ela (aplicada duas vezes) **9 provas** P1–P9 verdes.
- Flutter: `test/cartao_reserva_historico_test.dart` (novo) + `test/cancelar_escolha_reserva_test.dart` → 26 passed;
  `flutter analyze` 0 erros. Juiz: `anti_trapaca.py` limpo, `zonas_diff.py` limpo.

## Painel admin (PT-BR)

Já existia (30/11): no separador Pagamento do pedido, "Reservado no cartão (ainda não cobrado)", o valor, até quando
dura, a última falha, e os botões **"Cobrar agora"** (pedido vivo) e **"Liberar reserva"** (pedido cancelado).
Novo (08/12): pedido de cartão que já saiu da reserva mostra a linha "Reservado € X no cartão; cobrado em …" ou
"…; reserva liberada em … (o cliente não pagou nada)".

## precisa-claude-ai — o que publicar, pela ordem

Tudo com o interruptor DESLIGADO. Cada passo não muda o comportamento de nenhum pedido enquanto ele estiver desligado.

| # | O quê | Ficheiro(s) no repo | sha256 |
|---|---|---|---|
| 1 | Migração (apply_migration) | `supabase/migrations/20261208120000_cartao_reserva_portoes_que_faltavam.sql` | `6040c26f…0928b` |
| 2 | Função nova `capturar-reserva-pedido` (verify_jwt = **true**) | `capturar-reserva-pedido/index.ts` · `logica.ts` | `8d9119f9…ed5bb` · `a1cf5bd3…eba61` |
|   | com os `_shared` | `reserva_cartao.ts` · `chamadas.ts` · `cors.ts` · `chaves.ts` · `keys.ts` · `stripe_contas.ts` | `0dbae593…21688` · `4b9f0a2d…b97b4` · `0b07486d…c0b` · `c23dd545…3ad1` · `5fa0365b…9d56` · `ef6c5630…e685` |
| 3 | `finalize-order-from-intent` v18 (verify_jwt = **true**) | `_propostas/cancelar-escolha-reserva-2026-11-30/finalize-order-from-intent/index.ts` (+ `_shared` de cima) | `c5e27846…b7124` |
| 4 | Os dois webhooks: voltar a apontar os carregadores para o commit deste pedido de revisão depois de juntado | `_shared/stripe_webhook_core.ts` (v39) · `stripe-webhook-empresa/index.ts` · `planos.ts` | `7bfeae01…0da99` · `87741ab6…73c8f` · `39b7fd86…7b7e` |
| 5 | Na Stripe (conta **empresa** e conta **pessoal**), nos destinos `…/functions/v1/stripe-webhook-empresa` e `…/functions/v1/stripe-webhook`: acrescentar o evento `payment_intent.amount_capturable_updated` | — | — |
| 6 | `create-payment-intent` v31 (verify_jwt = **false**, como hoje) — por último, é a única que lê o interruptor | `_propostas/cancelar-escolha-reserva-2026-11-30/create-payment-intent/index.ts` (+ `_shared` de cima) | `c4e2aaa4…8c38` |

Os sha256 completos estão no e2e_log (`cartao-reserva-08-12`, passo `precisa-claude-ai`). A v18 e a v31 foram
feitas por cima exatamente do que está no ar (v17/v30): pode-se copiar o ficheiro inteiro.

Conferir depois do passo 6, ainda desligado: o próximo pedido de cartão nasce `paid`, com `reserva_cents` vazio.
Depois, com o "autorizo" do Danilo: pôr o id de utilizador dele em `cartao_reserva_piloto`, ligar
`cartao_reserva_ligado`, fazer um pedido de mercado com cartão e ver: nasce `authorized` → estafeta aceita → `paid`,
`reserva_capturada_em` preenchido; e um segundo pedido cancelado antes → `cancelled_no_charge`, nada cobrado.

## Fora do scope (reportado, não corrigido)

1. `lib/stores/order_store.dart` (zona trancada): o despacho pedido pela app (`_dispatch…`, "SERVER-TRUSTED DISPATCH
   GATE") só deixa chamar o estafeta com `payment_status == 'paid'`. Os caminhos do servidor (finalize, parceiro,
   regra dos 30 min, agendados) já não dependem dele, mas um despacho que só a app faça fica barrado num pedido
   reservado. Ver antes de abrir a todos (o ensaio com uma conta mostra se faz falta).
2. `_order_edit_guard` só deixa o parceiro editar pedidos `paid`: num pedido reservado em que a cobrança falhou por
   momentos, o parceiro só edita depois de a ronda cobrar (até 2 min). Fica assim de propósito (editar mexe em dinheiro).
3. O repo continua com `stripe-webhook/index.ts` = o ficheiro grande antigo (1003 linhas), que não é o que corre no
   ar (o ar é um carregador do núcleo partilhado). Quem publicar a partir dessa pasta faria a produção andar para trás.
4. `create-payment-intent/` e `finalize-order-from-intent/` na pasta oficial continuam versões antigas; as que valem
   estão em `_propostas/` (as pastas oficiais estão trancadas a esta sessão).

## Decisão só do Danilo

Mercados: hoje (e com a reserva) cobra-se ao aceitar o valor com folga e devolve-se a diferença depois do talão. A
Uber cobra o valor exato só no fim. Dá para fazer igual (cobrar só o valor do talão, até ao reservado, sem
devolução), mas muda o momento da cobrança que ele pediu ("quando o estafeta aceita"). Não foi feito.
