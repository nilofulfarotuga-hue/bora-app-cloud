# CONTINUAR — missão nota-90-2026-12-05

> Rede de segurança: se a sessão da nuvem acabar a meio, a sessão seguinte começa por aqui.
> Atualizado a 05/12/2026 ~15:40 UTC. O registo passo a passo está no `e2e_log`
> (`fluxo = 'nota-90-2026-12-05'`); as regras da missão em `PROMPT_nota90_2026-12-05.md`
> e em `.claude/.ai/provas/nota-90-2026-12-05/ESPEC.md`.

## Regras que apareceram a meio (valem até ao fim)

- Adendo 4 (Danilo, 05/12 ~11:00): reler o que se fez com olhos de revisor; cada problema é
  um `achado-N` no e2e_log (reportado → corrigido, commit `fix(achado-N)`); criar agentes,
  skills e robôs é permitido (robôs: Haiku, porteiro `ia_claude_pode`, ração diária,
  `ia_gastos`, interruptor); ler as notas `revisao-claude-ai` antes de cada bloco; enviar o
  ramo a cada bloco fechado.
- Trava (revisão da Claude.ai, e2e 23256): migração recusada pela trava = `PROPOSTA_*.sql` +
  `COMO-APLICAR.md` e segue-se. Não se reescreve, não se parte, não se tiram palavras para
  passar. Os ficheiros da trava só o Danilo muda.
- Apple Pay (B1) fica com a Claude.ai; quando o ramo tiver o que ela precisa, linha
  `b1-apple-pay-ramo-pronto` no e2e_log.
- achado-10 (preço de balcão legível por qualquer pessoa) é bloco próprio no FIM da fase 2,
  sem mudar preços, com o `revisor-dinheiro`: primeiro listar todas as leituras de
  `products`, passar cliente e visitante para colunas explícitas sem as duas colunas, só
  depois fechar as duas colunas e dar ao parceiro e ao admin função própria. Se a prova
  mostrar que parte algo, parar e reportar. Inventário começado: a projeção partilhada em
  `lib/stores/restaurant_store.dart` (~linha 544) pede as duas colunas e serve cliente e
  parceiro ao mesmo tempo; `shelfPricePerKg` entra nas contas de produtos ao peso.

## PAUSA POR LIMITE SEMANAL (escrito a 05/12/2026 ~15:40 UTC)

O plano do Claude está perto do limite de uso semanal (renova domingo 06/12 às 18:00, hora de
Portugal). Regra do Danilo: nunca carregar em "Obter mais uso"; espera-se a renovação.
Prioridade dada pela Claude.ai (15:35 UTC), por esta ordem:
1. Publicar a fase 1 (pedido 102) nas 3 assim que o CI do iPhone ficar verde no commit
   `228f841` (corrida 47529130547) e conferir Android, iPhone e web.
2. Juntar ao ramo da fase 2 só o que tem revisor aprovado e publicar o pedido 104 com os blocos
   de SQL travado desligados (B6, B7, B12 ficam escondidos até o Danilo destravar).
3. Não abrir blocos novos nem a Fase 0 a meio. Ajudante que acabe: juntar, testar, enviar.
4. Antes de parar: este ficheiro em dia e linha `pausa-limite-semanal` no e2e_log.

### Estado de cada bloco (atualizado 05/12 ~18:50 UTC; TODOS os ramos abaixo estão no GitHub)

O limite do motor Fable chegou às ~17:00 UTC; a sessão continuou com o motor Opus.

| Bloco | Ramo | Estado |
|---|---|---|
| B6 avaliações | já na fase 2 | SQL APLICADO em produção 15:42 (Claude.ai, autorização do Danilo), interruptor ligado |
| B7 ordenar lojas | já na fase 2 | SQL APLICADO em produção 15:42, interruptor ligado |
| B12 notificações à escolha | já na fase 2 | SQL por aplicar (conector pediu confirmação, e2e 23408) |
| B15 garantia + tempos justos | junto à fase 2 (2af4527) | revisor de dinheiro aprovou com correções; SQL em PROPOSTA; desligado |
| B14 presente e cartão-presente | junto à fase 2 (3016e70) | revisor de dinheiro aprovou com correções; SQL em PROPOSTA; desligado |
| B9 Descobrir | `ai/nota90-wt-b9-descobrir` (b95a2e8) | feito; revisor a correr (relançado às ~18:40) |
| B10 início vivo | `ai/nota90-wt-b10-inicio-vivo` (9822a00) | Guarda FC tirado (achado-48 corrigido, teste novo); revisor a correr |
| B11 ecrã bloqueado | `ai/nota90-wt-b11-ecra-bloqueado` (3601036, wip) | ajudante parado pelo limite a meio; trabalho guardado; NÃO juntar sem acabar e rever |
| B13 pedido em grupo | `ai/nota90-wt-b13-pedido-grupo` (7654a67, wip) | igual ao B11 |
| Convite por link (adendo 2) | `ai/nota90-wt-a2-convite-link` (15a7ef5) | revisor aprovou com correções; NÃO junto: pacote Android novo nunca compilado |
| Fase 0 visual v2 e escuro | `ai/nota90-wt-b01-visual` (7108f27, wip) | ajudante parado a meio; passos seguintes não arrancaram |

