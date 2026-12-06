# ISTO MEXE EM PAGAMENTO/DINHEIRO

Bloco B15 + adendo 3 da missão nota-90 (05/12/2026): tempos justos e garantia de pontualidade.

Nada disto está aplicado. Está tudo num ficheiro de proposta
(`supabase/migrations/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql`), provado numa base
local descartável. Quem aplica é o dono. Depois de aplicado nasce tudo DESLIGADO: os dois
interruptores (`feature_tempos_justos` e `feature_garantia_pontualidade`) ficam em `false`.


## ATUALIZAÇÃO 06/12/2026 21:15 — versão sem apagar nada (vale por cima do resto deste ficheiro)

A PROPOSTA de 05/12 ficou marcada "SUBSTITUÍDA, NÃO APLICAR" (trocava os gatilhos de `orders`
apagando e recriando; o Supabase pede confirmação humana a isso). Aplicar as 3 partes de
`docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/PARTES.md`, pela ordem e com os md5 de lá.

**O dinheiro não muda em nada:** a garantia continua a dar 200 tokens (1 €) por pedido atrasado
mais de 15 min, pela função oficial `add_tokens`, 1 por pedido, 1 por cliente por dia, teto de
12 000 tokens por mês, desligada de fábrica. Provado na base local que as 3 partes criam
EXATAMENTE o mesmo que a PROPOSTA de 05/12 (funções com corpo e permissões, tabelas, colunas,
índices, políticas, gatilhos, definições): `b14-b15-sem-drop/saida_prova_b15.txt` (130 OK).

- Os 4 gatilhos `zzzzz_pedido_promessa_*` só nascem se ainda não existirem; nada se apaga.
- As permissões fecham-se em cada parte, só nas funções e tabelas NOVAS dessa parte.
- Reverter: `b14-b15-sem-drop/REVERTER_b15.sql`. Prova em rollback:
  `b14-b15-sem-drop/PROVA_EM_ROLLBACK_b15.sql` (dá `RESULT TUDO CERTO | pedidos_na_prova=2 ...`).

## Lista fechada do que mexe em dinheiro

Só uma coisa dá dinheiro a alguém: a **garantia de pontualidade**.

- **Quem recebe:** o cliente do pedido.
- **Quanto:** 200 tokens, que valem 1,00 € (1 token = 0,005 €). São tokens normais: validade de
  60 dias, usam-se como os outros (o cliente gasta no máximo metade do valor dos tokens que tem).
- **Quando:** o pedido foi entregue mais de 15 minutos depois do FIM do intervalo prometido. A
  promessa é a que o servidor gravou no momento do pedido (o cliente não a consegue mudar).
- **Por que função oficial:** `add_tokens(cliente, 'client', 200, 'garantia-pontualidade-<pedido>')`.
  É a mesma função que dá os tokens da entrega. Não há nenhum INSERT nem UPDATE direto em
  `bora_tokens`, carteiras ou razão.
- **Quem corre:** um cron de 5 em 5 minutos (`garantia_pontualidade_processar`), sobre pedidos já
  entregues. Não é um gatilho na entrega: um erro aqui nunca impede uma entrega.

Nunca recebe: pedido agendado, pedido de teste, conta de demonstração, pedido em que o estafeta
reportou "cliente não atende" ou "morada errada", pedido sem promessa gravada (feito com os tempos
justos desligados), pedido para levantar na loja, favor, loja parceira por marcação.
A loja NÃO tira um pedido da garantia a adiar (ver "Decisão: os botões + minutos", mais abaixo).

### O que a proposta cria ou muda no servidor (lista completa)

- **Tabelas novas (6), todas com RLS e sem escrita para a app:** `tempos_justos_lojas`,
  `tempos_justos_corridas`, `tempos_justos_referencias`, `tempos_justos_erros`, `pedido_promessas`,
  `garantia_pontualidade_pagamentos`.
