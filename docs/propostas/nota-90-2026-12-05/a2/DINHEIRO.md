# ISTO MEXE EM PAGAMENTO/DINHEIRO

**Bloco:** nota-90-2026-12-05 · Adendo 2 · Convite por link ("indica um amigo, ganha 5 € em tokens").
**Autorização:** Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí") e adendo das 10:21, só com os valores abaixo.
**Estado:** NADA aplicado em produção. Está tudo pronto no ficheiro
`supabase/migrations/PROPOSTA_20261205_nota90_a2_convite_link.sql`; quem aplica é o dono.

O dinheiro aqui são **Bora Tokens** (1 token = 0,005 €; `token_value_cents_x100 = 50`). Não sai dinheiro da conta
bancária: os tokens gastam-se em pedidos (no máximo metade do valor dos tokens que a pessoa tem) e caducam aos 60 dias,
como todos os tokens dados por `add_tokens`.

## 1. Lista fechada do que muda

| O quê | Antes (produção, SELECT de 05/12/2026) | Depois da proposta |
|---|---|---|
| Prémio de quem convida | 100 tokens (0,50 €) por causa do erro `/ 5` | **1000 tokens (5 €)** = `referral_referrer_reward_cents` (500) × 100 ÷ 50 |
| Prémio do amigo | 100 tokens (0,50 €) | **1000 tokens (5 €)** = `referral_invited_reward_cents` (500) × 100 ÷ 50 |
| Quando paga | 1.º pedido entregue do amigo, total ≥ `referral_min_first_order_cents` (1000 = 10 €), dentro da validade (30 dias) | Igual, e ainda: pedido pago, não de teste, sem reembolso nem cancelamento |
| Por onde paga | `add_tokens` (função oficial) | `add_tokens` (a mesma), chaves únicas `referral-ref-<convite>` e `referral-inv-<convite>` |
| Teto por pessoa | não havia | **20 convites pagos por mês** (`referral_max_pagos_mes_por_pessoa`, mês de Lisboa) |
| Teto geral do mês | não havia | `referral_teto_global_mes_cents`, nasce **0 = sem limite** (como pedido no adendo) |
| Trava de digitação | não havia | `referral_teto_tokens_por_premio` = 1000: nenhum prémio passa disto |
| Mesmo telemóvel / mesmo aparelho | pagava | **não conta** (fica registado com o motivo, visível no painel; sem fila de aprovação) |
| Convidar-se a si próprio | recusado no registo | recusado no registo e outra vez na hora de pagar |
| Conta de demonstração ou de teste (quem convida ou o amigo) | pagava (há 2 códigos de convite de contas de demonstração em produção) | **não conta** (`conta_demo`), pela mesma regra do check-in diário (`is_demo_user`) |
| Conta antiga (já com pedidos entregues) a usar um código | aceitava | recusado (`conta_antiga`) |
| Erro no prémio | `RAISE WARNING` | fica guardado em `order_lifecycle_errors`; a entrega nunca falha por causa do prémio |

**Nenhuma definição existente muda de valor.** Os valores continuam em `platform_settings`, editáveis no painel
(Clientes › Referrals › aba "Link (funil)", com motivo obrigatório e registo de quem mudou). A função não tem números
escritos à mão: se faltar uma definição, não paga (o convite fica à espera).

**Objetos da base, lista fechada** (tudo no ficheiro da proposta; nada mais é criado nem alterado):

- `platform_settings`: 5 linhas novas (`feature_convite_link`, `referral_max_pagos_mes_por_pessoa`,
  `referral_teto_global_mes_cents`, `referral_teto_tokens_por_premio`, `referral_cliques_max_dia_por_codigo`).
- `referral_invites`: 6 colunas novas (`premio_estado`, `premio_motivo`, `premio_pedido_id`,
  `premio_tokens_referrer`, `premio_tokens_invited`, `premio_avaliado_at`), 1 regra de valores, 3 índices
  (2 únicos), e os convites já pagos ficam marcados `pago` com os tokens que receberam de facto.
- Tabelas novas: `referral_antifraude` e `referral_aparelhos` (só o admin lê; só as funções escrevem).
- `link_clicks` (já existia): passa a receber uma linha por clique no link (código, plataforma, dia).
- Funções que já existiam e mudam de corpo: `fn_referral_reward_on_first_delivery` (gatilho da entrega) e
  `client_register_with_referral`. O gatilho `trg_referral_reward` não muda.
- Funções novas internas (fechadas): `_convite_cfg_int`, `_convite_tel_norm`, `_convite_hash`,
  `_convite_codigo_norm`, `_convite_aparelho_hash`, `_convite_valores`, `_convite_registar_aparelho`,
  `_convite_marcar`, `_convite_avaliar` (**a única que paga**, sempre por `add_tokens`).
