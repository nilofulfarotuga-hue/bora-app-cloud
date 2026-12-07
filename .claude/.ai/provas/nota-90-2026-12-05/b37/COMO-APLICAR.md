# B37 Casa no automático — como aplicar (precisa-claude-ai)

Missão nota-90-2026-12-05, bloco B37 (06/12/2026). **Nada foi aplicado em produção** (nesta sessão o
MCP Supabase só fez SELECT). Não mexe em dinheiro: nada é cobrado nem comprado pelo SQL; o cabaz
confirmado vai para o carrinho pelo "Pedir de novo" de sempre e o cliente paga no checkout de sempre.

## 1. SQL (uma parte só; sem a palavra DROP; nenhuma permissão do que já existe muda)

| Ficheiro | md5 | sha256 |
|---|---|---|
| `supabase/migrations/PROPOSTA_20261206_nota90_b37_plano_casa.sql` | `1d4dbdd87c2a94a2d01646bc2891d0e2` | `1b8bd33a1cf6e71ea84199b52daa136c76febf2c8b488f428657dcf0c0f3458e` |

- Aplicar com `apply_migration` (nome sugerido `nota90_b37_plano_casa`). Idempotente: aplicar duas vezes
  dá o mesmo (provado). Só `insert ... on conflict do nothing`, `create table/index if not exists`,
  `create or replace function` (só funções NOVAS `plano_casa_*` / `_plano_casa_*`; a 06/12 não existe
  nenhuma: `select count(*) from pg_proc where proname like '%plano_casa%'` = 0), políticas e o cron
  dentro de `DO $$ ... if not exists`, e `revoke` só sobre as três tabelas novas e as funções novas.
- Revisão de 07/12 (segurança): `_plano_casa_int` e `_plano_casa_ligado` são SECURITY DEFINER e em
  produção o default ACL do postgres dá EXECUTE a `authenticated` em toda a função nova. Por isso as duas
  levam agora `revoke ... from public, anon, authenticated` (só as chamam as outras funções do bloco, que
  correm como dono) e `_plano_casa_int` só lê chaves `plano_casa_*` (qualquer outra devolve o recurso):
  um cliente com sessão já não consegue ler definições secretas de `platform_settings` por ela.
  O script de prova recusa a proposta se ela tiver a palavra DROP.
- Lê (não escreve) `orders` (só o pedido antigo do próprio cliente), `cleaning_bookings`,
  `cleaning_plans`, `farmacia_lembretes`, `restaurants`. Escreve só nas três tabelas novas.
- Cria o trabalho pg_cron `plano-casa-tick` (`17 * * * *`), só se não existir. Com
  `feature_plano_casa` = false o tick sai logo (`{"ligado": false}`).
- Depois de aplicar: correr o bloco `do $prova$ ... end $prova$;` do cabeçalho (rollback; tem de dar
  `"veredicto": "PASSA"` com `tipos` = limpeza, cabaz e farmácia — é o "Pronto" do bloco: plano de
  teste com as três coisas no calendário), guardar o ficheiro com o timestamp de produção em
  `supabase/migrations/` e correr `get_advisors` (as três tabelas nascem com RLS ligada).
  O bloco de prova só LÊ um pedido entregue que já existe; escreve (e desfaz) uma linha em
  `cleaning_plans` (sem gatilhos), uma em `farmacia_lembretes` e o cabaz.
- Prova local (Postgres 16 de deitar fora): `prova_local_saida.txt` — **65 verificações OK** (a base local reproduz o default ACL de produção; prova que o cliente leva `permission denied` em `_plano_casa_int` e que uma chave secreta devolve o recurso), bloco do
  cabeçalho = PASSA, aplicar 2 vezes igual, reverter limpo. Correr outra vez:
  `PGHOST=<socket> PGPORT=<porta> PGUSER=postgres ./02_correr_prova_local.sh`.

## 2. Edge Functions

Nenhuma. Os avisos (véspera e domingo) usam o que já existe: `_push_in_app_notification` + a Edge
`notify-client` pelo `net.http_post` com as chaves do vault, como os lembretes da farmácia. Sem IA.

## 3. Ligar e provar

1. Painel → Clientes → "Casa no automático" → Ligado (ou Definições → CLIENTE → `feature_plano_casa`).
2. Conta de teste com um pedido de mercado entregue, app nova (publicada com este ramo): Perfil →
   "Casa no automático" → "Juntar um cabaz semanal" → escolher o pedido → escolher o dia de amanhã.
   O calendário mostra o cabaz "Falta confirmar" e, se a conta tiver plano de limpeza / lembrete da
   farmácia, as limpezas e o lembrete.
3. Às 18h de Lisboa (véspera) chega o aviso "Amanhã é dia do seu cabaz". "Confirmar e ir ao carrinho"
   enche o carrinho com o pedido antigo; pagar em DINHEIRO, `is_test_order`. Sem confirmar, no dia
   seguinte o tick marca `saltado` (motivo `sem_confirmacao`) e não há compra.
4. Domingo às 19h: aviso "A sua semana em casa". SELECT de volta em `plano_casa_eventos`
   (`criado`, `aviso_vespera`, `confirmado`/`saltado`, `resumo_domingo`); linha `b37-pronto` no e2e_log.

## 4. Fica de fora (registado)

- **Compra automática do cabaz confirmado** (com o cartão guardado, sem passar pelo checkout): mexia em
  `_create_order_core` / `finalizePurchase` / cobrança Stripe fora de sessão — zona protegida e dinheiro.
  Hoje a confirmação leva ao carrinho e o cliente paga no checkout. Se o Danilo quiser a compra sozinha,
  é proposta à parte com o "autorizo".
- Lembretes da farmácia: o calendário mostra os que o cliente já tem (`farmacia_lembretes`); criar
  lembretes continua na página da farmácia (como já é).

## 5. Reverter

Só desligar: o interruptor no painel. De vez: `REVERTER_b37.sql` (corre-se à mão; tira o cron, as
funções, as três tabelas e as quatro definições).
