# Robô novo num canal (Facebook, Instagram, WhatsApp, Telegram, email)

Entrou na melhoria da semana de 20/12/2026. Cicatriz: a 14/12 o robô do Facebook foi ligado com um token de Página
sem as permissões `pages_read_engagement`, `pages_messaging` e `instagram_manage_messages`; tentou 11 vezes por
canal e encheu o `e2e_log` com 33 linhas `bloqueado` (Meta HTTP 403, código 230) numa hora.

Antes de ligar:
1. Conferir o token com a leitura do próprio serviço (Meta: `debug_token` → lista `scopes`; Telegram: `getMe`;
   WhatsApp/WAHA: estado da sessão). Comparar com as permissões que o robô usa em cada canal.
2. Falta uma permissão: o canal fica desligado, escreve-se UMA linha `bloqueado` com o nome da permissão em falta e
   o pedido vai para `melhoria-semanal-propostas` (pedir permissões à Meta é do Muse/Danilo). Os outros canais seguem.
3. Ligado: ao primeiro erro de permissão (403, código 10/200/230 da Meta, 401), o robô para esse canal e grava uma
   linha só; nunca repete o mesmo pedido à espera que passe.

Provar com o conteúdo da resposta (lista de `scopes`), não com o HTTP 200 da chamada (skill
`anti-falso-positivo-involucro`).
