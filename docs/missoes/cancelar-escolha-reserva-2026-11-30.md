# Missão cancelar-escolha-reserva-2026-11-30 — progresso

> Porta: Claude Code na nuvem (PC do Danilo desligado). Ramo `autonomous-night-2026-04-29`.
> Autorização do Danilo: 30/11/2026 05:09 ("faz do jeito que a Uber faz, os grandes fazem, já arruma isso aí")
> e "eu autorizo" às 05:33, na Claude.ai. Vale para o fluxo de cobrança e reembolso da Stripe. Não vale para
> preços, comissões nem taxas.
> Regra da nuvem: daqui não se chama o Supabase. O que é para aplicar está em
> `docs/missoes/cancelar-escolha-reserva-2026-11-30-sql.md`, pela ordem.

## O que NÃO foi feito (dito primeiro, regra 3.9 do PADRAO_BORA)

- **Nada foi aplicado em produção daqui**: nem migrações, nem funções. Fica para a Claude.ai, pela lista do
  ficheiro `-sql.md`. Por isso nada do servidor foi provado contra a base real nem contra a Stripe real: as
  provas são em base de brincar local e Stripe simulada.
- **A reserva no cartão (B2) fica DESLIGADA.** Está escrita e testada, mas só começa a valer quando a
  Claude.ai publicar as funções e ligar o interruptor (primeiro só para uma conta, em ensaio).
- **Quatro peças ficaram como proposta, não no sítio final**, porque as pastas estão trancadas ou o
  classificador recusou: `create-payment-intent`, `finalize-order-from-intent`, `client-cancel-order` e o núcleo
  do webhook. Estão em `supabase/functions/_propostas/cancelar-escolha-reserva-2026-11-30/`.
- **Não fiz o aviso no ecrã do estafeta** para o caso de a cobrança falhar por momentos. Se falhar de vez, o
  pedido é cancelado e ele é avisado; se falhar por momentos, o admin recebe alerta à 3.ª tentativa.
- **Não mandei nada pelo Telegram**: o caminho do Telegram passa pelo Supabase, que daqui não se chama.
- **Não confirmei na documentação da Stripe** (o endereço não abre a partir desta sessão). O que usei veio de
  pesquisa: a reserva de um cartão dura 7 dias, ou 4 dias e 18 horas num cartão Visa guardado. Por isso o
  limite dos pedidos marcados ficou em 4 dias (a missão dizia 6) e é um setting. Se o MB Way aceita reserva
  não ficou confirmado; por isso a reserva só é pedida para cartão e o MB Way fica igual.

## B0 — o que cada função faz HOJE (lido na implementação, não no nome)

**admin-cancel-order (v16).** Só admin. Chama a RPC `admin_cancel_order`, que cancela o pedido. Depois lê
o que foi pago (`lerPagoDoPedido`) e devolve tudo o que foi pago em dinheiro: a parte da Stripe volta
sempre ao cartão ou MB Way (`stripe.refunds.create`), a parte paga com saldo volta ao saldo
(`wallet_credit_refund_split`, chave = id do pedido). Não aceita destino: nunca manda a parte da Stripe para
o saldo. A gorjeta volta inteira ao meio original. Avisa cliente, estafeta e parceiro e grava auditoria.
Foi por isto que o caso da Isabel só podia ir ao cartão.

**client-cancel-order (v34, pasta trancada).** O cliente cancela pelo ecrã de rastreio. Calcula a taxa pelo
estado (graça de 180 s sem estafeta = zero). Aceita `refund_target` = `card` (por defeito, meio original) ou
`wallet` (tudo no saldo). MB Way pendente é cancelado na Stripe antes. Gorjeta volta pelo mesmo caminho.

**cancel-order-with-choice (v20).** O cliente cancela pelo ecrã de detalhe. Igual na ideia: `refund_method`
= `stripe` (por defeito) ou `wallet`. Trava contra duplo toque. Manda o aviso ao cliente com o meio e o prazo
certos (MB Way na hora, cartão 5 a 10 dias úteis).

**execute-cancellation (v17).** Executa um pedido de cancelamento já aprovado pelo admin
(`cancellation_requests`), com o método que o admin escolheu: `stripe`, `wallet` ou `none`.

**auto-refund-order (v5).** Só o servidor. Quando o SISTEMA cancela um pedido pago (regra de 07/10): devolve
tudo ao meio original; a parte paga com saldo volta ao saldo. Já sabe cancelar uma reserva por cobrar
(`requires_capture`). Não se mexeu na regra.