- **Tabelas que já existiam:** em `bora_tokens` entra uma linha por pagamento, SÓ pela função
  oficial `add_tokens`; em `platform_settings` entram 19 definições novas (categoria
  `tempos_justos`); em `in_app_notifications` e no push entram os avisos ao cliente, pela função
  oficial `_pedido_avisar_cliente`; em `admin_notifications` entra o aviso "teto atingido".
  Não escreve em `orders`, `drivers`, carteiras nem razão.
- **Gatilhos novos em `orders` (4):** `zzzzz_pedido_promessa_gravar` (depois de criar o pedido),
  `zzzzz_pedido_promessa_pago` (quando o MB WAY / cartão fica pago), `zzzzz_pedido_promessa_adiar`
  (depois de a loja mudar a hora de pronto) e `zzzzz_pedido_promessa_avisar` (o aviso ao cliente,
  no fim da transação). Todos apanham qualquer erro e registam-no: nunca fazem falhar o pedido,
  o pagamento nem a loja.
- **Funções novas (25):** as de dentro (`_tj_*`, `_promessa_aplica`, `_tempos_justos_pedidos`,
  `_promessa_entrega_calcular`, `_promessa_espera_pagamento`, `_pedido_promessa_registar`,
  `_pedido_promessa_gravar`, `_pedido_promessa_pago`, `_pedido_promessa_adiar`,
  `_pedido_promessa_avisar`, `_garantia_pontualidade_estado`) fechadas a todos;
  `promessas_entrega` (aberta também antes do login, só devolve minutos por loja);
  `promessa_do_pedido` (dono do pedido ou admin); `tempos_justos_recalcular` e
  `garantia_pontualidade_processar` (admin ou cron); `admin_tempos_justos_painel`,
  `admin_tempos_justos_referencia_gravar` e `admin_tempos_justos_referencia_apagar` (admin).
- **Função que já existia e muda (1, só leitura de dinheiro):** `fecho_contabilista_extras` (o
  fecho do contabilista) ganha UMA linha no CASE das origens dos tokens:
  `when bt.source_order_id like 'garantia-pontualidade-%' then 'garantia_pontualidade'`. Não muda
  nenhum valor: só tira estes tokens de "outros" e põe-nos na linha deles. A PROPOSTA lê a
  definição que estiver no ar e acrescenta só esta linha (se não a encontrar exatamente uma vez,
  não mexe).
- **Crons novos (2):** `tempos-justos-recalcular` (todas as noites, 03:40 UTC) e
  `garantia-pontualidade` (de 5 em 5 minutos). Só este último dá tokens.

O resto do bloco **não mexe em dinheiro**: o robô que mede os tempos, a promessa mostrada ao cliente,
a promessa gravada no pedido, o aviso ao cliente quando a loja pede mais tempo, o painel.
Não toca em preços, taxas, comissões, ganhos de estafeta, carteira, Stripe, nem nas duas funções que
repartem o dinheiro do pedido.

## Tetos

| Teto | Valor de fábrica | Onde está |
|---|---|---|
| Por pedido | 1 pagamento | chave primária da tabela dos pagamentos + chave única dos tokens |
| Por cliente | 1 pagamento por dia (dia de Lisboa) | índice único na tabela dos pagamentos |
| Por mês, todos os clientes | 12 000 tokens = 60 € | definição `garantia_pontualidade_teto_mensal_tokens`, lida com o cron fechado a uma corrida de cada vez |
| Tokens por pedido | 200 (o servidor nunca dá mais de 1000, mesmo que o painel diga outra coisa) | limite dentro da função |
| Teto do mês | o servidor nunca aceita mais de 200 000 tokens (1000 €), mesmo que o painel diga outra coisa | limite dentro da função |

Ao chegar ao teto do mês: não paga, regista o pedido como "teto_mensal" e deixa UM aviso por mês na
caixa do painel admin.