- Funções novas para as apps e o painel: `convite_regras` e `convite_abrir_link` (abertas a anónimos, de propósito),
  `convite_aplicar`, `convite_meu_estado`, `admin_convites_funil`, `admin_convite_reavaliar`.
- Lê, sem alterar: `orders`, `users`, `bora_tokens` (só pela `add_tokens`), `is_demo_user`, `_admin_op_guard`,
  `log_admin_action`, `get_setting`.

**O que NÃO muda:** preços, taxas, comissões, Stripe, carteira em euros, `post_order_to_ledger`,
`apply_order_financial_split`, `finalizePurchase`, as Edge Functions de pagamento. Nenhum INSERT/UPDATE direto em
`bora_tokens`, `client_wallets`, `wallet_transactions` ou `ledger_entries`.

**O interruptor `feature_convite_link`** (nasce DESLIGADO) só liga o que o cliente vê: link, botões de partilha,
convite aplicado sozinho, contagem de cliques. O valor certo (1000 + 1000), os tetos e o antifraude valem a partir do
momento em que a proposta é aplicada, com o interruptor ligado ou desligado: o programa de código que já existe passa
a pagar 5 € em vez de 0,50 € e não fica nenhum dia sem teto.

## 2. Pior caso em euros

- **Por convite pago:** 10 € em tokens (5 € + 5 €). Nunca mais do que isto: a trava de 1000 tokens por prémio corta
  qualquer valor maior, mesmo com erro de digitação.
- **Por pessoa que convida:** 20 convites pagos por mês = 100 € em tokens para ela + 100 € para os 20 amigos =
  **200 € por mês**. Os 20 podem cair todos no mesmo dia: **pior dia de uma pessoa = 200 €**, e depois zero até ao mês
  seguinte (os outros ficam à espera).
- **Programa inteiro:** o teto geral nasce sem limite, por isso o pior dia é **10 € × número de amigos cujo 1.º
  pedido é entregue nesse dia**. Cada um desses amigos teve de: criar conta com um telemóvel que nenhuma outra conta
  tem, num aparelho que nenhuma outra conta usou, e pagar e receber um pedido de 10 € ou mais. Ou seja, cada 10 € em
  tokens correspondem a um cliente novo verdadeiro com um pedido pago.
  Exemplo: 5 amigos novos num dia = 50 €; 30 num dia = 300 €.
- **Para pôr um teto em euros ao mês:** no painel, "Teto geral do mês" (em cêntimos; 30000 = 300 €/mês). Atingido o
  teto, os convites ficam à espera e não se perdem.

## 3. As três maneiras mais prováveis de pagar a mais ou a dobrar — e a prova de que estão fechadas

1. **O mesmo convite pago duas vezes** (gatilho a disparar duas vezes, pedido marcado "entregue" outra vez, dois
   pedidos do amigo entregues ao mesmo tempo).
   Fechado por: tranca na linha do convite (`FOR UPDATE`), estado `pago` verificado antes de pagar, chave única de
   `add_tokens` por convite e índice único "um convite pago por convidado".
   Prova local: secções 2 e 9 de `prova_a2.sql` (2.º pedido não paga; reentrega não paga; 1000 + 1000 uma vez só)
   e corrida C1 de `corrida_a2.sh` (dois pedidos do mesmo amigo entregues ao mesmo tempo em duas ligações: a 2.ª
   fica parada na tranca e depois não paga).
2. **A mesma pessoa a receber várias vezes com contas diferentes** (várias contas com o mesmo telemóvel ou no mesmo
   aparelho; registar-se outra vez com outro código depois de recusado; convidar-se a si própria).
   Fechado por: impressões (sha256) do telemóvel e do aparelho com índices únicos, recusa `already_referred` também
   para quem ficou "não conta", recusa de conta antiga, um só convite ativo por convidado.
   Prova local: secções 3, 4 e 9.
   Limite conhecido: o identificador do aparelho é criado pela app e muda se a pessoa reinstalar; por isso o telemóvel
   é obrigatório (sem telemóvel válido não paga, fica à espera) e é ele a trava forte.
3. **Valor errado numa definição ou corrida contra o teto** (alguém escreve 50000 em vez de 500; dois amigos da mesma
   pessoa entregues no mesmo segundo quando ela está no 20.º).
   Fechado por: trava de 1000 tokens por prémio, "sem definição não paga", tranca na linha de quem convida antes de
   contar os pagos do mês, e tranca única quando há teto geral.
   Prova local: secções 5, 6 e 7; fronteiras R4 a R8 de `prova_a2_revisor.sql` (20.º paga e 21.º espera; viragem
   do mês ao microssegundo; teto geral ao cêntimo; valor do token escrito errado) e corridas C2, C3 e C4 de
   `corrida_a2.sh` (uma só vaga disputada por duas ligações; 8 entregas ao mesmo tempo com teto 3 pagam 3).