**_shared/cobranca_stripe.ts (v3).** Lê o que o cliente pagou por fonte (Stripe, saldo), desconta o que já foi
devolvido e tira a gorjeta cobrada no mesmo pagamento. Reparte um reembolso: primeiro Stripe, o resto saldo.
Um pagamento que a Stripe ainda não cobrou conta como zero.

**_shared/gorjeta_devolver.ts.** Devolve a gorjeta inteira, uma vez só, ao meio original ou ao saldo.

**create-payment-intent (v30 em produção, pasta trancada; o repo tem a v29 na pasta oficial e a v30 em
`_propostas/stripe-duas-contas/`).** Cria o pagamento do cartão ANTES de o pedido existir: faz a cotação no
servidor, grava um rascunho (`payment_drafts`) e cria o PaymentIntent com o valor com folga
(`payment_buffer_total`) mais a gorjeta do carrinho. Cobra logo (captura automática).

**finalize-order-from-intent (v17, pasta trancada).** Chamada pelo webhook: confirma na Stripe que o
pagamento entrou (`succeeded`), cria o pedido a partir do rascunho (`create_order`, nasce `paid`), grava a
conta Stripe e o valor cobrado, e chama o estafeta se não for restaurante parceiro.

**stripe-webhook / stripe-webhook-empresa (núcleo em `_shared/stripe_webhook_core.ts`).** Em
`payment_intent.succeeded` com rascunho chama o finalize; com pedido já criado (MB Way) marca `paid` e chama
o estafeta. Em falha ou cancelamento apaga o rascunho por usar ou marca o pedido `failed`. Não conhecia o
evento de "reservado, por cobrar".

**payments-reconciler (v9).** Só observa: pagamentos cobrados sem pedido, reembolsos prometidos sem
reembolso, cobranças por gravar. Só olha para pagamentos `succeeded`.

**support-chatbot, ferramenta agent_propose_action_cancel.** Grava uma proposta de cancelamento
(`agent_propose_action`) com `{order_id, reason}`. Não tinha campo para o destino do dinheiro.

**App cliente.** Já tem a folha de escolha nos dois ecrãs (rastreio e detalhe), com o saldo primeiro. O pedido
marcado tem botão de cancelar (o botão só olha para o estado).

**admin_approve_action (SQL).** Num cancelamento não cancela nada: só valida e marca a proposta como
"despachada". Quem chama a `admin-cancel-order` é o painel, num segundo clique ("Executar dispatch"). O destino
do dinheiro entra, por isso, no painel e na `admin-cancel-order`, não nesta função (que não foi mexida — a
versão do repo está atrás da de produção).

**Gatilho _notify_on_order_cancel.** Escreve o aviso na app do cliente quando o pedido passa a cancelado. Dizia
sempre "Reembolso em curso se aplicável".

**fn_reembolso_cancelado_pelo_sistema (regra de 07/10).** Só atua em pedidos `paid` cancelados pelo sistema.
Não foi mexida.

## Porque é que a Isabel foi ao suporte em vez de cancelar na app

O botão existia. A causa mais provável está no texto do diálogo: o rastreio mostrava, a negrito, **"Taxa de
cancelamento: €1,00"** para qualquer pedido ainda sem estafeta com mais de 3 minutos (o caso de um pedido
marcado). Esse valor estava fixo no código da app; o servidor já não cobra nada nessa fase. Quem vê "€1,00" não
confirma e vai perguntar ao suporte. Não tenho como provar o que ela viu; o texto errado está provado no código
e ficou corrigido (o rastreio lê agora a taxa do servidor, como o ecrã de detalhe já fazia).

## B1 — o cliente escolhe sempre para onde vai o dinheiro (feito)

- **App cliente.** Nos dois ecrãs, o saldo é a 1.ª opção: "Saldo Bora — O valor todo, já." A 2.ª diz o meio pelo
  nome: "Devolver ao cartão — 5 a 10 dias úteis" ou "Devolver ao MB Way — Normalmente na hora". Nenhuma vem
  marcada. A taxa mostrada vem do servidor. O cartão de reembolso do detalhe deixou de dizer "5-10 dias" a quem
  pagou com MB Way.
- **Robô do suporte (v37).** A ferramenta de cancelar leva `refund_destination` (`carteira` ou `meio`) e a proposta
  fica gravada com ele; enquanto o playbook só escrever "DINHEIRO PARA: …" no motivo, lê-se de lá. As três frases
  que diziam "cartão ou MB Way, 5 a 10 dias úteis" foram corrigidas. O robô deixa de prometer minutos.
- **admin-cancel-order (v17).** `carteira` = tudo o que foi pago em dinheiro (Stripe + saldo) vai para o saldo, sem
  reembolso na Stripe, `refund_method = 'wallet'`, texto "X € já estão no teu saldo Bora". `meio` = como antes. Sem
  escolha = meio. Chamar duas vezes não devolve duas vezes (a RPC diz "já cancelado"; o crédito tem chave = id do
  pedido). Modo `previsao` para o painel.
