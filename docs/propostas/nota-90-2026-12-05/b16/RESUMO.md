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
- `prova_b16.sql` + `correr_prova.sh` → `saida_prova.txt`: **46 OK**, PROPOSTA
  aplicada duas vezes (idempotente). Prova portas fechadas (anon, cliente,
  outra loja, interna), interruptor, cada número de uma loja de brincar contado
  à mão, admin pior primeiro, e a loja real;
- `producao_select.sql` → `producao_resultados.txt`: a conta da Jyosmi feita por
  SELECT direto em **produção**, escrita sem usar as funções novas.

**Pronto: números de uma loja real batem com SELECT direto.** Jyosmi Sushi, 30
dias até 2026-12-06 18:00 UTC — produção (SELECT direto) = `loja_saude` (base
local, mesmos dados): pedidos 15, entregues 11, cancelados 4, faturação 336,55 €,
ticket médio 30,60 €, clientes novos 5, repetidos 2, aceitação 1,8 min,
preparação 47,3 min, avaliações 0, hora de pico 20h, prato ts10 com 11 vistas.

Flutter: `test/nota90_b16_saude_loja_test.dart` (20 testes: modelo, conselhos,
CSV, ecrã do parceiro, interruptor, admin, menu) verde; `test/l10n_*` verdes;
os 63 testes que mencionam os ficheiros mexidos verdes; `flutter analyze` sem
avisos novos. Traduções: `tool/l10n/traducoes/pt-en-53-nota-90-b16.json`.

## O que falta

1. Aplicar a PROPOSTA em produção (com a ordem do Danilo) e depois ligar
   `feature_saude_loja` no painel.
2. Definições a confirmar com o Danilo: "faturação" é a soma de
   `orders.subtotal` (valor dos produtos) dos entregues — não é o que a loja
   recebe depois da comissão (isso continua no acerto semanal); "preparação" vai
   da aceitação até o pedido sair da loja (inclui esperar pelo estafeta), porque
   não há em produção um carimbo fiável de "pronto" (só 11 eventos
   `partner_mark_ready`).
3. As avaliações das lojas em produção são poucas (10 em 4 lojas, nenhuma da
   Jyosmi), por isso a nota da avaliação pesa pouco por agora.
4. Ligar ao relatório semanal da outra sessão e ao assistente do parceiro (B23).
