# Relatório — missão servidor-leve-2026-12-07

Ramo `ai/2026-12-07-servidor-leve-2` (a partir de `autonomous-night-2026-04-29`). Corrido por uma tarefa agendada do Claude Code na nuvem, sem ninguém a ver, a 07/12/2026 a partir das 05:40 UTC.

**O que não ficou feito, logo à cabeça:** a prova do Bloco 2 (contagens antes/depois com as 4 contas) não correu. O servidor pediu confirmação para o script e ninguém estava lá para dizer que sim; a ferramenta da base de dados ficou parada o resto da corrida. A proposta e o script de prova estão no ramo, prontos para a Claude.ai correr. Pela mesma razão não escrevi a linha no `e2e_log` nem a medição "depois" das escritas em `driver_locations`. Nesta nuvem também não há Flutter (o download do SDK é bloqueado), por isso o `flutter analyze` e os testes ficam a cargo do CI do pedido de revisão.

## Bloco 1 — posição do estafeta sem pesar no tempo real

Escolhi o caminho do travão (5 s + 15 m, padrão Uber/Glovo) e não o Broadcast. Porquê: o travão não muda quem ouve nem o formato da mensagem, por isso o cliente continua a ver o carro mexer pelos dois sítios que já ouvem `driver_locations` (o `DriverLiveFeed` e o canal privado da corrida). O Broadcast obrigava a mudar o servidor e os 6 ecrãs que ouvem ao mesmo tempo, e as versões antigas da app ficavam sem carro no mapa até atualizarem.

O lado do servidor já tinha sido aplicado pela Claude.ai às 05:45 UTC (migração `20261207054501_posicao_estafeta_menos_escritas`): `driver_update_location` deita fora a posição parada (≤ 15 m) ou repetida em menos de 4,5 s, com sinal de vida a cada 25 s. Copiei-a para o repo para o repo ficar igual ao servidor.

Na app ficou o mesmo travão, para nem sair o pedido:
- `lib/utils/travao_posicao.dart` (novo, puro, com teste): nunca mais do que uma escrita a cada 5 s; parado só escreve de 24 em 24 s (sinal de vida, abaixo dos 25 s do servidor e dos 90 s da presença).
- `DriverStore.updateDriverLocation`: o PATCH a `drivers` (que passa pelo gatilho `trg_sync_drivers_to_driver_locations` e escrevia de 5 em 5 s mesmo parado) e a escrita de `orders.driver_lat` usam o travão. O salto grande (> 30 m) continua a furar.
- `DriverLocationPingService.ping`: parado dentro dos 24 s não envia (o servidor deitava fora de qualquer forma).

`driver_locations` **fica** na publicação do tempo real: ainda há ecrãs a ouvi-la (`driver_live_feed.dart`, usado no rastreio da entrega, da corrida TVDE e no mapa do estafeta). Tirá-la deixava o cliente sem o carro a mexer.

Números: a 07/12 às 05:45:13 UTC `driver_locations` tinha 169 096 escritas (UPDATE) e `drivers` 252 312 desde o último reset das estatísticas. Nas últimas 24 h houve 3 467 chamadas a `driver_update_location`, 1 064 a `driver_posicao_segredo` e 6 713 pedidos a `/rest/v1/drivers`. O "depois" mede-se repetindo o mesmo SELECT a `pg_stat_user_tables` umas horas depois de a app nova estar nas lojas.

Teste: `test/servidor_leve_travao_posicao_test.dart` — um minuto parado passa de 12 escritas para no máximo 3; um minuto a andar 30 m de 5 em 5 s mantém as 12 (o carro continua a mexer no mapa).

Achado pelo caminho (não corrigido, só reportado): o gatilho `fn_sync_drivers_to_driver_locations` escreve `driver_locations` com a chave `drivers.id`, e a RPC escreve com `user_id`. Nos estafetas em que os dois são diferentes há duas linhas por estafeta e duas escritas por posição. Vale uma missão própria (cuidado: o matching lê as duas chaves).

## Bloco 2 — regras de acesso repetidas

Proposta no ramo, **não aplicada**: `supabase/migrations/PROPOSTA_20261207_servidor_leve_b2_rls_juntar_regras.sql`. Junta numa só, com OR, as regras do mesmo comando e papel em `orders`, `products`, `restaurants` e `drivers`. `driver_transactions` e `platform_settings` já não tinham regras repetidas. USING novo = OR dos antigos; WITH CHECK novo = OR dos antigos (com o USING quando não havia CHECK), que é exatamente o que o Postgres já fazia. As regras antigas "TO public" partem numa parte `authenticated` (no OR) e numa parte `_anon` com a mesma expressão, para o anónimo ficar igual. As 30 regras permissivas destas 4 tabelas passam a 20.