Guiões dos ajudantes (para relançar igual): pasta
`/root/.claude/projects/-home-user-bora-app-cloud/<sessão>/workflows/scripts/` e
`/tmp/claude-0/s/799827286085/scratchpad/wf4/` e `wf5/` (só existem neste contentor).
Resultados de cada ajudante: `journal.jsonl` em `.../subagents/workflows/wf_*/`.

### Como juntar um bloco aprovado ao ramo da fase 2
`git merge --no-ff <ramo local>` na worktree `.claude/worktrees/fase2`; conflitos por união em
`interruptores_app.dart`, `admin_menu_registry.dart`, `admin_platform_settings_screen.dart`,
`main.dart`, `docs/TRANCAS.md`; em `lib/l10n/strings_en.dart` ficar com o nosso e correr
`python3 tool/l10n/gerar_dicionario.py --write`; depois `flutter analyze`, os testes do bloco,
`test/l10n_*`, `python3 .claude/juiz/anti_trapaca.py --base <commit antes da junção>`, commit,
`git push origin ai/2026-12-05-nota-90-fase2`. Cada PROPOSTA nova entra no
`COMO-APLICAR.md`. Blocos de dinheiro: interruptores DESLIGADOS na app e no SQL.

### PROPOSTAS de SQL paradas (só o Danilo destrava a trava)
Já no ramo da fase 2: `PROPOSTA_20261205_nota90_b7_ordenar_lojas.sql`,
`..._b6_avaliacoes_cliente.sql`, `..._b12_notificacoes_preferencias.sql`.
A chegar com os blocos: `..._b9_*`, `..._b10_inicio_vivo.sql`, `..._b11_*`, `..._b13_*`,
`..._b14_*`, `..._b15_*`, `..._a2_*`.

## Onde está cada coisa

- Produção: ramo `autonomous-night-2026-04-29`. Nunca enviar direto.
- Fase 1: ramo `ai/2026-12-05-nota-90-fase1`, pedido de revisão 102. Suíte local verde
  (4733 testes). Falta: CI do iPhone verde no último commit → marcar pronto →
  `node .claude/tools/publicar/publicar-pedido.mjs 102 --esperar-ci` → `relancar_ios.py` →
  conferir Android, web (skill `prova-web-nuvem`) e iPhone → linhas no e2e_log.
  Depois de publicar: ler no registo da compilação Android o passo "Relatório — bibliotecas
  nativas e páginas de 16 KB" (achado-47) e subir os plugins que aparecerem.
- Fase 2: ramo `ai/2026-12-05-nota-90-fase2`, pedido de revisão 104. Já tem B6, B7, B8, B12.
  Em ramos locais de ajudantes (não enviados; se o contentor morrer, perdem-se e refazem-se
  com os guiões de workflow, cujo texto está no e2e_log 23315 e nos relatórios):
  `ai/nota90-wt-b9-descobrir`, `-b10-inicio-vivo`, `-b11-ecra-bloqueado`,
  `-b13-pedido-grupo`, `-b14-presente`, `-b15-garantia`, `-a2-convite-link`.
  Juntar cada um ao ramo da fase 2 (conflitos por união em `interruptores_app.dart`,
  `admin_menu_registry.dart`, `admin_platform_settings_screen.dart`, `main.dart`; no
  `strings_en.dart` ficar com o nosso e regenerar com `tool/l10n/gerar_dicionario.py --write`),
  correr analyze, testes e o Juiz, enviar.
- Fase 0 (visual v2, modo escuro, letra grande, personalidade): ramos locais
  `ai/nota90-wt-b01-visual` → `-b01-acessibilidade` → `-b02-personalidade`, em cadeia, tudo
  atrás de interruptor. Juntar depois da fase 2, em pedido próprio.
- Fases 3 a 6 e Bloco F: por começar.

## Parado à espera do Danilo (só ele destrava a trava)

SQL pronto em `supabase/migrations/PROPOSTA_20261205_nota90_*.sql`, ordem e passos em
`.claude/.ai/missoes/nota-90-2026-12-05/COMO-APLICAR.md`: B7 (ordenar lojas), B6 (avaliações),
B12 (notificações à escolha), e as dos blocos novos quando chegarem. A app funciona sem elas:
cada funcionalidade nasce desligada.

## Precisa do PC ou de telemóvel

Fotos do Continente (B2, se a cópia deixar restos), 3 pagamentos MB WAY seguidos (B1),
capturas em Android/iPhone reais (B3, B4, B11), cópia do prompt para o Obsidian.

## Por fazer no fim

- (c) do adendo 4: reconstituir as migrações de produção sem ficheiro a partir de
  `supabase_migrations.schema_migrations` (só ficheiros novos, nada corre em produção; o repo
  é público: passar fiscal de segredos antes de gravar).
- Robô candidato "moderador das avaliações" (Haiku, porteiro, ração, interruptor) depois de o
  B6 estar aplicado.
- Bloco F: relatório, digest em `claude_ai_memoria`, página `paridade-nota-depois-nota-90`,
  e2e `fim`, Telegram em 6 linhas.
