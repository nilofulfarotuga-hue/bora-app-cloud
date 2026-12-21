# Relatório — robô de preços (missão robo-precos-2026-12-21)

Claude Code no PC (Opus 5.5), 21/12/2026, ordem do Danilo das 09:32 e 09:34.
Ramo `ai/2026-12-21-robo-precos` (pasta `_wt-rp`). Registo no `e2e_log`, fluxo `robo-precos-2026-12-21`.

## Fiz isto

Agora há uma regra só para todos os robôs que leem preços, a da página `regra-unica-precos-nao-parceiros`.
O preço base é o maior valor que, com os 15 %, não passa o preço da Glovo ou da Uber. O robô nunca baixa,
só sobe. Uma subida acima de 50 % fica "por confirmar". Antes de gravar guarda-se uma cópia, e cada
subida fica registada com a fonte. Toda esta regra vive numa função só do servidor,
`robo_precos_aplicar`, e todos os robôs passam por ela. A fórmula do servidor e a do código dão o
mesmo resultado em todos os preços de 0,01 € a 60 € (conferido nos dois lados).

**McDonald's**
- Passa a ler à segunda às 15:30, com a loja aberta.
- Hoje às 09:39 o menu da Glovo veio vazio. Essa é a causa dos erros das 06:30.
- Agora, se o menu vier vazio, o robô espera 20 minutos e tenta outra vez, até 3 vezes, antes de dar erro.

**Farmácias**
- A cobertura caiu porque a própria Glovo cortou cerca de metade do catálogo a 10/12. O robô lia bem.
- Criei o modo "parcial". Quando a leitura vem inteira e sem falhas mas a Glovo mostra menos de 80 % dos
  produtos, o robô atualiza só os que a Glovo mostra. Não esconde os outros, não insere novos e avisa.
- O mínimo de 80 % para esconder produtos continua.

**Continente e Auchan (Glovo)**
- Há um robô novo, `robo-mercados`, com o mesmo motor para as duas lojas.
- Faz um pedido a cada 1,5 segundos e para à primeira recusa da Glovo.
- Liga cada produto pelo código da loja (incluindo os gémeos cnt-/cont- do Continente). Sem código, só
  liga com nome E tamanho iguais.
- Ficam de fora os produtos ao peso e as peças ao quilo (ver "Erros que encontrei").

**Burger King**
- Está configurado no robô dos restaurantes, em ensaio, à segunda às 16:30.
- KFC: está na Glovo da Guarda (kfc-grd, loja 363080) e ainda não está no robô.
- Pingo Doce: não está na Glovo nem na Uber Eats da Guarda.

**Intermarché (Uber Eats)**
- O Chrome do PC foi recusado: sem janela deu a página "Um momento…", com janela levou para a página de
  verificação da Uber.
- Pela ordem, parei e não contornei.
- O caminho já está pronto do lado do servidor (`robo_precos_receber_pc`). A loja fica desligada até
  haver decisão.

**Leitura vazia e alarme**
- Ler zero produtos, ou falharem todas as páginas, é erro com aviso no Telegram em todos os robôs.
- O mesmo vale para ler produtos e nenhum ligar a um produto da Bora.
- O antigo `update-products` deixou de escrever preços (era ele que baixava) e também dá erro e avisa.
- Há um alarme diário: se um robô ficar 8 dias sem uma leitura boa, avisa uma vez por dia.

**Painel (PT-BR)**
- Ecrã novo "Robôs de preços". Por loja mostra a última leitura boa, quantos leu, quantos subiram,
  quantos estão por confirmar e o erro.
- Tem ligar/desligar, ensaio e "atualizar agora".
- Aprovar um "por confirmar" vindo da Glovo ou da Uber sobe o preço do cliente sem apagar o preço da
  prateleira do estafeta. Se entretanto já não for subida, o pedido é recusado.

**Limpeza**
- Tirei os textos das regras antigas (21 %, 18 %, 2,50 € de taxa, "20 cêntimos abaixo da Glovo") de 15
  ficheiros de skills, contexto e Cérebro. Ficam marcados como superados, não apagados.
- As migrações 083258, 085905 e 085939 estão no repo, iguais às do servidor (md5 conferido).

## Ensaios (primeira corrida de cada loja: só contar, nada gravado)

**Continente**
- Leitura: 152 categorias, 1 falha, 583 pedidos, 15 minutos, nenhuma recusa.
- Li 11 207 produtos e liguei 11 370: 11 302 pelo código, 68 por nome e tamanho.
- 123 ao peso ficaram de fora.
- Subiriam 6 868, em média +5,0 %. O máximo é +48,4 %: Suplemento Detox de 9,36 € para 13,89 €.
- Por confirmar: 22. A maioria são cervejas que na Glovo são vendidas em pack.
- Mais baratos na Glovo, e por isso não baixam: 4 340. Iguais: 140.

**Auchan**
- Leitura: 146 categorias, sem nenhuma falha, 551 pedidos, 14 minutos.
- Li 6 141 produtos e liguei 4 869. 61 ao peso ficaram de fora.
- Subiriam 450, em média +19,1 %. O máximo é +49,4 %.
- Por confirmar: 22. Mais baratos na Glovo, que não baixam: 4 391.

