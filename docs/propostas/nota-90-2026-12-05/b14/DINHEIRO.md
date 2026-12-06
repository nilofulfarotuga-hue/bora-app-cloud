# ISTO MEXE EM PAGAMENTO/DINHEIRO

Missão `nota-90-2026-12-05`, bloco B14 (presente e cartão-presente).
Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o dinheiro aí",
só com os valores do bloco. **Nada foi aplicado em produção.** Está tudo em ficheiros:
quem aplica é o dono.

Só a parte B (cartão-presente) mexe em dinheiro. A parte A (enviar um pedido como
presente) não muda preço, taxa, comissão nem ganho: grava nome, telemóvel e mensagem
numa tabela à parte, depois de o pedido já existir.


## ATUALIZAÇÃO 06/12/2026 21:15 — versão sem apagar nada (vale por cima do resto deste ficheiro)

A ronda das 20:25 não aplicou a versão de 05/12: o Supabase pediu confirmação humana por causa
do DROP da `wallet_credit_generic` de 5 parâmetros (e2e_log 24304). A PROPOSTA de 05/12 ficou
marcada "SUBSTITUÍDA, NÃO APLICAR". Aplicar as 4 partes de
`docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/PARTES.md`, pela ordem e com os md5 de lá.

O que muda no dinheiro (lista fechada, só isto):

| # | O quê | Antes (05/12) | Agora (06/12) |
|---|-------|---------------|---------------|
| 2 | Resgate do cartão | `wallet_credit_generic(..., 'gift_card', ..., 'gift_card:<id>')` | Função NOVA `wallet_credit_gift_card(uid, valor, motivo, 'gift_card:<id>')`. Mesmo valor (o do cartão), uma vez, mesmo saldo livre |
| 3 | Mudança na função oficial da Carteira | `wallet_credit_generic` trocada por uma de 6 parâmetros; restrição dos tipos ganhava `gift_card` | **Nenhuma.** `wallet_credit_generic` e `wallet_transactions_kind_check` ficam como em produção |

- A linha do cartão na Carteira leva o tipo `adjustment` (um dos 13 que a restrição de hoje já
  aceita) e a chave única `gift_card:<id>` em `idempotency_key`. **Para o contabilista: cartão
  resgatado = linha com `idempotency_key` a começar por `gift_card:`** (não pelo tipo).
- Trancas contra creditar duas vezes, iguais às de antes: (1) estado do cartão trancado na mesma
  transação; (2) a função nova não escreve se a chave já existir e, se duas chamadas baterem ao
  mesmo tempo, a segunda apanha o `unique_violation` e devolve "já creditado" (provado: 8 ao
  mesmo tempo → 1 creditou, 7 "já creditado", 0 erros); (3) `idempotency_key` é UNIQUE.
- A função nova só a chama o servidor (`service_role`; as funções do bloco chamam-na como dono);
  fechada a `anon` e `authenticated`.
- Na app, o histórico da Carteira mostra estas linhas pelo nome do tipo: `adjustment` aparece
  como "Ajuste manual" (o texto "Cartão-presente" da app era para o tipo `gift_card`, que deixa
  de ser usado). O motivo da linha diz "Cartão-presente Bora ····XXXX". Mudar o rótulo na app é
  decisão à parte (não foi tocado aqui).
- O alarme falso do vigia (ponto 5 dos riscos) passa a ser com o tipo `adjustment`: dois
  cartões do mesmo valor resgatados seguidos podem dar "crédito em duplicado". Cada linha tem a
  sua chave `gift_card:<id>`; o vigia não foi tocado.
- Reverter: `b14-b15-sem-drop/REVERTER_b14.sql` (já não há função da carteira a repor). Prova em
  rollback: `b14-b15-sem-drop/PROVA_EM_ROLLBACK_b14.sql` (dá `RESULT TUDO CERTO`).
- Provas locais: `b14-b15-sem-drop/saida_prova_b14.txt` (256 OK).

O resto deste ficheiro (valores, tetos, riscos, Stripe) continua a valer. Onde fala de
`wallet_credit_generic` de 6 parâmetros, do tipo `gift_card` ou do `reverter_b14.sql`, vale o
que está nesta secção.

