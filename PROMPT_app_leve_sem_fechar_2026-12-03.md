# Missão app-leve-sem-fechar — 03/12/2026

MOTOR: Opus 5.5 (claude-opus-5-5)
PORTA: Claude Code no PC do Danilo (Controlo Remoto, "bora-app-cloud · Danilo"), pasta `C:\Users\danil\Desktop\projetosflutter\bora_app`, ramo novo `ai/2026-12-03-app-leve` a partir de `autonomous-night-2026-04-29`. Precisa do PC por causa do emulador.
e2e_log: fluxo `app-leve-sem-fechar-2026-12-03`, um passo por bloco (estado + prova).

Regras de sempre, sem exceção: invoca primeiro o orquestrador CEO-AI em `.claude/skills/ceo-ai/` e segue `protocolo-missao-bora`. Lê `CLAUDE.md`, `business_rules.md` e o plano antigo `docs/missoes/servidor-nao-travar-2026-11-16/B5_B7_plano.md` (a parte B5 é a base do Bloco 3). Zonas protegidas não se tocam (dispatch_engine, pricing_service.dart, finalizePurchase, bora_tokens, webhook Stripe, RLS de orders/wallets/ledger). Preços e fotos não se alteram. Se encontrares outro erro pelo caminho, regista-o no relatório final e no e2e_log, não o corrijas calado. Pagamentos de teste sempre em dinheiro. Painel admin em PT-BR com termos técnicos explicados entre parênteses; app em PT-PT.

## Porque esta missão existe

A cliente Isabel Rebelo (user `4abf0e49-d44b-4356-9e17-9126f5988581`, Samsung Galaxy A20e SM-A202F, Android 11, ~3 GB de RAM, app 1.0.4+771) diz que a app fecha sozinha a toda a hora enquanto faz o pedido no Continente; o Danilo vê o mesmo no telemóvel dele. Ele quer que não volte a acontecer e que a app gaste o mínimo de bateria e memória, sobretudo em Android antigos.

Investigado pela Claude.ai por MCP e leitura do código (03/12, 11:30):

1. **Loja inteira na memória.** Ao abrir o Continente, `RestaurantStore.loadFullStoreProducts` (lib/stores/restaurant_store.dart ~146) puxa TODOS os 19 997 produtos disponíveis (20 páginas de 1000) para a RAM e faz `notifyListeners` a cada página — 20 reconstruções do ecrã enquanto ela já está a rolar. Num telemóvel de 3 GB o Android mata a app por falta de memória. Esta morte não aparece em `debug_crash_logs`, porque esse registo só apanha erros do Dart. Era o B5 de 16/11, que nunca foi feito.
2. **Fotos do Continente bloqueadas.** 12 299 produtos do Continente têm a foto em `www.continente.pt`, que agora responde 403 ao telemóvel. Só a Isabel gerou 665 erros desde 30/11 (até 44 por minuto; hoje das 09:57 às 10:42, depois de ela pedir às 10:02). No iPhone também (Ricardo, 29/11). O proxy `lib/utils/image_proxy.dart` só atua na web; na web o `/img` deu 502 a 20/11.
3. **Cada foto falhada vai ao servidor.** `_logCrashToSupabase` (lib/main.dart ~403) chama a RPC `log_client_crash` por cada imagem que falha → centenas de pedidos de rede por sessão = bateria, dados e servidor.
4. **Fotos sem guardar.** 96 usos de `Image.network`/`NetworkImage` (sem cache em disco), contra 22 de `CachedNetworkImage`; só 10 sítios com `cacheWidth`/`memCacheWidth`; `imageCache` sem limite ajustado. Os piores: `store_products_screen.dart` (5), `restaurant_menu_screen.dart` (5), `home_feed.dart`, `global_search_screen.dart`, `product_detail_screen.dart`. O erro da Isabel vem de `NetworkImage._loadAsync`, ou seja, de um destes ecrãs.
5. **Todos os clientes ligados ao vivo à tabela products inteira** (`_subscribeProductsRealtime`, canal `products_channel`, 63 346 produtos). Cada mudança de catálogo (robôs de preço, importações) chega a todos os telemóveis e reconstrói o ecrã.
6. **Relógios que continuam a correr**: 79 `Timer.periodic` no código (ex.: carrossel da home de 6 em 6 s, sino de 30 em 30 s, heartbeat, atalho de trabalho em curso). Falta confirmar quais param quando a app vai para segundo plano ou o ecrã não está visível.

## Bloco 0 — Medir antes de mexer (prova de partida)

- Cria um emulador "telemóvel fraco": Android 11 (API 30), 2 GB de RAM, ecrã 720p. Instala a build atual.
- Abre o Continente, rola 5 min por 10 secções, usa a lupa. Mede com `adb shell dumpsys meminfo pt.boraapp.bora` (pico de PSS) e conta quantos pedidos saem para o Supabase e para continente.pt. Tenta reproduzir o fecho; depois do fecho, `adb shell dumpsys activity exit-info pt.boraapp.bora` diz a causa (LOW_MEMORY, CRASH, ANR).
- Confirma o 403 do Continente pedindo uma foto com o mesmo cabeçalho que a app usa. Testa também pelo `/img` do site.
- Mede bateria: `adb shell dumpsys batterystats --reset`, 15 min de uso, e `dumpsys batterystats pt.boraapp.bora` (wakelocks, rede, CPU).
- Grava os números no e2e_log (passo B0). São eles que provam o "depois".

