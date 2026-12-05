# ISTO MEXE EM PAGAMENTO/DINHEIRO

Missão `nota-90-2026-12-05`, bloco B14 (presente e cartão-presente).
Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o dinheiro aí",
só com os valores do bloco. **Nada foi aplicado em produção.** Está tudo em ficheiros:
quem aplica é o dono.

Só a parte B (cartão-presente) mexe em dinheiro. A parte A (enviar um pedido como
presente) não muda preço, taxa, comissão nem ganho: grava nome, telemóvel e mensagem
numa tabela à parte, depois de o pedido já existir.

## 1. Lista fechada do que mexe em dinheiro

| # | O quê | Quem paga / recebe | Quanto | Quando | Por onde |
|---|-------|--------------------|--------|--------|----------|
| 1 | Compra do cartão | O comprador paga à Bora (Stripe, cartão ou MB WAY) | O valor do cartão: 10, 20, 50 € ou livre entre 5 € e 150 €. Sem taxa por cima | Ao comprar | Edge nova `cartao-presente-pagamento` (cria o pagamento na Stripe com a chave única `giftcard-<id do cartão>`) |
| 2 | Resgate do cartão | Quem resgata recebe saldo livre na Carteira Bora | Exatamente o valor do cartão, uma vez | Quando abre o link com sessão e carrega em "Juntar à minha Carteira" | `cartao_presente_resgatar` → função oficial `wallet_credit_generic(..., 'gift_card', ..., 'gift_card:<id>')` |
| 3 | Mudança na função oficial da Carteira | Ninguém recebe nada por isto | 0 € | Ao aplicar a PROPOSTA | `wallet_credit_generic` ganha o tipo `gift_card` e um 6.º parâmetro opcional (chave única). `wallet_transactions_kind_check` ganha `gift_card` |
| 4 | Devolução de um cartão por usar | O comprador recebe de volta | O valor do cartão | Só quando o dono devolve **à mão na Stripe** | O painel só pede ("Anular e pedir devolução") e fecha ("Fechar como devolvido", com a referência `re_…`). Nenhuma função deste bloco chama a devolução na Stripe |

Mais nada mexe em dinheiro. Não há comissão, cashback, tokens, ganho de estafeta nem
repasse a loja neste bloco. `post_order_to_ledger`, `apply_order_financial_split`,
`ledger_entries`, `bora_tokens`, `payouts`, `stripe-webhook`, `create-payment-intent`,
`create-mbway-payment-intent`, `refund` e `pricing_service.dart` não foram tocados.

Custo que fica com a Bora: a comissão da Stripe em cada compra não é passada ao
comprador (quem recebe fica com o valor inteiro). Não confirmei o preçário da conta;
pelo preçário público europeu (1,5 % + 0,25 € por cartão) um cartão de 5 € custa cerca
de 0,33 € e um de 50 € cerca de 1 €.

## 2. Porque é que a função oficial não servia tal como está

`wallet_credit_generic`, lida em produção a 05/12/2026: (1) só aceita os tipos
`cashback`, `referral` e `admin_grant`; (2) não deixa passar a chave única da linha.
Um cartão resgatado é dinheiro que um cliente já pagou, não é oferta nem cashback, e o
contabilista tem de o ver à parte; e sem chave única não há segunda tranca contra
creditar duas vezes. A mudança proposta é a mínima: o corpo é o de produção, mais o
tipo `gift_card` (que exige chave) e a chave opcional. Sem chave, tudo fica como antes.
Ninguém chama hoje esta função (procurei nas funções da base, nas Edge e na app), por
isso a troca de assinatura não parte nenhum caminho.

A PROPOSTA não escreve direto em `client_wallets`, `wallet_transactions`,
`bora_tokens` nem `ledger_entries`. As únicas escritas na Carteira estão dentro do
corpo da própria função oficial (há um teste que o confere).

## 3. Tetos (todos configuráveis no painel, em Clientes > Presentes e cartões-presente > Configurar)