- **Painel admin.** No diálogo de cancelar e nas aprovações do suporte: a escolha do cliente à vista, as duas
  opções, e "A Bora perde € X de taxa da Stripe se devolver ao cartão" (valor lido da Stripe). A proposta mostra
  "O cliente quer o dinheiro no saldo Bora".
- **Aviso do banco.** Diz o destino: saldo já, MB Way na hora, cartão 5 a 10 dias úteis, ou "não te foi cobrado
  nada".
- **Alerta dos 10 minutos.** De 2 em 2 minutos; avisa uma vez por proposta, pelo painel e pelo Telegram
  (`notify_admin_urgent_push`). Os minutos são um setting.

## B2 — reservar no cartão e cobrar depois (escrito e testado; desligado)

- **Como fica.** Ao pagar com cartão, o banco só reserva o valor. O pedido nasce `authorized`. A Bora cobra
  quando o pedido avança e, a partir daí, o pedido é `paid` e tudo é igual a hoje. Cancelar antes liberta a
  reserva: sem reembolso, sem taxa.
- **Quando se cobra.** Mercados e restaurantes não-parceiros: quando o estafeta aceita, como a missão pediu.
  **Restaurante parceiro: quando o restaurante aceita o pedido** (antes do estafeta). Decidi assim porque é aí
  que o restaurante começa a cozinhar e pode editar o pedido, e a edição mexe em dinheiro e precisa do pagamento
  já cobrado. É também o que a Uber Eats faz. O cliente continua a poder cancelar sem custo até o restaurante
  aceitar.
- **Valor.** Cobra-se o valor reservado inteiro (o mesmo que hoje se cobra à cabeça, com a folga dos mercados);
  o acerto da diferença e os extras ficam pelos caminhos que já existem. O código já sabe cobrar menos do que o
  reservado, mas não o usa.
- **Só cartão.** Pede-se a reserva só para o meio "cartão" (inclui Apple Pay e Google Pay). MB Way, Link e os
  outros continuam a cobrar logo.
- **Pedidos marcados.** Marcado para mais de 4 dias: cobra logo. Qualquer reserva a menos de 12 horas de caducar
  com o pedido vivo é cobrada sozinha pela ronda.
- **Cobrança falhada.** Se a reserva caiu: o pedido é cancelado pelo sistema, cliente, estafeta e loja são
  avisados, o saldo usado volta, e o admin recebe alerta urgente. Se foi só a Stripe a não responder: fica
  reservado, a ronda repete de 2 em 2 minutos e à 3.ª falha o admin é avisado.
- **Cobrança e cancelamento no mesmo instante** (raro). Se foi o sistema a cancelar, o valor cobrado é devolvido
  ao cartão sozinho. Se foi o cliente ou o admin, a devolução é da função de cancelamento (com a escolha dele) e
  aqui só sai um alerta para o admin conferir; devolver nos dois sítios podia dar o dinheiro duas vezes.
- **Gorjeta do carrinho.** Fica "pendente" enquanto o valor está só reservado e "paga" na cobrança. Num
  cancelamento antes de cobrar é cancelada, nunca devolvida de um dinheiro que não entrou (provado com o código
  de gorjetas que já existe, sem o mudar).
- **Sem alarmes falsos.** O reconciliador só olha para pagamentos cobrados; um pagamento reservado não o
  dispara. Não foi preciso mexer nele.
- **App.** O pedido reservado conta como pago em toda a app (as verificações de "pago" que existem continuam a
  funcionar) e o cliente vê "Valor reservado no teu cartão…" e "Cartão (reservado)". No painel: "Reservado no
  cartão (ainda não cobrado)", com os botões "Cobrar agora" e "Liberar reserva".
- **Ensaio.** O setting `cartao_reserva_piloto` deixa ligar só para uma conta antes de abrir a todos.

## Provas

- 59 testes do servidor com a Stripe simulada (`deno test`): reservar, cobrar, cobrar duas vezes, libertar,
  libertar duas vezes, corridas entre cobrança e cancelamento, cobrança falhada (o pedido é cancelado e o
  estafeta avisado), a ronda, gorjeta, ensaio, destino no robô. Nenhum pagamento real.
- 9 provas SQL numa base de brincar local, com as três migrações aplicadas duas vezes
  (`supabase/tests/cancelar-escolha-reserva-2026-11-30/provar.sh`).