## 1. Lista fechada do que mexe em dinheiro

| # | O quê | Quem paga / recebe | Quanto | Quando | Por onde |
|---|-------|--------------------|--------|--------|----------|
| 1 | Compra do cartão | O comprador paga à Bora (Stripe, cartão ou MB WAY) | O valor do cartão: 10, 20, 50 € ou livre entre 5 € e 150 €. Sem taxa por cima | Ao comprar | Edge nova `cartao-presente-pagamento` (cria o pagamento na Stripe com a chave única `giftcard-<id do cartão>`) |
| 2 | Resgate do cartão | Quem resgata recebe saldo livre na Carteira Bora | Exatamente o valor do cartão, uma vez | Quando abre o link com sessão e carrega em "Juntar à minha Carteira" | `cartao_presente_resgatar` → função oficial `wallet_credit_generic(..., 'gift_card', ..., 'gift_card:<id>')` |
| 3 | Mudança na função oficial da Carteira | Ninguém recebe nada por isto | 0 € | Ao aplicar a PROPOSTA | `wallet_credit_generic` ganha o tipo `gift_card` e um 6.º parâmetro opcional (chave única). `wallet_transactions_kind_check` ganha `gift_card` |
| 4 | Devolução de um cartão por usar | O comprador recebe de volta | O valor do cartão | Só quando o dono devolve **à mão na Stripe** | O painel só pede ("Anular e pedir devolução") e fecha ("Fechar como devolvido", com a referência `re_…`, ou `dp_…` numa contestação). Nenhuma função deste bloco chama a devolução na Stripe |
| 5 | Ronda das devoluções feitas na Stripe (06/12) | Ninguém recebe nada por isto | 0 € | De hora a hora | A Edge `cartao-presente-confirmar` (modo `devolucoes`) só LÊ a Stripe; `cartao_presente_stripe_devolvido` só TRAVA o cartão e avisa. Não credita, não debita, não devolve |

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

A conta de visitante (`guest@bora.com`) não compra nem resgata. As contas de
demonstração (as das lojas de apps e de testes; a função oficial `is_demo_user`, 22
contas em produção a 05/12/2026) também não: o servidor recusa com `conta_demonstracao`
antes de criar o cartão ou de tocar na Carteira. (Acrescentado na revisão de dinheiro:
a versão inicial só recusava a conta de visitante. O extrato do dono não conta as
contas de demonstração, por isso um cartão pago por uma delas ficava fora das contas.)

Não há teto próprio para os resgates de um dia: o que se resgata está limitado pelo
que se vendeu (500 €/dia), e cada resgate tem um pagamento recebido por trás.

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
Prova corrida na base local (ver ponto 7): `prova_b14.sql` (segundo resgate recusado,
contas finais batem ao cêntimo), 12 resgates do mesmo cartão ao mesmo tempo de 3
contas → 1 aceite e UMA linha na Carteira, e 8 créditos com a mesma chave ao mesmo
tempo → 1 creditou, os outros 7 foram recusados pela própria base (a chave UNIQUE).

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

**d) Devolução feita direto na Stripe, ou contestação do banco** (correção de 06/12,
sem tocar no `stripe-webhook`). Um cron de hora a hora chama a Edge
`cartao-presente-confirmar` em modo `devolucoes`, que lê na Stripe o pagamento de cada
cartão pago, resgatado ou expirado dos últimos 180 dias (`latest_charge`:
`amount_refunded` e `disputed`) e chama `cartao_presente_stripe_devolvido`. Um cartão
por resgatar fica TRAVADO (pedido de devolução aberto: o resgate dá `em_revisao`,
"Destravar" é recusado com `devolvido_na_stripe`) e o painel recebe UM aviso crítico; o
dono fecha com `re_…` (ou `dp_…` numa contestação). Um cartão já resgatado só abre
aviso crítico: a carteira não mexe.

### O que NÃO fica fechado (dito às claras)

