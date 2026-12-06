# ISTO MEXE EM PAGAMENTO/DINHEIRO

**Bloco:** nota-90-2026-12-05 · Adendo 2 · Convite por link ("indica um amigo, ganha 5 € em tokens").
**Autorização:** Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí") e adendo das 10:21, só com os valores abaixo.
**Correções do revisor de dinheiro:** 06/12/2026 (e2e_log 23474): revisão acima de N convites, mesma morada,
retirar o prémio depois de reembolso, sem o pacote Android do referrer, convite guardado até aplicar com rede lenta.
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
| Mesmo telemóvel / mesmo aparelho | pagava | **não conta** (fica registado com o motivo, visível no painel) |
| Mesma morada de entrega (06/12) | pagava | **não conta**: 1.º pedido do amigo a menos de `referral_mesma_morada_metros` (50 m) de onde quem convida recebe pedidos (`mesma_morada`) ou de onde outro amigo que já contou recebeu o pedido do prémio (`morada_repetida`); sem coordenadas, compara o texto da morada |
| Muitos convites da mesma pessoa (06/12) | pagava | a partir de `referral_revisao_acima_de` (**5**) convites pagos à mesma pessoa, cada convite novo dela fica **EM REVISÃO**: só é pago quando o admin carrega em "Aprovar" (com motivo; passa outra vez por todas as regras e tetos) |
| Pedido do prémio reembolsado/cancelado depois (06/12) | os tokens ficavam | o convite aparece no painel em "Prémios a retirar"; "Retirar prémio" tira **o que sobra do prémio** pela função oficial `admin_revoke_token_grant`, mesmo quando a pessoa gastou só uma parte (segue o troco e as devoluções, ver secção 3, ponto 5); o que foi mesmo gasto em pedidos não volta e fica contado com o valor certo |
| Convidar-se a si próprio | recusado no registo | recusado no registo e outra vez na hora de pagar |
| Conta de demonstração ou de teste (quem convida ou o amigo) | pagava (há 2 códigos de convite de contas de demonstração em produção) | **não conta** (`conta_demo`), pela mesma regra do check-in diário (`is_demo_user`) |
| Conta antiga (já com pedidos entregues) a usar um código | aceitava | recusado (`conta_antiga`) |
| Erro no prémio | `RAISE WARNING` | fica guardado em `order_lifecycle_errors`; a entrega nunca falha por causa do prémio |

**Nenhuma definição existente muda de valor.** Os valores continuam em `platform_settings`, editáveis no painel
(Clientes › Referrals › aba "Link (funil)", com motivo obrigatório e registo de quem mudou). A função não tem números
escritos à mão: se faltar uma definição, não paga (o convite fica à espera).

**Objetos da base, lista fechada** (tudo no ficheiro da proposta; nada mais é criado nem alterado):

- `platform_settings`: 7 linhas novas (`feature_convite_link`, `referral_max_pagos_mes_por_pessoa`,
  `referral_teto_global_mes_cents`, `referral_teto_tokens_por_premio`, `referral_cliques_max_dia_por_codigo`,
  e de 06/12 `referral_revisao_acima_de` = 5 e `referral_mesma_morada_metros` = 50).
- `referral_invites`: 9 colunas novas (`premio_estado`, `premio_motivo`, `premio_pedido_id`,
  `premio_tokens_referrer`, `premio_tokens_invited`, `premio_avaliado_at`, e de 06/12
  `premio_aprovado_at`, `premio_retirado_at`, `premio_retirado_detalhe`), 1 regra de valores (estados `pago`,
  `a_espera`, `nao_conta`, `revisao`), 3 índices (2 únicos), e os convites já pagos ficam marcados `pago` com os
  tokens que receberam de facto.
- Tabelas novas: `referral_antifraude` e `referral_aparelhos` (só o admin lê; só as funções escrevem).
- `link_clicks` (já existia): passa a receber uma linha por clique no link (código, plataforma, dia).
- Funções que já existiam e mudam de corpo: `fn_referral_reward_on_first_delivery` (gatilho da entrega) e
  `client_register_with_referral`. O gatilho `trg_referral_reward` não muda.
- Funções novas internas (fechadas): `_convite_cfg_int`, `_convite_tel_norm`, `_convite_hash`,
  `_convite_codigo_norm`, `_convite_aparelho_hash`, `_convite_valores`, `_convite_registar_aparelho`,
  `_convite_marcar`, `_convite_mesmo_sitio` (06/12), `_convite_avaliar` (**a única que paga**, sempre por
  `add_tokens`).
