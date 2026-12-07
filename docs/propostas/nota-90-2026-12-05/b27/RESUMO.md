# B27 · Agendar e melhores horas — resumo (06/12/2026)

## O que é
Na app do estafeta, por baixo de "Onde há mais pedidos", aparece "Agendar e melhores horas":
- **Agendar**: o estafeta marca "vou estar online amanhã das 12 às 15" (chips de dia: Hoje,
  Amanhã, Ter 08/12…; horas inteiras de Lisboa; até 4 blocos por dia; até N dias à frente,
  7 por defeito). Pode desmarcar. É só intenção: não o liga sozinho nem mexe nas ofertas.
- **Melhores horas**: gráfico de barras das 24 horas para cada dia da semana (abre no dia de
  amanhã), as 3 melhores horas com o ganho médio em número grande, as 5 zonas com mais
  pedidos ("Perto de <loja>") e o botão "Ver no mapa de procura" (o mapa que já existia).
  Mesma base do mapa: pedidos de loja dos últimos 30 dias, pelo ponto de recolha, sem
  cancelados, recusados nem pedidos de teste.

Painel admin (PT-BR): **Entregas → "Agenda dos estafetas (cobertura de amanhã)"**
(`lib/screens/admin/admin_agenda_estafetas_screen.dart`). Abre em AMANHÃ: entregadores
marcados por hora ao lado da procura média dessa hora no mesmo dia da semana (últimas 4
semanas), as horas com procura e ninguém marcado (a vermelho), a lista das marcações com o
nome, setas para mudar de dia, interruptor, "dias à frente" (1 a 14) e exportar CSV.

## Ficheiro a aplicar
`supabase/migrations/PROPOSTA_20261206_nota90_b27_agenda_estafeta.sql` (388 linhas)
- sha256 `1cf5980b0d180824092d6db8076b74640a004fdfb36377bddfb76048e79455f1`
- md5 `fb57a210e9ebadf8b3657d51fa53eabc`

Uma só parte (não precisa de ser cortada: não toca em nenhum objeto que já exista em produção;
os nomes novos foram confirmados livres por SELECT a 06/12).
- Sem DROP e sem REVOKE. Tudo CREATE TABLE IF NOT EXISTS / CREATE INDEX IF NOT EXISTS /
  CREATE OR REPLACE FUNCTION / INSERT … ON CONFLICT DO NOTHING. Aplicada duas vezes seguidas
  na prova: igual.
- Nasce DESLIGADO (`feature_agenda_estafeta = false`, `agenda_estafeta_max_dias = 7`).
- Não mexe em dinheiro, preços, ganhos, despacho, ofertas, nem RLS de orders/wallets/ledger.
  Só LÊ `orders`, `restaurants` e `drivers`; escreve só na tabela nova `estafeta_agenda` e,
  no configurar do admin, em `platform_settings` (as 2 chaves novas) + `admin_audit_log`.
- Tabela nova com RLS ligada e nenhuma política: só as funções (SECURITY DEFINER) leem e
  escrevem. Todas as funções recusam sem sessão; as do painel recusam quem não é admin.
  Identidade pelo `user_id` (nunca `drivers.id`).

## Prova (Postgres 16 local, base descartável, tudo em ROLLBACK)
`bash docs/propostas/nota-90-2026-12-05/b27/correr_prova.sh` → `saida_prova.txt`
- T1 sem sessão recusa; T2 desligado recusa; T3 admin valida 1–14, liga e fica 1 linha em
  `admin_audit_log`; T4 banido, pendente e cliente não marcam; T5 marca 12–15 e recusa
  sobreposto, horas erradas, dia fora, já passou e o 5.º bloco (encostado 15–17 vale);
  T6 SELECT direto à tabela devolve 0 linhas; T7 o Bruno não cancela a marcação da Ana;
  **T8 cobertura de AMANHÃ no painel: 12h=1, 13h=2, 14h=1, 16h=1, 17h=0, procura 20h=1,0 e
  13h=0,5, buraco às 20h** (pedido de teste e cancelado não contam); T9 desmarcar tira da
  cobertura; T10 melhores horas: 20h com 4 pedidos e 4,30 € de ganho médio, zona 1 perto de
  "Tasca do Teste"; T11 desligado recusa marcar e deixa desmarcar.
  T12 (revisão 07/12): para um dia mais à frente (amanhã+7) a procura média usa as 4
  últimas semanas COMPLETAS antes de hoje (20h=1,0; antes dava 0,8 por contar amanhã, que
  ainda não tem pedidos). T13: as auxiliares `_agenda_estafeta_aprovado/_ligado/_max_dias`
  já não são SECURITY DEFINER (um cliente com sessão não consegue saber se um uuid é
  estafeta aprovado); as funções públicas continuam DEFINER e chamam-nas como dono.
- Leitura real da produção (só SELECT, mesma conta da função, 06/12 ~21:50): as melhores horas
  de segunda (amanhã) nos últimos 30 dias são 14h e 16h (2 pedidos cada, 4,04 € e 4,85 € de
  ganho médio).

## App (Flutter)
- `lib/services/agenda_estafeta_service.dart`, `lib/screens/driver/agenda_estafeta_screen.dart`,
  atalho `BotaoAgendaEstafeta` em `lib/screens/driver_home_screen.dart`.
- Interruptor `InterruptoresApp.agendaEstafeta` (recurso false) e `kInterruptoresApp`.
- PT-PT com `.tr`; inglês em `tool/l10n/traducoes/pt-en-55-nota-90-b27.json`.
- Teste `test/nota90_b27_agenda_estafeta_test.dart` (20 casos).

## Depois de aplicar
1. `select key, value from platform_settings where key in ('feature_agenda_estafeta','agenda_estafeta_max_dias');` → false, 7.
2. `select relrowsecurity from pg_class where relname = 'estafeta_agenda';` → true.
3. Ligar no painel: Entregas → "Agenda dos estafetas (cobertura de amanhã)".
4. Teste real: um estafeta de teste marca "amanhã das 12 às 15"; o painel mostra 1 nas horas
   12, 13 e 14 de amanhã.
5. Reverter: desligar o interruptor (a tabela e as funções ficam inertes).
