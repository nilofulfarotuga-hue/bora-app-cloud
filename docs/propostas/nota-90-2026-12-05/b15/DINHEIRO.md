# ISTO MEXE EM PAGAMENTO/DINHEIRO

Bloco B15 + adendo 3 da missão nota-90 (05/12/2026): tempos justos e garantia de pontualidade.

Nada disto está aplicado. Está tudo num ficheiro de proposta
(`supabase/migrations/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql`), provado numa base
local descartável. Quem aplica é o dono. Depois de aplicado nasce tudo DESLIGADO: os dois
interruptores (`feature_tempos_justos` e `feature_garantia_pontualidade`) ficam em `false`.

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
- **Gatilhos novos em `orders` (2):** `zzzzz_pedido_promessa_gravar` (depois de criar o pedido) e
  `zzzzz_pedido_promessa_adiar` (depois de a loja mudar a hora de pronto). Os dois apanham qualquer
  erro e registam-no: nunca fazem falhar o pedido nem a loja.
- **Funções novas (21):** as de dentro (`_tj_*`, `_promessa_aplica`, `_tempos_justos_pedidos`,
  `_promessa_entrega_calcular`, `_pedido_promessa_gravar`, `_pedido_promessa_adiar`,
  `_garantia_pontualidade_estado`) fechadas a todos; `promessas_entrega` (aberta também antes do
  login, só devolve minutos por loja); `promessa_do_pedido` (dono do pedido ou admin);
  `tempos_justos_recalcular` e `garantia_pontualidade_processar` (admin ou cron);
  `admin_tempos_justos_painel`, `admin_tempos_justos_referencia_gravar` e
  `admin_tempos_justos_referencia_apagar` (admin). Nenhuma função que já existia é alterada.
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
3. Tirar os gatilhos de `orders`: `drop trigger if exists zzzzz_pedido_promessa_gravar on public.orders;`
   e `drop trigger if exists zzzzz_pedido_promessa_adiar on public.orders;`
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

Coisas que ficam como estão e convém saber:
- O relógio da promessa começa quando o pedido é criado. No MB WAY o pedido nasce antes de o cliente
  aprovar o pagamento (em produção demora cerca de 1 minuto): esse minuto conta contra a promessa.
  O robô mede os tempos reais do mesmo modo, por isso a promessa já o inclui.
- O teto do mês conta pelo mês em que o pedido foi ENTREGUE. Um pedido entregue no último dia do mês
  e pago pelo cron já depois da meia-noite conta para o mês da entrega.
- No fecho mensal do contabilista (`fecho_contabilista_extras`) estes tokens aparecem em "outros":
  a função não conhece a chave `garantia-pontualidade-…`. Não se mexeu nela (fora do bloco).

## Para ligar (só com o "autorizo" do Danilo, com data)

1. Aplicar a proposta. 2. Ligar `feature_tempos_justos` e deixar o robô juntar 7 dias de dados.
3. Conferir as referências por tipo de loja (estão marcadas "a conferir"). 4. Só então ligar
`feature_garantia_pontualidade`; mesmo ligada, só paga quando os números do painel o permitirem.