- Funções novas para as apps e o painel: `convite_regras` e `convite_abrir_link` (abertas a anónimos, de propósito),
  `convite_aplicar`, `convite_meu_estado`, `admin_convites_funil`, `admin_convite_reavaliar`, e de 06/12
  `admin_convite_aprovar` e `admin_convite_retirar_premio` (só admin, motivo obrigatório, auditadas).
- Lê, sem alterar: `orders` (também a morada de entrega: `dropoff_lat`, `dropoff_lng`, `dropoff_address`), `users`,
  `bora_tokens` (só pela `add_tokens` e, para retirar, pela `admin_revoke_token_grant`), `is_demo_user`,
  `_admin_op_guard`, `log_admin_action`, `get_setting`.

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
- **Por pessoa que convida, sem o admin aprovar nada (06/12):** os primeiros **5 convites pagos na vida** =
  25 € para ela + 25 € para os 5 amigos = **50 €**. Do 6.º em diante cada convite fica EM REVISÃO e só é pago com
  "Aprovar".
- **Por pessoa que convida, com tudo aprovado:** 20 convites pagos por mês = 100 € em tokens para ela + 100 € para os
  20 amigos = **200 € por mês**. Os 20 podem cair todos no mesmo dia: **pior dia de uma pessoa = 200 €**, e depois zero
  até ao mês seguinte (os outros ficam à espera).
- **Programa inteiro:** o teto geral nasce sem limite, por isso o pior dia é **10 € × número de amigos cujo 1.º
  pedido é entregue nesse dia**. Cada um desses amigos teve de: criar conta com um telemóvel que nenhuma outra conta
  tem, num aparelho que nenhuma outra conta usou, numa morada que não é a de quem convidou nem a de outro amigo que
  já contou, e pagar e receber um pedido de 10 € ou mais. Ou seja, cada 10 € em tokens correspondem a um cliente novo
  verdadeiro com um pedido pago.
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

4. **(06/12) Prémio pago e o pedido reembolsado ou cancelado depois; ou muitos convites da mesma pessoa.**
   Fechado por: lista "Prémios a retirar" no funil e "Retirar prémio" pela função oficial (cada crédito uma vez;
   retirar outra vez não tira nada; o convite continua `pago`, ninguém volta a ser pago por ele) e a revisão a partir
   de 5 convites pagos (a aprovação fica escrita e não fura tetos nem o antifraude).
   Prova local: `prova_a2_correcoes.sql`, secções K1 (revisão), K2 (mesma morada) e K3 (retirar).

5. **(06/12, 2.ª ronda do revisor de dinheiro) Retirar o prémio depois de a pessoa gastar SÓ UMA PARTE.**
   O revisor tinha razão: a 1.ª versão de `admin_convite_retirar_premio` olhava só para as linhas
   `referral-ref-<convite>` / `referral-inv-<convite>`. Em produção (SELECT de 06/12/2026 às funções
   `consumir_tokens_do_pedido` e `consume_tokens`) gastar parte de um crédito marca a linha INTEIRA `is_used=true` e
   cria uma linha nova com o resto (o "troco"), sem `source_order_id`; e `devolver_tokens_do_pedido` devolve numa
   linha nova (`pedido_tokens_gastos.devolvido_token_id`). Como o cliente só pode usar metade do valor em tokens,
   gastar só parte é o caso normal. Resultado antigo (refutação do revisor): a amiga recebe 1000, gasta 300, o pedido
   é reembolsado, o retirar dizia `tokens_ja_gastos: 1000` e a amiga ficava com 700 tokens (3,50 €) pagos pela Bora.
   A afirmação antiga "o que o cliente já gastou fica contado à parte" estava errada nesse caso.
   Fechado por: o retirar segue agora a família inteira de cada crédito do prémio: o troco (mesma pessoa, papel e
   validade, sem `source_order_id`, nascido na mesma transação em que a linha mãe foi gasta e, quando há registo em
   `pedido_tokens_gastos`, a valer exatamente o crédito menos o gasto) e as devoluções (`devolvido_token_id`). Todas
   as linhas da família ainda por usar e dentro da validade saem, cada uma inteira, pela função OFICIAL
   `admin_revoke_token_grant` (cada linha é só do prémio: nunca sai um token que não seja dele, por exemplo do
   check-in). O admin lê `tokens_retirados`, `tokens_ja_gastos` (= prémio - retirado - expirado, o que foi mesmo
   usado em pedidos) e `tokens_expirados`. Antes de seguir a família trancam-se as linhas por usar das duas pessoas
   (`FOR UPDATE`), as mesmas que um gasto em curso tranca. Não se escreve em `bora_tokens` fora da função oficial nem
   se mexe nas funções de gastar.
   Prova local: `prova_a2_correcoes.sql`, secção K4, com cópias fiéis de produção (md5 conferido) de
   `consumir_tokens_do_pedido`, `consume_tokens`, `devolver_tokens_do_pedido` e `get_user_tokens` e da tabela
   `pedido_tokens_gastos`: (a) a amiga gasta 300 num pedido e quem convida 400 pela app antiga, reembolso: saem 1300,
   lê-se 700 gastos, as duas contas ficam a 0; (b) a amiga gasta 300 e depois 200 (o troco parte-se duas vezes), o
   pedido dos 300 é cancelado e devolvido, e tem 55 tokens do check-in: saem 1800 (500 + 300 + 1000 de quem
   convida), lê-se 200 gastos e ficam-lhe só os 55 do check-in.
   **Substituído pelo ponto 6:** o critério do troco sem registo ("nascido no instante do gasto") estava errado, e
   o "limite que fica" escrito aqui acontecia de facto (ver o caso 1 do ponto 6).

