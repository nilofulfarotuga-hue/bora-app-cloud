# Missão servidor-leve-2026-12-07

MOTOR: Opus. PORTA: repo bora-app-cloud, ramo novo `ai/2026-12-07-servidor-leve-2` a partir de `autonomous-night-2026-04-29`.
Usa o orquestrador CEO-AI em `.claude/skills/ceo-ai/`.

## Porquê
O Danilo queixou-se a 07/12 de que a app (estafeta, cliente e parceiro) fica a carregar e mostra "tente de novo". O servidor Supabase é Micro (60 ligações, CPU partilhado).
A Claude.ai já fez por MCP, em produção (não refazer, ver `supabase/migrations/20261207*`):
- tarefas do cron juntas em 7 lotes desencontrados (era a causa principal: ~30 a arrancar no mesmo segundo);
- conversão de tokens a aceitar drivers.user_id (caso Valdemir);
- `users` fora do tempo real; espelho de fotos de 30 em 30 min; 2 índices duplicados apagados;
- 245 regras de acesso passaram a `(select auth.uid())` (cópia das antigas em `bkp_policies_20261207`).

O que falta, e é o que esta missão faz:

## Bloco 1. Posições dos estafetas sem pesar no tempo real
`driver_locations` tem ~170 mil escritas e está na publicação `supabase_realtime`; cada escrita passa pelo tempo real.
- Ler onde a app escreve a posição (`driver_update_location`, PATCH em `drivers`, `driver_posicao_segredo`) e onde a ouve (2 sítios com `table: 'driver_locations'`, mais `client_live_locations`).
- Passar a ouvir por canal Broadcast do Supabase (mensagem enviada pelo servidor só a quem segue AQUELE pedido) em vez de Postgres Changes, ou, se for mais simples e seguro, gravar a posição no máximo de 5 em 5 s por estafeta e só com movimento > 15 m (padrão Uber/Glovo). Escolhe o caminho, explica no relatório porquê.
- No fim, tirar `driver_locations` da publicação só se nenhum ecrã a ouvir.
- O cliente tem de continuar a ver o carro/estafeta a mexer no mapa (testar no emulador ou com teste de widget).

## Bloco 2. Regras de acesso repetidas (539 avisos "multiple_permissive_policies")
- Correr `get_advisors performance` e começar pelas tabelas mais usadas: orders, products, restaurants, drivers, driver_transactions, platform_settings.
- Juntar as regras do mesmo comando e papel numa só com OR, sem mudar quem vê o quê.
- Provar com SELECT como 4 contas (cliente, estafeta Valdemir e355fde0-b634-48ba-bce1-e2a4466c4cc2, parceiro, anónimo) que as contagens são IGUAIS antes e depois. Se alguma mudar, voltar atrás nessa tabela.
- Migrações no ramo; NÃO aplicar em produção: a Claude.ai aplica e prova.

## Bloco 3. A app não pede o mesmo várias vezes
- Ver nos logs (edge_logs) quem chama mais: `get_setting` (~1400 em 3 h), `platform_settings` (~1000 em 3 h), `whatsapp_*`, `motor_estado`, `porteiro_entrada` (~1000 cada em 3 h, de 10 em 10 s — devem ser robôs da VPS).
- Na app: guardar `get_setting`/`platform_settings` em memória por 5 min (com reler quando a app volta ao primeiro plano).
- Robôs da VPS: só reportar quais são e com que intervalo; não mexer na VPS.

## Regras
- Não mexer em preços, comissões, tokens, Stripe, dispatch_engine, pricing_service.dart, finalizePurchase.
- Outro erro encontrado pelo caminho: REPORTA no relatório, não corrige por conta própria.
- `flutter analyze` 0 erros e testes verdes antes de enviar.
- Publicar nas 3 (Play, Apple, web) através do pedido de juntar código e do CI de sempre; o versionCode é o CI que sobe.

## Pronto é
- Bloco 1: app publicada nas 3, cliente vê o estafeta a mexer, e `driver_locations` com muito menos escritas por minuto (mostrar o antes e depois).
- Bloco 2: migrações no ramo + tabela de contagens antes/depois iguais.
- Bloco 3: menos de metade das chamadas de `get_setting` por utilizador (mostrar nos logs).
- Relatório final curto em português, em `docs/missoes/servidor-leve-2026-12-07/RELATORIO.md`, e linha no `e2e_log` com fluxo `servidor-leve-2026-12-07`.
- Terminar com `/ctx doctor` e `/ctx stats`, e enviar o código para o servidor (`git push`).