Saída completa da prova: `docs/propostas/nota-90-2026-12-05/a2/saida_prova.txt` (125 afirmações "OK": as 74 do
implementador, mais as do revisor de dinheiro — fronteiras, corridas em duas ligações e reversão —, incluindo o bloco
em rollback do fim da proposta: `tokens de quem convida: +1000 | tokens do amigo: +1000`, 2.ª avaliação `ja_tratado`).
Cada tranca foi tirada à vez numa cópia da proposta e a prova falhou de todas as vezes (as provas mordem).

## 4. Riscos que ficam (para o dono saber)

- **Reembolso depois de entregue:** se o pedido for reembolsado depois de o prémio ser pago, os tokens não voltam
  sozinhos. Não há estorno automático (não foi pedido).
- **"Mesmo cartão":** não foi feito. A base não guarda a impressão do cartão nos pedidos (só o identificador do
  pagamento na Stripe), e para a ir buscar era preciso mexer nas funções de pagamento protegidas.
- **Convite antigo pago a menos:** em produção há 1 convite (criado a 11/11/2026) pago com 100 + 100 tokens em vez de
  1000 + 1000: duas pessoas receberam 900 tokens (4,50 €) a menos cada. Esta proposta **não** compensa (não foi
  pedido). Se o dono quiser, faz-se pelo painel (dar tokens), 900 a cada uma.
- **Telemóveis repetidos hoje:** há 10 números de telemóvel que aparecem em mais de uma conta. Um amigo com um desses
  números fica "não conta" (aparece no painel com o motivo).
- **O telemóvel não é confirmado por SMS:** a ficha aceita qualquer número com formato de telemóvel português. Quem
  quiser enganar pode criar contas com números inventados. O que trava de verdade é cada conta precisar de um pedido
  pago e entregue de 10 € ou mais, e o teto de 20 por mês por pessoa. O aparelho também é trava fraca: uma app antiga
  ou uma chamada direta à função de sempre não envia o aparelho.
- **Entrega combinada em dinheiro:** estafeta, loja e "amigo" combinados podem dar por entregue um pedido em dinheiro
  que não existiu. O check-in diário já se protege disto (não conta o pedido que o próprio marcou entregue); este
  prémio não tem essa trava. **Recomendação do revisor:** ligar o "Teto geral do mês" (por exemplo 30000 = 300 €)
  antes de ligar o link, e ver a lista "Convites que não foram pagos" e o funil por pessoa na primeira semana.
- **Quem convida vê o motivo:** pela regra de acesso que já existia em `referral_invites`, quem convidou consegue ler
  as colunas novas dos seus convites (o estado, o motivo e o número do pedido do amigo). Não há telefone nem nome.
- **Texto antigo da partilha:** com o interruptor desligado, a mensagem de sempre continua a dizer "ganhamos os dois
  €5". Só passa a ser verdade depois de a proposta ser aplicada (hoje o servidor paga 0,50 €).

## 5. Como se reverte, passo a passo

1. **Parar de pagar já, sem SQL:** no painel, pôr "Teto por pessoa" a 0. Nenhum convite é pago; ficam todos à espera
   e não se perdem. Para retomar, repor 20.
2. **Esconder o link:** no painel, desligar "Convite por link". O ecrã do cliente volta a mostrar só o código.
3. **Parar o gatilho (SQL, dono):** `drop trigger trg_referral_reward on public.orders;`
4. **Voltar às funções de antes (SQL, dono):** correr `docs/propostas/nota-90-2026-12-05/a2/REVERTER_a2.sql` tal
   como está (repõe `fn_referral_reward_on_first_delivery` e `client_register_with_referral`, cópia fiel de
   produção). Atenção: isso traz de volta o erro dos 100 tokens e tira os tetos.
5. **Tirar o resto (opcional):** a parte comentada no fim do mesmo ficheiro (funções, tabelas, colunas e definições
   novas). Pode ficar tudo: nada antigo as lê.
6. **Tokens dados por engano:** cada crédito tem `source_order_id = 'referral-ref-<convite>'` ou
   `'referral-inv-<convite>'` em `bora_tokens`. O dono decide caso a caso; não há estorno automático.

Os passos 1, 4 e 5 foram corridos na base local (`correr_prova.sh`): em pausa ninguém é pago e o convite não se perde
(R7); depois do REVERTER uma entrega volta a pagar 100 + 100; aplicar a proposta outra vez volta aos 1000 + 1000 sem
mexer nas definições; e, tirado tudo, o programa antigo continua a registar e a pagar sem erros.

## 6. Ordem para pôr a funcionar

1. O dono aplica a proposta (corre uma vez; pode correr duas, é idempotente). A partir daqui o programa de código paga
   1000 + 1000 com tetos.
2. Publicar a app (o CI compila o pacote novo do Android) e a página `boraguarda.com/c/<código>` no repositório do
   site.
3. Só depois, ligar `feature_convite_link` no painel.