A garantia desliga-se sozinha (não paga, regista "garantia_desligada" com o motivo) enquanto:
o robô não tiver 7 dias de dados; houver menos de 10 pedidos com promessa nos últimos 7 dias;
ou menos de 85% desses pedidos tiverem chegado a horas. As contas são do servidor e aparecem no painel.

## Pior caso em euros por dia

- **Com os valores de fábrica:** 60 € num só dia, se 60 clientes diferentes tivessem um pedido
  atrasado nesse dia. Aí o teto do mês fica gasto e não paga mais nada até ao mês seguinte.
  Ou seja: pior dia 60 €, pior mês 60 €.
- **Com o movimento de hoje** (cerca de 1 entrega por dia): no máximo 1 € a 2 € por dia.
- **Se alguém mexer mal nas definições do painel:** o servidor limita a 1000 tokens (5 €) por pedido
  e a 1000 € por mês. Só um admin muda definições, e cada mudança fica no registo de auditoria.
- Os tokens só custam dinheiro quando o cliente os gasta, e caducam em 60 dias.

## Como se reverte, passo a passo

1. Desligar (pára logo, no próximo cron):
   `update public.platform_settings set value = 'false'::jsonb where key = 'feature_garantia_pontualidade';`
   (ou o interruptor no painel: Tempos justos e garantia).
2. Parar os crons: `select cron.unschedule('garantia-pontualidade');` e
   `select cron.unschedule('tempos-justos-recalcular');`
3. Tirar os gatilhos de `orders`: `drop trigger if exists zzzzz_pedido_promessa_gravar on public.orders;`,
   `drop trigger if exists zzzzz_pedido_promessa_pago on public.orders;`,
   `drop trigger if exists zzzzz_pedido_promessa_adiar on public.orders;` e
   `drop trigger if exists zzzzz_pedido_promessa_avisar on public.orders;`
3b. Fecho do contabilista de volta ao que era (os tokens da garantia voltam a "outros"): o bloco
   comentado no cabeçalho da PROPOSTA ("fecho do contabilista: tirar só a linha acrescentada").
   Conferido por SELECT no texto real de produção: tirar a linha devolve a função letra a letra.
4. Tokens já dados: a lista está em `garantia_pontualidade_pagamentos` (estado "pago", com o
   `token_id`). Anulam-se um a um pela função oficial `admin_revoke_token_grant(token_id, 'motivo')`.
   ATENÇÃO: esta função só aceita uma sessão de admin (é a do botão de anular no painel, ecrã dos
   tokens do cliente); chamada por SQL direto recusa com "admin_required". Tokens já gastos pelo
   cliente não voltam (a função recusa com "already revoked/used").
5. As tabelas podem ficar (são histórico). A app volta ao que era só com o interruptor
   `feature_tempos_justos` desligado: cada ecrã mostra o tempo de antes.

## As três maneiras mais prováveis de pagar a mais ou em duplicado, e a prova de que estão fechadas

Dúvida feita em modo degradado: este agente é um subagente e não pode chamar um revisor de contexto
novo. Segunda opinião de outro modelo: saltada (contexto não interativo). Cada dúvida virou uma
afirmação da prova local (`saida_prova.txt`), que é uma tentativa real de fazer pagar a mais.

1. **O mesmo pedido pagar duas vezes** (o cron corre de novo, o pedido volta a "entregue", alguém
   chama a função outra vez).
   Fechado por: uma linha por pedido (chave primária), a chave única dos tokens
   (`garantia-pontualidade-<pedido>`), e uma corrida de cada vez (trinco).
   Prova: "o cron repete (2 vezes): não paga outra vez"; "o pedido volta a entregue segunda vez:
   continua com UM pagamento só"; "mesmo chamando a função oficial outra vez com a chave do pedido,
   ela não dá tokens".