6. **(06/12, 3.ª ronda do revisor de dinheiro) Retirar só por ligação CERTA; sem selo definitivo.**
   O revisor refutou o commit `833933a8` com dois casos reproduzidos:
   - **Caso 1 (tirava tokens alheios).** Em produção `trg_award_tokens_on_delivery` (tokens do pedido) e
     `trg_referral_reward` (prémio) correm no MESMO UPDATE para `delivered`, os dois com `add_tokens`
     (`now() + 60 days`): a linha do pedido e a do prémio do amigo têm o mesmo `expires_at` e `created_at`. Com o
     gasto pela `consume_tokens` antiga (sem registo em `pedido_tokens_gastos`), o troco da linha do PEDIDO era lido
     como se fosse do prémio. A Bia (prémio 1000 + 60 do pedido) gasta 20 e depois 1010: a versão anterior retirava
     1030, 30 deles alheios.
   - **Caso 2 (devolução depois de retirar).** A Dora gasta o prémio num pedido em curso; o admin retira (0 tokens
     dela); o pedido é cancelado e `devolver_tokens_do_pedido` cria uma linha nova de 1000; a 2.ª chamada respondia
     `ja_retirado` e a Dora ficava com 1000 (5 € pagos pela Bora).
   Fechado por (prefere não retirar a retirar mal):
   - **Só ligação certa.** A família do prémio segue-se só pelo que está escrito em `pedido_tokens_gastos`: o troco
     de uma linha com registo do gasto (a ÚNICA linha da mesma pessoa, papel e validade, sem `source_order_id`,
     nascida no instante do gasto e a valer exatamente o crédito menos o gasto; havendo duas candidatas iguais,
     nenhuma é ligada) e a devolução (`devolvido_token_id`). Uma linha do prémio usada SEM registo (app antiga) não
     se segue: os tokens dela contam como **"por rever à mão"** (número e lista com a linha, a pessoa e quando foi
     usada, no painel), nunca como gastos nem como retirados, e nada deles sai sozinho.
   - **Sem selo definitivo.** Retirar pode chamar-se outra vez: cada chamada tira só as linhas da família ainda por
     usar e dentro da validade (idempotente; sem nada novo responde `nada_a_retirar` e não escreve nada). O convite já
     retirado volta à lista "Prêmios a retirar" sempre que a família tiver linhas por usar novas (devolução
     posterior) ou gastos em pedidos ainda por fechar ("devolução possível"). Guarda-se o histórico das retiradas
     (`premio_retirado_detalhe.historico`), não um estado final que bloqueie.
   - **Números devolvidos ao painel:** `tokens_premio`, `tokens_retirados` (acumulado, lido da auditoria
     `tokens_revoke` de cada linha da família), `tokens_retirados_agora`, `tokens_gastos` (só gastos com registo
     certo), `tokens_devolucao_possivel` (parte dos gastos num pedido ainda aberto), `tokens_por_rever`,
     `tokens_expirados`, `por_rever` (lista). A conta fecha sempre: prémio = por usar + retirados + gastos + por
     rever + expirados. O painel mostra tudo em PT-BR, com a explicação de cada número.
   - Continua só pela função oficial `admin_revoke_token_grant`; nada escrito à mão em `bora_tokens`; nenhum
     gatilho novo em `bora_tokens`. As duas funções novas de contas (`_convite_premio_linhas`,
     `_convite_premio_contas`) são só de leitura e fechadas a `anon` e `authenticated`.
   Prova local: `prova_a2_correcoes.sql`, secção K5 (26 afirmações), sem CREATE TRIGGER (a entrega e o `add_tokens`
   do pedido correm na mesma transação, como em produção):
   - caso 1 do revisor: saem só os 1000 de quem convida; os 1000 da Bia ficam POR REVER (1 linha na lista) e ela
     continua com os 30; o mesmo caso gasto pelo servidor (com registo): do amigo sai só o que é do prémio
     (retirados + gastos = 1000, qualquer que seja a linha que o servidor gastou primeiro);
   - caso 2 do revisor: a 1.ª retirada deixa 1000 em "devolução possível" e o convite fica na lista; depois da
     devolução a 2.ª retirada tira os 1000 (a Dora fica com 0), o histórico guarda as duas e a 3.ª chamada não faz
     nada;
   - caso C: gastos parciais (300 e 200), devolução dos 300, um gasto que apanha o troco e parte da devolução (fica
     um troco de 100), 55 tokens do check-in à parte: a 1.ª retirada tira 100 e deixa 200 em devolução possível;
     depois de o 2.º pedido ser cancelado a 2.ª tira os 200; o check-in fica intacto e nenhuma linha de tokens de
     pedido nem de check-in é retirada.
   As secções K3 e K4 passaram a ler os números novos: uma linha do prémio usada sem registo conta "por rever" (já
   não "gasta"), e o troco de quem convida gasto pela app antiga (600) fica com ele, por rever à mão.

