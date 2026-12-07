# B25 · A caminho de casa — resumo (06/12/2026)

## O que é
Na app do estafeta, ao lado de "Onde há mais pedidos", aparece "A caminho de casa". O estafeta
escreve para onde vai (casa ou outro sítio, ou "Usar o último destino" num toque) e liga o modo
por 90 minutos. Enquanto dura, o despacho põe-no **primeiro** nos pedidos que o levam nesse
sentido. Duas vezes por dia (dia de Lisboa). Trocar o destino com o modo ligado não gasta outra vez.

**Preferência, nunca bloqueio:** só muda a ORDEM dos estafetas para cada pedido. Ninguém sai da
lista, os filtros são os de hoje, o estafeta continua a receber os pedidos que não vão no sentido
dele, e se recusar o pedido segue para o próximo como sempre.

## Regra "no sentido do destino" (linha reta, valores no painel)
- avanço = (estafeta → destino) − (entrega → destino) ≥ **1 km**
- desvio = (estafeta → recolha) + (recolha → entrega) + (entrega → destino) − (estafeta → destino) ≤ **3 km**
- Favor sem `dropoff_lat` usa `errand_location_lat/lng`. Dado em falta ou erro → sem preferência.

Ordem nova dos candidatos: **mesma loja** > **prioridade paga com tokens** > **a caminho de casa
nesse sentido** > mais perto. Decisão do Danilo (07/12/2026 08:35, e2e_log 24772): a prioridade
paga com tokens fica À FRENTE do "a caminho de casa" (a proposta de 06/12 tinha o contrário).
`ORDER BY x.leva_mesma_loja DESC, x.d_prio DESC, x.no_sentido DESC, x.km ASC NULLS LAST`.

## Porque é PROPOSTA (mexe no despacho)
Zona protegida: nada foi aplicado em produção. O MCP do Supabase só correu SELECT (esquema,
`pg_get_functiondef` e md5 das funções do despacho, valor de `dispatch_forcado_ligado`).
**Quem aplica: Claude.ai/Danilo.** Sem DROP, sem REVOKE, sem ALTER FUNCTION, sem DELETE (o teste
`test/nota90_b25_caminho_casa_test.dart` confirma). Tudo CREATE OR REPLACE / IF NOT EXISTS /
ON CONFLICT DO NOTHING: aplicadas duas vezes seguidas na prova, igual.

## Ficheiros a aplicar (por esta ordem)
| parte | ficheiro | sha256 |
|---|---|---|
| 1 | `supabase/migrations/PROPOSTA_20261206_nota90_b25_parte1_caminho_casa.sql` | `d5ab48cf944bfa7389914a0b2a46d59f4e88f685251664d55d632206ee1e9515` |
| 2 | `supabase/migrations/PROPOSTA_20261206_nota90_b25_parte2_despacho.sql` | `d96970641c9df426b91b1b6f412b7e17c0e8354bff0f0c52e4c37f067db43ccd` |

- **Parte 1** (não toca no despacho): 5 chaves em `platform_settings` (`feature_caminho_casa` =
  **false**, `caminho_casa_vezes_dia` 2, `caminho_casa_validade_min` 90,
  `caminho_casa_avanco_min_km` 1, `caminho_casa_desvio_max_km` 3); tabela
  `estafeta_caminho_casa` (RLS ligada, sem políticas); funções `_caminho_casa_km`,
  `_caminho_casa_no_sentido` (nunca dá erro: `EXCEPTION WHEN OTHERS → false`),
  `estafeta_caminho_casa_estado/_marcar/_parar`, `admin_caminho_casa_painel/_configurar`
  (auditado em `admin_audit_log`).
- **Parte 2** (despacho): `CREATE OR REPLACE public._dispatch_candidatos_online` com o corpo que
  está no ar hoje (md5 da produção `5d8b0f65be3ae5c028b66c30970289d9`, igual à cópia local) mais
  3 coisas: a variável `v_casa` (comparação de texto, um valor estranho nunca dá erro), a coluna
  `no_sentido` no CTE `dist` (só chama a função nova com o interruptor ligado) e `x.no_sentido DESC`
  no `ORDER BY`, logo a seguir a `x.d_prio DESC` (07/12/2026). Mesma assinatura e tipo de retorno. Começa com uma guarda: sem a parte 1 aplicada
  pára com erro e não muda nada (provado).
- Com a parte 1 + 2 aplicadas e o interruptor a false, o despacho é exatamente o de hoje.
- Nota: em produção `dispatch_forcado_ligado = true`. Na fase "forçado" o
  `dispatch_candidatos_entrega` devolve só o estafeta forçado (o B25 não mexe nisso); a preferência
  conta nas fases online (online1/online2), que é onde se escolhe entre vários estafetas.