| Definição | Valor | O que trava |
|-----------|-------|-------------|
| `feature_cartao_presente` | `false` | Desligado: não se compra, não se vê, não se resgata |
| `cartao_presente_min_cents` / `_max_cents` | 500 / 15000 | Valor de um cartão: 5 € a 150 € |
| `cartao_presente_compras_dia` | 3 | Cartões que uma conta compra em 24 h |
| `cartao_presente_teto_dia_cents` | 50000 | Vendas de TODAS as contas em 24 h: 500 € |
| `cartao_presente_tentativas_hora` | 5 | Códigos errados por conta numa hora |
| `cartao_presente_validade_meses` | 24 | Prazo para resgatar |
| `cartao_presente_resgate_proprio` | `true` | Quem comprou pode resgatar o próprio cartão |

A conta de visitante (`guest@bora.com`) não compra nem resgata.

## 4. Pior caso em euros por dia

- **Crédito criado sem pagamento por trás: 0 €.** Um cartão só fica `pago` depois de a
  Edge ler na Stripe que o pagamento está `succeeded`, que é o deste cartão e que o
  valor recebido é o valor do cartão. Só um cartão `pago` se resgata, uma vez.
- **Venda máxima num dia: 500 €** (teto global), 450 € por conta (3 cartões de 150 €).
- **O que a Bora pode perder de verdade:** compras com cartão roubado que são
  resgatadas e gastas antes de o banco contestar. No pior dia: até 500 € de
  contestações, mais a taxa de contestação da Stripe por cada uma, mais a comissão da
  Stripe das vendas (ordem dos 30 € se fossem 100 cartões de 5 €). Baixar o teto do dia
  baixa este número na mesma proporção.
- Resgates num dia podem somar mais de 500 € se forem de cartões vendidos em dias
  diferentes. Cada um tem um pagamento recebido por trás.

## 5. As três maneiras mais prováveis de pagar a mais ou duas vezes, e como cada uma fica fechada

**a) O mesmo cartão resgatado duas vezes** (dois toques, duas contas ao mesmo tempo, ou
a app a repetir o pedido sem rede).
Três trancas: (1) `cartao_presente_resgatar` lê o cartão com `for update` e muda
`pago` → `resgatado` na mesma transação em que credita; o segundo pedido espera e já
encontra `resgatado`; (2) a linha da Carteira leva a chave `gift_card:<id>`, que é
UNIQUE em `wallet_transactions`: uma segunda linha rebenta e desfaz a transação
inteira; (3) se a Carteira responder "já creditado" com o cartão ainda por resgatar,
não se credita e abre-se um aviso crítico no painel.
Prova escrita: `prova_b14.sql` (segundo resgate recusado, contas finais batem ao
cêntimo) e a corrida de `correr_prova.sh` (12 resgates ao mesmo tempo de 3 contas →
1 aceite). **Não foi corrida** (ver ponto 7).

**b) Cartão dado como pago sem o dinheiro ter entrado** (pagamento cancelado, de outro
cartão, ou de outro valor).
A app nunca diz "está pago". A Edge `cartao-presente-confirmar` vai buscar o pagamento
à Stripe pelo id guardado na linha e só segue se `status = succeeded`, se
`metadata.cartao_presente_id` for o deste cartão, a moeda for euro e o valor for o do
cartão. `cartao_presente_marcar_pago` volta a conferir o id do pagamento e o valor
recebido; se não bater, não marca e abre aviso crítico (um por cartão por dia). As
funções `cartao_presente_criar`, `_ligar_pagamento`, `_marcar_pago` e
`_marcar_cancelado` só se chamam com `service_role`: uma sessão de cliente não lhes
chega. O valor do pagamento é o que o servidor validou, não o que a app mandou.

**c) Devolver o dinheiro e o cartão ser resgatado na mesma** (pagar duas vezes: à
pessoa que comprou e à que resgatou).
"Anular e pedir devolução" marca o pedido na linha e, a partir daí, o resgate é
recusado com `em_revisao`. Só um cartão `pago` (nunca um `resgatado`) pode ter
devolução pedida. Só depois é que o dono devolve na Stripe e fecha no painel com a
referência `re_…` (estado `reembolsado`, que nunca mais se resgata). Um cartão
cancelado só fica `cancelado` depois de a Stripe confirmar o cancelamento; se a Stripe
disser "pago" num cartão cancelado, não se reativa sozinho: vai para revisão.

### O que NÃO fica fechado (dito às claras)

1. **Devolução feita direto na Stripe, sem passar pelo painel**, ou **contestação do
   banco** num cartão ainda por resgatar: o cartão continua `pago` e pode ser
   resgatado. O `stripe-webhook` é zona protegida e não foi tocado, por isso o sistema
   não fica a saber sozinho. Regra de operação: devolver um cartão-presente começa
   SEMPRE no painel. Fechar isto de vez pede uma mudança no `stripe-webhook` (ordem do
   dono).