2. **O mesmo cliente receber muitas vezes, ou o mês disparar** (cliente com vários pedidos atrasados,
   dia mau com muitos atrasos, número mal posto no painel).
   Fechado por: índice único "um pago por cliente por dia", teto do mês lido com o trinco fechado,
   limites dentro do servidor, e a garantia que se desliga sozinha abaixo de 85%.
   Prova: "segundo atraso do mesmo cliente no mesmo dia: NÃO paga"; "a regra está na própria tabela
   (23505)"; "teto do mês em 500 e já pagos 400: NÃO paga (teto_mensal)"; "UM aviso por mês";
   "alguém põe 999 999 tokens: o servidor nunca dá mais de 1000"; "com menos de 85% NÃO paga";
   "sem 7 dias de dados NÃO paga".

3. **Pagar um atraso que não é atraso** (promessa forjada pelo cliente, loja que pede mais tempo,
   pedido agendado, de teste, de demonstração, culpa do cliente).
   Fechado por: a promessa é escrita só pelo servidor (o cliente não tem permissão de escrita);
   só entra pedido com promessa gravada no momento do pedido; exclusões decididas antes de pagar.
   Prova: "o cliente não consegue escrever em pedido_promessas (42501)"; "a horas, 10 min e 15 min
   certos depois do fim: NÃO paga"; "agendado, teste, demonstração e culpa do cliente: NÃO pagam";
   "cliente normal não chama as funções de dentro (add_tokens, ...)".
   Esta dúvida apanhou um erro verdadeiro durante o trabalho, já corrigido: as funções de dentro
   tinham ficado abertas a quem tem sessão (o Supabase abre por omissão).

Risco que fica (aceite, com teto): um estafeta combinado com um cliente pode demorar a marcar
"entregue" para o pedido contar como atrasado. Vale no máximo 1 € por cliente por dia e 60 € por mês.
O relato "cliente não atende" tem 10 minutos de espera antes de o cron avaliar; se chegar depois
disso, o pedido já foi pago.

## Decisão: os botões "+ minutos" do parceiro

- Quando a loja pede mais tempo e a nova hora (mais a estrada) passa do fim prometido, o fim
  MOSTRADO ao cliente anda para a hora nova e o cliente é avisado (sininho, push e página do pedido).
- Para a GARANTIA o fim só anda até um teto: **+15 minutos no total por pedido**
  (`tempos_justos_adiamento_teto_min`). A loja não anula a garantia a adiar. Prova: "mesmo com +70 min
  mostrados, a garantia conta pelo fim original +15".
- **De fábrica não há exceção nenhuma** (mudado na revisão de dinheiro, ver abaixo): por muito que
  a loja adie, o pedido continua na garantia e conta pelo fim original +15. Prova: "de fábrica, a
  loja que adiou 3 horas NÃO anulou a garantia: o cliente recebe os 200 tokens".
- Fica um botão para o Danilo, desligado: a definição `tempos_justos_hora_marcada_min` (0 = nunca).
  Se ele lá puser 60, o pedido em que a loja marca o "pronto" para mais de 60 minutos depois do fim
  prometido passa a contar como encomenda com hora marcada e sai da garantia e da percentagem.

## Revisão de dinheiro (05/12/2026)

Quem fez não foi quem conferiu. O revisor refez as contas, voltou a correr a prova e mudou três coisas:

1. **A loja deixava de pagar garantia se adiasse mais de 1 hora.** A primeira versão tirava da
   garantia o pedido em que a loja marcava o "pronto" para mais de 1 hora depois do fim prometido.
   O adendo 3 (ponto 6) diz o contrário: o adiamento da loja nunca pode anular a garantia. E "1 hora"
   era um número que ninguém decidiu. Agora, de fábrica, a loja nunca tira um pedido da garantia;
   o número ficou numa definição, a 0, para o Danilo decidir.
   **Para o Danilo decidir:** há lojas de comida que aceitam um pedido e marcam o pronto para horas
   depois (aconteceu pelo menos uma vez em produção: pronto 3 h 40 depois do pedido). Com a regra de
   fábrica, esse cliente recebe 1 € se a garantia estiver a pagar. Se não for isso que queres, põe
   60 na definição.
