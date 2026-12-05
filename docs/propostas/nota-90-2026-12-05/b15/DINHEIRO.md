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

Nunca recebe: pedido agendado, pedido com hora marcada pela loja (pronto para mais de 1 hora depois
do fim prometido), pedido de teste, conta de demonstração, pedido em que o estafeta reportou "cliente
não atende" ou "morada errada", pedido sem promessa gravada (feito com os tempos justos desligados),
pedido para levantar na loja, favor, loja parceira por marcação.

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
   Tokens já gastos pelo cliente não voltam.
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
   pedido agendado, de teste, de demonstração, culpa do cliente, encomenda com hora marcada).
   Fechado por: a promessa é escrita só pelo servidor (o cliente não tem permissão de escrita);
   só entra pedido com promessa gravada no momento do pedido; exclusões decididas antes de pagar.
   Prova: "o cliente não consegue escrever em pedido_promessas (42501)"; "a horas, 10 min e 15 min
   certos depois do fim: NÃO paga"; "agendado, teste, demonstração e culpa do cliente: NÃO pagam";
   "HORA MARCADA: NÃO paga"; "cliente normal não chama as funções de dentro (add_tokens, ...)".
   Esta dúvida apanhou dois erros verdadeiros durante o trabalho, já corrigidos: as funções de dentro
   tinham ficado abertas a quem tem sessão (o Supabase abre por omissão), e uma encomenda com hora
   marcada pela loja para o dia seguinte ia contar como atraso.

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
- Exceção: se a loja marca o pronto para mais de 1 hora depois do fim prometido, deixa de ser "mais
  uns minutos" e passa a ser uma encomenda com hora marcada pela loja: fica fora da garantia, como um
  pedido agendado. A loja não ganha nada com isto (quem paga a garantia é o Bora, não a loja) e o
  cliente é avisado da hora nova.

## Para ligar (só com o "autorizo" do Danilo, com data)

1. Aplicar a proposta. 2. Ligar `feature_tempos_justos` e deixar o robô juntar 7 dias de dados.
3. Conferir as referências por tipo de loja (estão marcadas "a conferir"). 4. Só então ligar
`feature_garantia_pontualidade`; mesmo ligada, só paga quando os números do painel o permitirem.