1. **Janela de até 1 hora** entre a devolução/contestação feita direto na Stripe e a
   ronda dar por ela: nesse intervalo o cartão ainda se resgata. Regra de operação que
   continua: devolver um cartão-presente começa SEMPRE no painel ("Anular e pedir
   devolução" trava na hora). Fechar a janela de vez pede uma mudança no
   `stripe-webhook` (zona protegida, ordem do dono). A ronda lê 50 cartões por hora,
   os menos vistos primeiro: com mais de 50 cartões vivos, a volta inteira demora mais
   de 1 hora.
2. **Cartão resgatado e depois contestado no banco:** o saldo já está na Carteira de
   alguém (ou já foi gasto). É o risco do ponto 4; os tetos limitam-no, não o anulam.
3. **Teto do dia ocupado por cartões por pagar:** os cartões `por_pagar` contam para os
   500 € até serem cancelados (ao fim de 1 hora sem pagamento, ou 24 horas com
   pagamento por concluir). Duas contas mal-intencionadas conseguem parar a venda por
   um dia. Não se perde dinheiro; perde-se venda.
4. **`stripe-webhook` e o reconciliador veem estes pagamentos como "sem etiqueta"**:
   cada venda gera um aviso `pagamento_sem_etiqueta` no painel. É ruído, não é erro.
   Ensinar o webhook a reconhecer `kind = gift_card` é decisão do dono.
5. **Alarme falso do vigia do dinheiro** (encontrado na revisão): `vigia_dinheiro_diario`
   → `vigia_duplicado_carteira` dá alerta CRÍTICO "crédito em duplicado" quando a mesma
   conta tem duas linhas da Carteira do mesmo tipo e do mesmo valor, sem pedido, em
   menos de 10 minutos. Quem resgatar dois cartões-presente do mesmo valor seguidos
   (dois de 20 € recebidos no Natal) dispara esse alerta, sem haver duplicado nenhum
   (cada linha tem a sua chave `gift_card:<id>`). O vigia fica fora deste bloco e não
   foi tocado. Correção sugerida, por ordem do dono: o vigia agrupar também por
   `idempotency_key`, ou deixar de fora o tipo `gift_card`.
6. **"Destravar (não devolver)" depois de já ter devolvido na Stripe**: desde 06/12, a
   partir do momento em que a ronda viu a devolução, "Destravar" é recusado e o botão
   desaparece da ficha. Fica a janela de até 1 hora do ponto 1: se o dono devolver na
   Stripe e carregar em "Destravar" antes da ronda passar, o cartão volta a poder ser
   resgatado. Regra de operação: depois de devolver na Stripe, o único botão é "Fechar
   como devolvido".
9. **Cartão resgatado e depois devolvido/contestado:** a ronda avisa (crítico), mas não
   tira o saldo a ninguém. Tirar saldo é decisão do dono, caso a caso.
10. **Devolução parcial** (por exemplo 1 € de um cartão de 50 €): trava o cartão inteiro
    (fica por decidir no painel). Escolha conservadora: nunca se paga a mais.
7. **O painel não trava valores absurdos na configuração**: quem é admin pode pôr o
   mínimo, o máximo ou o teto do dia em qualquer número. Mudar estes números é mexer em
   dinheiro e pede o "autorizo" do dono; os valores autorizados são os da tabela do
   ponto 3.
8. **O aviso crítico "a Carteira já tinha esta chave"** (tranca 3 do ponto 5a) repete-se
   a cada tentativa de resgate desse cartão: não está limitado a um por dia. É ruído no
   painel, não é dinheiro.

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
4. **Tirar o esquema:** correr `docs/propostas/nota-90-2026-12-05/b14/reverter_b14.sql`,
   de uma vez. Esse ficheiro:
   - **recusa correr** enquanto houver cartões `pago` por resgatar (diz quantos e quanto
     dinheiro de clientes é);
   - desliga os dois interruptores e pára os 4 crons;
   - apaga as 36 funções do bloco (as 25 que se chamam e as 11 auxiliares) e as 3
     tabelas, pela ordem certa (`_cartao_presente_recusa` sai antes da tabela
     `cartoes_presente`, senão o `drop` da tabela falha);
   - **a Carteira:** havendo linhas `gift_card`, não mexe em nada (fica a função de 6
     parâmetros e o tipo `gift_card`; o livro é só de acrescentar). Não havendo
     nenhuma, repõe `wallet_credit_generic` de 5 parâmetros (cópia do que estava em
     produção a 05/12/2026), com as permissões de produção (só `postgres` e
     `service_role`), e tira `gift_card` da lista de tipos.
   Provado na base local: aplicar, reverter e comparar com a fotografia de antes
   (funções, permissões, tabelas, regras e políticas iguais); reverter duas vezes não
   rebenta; reverter com dinheiro já creditado deixa as linhas da Carteira intactas.
5. **NUNCA recriar a função antiga a partir de**
   `supabase/migrations/20260430120000_client_wallets.sql`. Esse ficheiro acaba em
   `GRANT EXECUTE ... TO authenticated, service_role`: qualquer conta com sessão
   passava a poder creditar a própria Carteira, sem teto. (A versão inicial deste
   documento mandava fazer isso; foi corrigido na revisão de dinheiro.)
6. **Edge functions:** apagar `cartao-presente-pagamento` e `cartao-presente-confirmar`.
   (Só desligar a ronda das devoluções, sem reverter nada:
   `select cron.unschedule('cartao-presente-devolucoes-stripe');`. Os cartões já
   travados continuam travados; fecham-se no painel.)
7. **App:** com o interruptor desligado, a entrada "Cartão-presente" do Perfil não
   aparece. Não é preciso versão nova.

## 7. Provas: o que foi corrido e o que NÃO foi

- Testes da app: `test/nota90_b14_presente_cartao_test.dart` (verdes).
- **Prova SQL local: CORRIDA na revisão de dinheiro** (Postgres local descartável,
  base `prova_b14`; nunca a produção). Comando:
  `bash docs/propostas/nota-90-2026-12-05/b14/correr_prova.sh`. A saída inteira está em
  `saida_prova.txt`, nesta pasta: 206 linhas `OK`, nenhuma falha, acaba em
  `B14: TUDO CORRIDO ATE AO FIM`.
  A primeira vez que correu, a prova do implementador parou a meio (uma verificação
  lia o registo de ações do painel com a sessão de um cliente, que não o pode ler); foi
  corrigida a verificação, não a PROPOSTA. O implementador não a tinha corrido: a Trava
  do repo recusou-lhe o comando.
  O que a prova faz, por ordem:
  1. reversão: fotografia do esquema, PROPOSTA, `reverter_b14.sql` (recusa com um
     cartão pago; depois deixa tudo igual à fotografia), reverter outra vez;
  2. PROPOSTA duas vezes seguidas (pode-se repetir sem estragar);
  3. `prova_b14.sql`: as verificações do implementador (presente, compra, pagamento,
     resgate, prazo, devoluções, painel, permissões, contas finais);
  4. `prova_b14_revisor.sql`, acrescentado na revisão: conta de demonstração não compra
     nem resgata; 5,00 € e 150,00 € exatos aceites, 4,99 €, 150,01 €, zero, negativo e
     vazio recusados; teto do dia ao cêntimo (1 cêntimo acima recusa, igual aceita, o
     por pagar conta, o cancelado liberta, 23h59 conta e 24h01 já não, teto a zero e
     negativo fecham a venda); limite por conta (o 4.º do dia recusa; definição ilegível
     volta a 3); prazo (no minuto em que acaba já não resgata); cartão fora do prazo com
     devolução pedida continua a poder ser fechado no painel; a Carteira já ter a chave
     do cartão → não credita e avisa;
  5. o bloco de prova em rollback do fim da PROPOSTA, tal como lá está: dá
     `RESULT TUDO CERTO` e não deixa nada escrito;
  6. corridas com ligações a sério ao mesmo tempo (portão de partida, para arrancarem
     todas no mesmo instante): 12 resgates do mesmo cartão → 1 aceite; 8 compras da
     mesma conta com limite 3 → 3 aceites; 10 contas a comprar com espaço para um só no
     teto → 1 aceite e a soma do dia igual ao teto ao cêntimo; em 6 cartões, resgate e
     pedido de devolução ao mesmo tempo → em cada cartão ganha um só, nunca os dois; 8
     créditos com a mesma chave → 1 linha;
  7. contas finais: nenhuma chave repetida, o saldo de todas as carteiras igual à soma
     do seu histórico, linhas `gift_card` = cartões resgatados;
  8. reversão com dinheiro já creditado: as linhas da Carteira ficam intactas.
  A base local traz cópias fiéis das funções e dos gatilhos da Carteira de produção
  (`00_base_local.sql`); não é a produção. O que só a produção tem (o cron, o cofre das
  chaves, a chamada à Edge) não foi exercitado.
- Prova em rollback para produção: bloco comentado no fim da PROPOSTA (acaba sempre em
  exceção, não deixa nada escrito). Corrida na base local (passo 5 de cima); em
  produção quem a corre é o dono, trocando os dois ids por contas reais que não sejam
  de demonstração.
- **Não corrido:** as duas Edge functions não foram compiladas, publicadas nem testadas
  contra a Stripe (foram lidas à mão, linha a linha).
- **Falta a prova real:** comprar um cartão de 5 € e resgatá-lo noutra conta, antes de
  ligar o interruptor.

## 7b. Correções de 06/12/2026 (ramo `ai/2026-12-06-nota-90-b14-correcoes`)

Estado de partida (e2e_log 23473 e 23740): o revisor de dinheiro aprovou "com
correções". As correções dele de 05/12 (contas de demonstração fora, reversão segura
sem abrir a função da Carteira a quem tem sessão, prova corrida com 206 `OK`) já
estavam no ramo e estão nas secções de cima. O que ainda estava por fazer, e o que se
fez:

| # | Estava por fazer | O que se fez (ficheiro:linha) | Prova |
|---|------------------|-------------------------------|-------|
| 1 | Devolução feita direto na Stripe (ou contestação) não travava o cartão; fechar pedia mexer no `stripe-webhook` | Sem tocar no webhook. PROPOSTA: colunas `stripe_devolvido_*` (`PROPOSTA…sql:776`), `cartao_presente_stripe_devolvido` só para `service_role` (`:1746`, permissões `:1830-1831`), resgate recusa (`:1130`), cron de hora a hora `cartao_presente_cron_devolucoes` (`:1835`, agendado `:1882`). Edge `cartao-presente-confirmar/index.ts:122` (`verDevolucao`, só lê `latest_charge`), `:134` (`rondaDevolucoes`), `:187` (modo `devolucoes`). Reverter: `reverter_b14.sql` apaga as 2 funções e o cron | `prova_b14_correcoes_2026_12_06.sql`, S1 a S11 (36 `OK`): trava, aviso único, carteira intacta, cron de expirar não mexe, parcial, pagamento errado, nada devolvido, caminho normal sem aviso, contestação depois de resgatado, estados e motivos, permissões (cliente, anónimo e admin recebem 42501) |
| 2 | "Destravar" depois de devolver na Stripe pagava duas vezes | `admin_cartao_presente_cancelar_reembolso` recusa com `devolvido_na_stripe` (`PROPOSTA…sql:1673`); a ficha do painel esconde o botão e avisa (`admin_cartoes_presente_screen.dart:510`, `:615`, `:484`) | S2; testes "devolvido direto na Stripe: a ficha avisa e NÃO deixa destravar" e "contestação depois de resgatado" |
| 3 | Uma contestação perdida não se conseguia fechar (só aceitava `re_…`) | `admin_cartao_presente_fechar_reembolso` aceita `dp_…` só quando a ronda viu contestação (`PROPOSTA…sql:1707`) | S9 |
| 4 | Painel sem forma de achar os cartões devolvidos na Stripe | Filtro "Devolvido na Stripe" (`admin_cartoes_presente_screen.dart:335`, `PROPOSTA…sql:1540`); ficha mostra quanto, porquê e quando | S11; teste de widget |
| 5 | `cartao_presente_resgate_proprio` nasce true (decisão do dono): confirmar e testar | Confirmado na PROPOSTA (`:149`) e no default de `_cartao_presente_recusa` | `correr_prova.sh:78` (logo depois de aplicar: `true`, e `feature_cartao_presente` `false`); S12 (sem a linha vale `true`); teste Dart "nasce true" |
| 6 | Validade de 24 meses: fonte legal no ESPEC | Escrita e atualizada em `ESPEC.md` secção C (continua sem fonte primária que fixe um prazo; fica para alguém com formação jurídica) | — |
| 7 | Prova em rollback completa (compra, resgate, carteira, reversão) | O bloco do fim da PROPOSTA (`:1904` em diante) ganhou os passos 5 (devolução pelo painel → resgate recusado → fechar → `reembolsado`), 6 (devolvido na Stripe → travado → resgate e destravar recusados) e 7 (contestação depois de resgatado → carteira igual). Pede 3 contas (comprador, quem resgata, admin) | Corrido no Postgres local: `RESULT TUDO CERTO` e nada escrito (`saida_prova.txt`) |
| 8 | Edge functions prontas no repo | `deno check` das duas Edge com os tipos de `stripe@14.21.0` e `supabase-js@2`: sem erros. Não publicadas | — |