Saída completa da prova: `docs/propostas/nota-90-2026-12-05/a2/saida_prova.txt` (201 afirmações "OK": as 74 do
implementador, as do revisor de dinheiro — fronteiras, corridas em duas ligações e reversão — e, de 06/12, 75 das
correções (`prova_a2_correcoes.sql`, 15 delas da secção K4 e 26 da K5), incluindo o bloco em rollback do fim da proposta:
`tokens de quem convida: +1000 | tokens do amigo: +1000`, 2.ª avaliação `ja_tratado`). As secções de antes correm com
a revisão a 0, porque provam os tetos com 7 e 20 convites pagos à mesma pessoa; a K1 liga-a e prova-a. Cada tranca
foi tirada à vez numa cópia da proposta e a prova falhou de todas as vezes (as provas mordem); a 06/12 tirou-se a
revisão e a verificação da morada, uma de cada vez, e a prova falhou nas duas.

## 4. Riscos que ficam (para o dono saber)

- **Reembolso depois de entregue (06/12):** o convite aparece em "Prémios a retirar" e o admin retira os tokens com
  um toque. **Não é automático** de propósito: a única função oficial que retira um crédito de tokens é
  `admin_revoke_token_grant` (precisa de admin); um gatilho novo a escrever em `bora_tokens` seria mexer na zona
  protegida dos tokens. Os tokens que a pessoa já gastou num pedido com registo ficam contados em "gastos"; se o
  pedido for cancelado depois e voltarem, o convite volta à lista e retira-se outra vez. O resto ligado com
  certeza ao prémio (troco ou devolução) sai.
- **Por rever à mão (06/12, 3.ª ronda):** uma linha do prémio gasta pela app antiga (`consume_tokens`, sem registo)
  não se segue, porque o troco dela pode ser de outra linha nascida no mesmo instante (tokens do pedido). Esses
  tokens aparecem no painel como "por rever à mão" (número e lista) e ficam com a pessoa até o dono decidir:
  prefere-se não retirar a retirar tokens alheios.
- **"Mesmo cartão":** continua por fazer. Em produção (SELECT de 06/12/2026) a tabela `orders` não guarda a impressão
  do cartão (`fingerprint`): só `payment_intent_id`. Para a ter era preciso pedi-la à Stripe dentro do
  `stripe-webhook` ou das funções de pagamento (zona protegida). Fica para o dono decidir. Hoje: 62 dos 119 pedidos
  entregues foram em dinheiro, 51 por MB WAY e 6 por cartão.
