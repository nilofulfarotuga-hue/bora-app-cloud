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
| Conta antiga (já com pedidos entregues) a usar um código | aceitava | recusado (`conta_antiga`) |
| Erro no prémio | `RAISE WARNING` | fica guardado em `order_lifecycle_errors`; a entrega nunca falha por causa do prémio |

**Nenhuma definição existente muda de valor.** Os valores continuam em `platform_settings`, editáveis no painel
(Clientes › Referrals › aba "Link (funil)", com motivo obrigatório e registo de quem mudou). A função não tem números
escritos à mão: se faltar uma definição, não paga (o convite fica à espera).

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
   Prova local: secções 2 e 9 de `prova_a2.sql` (2.º pedido não paga; reentrega não paga; 1000 + 1000 uma vez só).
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
   Prova local: secções 5, 6 e 7.

Saída completa da prova: `docs/propostas/nota-90-2026-12-05/a2/saida_prova.txt` (74 afirmações "OK", incluindo o bloco
em rollback do fim da proposta: `tokens de quem convida: +1000 | tokens do amigo: +1000`, 2.ª avaliação `ja_tratado`).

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
- **Texto antigo da partilha:** com o interruptor desligado, a mensagem de sempre continua a dizer "ganhamos os dois
  €5". Só passa a ser verdade depois de a proposta ser aplicada (hoje o servidor paga 0,50 €).

## 5. Como se reverte, passo a passo

1. **Parar de pagar já, sem SQL:** no painel, pôr "Teto por pessoa" a 0. Nenhum convite é pago; ficam todos à espera
   e não se perdem. Para retomar, repor 20.
2. **Esconder o link:** no painel, desligar "Convite por link". O ecrã do cliente volta a mostrar só o código.
3. **Parar o gatilho (SQL, dono):** `drop trigger trg_referral_reward on public.orders;`
4. **Voltar às funções de antes (SQL, dono):** recriar `fn_referral_reward_on_first_delivery` e
   `client_register_with_referral` com as definições guardadas em
   `docs/propostas/nota-90-2026-12-05/a2/00_base_local.sql` (cópia fiel de produção). Atenção: isso traz de volta o
   erro dos 100 tokens.
5. **Tirar o resto (opcional):** `drop function` das funções novas (lista na secção GRANTS da proposta); as colunas
   `premio_*` e as tabelas `referral_antifraude` / `referral_aparelhos` podem ficar, nada mais as lê.
6. **Tokens dados por engano:** cada crédito tem `source_order_id = 'referral-ref-<convite>'` ou
   `'referral-inv-<convite>'` em `bora_tokens`. O dono decide caso a caso; não há estorno automático.

## 6. Ordem para pôr a funcionar

1. O dono aplica a proposta (corre uma vez; pode correr duas, é idempotente). A partir daqui o programa de código paga
   1000 + 1000 com tetos.
2. Publicar a app (o CI compila o pacote novo do Android) e a página `boraguarda.com/c/<código>` no repositório do
   site.
3. Só depois, ligar `feature_convite_link` no painel.