## Bloco 1 — Saber sempre porque a app fechou

- No arranque da app Android, lê o último `ApplicationExitInfo` (Android 11+, por um canal de plataforma pequeno em Kotlin) e, se o motivo for LOW_MEMORY, CRASH, CRASH_NATIVE ou ANR, regista UMA linha em `debug_crash_logs` (screen = `saida_app`, extra = motivo, pss, rss, descrição). No iPhone e Android antigos: marca "app aberta" ao arrancar e limpa ao fechar normalmente; se ao abrir a marca ainda lá estiver, regista "fecho inesperado".
- Painel admin, ecrã de crashes existente (`admin_crash_logs_screen.dart`): separador "Fechos da app (saída inesperada)" agrupado por telemóvel e motivo, em PT-BR.

## Bloco 2 — Não inundar o servidor com erros de fotos

- Em `_logCrashToSupabase`, erros de carregar imagem (`NetworkImageLoadException`, "HTTP request failed" em image codec) deixam de ir um a um: junta por sessão e manda no máximo 1 resumo por domínio a cada 10 min (quantas falharam, código, exemplo).

## Bloco 3 — Lojas grandes por partes (causa principal do fecho)

- Faz o B5 do plano de 16/11: RPC `loja_secoes` (secções + primeiros 12 de cada) e `loja_secao_pagina` (página seguinte por cursor), índice `products (restaurant_id, category, sort_order, id) where is_available`. A app pede as secções ao abrir e carrega cada secção ao rolar; a pesquisa continua no servidor.
- Interruptor em `platform_settings` (`loja_por_partes_ativa`, não financeiro) para voltar ao modo antigo num toque, editável no painel admin.
- Limite de memória: só a loja aberta fica na RAM; ao sair, liberta-se.
- Atenção à lição do build 288: os ecrãs que montam categorias sobre o que já desceu têm de passar a ler das secções, senão as categorias partem.
- Vale para todos os mercados grandes (Continente, Auchan, Intermarché, Pingo Doce, Mercadona, Leroy Merlin).

## Bloco 4 — Fotos leves e que aparecem

- Fotos do Continente no telemóvel: decide pela prova do B0. Se o `/img` funciona, o telemóvel passa a usar o proxy para os domínios que bloqueiam. Se não funciona, consertá-lo ou copiar as fotos (iguais, sem editar) para o nosso Storage por um trabalho em segundo plano e trocar o `photo_url`, com backup da coluna antes. A foto não pode mudar, só o sítio de onde vem.
- Troca `Image.network`/`NetworkImage` por `CachedNetworkImage` nos ecrãs do cliente, sempre com `memCacheWidth` igual ao tamanho mostrado (× densidade do ecrã) e espaço reservado leve.
- Limites do `imageCache` no arranque; mais baixos quando o telemóvel tem pouca RAM (ex.: 60 MB e 150 imagens abaixo de 4 GB).

## Bloco 5 — Bateria e trabalho escondido

- Cliente deixa de ouvir a tabela products inteira: ouve só a loja aberta (filtro `restaurant_id`), ou relê ao entrar na loja. O canal `restaurants_channel` fica, mas só atualiza o que está no ecrã.
- Revê os 79 `Timer.periodic`: os do cliente param quando a app vai para segundo plano ou o widget sai do ecrã (carrossel da home, sino, heartbeat do cliente, atalho de trabalho). Os do estafeta/parceiro que têm de correr em segundo plano mantêm-se; não mexer na chamada persistente nem no GPS do estafeta em entrega.
- Confirma que o cliente não pede GPS contínuo (`client_live_location_service`) fora de um pedido ativo.
- Animações em `repeat()` param fora do ecrã.

## Bloco 6 — Provar o depois e publicar

- Repete exatamente as medições do B0 no emulador fraco e no Android normal. "Pronto" é: 10 min seguidos no Continente (rolar, secções, lupa, carrinho, pedido em dinheiro) sem a app fechar; pico de memória pelo menos 40% abaixo do B0; fotos do Continente a aparecer no telemóvel; zero rajadas de 403 em `debug_crash_logs`; menos pedidos de rede por minuto e menos wakelocks que no B0. Números antes/depois no e2e_log.
- `flutter analyze` com 0 erros, testes verdes, Juiz limpo.
- Junta o código ao ramo `autonomous-night-2026-04-29` e publica nas 3: Play Store, Apple e web. Verifica nas 3. O versionCode quem sobe é o CI, nunca à mão.
- Termina com o envio para o servidor: `git push origin autonomous-night-2026-04-29`.
- Relatório final curto em português simples: "fiz isto, falta isto", e a lista de outros erros encontrados.

/ctx doctor
/ctx stats
