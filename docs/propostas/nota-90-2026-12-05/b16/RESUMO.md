# B16 · Saúde da loja e relatórios (nota-90, 06/12/2026)

Ramo `ai/2026-12-06-nota-90-b16`. Só leitura: não mexe em pedidos, dinheiro,
ledger, tokens nem zonas protegidas (não houve nada para `POR-DECIDIR.md`).

## O que faz

**App do parceiro (PT-PT)** — separador "Loja" → cartão "Saúde da loja"
(`lib/screens/partner/partner_saude_loja_screen.dart`, entrada
`SaudeLojaEntradaCard` em `partner_dashboard_screen.dart`). Período de 7 ou 30
dias, sempre comparado com o período anterior do mesmo tamanho:

- pedidos, faturação, ticket médio, cancelados, clientes novos e que voltaram
  (com a variação em % face ao período anterior);
- tempo de aceitação e de preparação;
- vendas por hora (hora de Portugal) e por dia da semana (barras);
- cancelamentos e motivos;
- pratos vistos e pouco pedidos (o funil que já existe: `product_view_daily`);
- avaliações (média e quantas de cada estrela);
- **3 conselhos simples tirados dos números, por regras, sem IA**
  (`conselhosSaudeLoja` em `lib/models/saude_loja.dart`): cancelamentos acima
  de 15 %, aceitação acima de 5 min, preparação acima de 25 min, nota abaixo de
  4,3, prato muito visto e pouco pedido, queda de 20 % nos pedidos, nenhum
  cliente a voltar, hora de pico, subida de 20 %; se faltar, conselhos gerais;
- **Exportar CSV** (separador `;`, vírgula decimal) e **Exportar PDF** (o pacote
  `pdf`/`printing` já estava no pubspec), pelo `AdminExportService` que já existe.

Um só laranja no ecrã (o ícone dos conselhos); verde `AppColors.primary` no resto.

**Painel admin (PT-BR)** — **Parceiros → Saúde das lojas**
(`lib/screens/admin/admin_saude_lojas_screen.dart`, entrada
`parceiros_saude_lojas` em `admin_menu_registry.dart`):

- ver: as lojas com pedidos, **pior primeiro**, pela nota de saúde 0–100
  (100 − 50 × taxa de cancelamento − até 20 pela aceitação acima de 5 min − até
  20 pela avaliação abaixo de 4,5 − até 10 pela queda de pedidos); toque abre o
  detalhe com cada termo explicado;
- ligar/desligar: a página do parceiro (`feature_saude_loja`);
- configurar: período 7 ou 30 dias;
- exportar: CSV da lista.

## Interruptor

`platform_settings.feature_saude_loja` — nasce **DESLIGADO**:
- na app: `InterruptoresApp.saudeLoja`, valor de recurso `false`;
- na PROPOSTA SQL: `insert ... 'false'::jsonb ... on conflict do nothing`;
- na lista do painel (`kInterruptoresApp`) e no teste de paridade
  (`test/adendo4_habituais_avaliacao_funil_mapa_test.dart`, conjunto `doCodigo`).

Desligado, o parceiro recebe `{ok:false, error:'desligado'}` e o cartão não
aparece; o admin continua a ver.

## PROPOSTA (não aplicada em produção)

`supabase/migrations/PROPOSTA_20261206_nota90_b16_saude_loja.sql`:

- `_loja_saude_numeros(loja, de, ate)` — interna, fechada a `public`, `anon` e
  `authenticated`;
- `loja_saude(loja, dias, ate)` — `security definer`, só a própria loja
  (`restaurants.user_ = auth.uid()` OU `restaurants.user_id = auth.uid()`) ou
  `is_admin()`; fechada a `anon`, aberta a `authenticated`;
- `admin_lojas_saude(dias, ate)` — só `is_admin()`; fechada a `anon`.

Nenhuma tabela nova (por isso não há RLS nova a ligar). Pedidos de teste
(`is_test_order`) não contam; lojas de demonstração ficam fora da lista do admin.
Desfazer: no topo do ficheiro.

## Prova

`docs/propostas/nota-90-2026-12-05/b16/`:

- `00_base_local.sql` — o mínimo das tabelas reais, com nomes/tipos lidos de
  produção (`information_schema.columns`);
- `01_amostra_jyosmi.sql` — os pedidos, eventos de estado e vistas **reais** da
  loja Jyosmi Sushi, lidos de produção por SELECT (ids de cliente trocados por
  md5, itens só com productId e quantidade, sem moradas/nomes/telefones);
- `prova_b16.sql` + `correr_prova.sh` → `saida_prova.txt`: **48 OK**, PROPOSTA
  aplicada duas vezes (idempotente). Prova portas fechadas (anon, cliente,
  outra loja, interna), interruptor, cada número de uma loja de brincar contado
  à mão, admin pior primeiro, e a loja real;
- `producao_select.sql` → `producao_resultados.txt`: a conta da Jyosmi feita por
  SELECT direto em **produção**, escrita sem usar as funções novas.

