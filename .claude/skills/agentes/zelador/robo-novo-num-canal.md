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

## Vigias e guardiões: uma linha por incidente (melhoria da semana de 27/12/2026)

Cicatriz: de 23/12 16:54 a 24/12 14:47 o vigia do WhatsApp da loja (`whatsapp-sempre-ligado`, "separador parado")
escreveu `falhou` de 2 em 2 minutos: 259 das 346 linhas de erro da semana vieram dele, para um só problema.
O alarme afogou os outros e o placar subiu 284% com só 14% mais incidentes reais.

- Um vigia escreve no `e2e_log` só quando o estado MUDA: ok → falhou (uma linha, com a causa) e falhou → ok (uma
  linha `ok` no mesmo fluxo e passo, que fecha o incidente). Enquanto continua igual, só o log local.
- Se o problema dura, no máximo uma linha de lembrete a cada 6 h (com "continua desde HH:MM").
- Vigia novo ou mexido: provar com `-Ensaio`/simulação que 10 voltas seguidas no mesmo estado dão 1 linha só.