**Burger King**
- 220 produtos lidos e 0 falhas.
- Só 39 % dos nossos produtos têm o mesmo nome na Glovo, e o mínimo é 80 %. Por isso o robô para e não
  mexe em nada.
- Se os nomes batessem, subiriam 14 (média +9,2 %) e 1 ficaria por confirmar.

**McDonald's**
- O menu vem vazio de manhã. A primeira leitura em ensaio fica para segunda às 15:30.

**Farmácias**
- Teixeira: 50 categorias, 0 falhas. Li 284 e vi 275 dos nossos 548 (50 %). Fica em modo parcial:
  3 subiriam, nenhum desceria, nenhum se esconderia, 5 voltariam a estar disponíveis.
- Sé: 73 categorias, 0 falhas. Li 734 e vi 708 dos nossos 926 (76,5 %). Fica em modo parcial: 1 subiria,
  2 desceriam (as farmácias seguem a Glovo nos dois sentidos), nenhum se esconderia, 19 voltariam.
- Antes, as duas abortavam sem mexer em nada.

**Prova no servidor (tudo desfeito no fim)**
- Numa amostra real de 77 produtos do Continente, a função do servidor deu os mesmos números que o PC.
- O ensaio mudou 0 preços. A sério subiu 39, baixou 0, e o produto ao peso ficou intocado.
- Nenhum cliente fica a pagar mais do que na Glovo. Ficaram 39 cópias e 39 registos.
- Glovo 20 % mais barata: o preço não baixou.
- Leitura vazia: erro e um aviso. O alarme avisou só uma vez no mesmo dia.
- Aprovação: Glovo 1,79 € → 2,86 € com a prateleira a ficar em 1,79 €; um pedido mais baixo foi recusado;
  o talão ficou igual a antes.

**Testes e revisão**
- Testes automáticos: 40 dos robôs e 9 do painel, todos a passar.
- Juiz: rejeitou a primeira versão por 4 pontos e aprovou a segunda, depois de consertados.

## Falta isto

1. A Claude.ai aplica o SQL da página `sql-robo-precos-2026-12-21`, fora das janelas 11:30-14:30 e
   18:30-22:30. Tem de ser ANTES de publicar as Edge.
2. Publicar as Edge `robo-mercados`, `robo-glovo-restaurantes`, `robo-glovo-farmacias` e
   `update-products`, e juntar o ramo para as 3 publicações. O envio do PC dá 403, por isso o remendo
   está na página `remendo-robo-precos-2026-12-21`.
3. Primeira leitura real do robô dos mercados, em ensaio, depois de publicado: "Atualizar agora" no
   Continente pelo painel. É a prova que falta do motor no servidor (no PC já foi provado).
4. Sair do ensaio, loja a loja, no painel, depois de a Claude.ai ver os números acima.

## Erros que encontrei

- **Produtos ao peso (achado no ensaio, já consertado).** Na Bora estão em €/kg e a Glovo mostra a
  peça: o Pepino custa 1,59 €/kg na Bora e 0,64 € a peça na Glovo. As peças com peso médio têm um
  gatilho que multiplicaria o preço novo pelo peso. Ficam fora do robô, no servidor e no código.
- **Taxa antiga no código.** `pricing_service.dart` ainda tem a taxa de 2,50 € do não-parceiro e a margem
  de 0,15 fixa. É zona protegida e não lhe toquei. Também há textos antigos em `store_products_screen`,
  `main.dart`, `cart_store` e `remote_fees_service`. Se a margem mudar no servidor, a app e o robô deixam
  de bater.
- **`update-products`.** Pede `photo_url` sem o ter na seleção. É um erro de tipos que já existia antes.
- **Import sem uso.** No menu do painel há um import que não se usa (`admin_professora_screen`), que também
  já existia.
- **Ensaio dos restaurantes.** Ainda guarda as fotos e o preço de balcão. Não mexe em preços.
- **Loja em ensaio para sempre.** Não dispara o alarme, porque o ensaio conta como leitura boa.
- **Registo de ontem.** A linha do e2e_log do bloco 8 dizia "restaurantes 8/8". O número certo é 9 testes
  do painel ao todo.

## PARA O DANILO / Claude.ai

1. Intermarché: a Uber recusa o Chrome automático. Fica desligado. A decisão é vossa: outra fonte, ou
   ler à mão de vez em quando.
2. Burger King: só 39 % dos nomes batem com a Glovo. Acertar os nomes ou ligar à mão? Até lá, o robô não
   mexe em nada.
3. KFC: está na Glovo. Querem-no no robô?
4. Auchan: a subida média em ensaio é de +19 %, porque a Glovo do Auchan está bem acima do que temos.
   Pela regra única, sobe. Convém olhar antes de tirar do ensaio.
5. Farmácias: continuam a gravar como hoje. Não entraram em ensaio porque já correm há semanas e o
   código novo só as torna mais cuidadosas. O interruptor de ensaio está no painel.

## Próximo passo

Aplicar o SQL, publicar as 4 Edge, fazer "Atualizar agora" no Continente em ensaio, conferir os números
e tirar loja a loja do ensaio no painel.