- **Convite antigo pago a menos:** em produção há 1 convite (criado a 11/11/2026) pago com 100 + 100 tokens em vez de
  1000 + 1000: duas pessoas receberam 900 tokens (4,50 €) a menos cada. **Não se compensa: decisão do Danilo.** Fica só
  registado aqui e no e2e_log.
- **Mesma morada pode apanhar família ou vizinhos:** dois amigos verdadeiros no mesmo prédio (menos de 50 m) não
  contam. Para afrouxar, baixar `referral_mesma_morada_metros` no painel (0 desliga a verificação).
- **Telemóveis repetidos hoje:** há 10 números de telemóvel que aparecem em mais de uma conta. Um amigo com um desses
  números fica "não conta" (aparece no painel com o motivo).
- **O telemóvel não é confirmado por SMS:** a ficha aceita qualquer número com formato de telemóvel português. Quem
  quiser enganar pode criar contas com números inventados. O que trava de verdade é cada conta precisar de um pedido
  pago e entregue de 10 € ou mais **numa morada diferente** da de quem convida e da dos outros amigos que já contaram,
  o teto de 20 por mês por pessoa e, a partir de 5 convites pagos, a aprovação do admin. O aparelho também é trava
  fraca: o identificador é criado pela app (muda ao reinstalar) e uma app antiga ou uma chamada direta à função de
  sempre não o envia.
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
   1000 + 1000 com tetos, revisão a partir de 5 e a verificação da morada.
2. Publicar a app (06/12: **sem pacote Android novo**; o `app_links` já vinha com o `supabase_flutter`, na mesma
   versão) e a página `boraguarda.com/c/<código>` no repositório do site (ver "Como publicar a página", abaixo).
3. Só depois, ligar `feature_convite_link` no painel.

## 7. Porque saiu o pacote Android `play_install_referrer` (06/12/2026)

O pacote (0.5.0) é só Kotlin, sem bibliotecas nativas `.so`, e pede minSdk 16. Mas o `build.gradle` dele traz no
`buildscript` o Android Gradle Plugin **8.13.0** e o Kotlin 2.2.10, enquanto a app compila com o AGP **8.9.1** e o
Kotlin 2.3.10; e nunca foi compilado no CI de produção (aqui não há SDK Android para o provar). Um erro aí partia a
compilação Android que publica nas 3. Por isso saiu e o convite faz-se **sem ele, com o código no link**:

- a página `boraguarda.com/c/<código>` mostra o código em grande; o botão copia-o e abre a loja de apps; "Já tenho a
  app" abre a app com `pt.boraapp.bora://convite/<código>` (Android: `intent-filter` novo no `AndroidManifest.xml`;
  iPhone: o esquema `pt.boraapp.bora` já estava no `Info.plist`);
- a app guarda o código que chegou pelo link até a conta ser criada; no registo o campo "Tens um convite?" aparece já
  preenchido (pelo link, ou lido da área de transferência no iPhone e no Android, só se tiver o formato
  `BORA-XXX-XXXX`); a pessoa também pode colar ou escrever o código à mão;
- rede lenta (correção do revisor): o código fica guardado no aparelho até o servidor responder; tenta outra vez com
  espera crescente (2 s, 5 s, 15 s, 30 s), no arranque da app com a conta aberta e sempre que alguém entra na conta.
  Só se esquece com uma resposta certa (aplicado ou recusado).

## 8. Como publicar a página do convite (repositório bora-site) — fica para a Claude.ai

Os ficheiros estão prontos em `docs/propostas/nota-90-2026-12-05/a2/site/` (teste: `node --test
docs/propostas/nota-90-2026-12-05/a2/site/convite.test.js`, 12 verdes).

1. Copiar a pasta `site/c/` (`index.html` + `convite.js`) para a raiz do repositório `bora-site`, em `c/`.
2. Fazer com que qualquer `/c/<código>` sirva `c/index.html` com resposta 200: em Cloudflare Pages/Netlify juntar as
   linhas de `site/_redirects.exemplo` ao `_redirects` do site; noutro alojamento, a regra equivalente.
3. Na página, antes do `<script src="/c/convite.js">`, pôr `window.BORA_CONFIG = { supabaseUrl, supabaseKey }` com a
   configuração **pública** que o site já usa (nunca escrever chaves no ficheiro do convite).
4. Publicar o site e abrir `https://boraguarda.com/c/TESTE-123` num telemóvel: tem de mostrar a página (sem prémio,
   enquanto o convite estiver desligado) e o botão para a loja de apps.
5. Só faz efeito com a proposta aplicada e `feature_convite_link` ligado.