2. **A percentagem "a horas" contava pedidos de contas de demonstração.** Esses pedidos andam
   sozinhos e chegam sempre a horas: podiam fazer a garantia ligar-se com números que não são de
   clientes verdadeiros. Agora ficam de fora (como já ficavam de fora das medições do robô).
3. **A função que paga só corre no modo normal da base (READ COMMITTED).** Noutro modo podia ler a
   soma do mês desatualizada e passar do teto; agora recusa correr. O cron e o painel usam o modo normal.

Contas refeitas à mão, todas a bater: 200 tokens × 0,005 € = 1,00 €; teto 12 000 tokens × 0,005 € =
60,00 €; pior dia 60 clientes × 1,00 € = 60 € (e o mês fica gasto); limites do servidor 1000 tokens
= 5,00 € por pedido e 200 000 tokens = 1000 € por mês.

Prova acrescentada (`prova_revisor.sql`, `correr_prova_revisor.sh`, saída em `saida_prova_revisor.txt`):
- **Corrida:** duas ligações ao mesmo tempo sobre os mesmos 6 pedidos atrasados, com o teto só com
  espaço para 4: a segunda esperou 3 s pela primeira e não pagou nada; ficaram 4 pagos e 2 no teto.
  Depois quatro ligações juntas sobre 3 atrasados novos com espaço para 1: pagou-se 1 só.
- **Fronteira do teto:** paga até bater exatamente no teto (600 de 600; 800 de 800); com o teto 1
  token abaixo (799) já não paga; teto a 0 não paga nada; teto mal escrito, vazio ou com dígitos a
  mais vale 12 000 e nunca "sem teto"; negativo conta como 0.
- **Fronteira do dia:** o mesmo cliente com atrasos às 23:58 de anteontem e às 23:50 de ontem recebe
  os dois (dias de Lisboa diferentes); um terceiro às 23:58 de ontem não recebe.
- O gatilho dos "+ minutos" com erro não faz falhar a mudança de hora da loja.

Coisas que ficavam como estavam (1.ª revisão) e que a 2.ª ronda corrigiu: ver a secção seguinte.

## Para ligar (só com o "autorizo" do Danilo, com data)

1. Aplicar a proposta. 2. Ligar `feature_tempos_justos` e deixar o robô juntar 7 dias de dados.
3. As referências de restaurante e supermercado já estão conferidas com produção (06/12);
farmácia, festas, loja e beleza têm menos de 8 entregas e continuam "a conferir". 4. Só então ligar
`feature_garantia_pontualidade`; mesmo ligada, só paga quando os números do painel o permitirem.

## Revisão de dinheiro · correções da 2.ª ronda (06/12/2026)

Notas do revisor (e2e_log 23472 e 23740) e o que se fez. Ficheiro da proposta:
`supabase/migrations/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql` (abaixo "PROPOSTA").
Prova: `correr_prova.sh` passou com **99 afirmações OK** (eram 83; 16 novas, secções 3 e 9 de
`prova_b15.sql`) mais o bloco de rollback; `correr_prova_revisor.sh` continua com **24 OK** e a
corrida. Saídas em `saida_prova.txt` e `saida_prova_revisor.txt`.

1. **Tokens da garantia caíam em "outros" no fecho do contabilista.**
   Feito: parte 11 da PROPOSTA (`do $fecho$`, linhas 1252–1288) acrescenta UMA linha ao CASE de
   `fecho_contabilista_extras` (função de outra área, por isso aditivo: lê a definição do ar,
   acrescenta só a linha, não mexe se não encontrar o sítio exatamente uma vez). O e-mail
   (`fecho-mensal-contabilista`) e o painel já mostram origens novas sem mudar.
   Prova: "FECHO: a PROPOSTA (aplicada 2 vezes) acrescentou a linha da garantia UMA vez" e "os
   tokens da garantia aparecem em garantia_pontualidade (tokens e euros certos) e outros fica só
   com o que é mesmo outro" (`prova_b15.sql`, 9.3). Além disso, por SELECT de só leitura sobre o
   texto REAL de produção: o sítio aparece 1 vez, a função ganha 100 caracteres (a linha) e
   tirando-a volta igual letra a letra.