**Pronto: números de uma loja real batem com SELECT direto.** Jyosmi Sushi, 30
dias até 2026-12-06 18:00 UTC — produção (SELECT direto) = `loja_saude` (base
local, mesmos dados): pedidos 11, entregues 11, cancelados 0, faturação 336,55 €,
ticket médio 30,60 €, clientes novos 5, repetidos 2, aceitação 1,8 min,
preparação 24,2 min (9 pedidos), avaliações 0, hora de pico 20h, prato ts10 com
11 vistas na amostra (12 em produção à noite: alguém voltou a ver o prato).

Flutter: `test/nota90_b16_saude_loja_test.dart` (21 testes: modelo, conselhos,
CSV, ecrã do parceiro, interruptor, admin, menu) verde; `test/l10n_*` verdes;
os 63 testes que mencionam os ficheiros mexidos verdes; `flutter analyze` sem
avisos novos. Traduções: `tool/l10n/traducoes/pt-en-53-nota-90-b16.json`.

## O que falta

1. Aplicar a PROPOSTA em produção (com a ordem do Danilo) e depois ligar
   `feature_saude_loja` no painel.
2. Definições a confirmar com o Danilo: "faturação" é a soma de
   `orders.subtotal` (valor dos produtos) dos entregues — não é o que a loja
   recebe depois da comissão (isso continua no acerto semanal); "preparação" vai
   da aceitação até a loja chamar o estafeta (ver a revisão abaixo).
3. As avaliações das lojas em produção são poucas (10 em 4 lojas, nenhuma da
   Jyosmi), por isso a nota da avaliação pesa pouco por agora.
4. Ligar ao relatório semanal da outra sessão e ao assistente do parceiro (B23).

## Revisão (06/12/2026) — os 2 problemas que bloqueavam

Os dois eram **reais**. Corrigidos, com prova nova.

### 1. Checkouts nunca pagos contavam como cancelamento da loja — REAL, corrigido

Confirmado em produção por SELECT: os 4 "cancelados" da Jyosmi eram 2 checkouts
com `payment_status='failed'` (21/11) e 2 com `'cancelled_no_charge'` (27/11),
todos com `accepted_at` nulo e sem motivo; em toda a produção, nos últimos 60
dias, 20 dos 41 cancelamentos são deste tipo.

Conserto (PROPOSTA): em `_loja_saude_numeros` (base de pedidos, logo também
cancelados e a taxa do admin), em `cancelamentos` (motivos) e no filtro de lojas
do `admin_lojas_saude`, fica de fora todo o pedido com `payment_status in
('failed','cancelled_no_charge') and accepted_at is null`. Um pedido aceite e
depois cancelado sem cobrança continua a contar (é da loja).

Jyosmi medida de novo: **11 pedidos e 0 cancelados** (antes 15 e 4); a lista
de motivos fica vazia (antes 4 "Sem motivo indicado"); a nota no admin passa a
100. O conselho "4 de 15 pedidos foram cancelados" desaparece (teste novo
"Jyosmi real: não culpa a loja...").

Prova: `00_base_local.sql` ganhou `payment_status` e `accepted_at` (tipos de
produção: text e timestamptz); a amostra tem os valores reais de cada pedido;
`prova_b16.sql` tem checkouts nunca pagos na loja A (não mudam nenhum número) e
na loja B um nunca pago (fora) e um aceite e cancelado sem cobrança (conta) →
loja B 5 pedidos, 4 cancelados, nota 60. `producao_select.sql` foi reescrito com
a definição nova e mostra quantos checkouts saíram.

### 2. "Preparação" incluía a procura e a viagem do estafeta — REAL, corrigido

Conserto: a preparação vai do 1.º `preparing` ao 1.º `callingDriver` ou
`readyForPickup` depois dele. Na app do parceiro o botão "Chamar estafeta já"
(`markReadyForDriver`) põe o pedido em `callingDriver`; é o momento em que a
cozinha diz que está (quase) pronto, antes da procura e da viagem do estafeta.
Intervalos abaixo de 1 min ficam de fora: são lojas sem painel em que a chamada
é automática na aceitação (Continente, McDonald's, Burger King: 0,0 min), que
não medem cozinha nenhuma.

Jyosmi medida de novo: **24,2 min em 9 pedidos** (antes 47,3 min). Em toda a
produção, 30 dias, só a Sabores do Brasil (25,5 min em 5) passa os 25 min do
conselho; antes quase todas passavam. O conselho passou a dizer "Da aceitação
até chamares o estafeta passam X min" (tradução atualizada); no admin a linha
diz "Preparação (da aceitação até a loja chamar o entregador; sem a espera
dele)". O rótulo "Preparação" na app do parceiro ficou, porque agora mede mesmo
a cozinha.

Prova: a amostra tem os eventos `callingDriver` reais da Jyosmi; a loja A
passa a 18,0 min (16 e 20, já sem a espera do estafeta) e a loja B tem uma
chamada automática de 20 s que não conta.

Limite que fica: um `callingDriver` às :00 certos (ex. 18:50:00, 20:04:00)
parece a chamada automática pela hora prometida de pronto; mede o que a loja
prometeu, não o carimbo "pronto" da cozinha. É o melhor sinal que há em
produção (só 1 evento `readyForPickup`).

Testes da revisão: `flutter analyze` limpo nos ficheiros mexidos;
`test/nota90_b16_saude_loja_test.dart`, `test/l10n_*`, paridade e os testes que
mencionam os ficheiros mexidos verdes; prova SQL 48 OK.