2. **Cartão resgatado e depois contestado no banco:** o saldo já está na Carteira de
   alguém (ou já foi gasto). É o risco do ponto 4; os tetos limitam-no, não o anulam.
3. **Teto do dia ocupado por cartões por pagar:** os cartões `por_pagar` contam para os
   500 € até serem cancelados (ao fim de 1 hora sem pagamento, ou 24 horas com
   pagamento por concluir). Duas contas mal-intencionadas conseguem parar a venda por
   um dia. Não se perde dinheiro; perde-se venda.
4. **`stripe-webhook` e o reconciliador veem estes pagamentos como "sem etiqueta"**:
   cada venda gera um aviso `pagamento_sem_etiqueta` no painel. É ruído, não é erro.
   Ensinar o webhook a reconhecer `kind = gift_card` é decisão do dono.

## 6. Como se reverte, passo a passo

1. **Parar já, sem migração:** no painel, desligar "Cartão-presente", ou
   `select public.admin_update_setting('feature_cartao_presente', 'false'::jsonb);`
   A partir daí não se vende, não se vê e não se resgata.
2. **Cartões já pagos e por resgatar:** são dinheiro de clientes. No painel, um a um:
   "Anular e pedir devolução" → devolver na Stripe → "Fechar como devolvido" com a
   referência. Ou voltar a ligar e deixar resgatar.
3. **Cartões já resgatados:** o saldo está na Carteira de quem resgatou. As linhas
   `gift_card` de `wallet_transactions` não se apagam (o livro é só de acrescentar).
   Tirar saldo a alguém é decisão do dono, caso a caso, fora deste bloco.
4. **Parar os crons:** `select cron.unschedule('cartao-presente-expirar');`
   `select cron.unschedule('cartao-presente-confirmar-pendentes');`
   `select cron.unschedule('presentes-rgpd-limpeza');`
5. **Tirar o esquema** (só sem cartões pagos por resgatar): a lista de `drop` está no
   cabeçalho da PROPOSTA, secção "COMO SE REVERTE".
6. **Repor a função antiga da Carteira** (só se não houver nenhuma linha `gift_card`):
   `drop function if exists public.wallet_credit_generic(uuid, integer, text, text, text, text);`
   e recriar a de 5 parâmetros a partir de `supabase/migrations/20260430120000_client_wallets.sql`.
7. **Edge functions:** apagar `cartao-presente-pagamento` e `cartao-presente-confirmar`.
8. **App:** com o interruptor desligado, a entrada "Cartão-presente" do Perfil não
   aparece. Não é preciso versão nova.

## 7. Provas: o que existe e o que NÃO foi corrido

- Testes da app: `test/nota90_b14_presente_cartao_test.dart` (verdes).
- Prova SQL local escrita em `docs/propostas/nota-90-2026-12-05/b14/` (`00_base_local.sql`,
  `prova_b14.sql`, `prova_b14_corrida_antes.sql`, `prova_b14_corrida_depois.sql`,
  `correr_prova.sh`). **NÃO FOI CORRIDA:** a Trava do repo recusou o comando (DDL sobre
  a família `wallet_*` em contexto psql). Não contornei. Quer dizer que o SQL da
  PROPOSTA **nunca correu em base nenhuma**: pode ter erros que só aparecem ao correr.
  Correr `bash docs/propostas/nota-90-2026-12-05/b14/correr_prova.sh` antes de aplicar.
- Prova em rollback para produção: bloco comentado no fim da PROPOSTA (acaba sempre em
  exceção, não deixa nada escrito).
- As duas Edge functions não foram publicadas nem testadas contra a Stripe.
- Falta a prova real: comprar um cartão de 5 € e resgatá-lo noutra conta, antes de
  ligar o interruptor.

## 8. Ordem para pôr no ar

1. Correr `correr_prova.sh` (tem de acabar em `B14: PROVA SQL COMPLETA` e
   `resgates aceites em 12 ao mesmo tempo: 1`).
2. Aplicar a PROPOSTA. 3. Publicar as duas Edge. 4. Publicar `web/presente.html`.
5. Prova real com 1 cartão de 5 €. 6. Só então ligar os interruptores.