Prova inteira: `bash docs/propostas/nota-90-2026-12-05/b14/correr_prova.sh` →
**249 linhas `OK`, 0 `FALHOU`, 0 `ERROR`**, acaba em `B14: TUDO CORRIDO ATE AO FIM`
(`saida_prova.txt`). Testes da app: `flutter test test/nota90_b14_presente_cartao_test.dart`
→ 79 verdes.

O que muda em dinheiro com estas correções: **nada**. Nenhum valor, teto, preço,
comissão ou ganho mudou. As funções novas só travam um cartão e avisam; o dinheiro
continua a ser devolvido à mão pelo dono na Stripe. Reverter: ver secção 6 (o
`reverter_b14.sql` já leva as funções e o cron novos).

## 8. COMO PUBLICAR (para a Claude.ai; nada disto foi feito)

1. Correr `correr_prova.sh` (tem de acabar em `B14: TUDO CORRIDO ATE AO FIM`, sem
   nenhuma linha `FALHOU` nem `ERROR`).
2. Aplicar `supabase/migrations/PROPOSTA_20261205_nota90_b14_presente_cartao.sql` tal
   como está (é idempotente). Confirmar com
   `select key, value from platform_settings where key in ('feature_cartao_presente','feature_enviar_presente','cartao_presente_resgate_proprio');`
   → `false`, `false`, `true`; e `select jobname, schedule from cron.job where jobname like 'cartao-presente%' or jobname = 'presentes-rgpd-limpeza';` → 4 linhas.