2. **O relógio contava desde a criação e incluía a espera do MB WAY.**
   Feito: `_promessa_espera_pagamento` (PROPOSTA:686) diz se o pedido está à espera de aprovação
   (não é dinheiro e `payment_status` é pending/processing); o gatilho de criação não grava nesse
   caso; o gatilho novo `zzzzz_pedido_promessa_pago` (PROPOSTA:741–764) grava a promessa no momento
   em que o stripe-webhook põe `payment_status = 'paid'` (sem tocar no stripe-webhook). Coluna
   `pedido_promessas.relogio_origem` = 'criacao' ou 'pagamento' (PROPOSTA:226). O robô passou a medir
   do mesmo sítio (`pedido_promessas.criado_em` quando existe, PROPOSTA:439), para a promessa e a
   medição contarem igual. Dinheiro e pedidos já pagos ao criar: o relógio continua na criação.
   Prova (9.1): MB WAY por aprovar não tem promessa; aprovado 10 min depois ganha-a nesse momento;
   o que falhou nunca a ganha; dinheiro que passa a pago não mexe; erro no gatilho não impede o
   pagamento; o robô mede 30 min e não 40.

3. **Teto mensal pelo mês da entrega.**
   Regra certa (decidida e escrita): o teto conta pelo **mês de Lisboa em que o token é dado**, que
   é o mês em que o fecho do contabilista o mostra (`bora_tokens.created_at`). O limite "1 por dia
   por cliente" continua pelo **dia de Lisboa da entrega** (é o dia que o cliente viveu o atraso).
   Feito: coluna `garantia_pontualidade_pagamentos.mes_pago` (PROPOSTA:241), preenchida pela função
   com o mês de agora; `garantia_pontualidade_processar` soma por `mes_pago` (PROPOSTA:979 e 1027),
   o estado do painel também (PROPOSTA:938) e o aviso "teto atingido" é o do mês em que se paga.
   Prova (9.2): todas as decisões ficam com o mês corrente; 50 000 tokens com `mes_pago` no mês
   passado não gastam o teto deste mês (paga); 200 tokens dados este mês por uma entrega do último
   dia do mês passado contam para este mês (teto cheio, não paga); o painel soma igual; um aviso só.

4. **A espera do estafeta na loja não se mede.**
   Documentado (sem tocar no despacho): não há carimbo de "cheguei à loja" e `driver_locations` só
   guarda a última posição (sem histórico), confirmado por SELECT ao esquema de produção. A
   "recolha" (estafeta aceitou → saiu da loja) inclui o caminho até à loja E a espera lá; o "total"
   inclui tudo, e é o total que faz a promessa, por isso a espera já está dentro dela. Comentário
   no robô (PROPOSTA, parte 4). Medir a espera à parte exige um botão/carimbo na app do estafeta:
   fica por decidir (abaixo).

5. **Barra do pedido ativo e "Mais rápido" usavam a conta antiga.**
   Feito na app (nada muda com `feature_tempos_justos` desligado):
   - `lib/widgets/barra_pedido_ativo.dart:118`: com a promessa gravada, a barra mostra
     "Chega entre as 13:00 e as 13:15" (o mesmo texto da página do pedido); lida por
     `PromessaEntregaService.doPedido` (linhas 182–216), de novo quando o estado, o pagamento ou a
     hora de pronto mudam.
   - `lib/utils/ordenar_lojas.dart:89`: "Mais rápido" ordena pelo início da promessa do servidor.
   - `lib/widgets/ordem_e_filtros_lojas.dart:61 e 152`: as listas pedem as promessas da morada e
     redesenham quando chegam.
   Prova: `test/nota90_b15_revisao_dinheiro_test.dart` (7 testes verdes) e os testes da barra, das
   listas e da promessa (182 verdes no total).