- Testes da app: `test/cancelar_escolha_reserva_test.dart` (novo) e os dois testes de textos atualizados.
- Juiz: `anti_trapaca.py` limpo; `zonas_diff.py` sem zonas protegidas no envio; `flutter analyze` sem erros.

## Envio e publicação

- Enviado para `autonomous-night-2026-04-29` no commit `2fe036d` (30/11/2026, 06:33 UTC). Antes de enviar, a
  cópia local foi atualizada para o ramo do servidor (estava 96 envios atrás); só o ficheiro `docs/TRANCAS.md`
  teve conflito.
- Não foi aberto pedido de revisão: o envio foi direto para o ramo de produção, como a missão mandou, e esse
  ramo é a própria base dos pedidos de revisão deste repositório.
- Corridas do CI deste commit: web (n.º 319) verde; teste visual olho-golden (n.º 457) verde; Android (n.º 626)
  verde às 07:13 UTC, publicado na Play Store com o versionCode 768; iPhone (n.º 454) a compilar desde as 06:58
  UTC (estas corridas demoram entre 1 h 30 e 2 h 50): ver o estado final no relatório da sessão.
- O endereço público da web (`app.boraguarda.com`) não abre a partir da sessão da nuvem (a rede da sessão não
  o permite). A corrida da web acabou verde, mas **a página no ar não foi conferida por mim**; fica para a
  Claude.ai conferir nas 3.
- Registado no Córtex (`hermes-reporte`, ref-f8d3d2, por rever).

## B3 — o que não se mexeu

Preços, comissões, `cancel_fee_before_dispatch_cents` (continua 0), taxas. Não há taxa nenhuma para quem pede o
dinheiro de volta ao cartão. Uma regra que só reporto: com a taxa "antes do estafeta" a zero, um cliente que
cancela depois de o restaurante parceiro aceitar e começar a cozinhar não paga nada, e nessa altura o cartão já
foi cobrado, por isso a Bora devolve o valor e fica sem a taxa da Stripe. Se quiserem uma taxa nessa fase, é
decisão do Danilo.

## Outros erros encontrados pelo caminho (reportados, não corrigidos, salvo indicação)

1. **O repositório não é igual à produção em várias funções de dinheiro.** `create-payment-intent` e
   `finalize-order-from-intent` na pasta oficial são versões antigas (as novas só existem em `_propostas/`);
   `stripe-webhook/index.ts` é o ficheiro grande antigo. Faltam no repo as migrações de `wallet_credit_refund_full`,
   das colunas `orders.stripe_charge_cents` e `orders.scheduled_for`, e de `support_pending_actions.dispatch_target`
   / estado `dispatched`. Quem publicar a partir do repo sem comparar pode fazer a produção andar para trás.
2. **Aprovar um cancelamento do suporte são dois cliques em dois momentos** ("Aprovar e executar" e depois
   "Executar dispatch"). Entre um e outro o pedido continua vivo. Ajuda a explicar a hora de espera da Isabel.
3. **`admin_finalize_action` no repo só aceita propostas em `pending`**, mas as despachadas estão em `dispatched`.
   Se a produção for igual ao repo, fechar a proposta falha. Não confirmado (ver ponto 1).
4. **`client-cancel-order` avisa o admin de um reembolso falhado com um formato que a `notify-admin-urgent` não
   aceita** (`kind: 'cancel_refund_failed'`, sem título nem texto). O mais provável é a função responder 400 e o
   alerta não chegar. Não testado.
5. **`wallet_credit_refund_full` não tem chave contra repetição** (é a usada na graça dos 3 minutos). Uma repetição
   de rede podia creditar duas vezes.
6. **`auto-refund-order`, no ramo de uma reserva por cobrar, grava como reembolsado o valor reservado**, que o
   limite do banco (`_enforce_refund_cap`) recusa porque nada foi cobrado. Hoje nunca acontece (o gatilho do
   sistema só a chama para pedidos `paid`); fica o aviso para não se ligar esse caminho sem o corrigir.
7. **Cancelamento em lote no painel** (`admin_orders_screen`) continua sem escolha de destino: vai ao meio original.
8. **O parceiro não consegue editar um pedido só reservado antes de o aceitar** (`_order_edit_guard` pede
   pagamento confirmado). Depois de aceitar já consegue. É uma limitação conhecida da reserva.
9. **A cópia do repositório nesta sessão da nuvem estava 96 envios atrás do servidor.** Atualizei antes de enviar.
   Vale a pena a Claude.ai lançar as sessões da nuvem já com o ramo atualizado.
10. Corrigidos, por serem o mesmo erro dito à cliente: a taxa fixa de €1,00 no rastreio, "5-10 dias" para MB Way no
    cartão de reembolso do detalhe, e as três frases do robô.