3. Correr a PROVA EM ROLLBACK do fim da PROPOSTA, trocando os 3 uuid (comprador, quem
   resgata, admin; nenhum de demonstração). Tem de acabar em `RESULT TUDO CERTO`.
4. Publicar as duas Edge, com `verify_jwt` desligado como as outras que confirmam
   pagamentos com a chave do servidor ou a sessão do cliente (a função valida a sessão
   por dentro com `utilizadorDoPedido` e o servidor com `chamadaDoServidor`):
   `supabase functions deploy cartao-presente-pagamento --no-verify-jwt` e
   `supabase functions deploy cartao-presente-confirmar --no-verify-jwt`.
   (`supabase/config.toml` já traz as duas com `verify_jwt = false`.) Os segredos que
   usam já existem (os das duas contas Stripe, `_shared/stripe_contas.ts`).
5. Confirmar a ronda: `select public.cartao_presente_cron_devolucoes();` dá `null`
   enquanto não houver cartões pagos (é o normal).
6. Publicar `web/presente.html` com a web da app.
7. Prova real: comprar 1 cartão de 5 € numa conta, resgatá-lo noutra, ver a linha
   `gift_card` na Carteira. Depois devolver um segundo cartão de 5 € direto na Stripe
   (sem painel) e ver, até 1 hora depois, o aviso "devolvido na Stripe" e o cartão
   travado.
8. Só então ligar os interruptores (no painel).

## 8b. Ordem antiga (mantida)

1. Correr `correr_prova.sh` (tem de acabar em `B14: TUDO CORRIDO ATE AO FIM`, sem
   nenhuma linha `FALHOU` nem `ERROR`).
2. Aplicar a PROPOSTA. 3. Publicar as duas Edge. 4. Publicar `web/presente.html`.
5. Prova real com 1 cartão de 5 €. 6. Só então ligar os interruptores.