6. **Aviso duplo no "+ minutos".**
   Causa: `partner_mais_tempo` (produção) muda a hora de pronto e avisa o cliente
   ("O restaurante precisa de mais um pouco") na mesma transação; o gatilho da promessa mandava um
   segundo aviso. Feito: o gatilho que mexe na promessa já não avisa; o aviso passou para um gatilho
   diferido (`zzzzz_pedido_promessa_avisar`, PROPOSTA:840–872) que corre no fim da transação e só
   avisa se a promessa andou E ninguém avisou já nessa transação. `partner_set_ready_at` num
   restaurante (que não avisa) continua a dar UM aviso. Não se mexeu nas funções da loja.
   Prova (9.4): "+ minutos" = 1 aviso (o da loja); dois UPDATE seguidos sem aviso da loja = 1 aviso
   com a hora final; erro no aviso não impede a hora nova da loja. As 3 afirmações antigas da
   secção 5 (um aviso por cada mudança, em transações separadas) continuam a passar.

7. **Referências por tipo eram sementes por conferir.**
   Feito: SELECT de só leitura em produção (parte 2 de `producao_mediana_p80.sql`), 90 dias:
   restaurante 52 entregas, mediana 39,3, P80 53,9 → **40–55** (era 30–40); supermercado 22,
   38,1 / 62,2 → **40–65** (era 45–60); festas 5, 61,7 / 69,2 → **60–70** (sobe; poucos dados);
   farmácia 3, 19,1 / 28,4 → **fica 30–45** (poucos dados, não se encurta); loja e beleza sem
   entregas → ficam 40–55. Regra: início = mediana a 5; fim = P80 a 5 **para cima**.
   PROPOSTA:170–191. Prova: "SEMENTES CONFERIDAS COM PRODUÇÃO" e "SEMENTES REAIS: restaurante sem
   dados promete 40–55, supermercado 40–65" (secção 3). Os casos de regra da secção 3 (iguais aos do
   teste em Dart) continuam com os números redondos antigos, postos pela própria prova logo a seguir.
   Efeito em dinheiro: promessas mais largas = menos atrasos pagos, nunca mais.

### O que muda em dinheiro com esta ronda (lista fechada) e como se reverte

- Nada novo dá dinheiro. Valores iguais: 200 tokens = 1 €, 1 por dia por cliente, teto 12 000
  tokens = 60 € por mês, atraso > 15 min.
- **Relógio do MB WAY começa no pagamento:** a promessa acaba mais tarde nesses pedidos, por isso
  pode pagar MENOS que antes, nunca mais. Reverter: `drop trigger zzzzz_pedido_promessa_pago` e
  pôr de volta o gatilho de criação sem a verificação do pagamento (versão de 05/12 no git).
- **Teto pelo mês em que se dá o token:** o total por mês continua a ser 60 €; só muda a que mês
  conta um pagamento feito na madrugada do dia 1. Reverter: somar por `date_trunc('month', dia_lisboa)`.
- **Sementes reais:** promessas mais largas (restaurante 40–55, supermercado 40–65, festas 60–70):
  menos pedidos contam como atrasados. Reverter: `admin_tempos_justos_referencia_gravar(null, '<tipo>', de, ate)`.
- **Fecho do contabilista:** só muda o nome da linha onde estes tokens aparecem; o total do fecho é
  igual. Reverter: passo 3b acima.

### Fica por decidir

- Medir a espera do estafeta NA loja: precisa de um carimbo "cheguei à loja" na app do estafeta
  (ecrã do mapa, `driver_map_screen.dart`, que outra sessão está a mexer agora) e de o gravar sem
  passar pelo despacho. Não se fez.
- Farmácia, festas, loja e beleza: menos de 8 entregas reais em 90 dias. Voltar a conferir quando
  houver 8.