## Prova (Postgres 16 local, base descartável, tudo em ROLLBACK)
`bash docs/propostas/nota-90-2026-12-05/b25/correr_prova.sh` → `saida_prova.txt`.
Dois estafetas: A (0,08 km da loja, sem modo) e B (0,8 km da loja, a caminho de casa a norte).
"Quem recebe a oferta" = 1.ª linha livre de `dispatch_candidatos_entrega` (como o
`findNextDriver` do dispatch-engine), cópia verbatim da produção.
- ANTES (despacho de hoje): pedido para norte → `A > B`.
- T0 desligado: ordem igual, marcar recusa, nada gravado. T1 ligado sem destino: ordem igual.
- T2 B marca casa (resta 1 hoje, 90 min).
- **T3 pedido para norte → `B > A`, oferta vai ao B; B recusa → vai ao A. Pedido para sul →
  `A > B` e, se o A recusar, o B recebe. Favor no sentido → B primeiro. Recolha com desvio
  grande → não conta.** Com o A a comprar prioridade com tokens (e o B a caminho de casa) →
  `A > B`, a oferta vai ao A; se o A recusar, vai ao B (prioridade paga à frente, 07/12).
- T4 A já leva um pedido da mesma loja → `A > B` (mesma loja continua acima de tudo).
- T5 trocar destino ligado não gasta. T6 3.ª vez no mesmo dia → `limite_do_dia`.
- T7 dia novo volta a poder; modo expirado → ordem de sempre.
- T8 valores estragados no painel (`"abc"`, `"sim"`) → sem preferência, sem erro, despacho segue.
- T9 sem sessão / não estafeta / destino inválido recusados. T10 painel: não-admin recusado,
  validações, auditoria, desligar no painel volta à ordem de sempre. T11 RLS: estafeta não lê nem
  escreve a tabela diretamente.
- T12 (revisão 07/12/2026) a casa do estafeta não se descobre: `_caminho_casa_no_sentido` é
  SECURITY INVOKER. Com o ACL de produção imitado (EXECUTE para authenticated), um cliente que
  varre 31 latitudes recebe sempre false; o mesmo varrimento feito pelo dono dá true e false
  (controlo); pelo despacho (SECURITY DEFINER do postgres) o B continua primeiro. Com a versão
  antiga (SECURITY DEFINER) a prova falha em T12.

## App e painel (já no ramo, inertes até a PROPOSTA ser aplicada e ligada)
- Estafeta: `lib/screens/driver/caminho_casa_screen.dart` (`BotaoCaminhoCasa` no ecrã de casa do
  estafeta, `driver_home_screen.dart`), serviço `lib/services/caminho_casa_service.dart`. PT-PT,
  inglês em `tool/l10n/traducoes/pt-en-58-nota-90-b25.json`.
- Painel (PT-BR): Entregas → "A caminho de casa (estafeta)"
  (`lib/screens/admin/admin_caminho_casa_screen.dart`): ver ativações e pedidos pegos durante o
  modo, ligar/desligar, editar os 4 valores, exportar CSV.
- Interruptor `feature_caminho_casa` em `lib/services/interruptores_app.dart` (recurso false) e
  em `kInterruptoresApp`.

## Depois de aplicar
1. `select key, value from platform_settings where key = 'feature_caminho_casa' or key like 'caminho_casa_%';` → false, 2, 90, 1, 3.
2. `select md5(pg_get_functiondef('public._dispatch_candidatos_online(text)'::regprocedure));` muda (parte 2 aplicada).
3. Ligar no painel. Teste real: dois estafetas de teste online, B liga "A caminho de casa" para
   um sítio a norte, pedido `is_test_order` com entrega a norte → a oferta chega primeiro ao B.
4. Reverter: desligar o interruptor (fica inerte). Reverter a parte 2 a sério = voltar a correr o
   corpo de `supabase/migrations/20261204181000_dispatch_prioridade_com_tokens.sql`.

## precisa-claude-ai (linha para o e2e_log, não escrita por mim: MCP só SELECT nesta ronda)
```sql
insert into e2e_log (fluxo, passo, estado, detalhe) values ('nota-90-2026-12-05', 'b25-caminho-casa', 'precisa-claude-ai',
 'PROPOSTA B25 em 2 partes (sem DROP/REVOKE): parte1 sha256 d5ab48cf944bfa7389914a0b2a46d59f4e88f685251664d55d632206ee1e9515, parte2 (despacho) sha256 d96970641c9df426b91b1b6f412b7e17c0e8354bff0f0c52e4c37f067db43ccd. Prova local T0-T12 ok; _caminho_casa_no_sentido SECURITY INVOKER (cliente não descobre a casa do estafeta) (docs/propostas/nota-90-2026-12-05/b25/saida_prova.txt). Ramo ai/2026-12-06-nota-90-b25.');
```
(Confirmar as colunas do `e2e_log` antes de correr.)