Prova: `docs/missoes/servidor-leve-2026-12-07/prova_rls_rollback.sql` aplica a proposta dentro de uma transação que acaba sempre em erro (= ROLLBACK) e devolve as contagens de `orders`, `products`, `restaurants` e `drivers` antes e depois, como cliente (`4abf0e49…`), estafeta Valdemir (`e355fde0…`), parceiro (`6d9a1fe4…`) e anónimo. **Não correu** (o servidor pediu confirmação e ninguém respondeu). Se alguma contagem mudar, fica de fora essa tabela.

Nota: as regras partidas deixam de valer para papéis internos que não são anon nem authenticated (ex.: `authenticator`, `dashboard_user`). Nenhum destes lê como si próprio, e o `service_role` passa por cima das regras.

## Bloco 3 — a app não pede o mesmo várias vezes

Nas últimas 24 h (06/12 06:00 → 07/12 06:00): `get_setting` 14 291 chamadas de 44 utilizadores com sessão (cerca de 325 por utilizador por dia, mais os visitantes), `platform_settings` 10 448.

Na app: `lib/services/definicoes_cache.dart` (novo) guarda cada chave de `get_setting` em memória 5 min, junta pedidos iguais feitos ao mesmo tempo e esquece tudo quando a app volta ao primeiro plano. As chaves de dinheiro (preço, taxa, comissão, token, Stripe, cartão, pagamento, gorjeta, carteira…) vão sempre ao servidor: esta missão não toca em preços. Foi ligada em 13 ficheiros (lojas TVDE, limpeza, serviços, sessão, mapa, ETA, GPS parado, visibilidade TVDE, atualização da app, entrada social, rastreio). Ficaram de fora, de propósito: o painel admin (tem de ver sempre o valor real), `payment_service`, `partner_price_rules`, `taxas_cancelamento`, `tip_service`, `ajustes_peso`, `limpeza_qualidade` (preço/hora), `definicoes_publicas` (taxas mostradas ao visitante) e o tempo da oferta do estafeta (zona do despacho). Teste: `test/servidor_leve_definicoes_cache_test.dart` — uma sessão de estafeta com 6 ecrãs × 8 chaves em 10 min faz 16 pedidos em vez de 48 (menos de metade).

Robôs da VPS (só reporto, não mexi): duas máquinas em Python (`Python-urllib/3.12`) — a VPS Hostinger (Frankfurt, 187.124.1.156) e uma máquina NOS em Almada (89.180.57.105, provavelmente o PC). Cada uma, em 3 h: `motor_estado` ~1 060 (de 10 em 10 s), `porteiro_entrada` ~1 070 (só a VPS, de 10 em 10 s), `whatsapp_settings` ~820 (de 13 em 13 s), `whatsapp_saida` / `whatsapp_messages` / `whatsapp_tasks` ~530 cada (de 20 em 20 s). As duas máquinas fazem o mesmo trabalho em duplicado. Há também uma Edge Function (Deno) a ler `platform_settings` 690 vezes em 3 h (de 16 em 16 s).

## Publicação (07/12, 09:50 UTC)

Pedido #121 junto em `autonomous-night-2026-04-29` (commit `fee43591`) pelo `publicar-pedido.mjs`, com os 3 testes verdes (no head `47c3d2d6`: análise 0 erros, testes unitários verdes, varredura de ecrãs no simulador iPhone verde).
- **Web:** publicada (Build & Deploy Web, Cloudflare, verde às 08:4x UTC).
- **Android:** publicado no Play, testes fechados (alpha), versionCode 807 (autoteste dos 3 perfis no emulador verde; AAB enviado às 09:26 UTC).
- **iPhone:** `build-ios` ainda a correr às 09:50 UTC; o resultado vê-se no run 47782339834.

Correção à secção do Bloco 3: o primeiro CI apanhou um erro meu no `DefinicoesCache` (o `whenComplete` devolvia o próprio Future e a segunda leitura ficava pendurada; 7 testes com timeout). A sessão B corrigiu no `47c3d2d6` antes de publicar. Ver também `RELATORIO-sessao-b.md`: foi a sessão B que aplicou o Bloco 1 no servidor, e o meu `prova_rls_rollback.sql` **não se corre** (tranca as tabelas); usar `prova_bloco2_sem_trancas.sql`.

Fica para a Claude.ai (por MCP): correr a prova do Bloco 2 sem trancas e só então aplicar a proposta; medir as escritas de `driver_locations` depois da app nova; escrever a linha no `e2e_log` (fluxo `servidor-leve-2026-12-07`).

## Regras cumpridas

Não mexi em preços, comissões, tokens, Stripe, `dispatch_engine`, `pricing_service.dart` nem `finalizePurchase`. Nada do Bloco 2 foi aplicado em produção.
