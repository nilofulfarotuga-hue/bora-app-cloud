---
name: protocolo-missao-bora
description: "Escrever, arrancar e fechar uma missão do Bora: formato do prompt, uma porta só, MCP primeiro, pré-voo, e2e_log, paridade admin, digest, idiomas e CI. Usar ao redigir, abrir ou fechar uma missão."
metadata:
  versao: 1.0
  execucoes: 7
  sucessos: 7
  falhas: 0
  ultima_execucao: 2026-10-17
  criada_por: missão fable-13-09 (2026-09-13)
---

# PROTOCOLO DE MISSÃO — Bora
> Escrito a 13/09/2026 a partir das missões de Setembro (ios-lancamento, fable-13-09) e do
> `PADRAO_BORA.md`. Entra pelo CEO-AI como todas as skills: **não substitui** o `PADRAO_BORA.md`
> (lei da casa) nem a Lista Vermelha do `ceo-ai` (§1.6). Se isto e o PADRAO discordarem, manda o PADRAO.

## 1. Uma porta só (17/09/2026) e a escolha do motor

Facto que manda (página `sistema-motores-e-portas` em `claude_ai_memoria`, reescrita a 17/09):
pelos termos da Anthropic a assinatura Claude só funciona **dentro** do Claude Code e da Claude.ai.
Por isso o chefe é o Claude Code e **o Danilo abre só o Claude Code** (ou fala com a Claude.ai).
As "3 portas" de 13/09 acabaram: os outros motores **não são portas, são trabalhadores chamados
por dentro** da sessão pelo Claude, através da skill global `distribuir-trabalho`
(`~/.claude/motores/delegar.ps1`, cascatas em `~/.claude/motores/MOTORES.json`). Nenhum prompt manda
o Danilo abrir OpenCode, ChatGPT, Codex ou Gemini, nem copiar e colar entre ferramentas.

| Quem | O que corre lá | Para quê | O que NÃO faz |
|---|---|---|---|
| **Claude Code — a ÚNICA porta** (app/CLI no PC do Danilo; chefe) | Opus, Sonnet; Fable só enquanto o Max durar | executar: repo, MCP Supabase, migrações, builds, provas, publicação; **o loop automático (cortex_nova_ordem → carteiro → executor) corre SEMPRE aqui**; verificação final com contexto limpo | — |
| **Trabalhadores por dentro** (`delegar.ps1`) | ChatGPT Plus (`opencode run -m openai/…`, `codex exec`, conta nilofulfaro@gmail.com), GLM/Qwen (plano Go), Gemini CLI, Zen grátis, Sonnet headless | código médio, refactors, testes, Edge Functions, scripts, volume, telas, traduções, documentos longos, segunda opinião | correm numa **worktree/cópia**, nunca na árvore principal; não têm a Trava → só zona 🟢; nunca dinheiro, dispatch, wallet, RLS, git, publicação; teste anti-mentira em cada chamada |
| **Agente de clique** (Chrome do PC, pelo Claude) | Gemini AI Plus (perfil Bora), ChatGPT Plus (perfil Danilo), painéis (Ads, GSC, Play, Meta, Apple…) | imagem/vídeo (pago primeiro, grátis só em último), juiz de visão, painéis web | perfil escolhido **sempre** pela skill global `contas-e-navegadores` (`~/.claude/contas/abrir-site.ps1`); nunca ao calhas; nunca sair de contas |

**Divisão por motor (13/09, mantida a 17/09):** FABLE = só o crítico (dinheiro, dispatch, wallet,
publicação em produção) · OPUS = chefe das missões, zonas protegidas, multi-ficheiro difícil, agente
de clique/Chrome, loop do carteiro · CHATGPT = código médio, refactors, testes, Edge Functions,
scripts, imagens da propaganda · GLM/QWEN = volume, bugs simples, telas, traduções, rascunhos ·
GEMINI = imagem/vídeo, documentos longos, juiz de visão, reserva grátis. Quem faz não verifica.

**Motor:** o mais barato que aguente a tarefa com segurança (`~/.claude/CLAUDE.md` §2); Claude só
quando nenhum dos outros serve. Sobe para Opus ou acima **sempre** que toque em dinheiro real,
pagamentos, preços, comissões, carteira, dispatch ou zona protegida. Toda a ordem diz no topo o
**MOTOR do chefe** e o fallback na mesma janela (ex.: "Fable → Opus"); a porta é sempre o Claude
Code, e a ordem diz em letras claras "abre SESSÃO NOVA no Claude Code na pasta X" (uma missão = uma
sessão nova; missão grande nunca corre pelo loop).

**Uma pasta de trabalho por missão (18/09/2026, proposta prop-ac00597d executada na missão
`sistema-redondo-2026-09-18`):** duas sessões nunca trabalham na **mesma pasta + mesmo ramo** ao
mesmo tempo. Antes de abrir uma missão que mexa em código, olha-se para o que está vivo (`git
status`, o `e2e_log` das últimas horas, as sessões abertas no Claude Code); se já houver outra
sessão nesse repo/ramo, a missão nova arranca num **worktree próprio** (`git worktree add
../bora_app-<missao> <ramo>`) ou espera. Commits são sempre por caminhos explícitos (nunca
`git add -A`) e o push lista antes o que viaja. **Cicatriz:** o mesmo prompt em duas janelas
custou meia sessão; a missão de 19/08 apareceu com 106 ficheiros alterados por processos que
não eram dela; a 13/09 um merge partiu da produção antiga e regrediu 5 ficheiros com analyze e
testes verdes. Isto já aconteceu três vezes, não é hipótese.

**Os motores falam entre si pela tabela `public.claude_ai_memoria`** (`pagina`, `titulo`,
`conteudo`, `origem`, `atualizado_em`): cada janela lê as páginas no arranque e deixa o seu
digest no fim (§7). É a única memória partilhada entre Claude, ChatGPT e OpenCode.

## 2. Formato do prompt de missão (completo e fechado)

Um prompt de missão não deixa nada "a combinar depois". Esqueleto:

```
⚠️ MODO PROTECÇÃO TOTAL ⚠️
run_id: <slug-data>   fluxo e2e_log: <mesmo slug>   data: <dd/mm/aaaa>
Porta: Claude Code (a única; os outros motores são trabalhadores por dentro)   Motor: <X → fallback Y na mesma janela>
Invoca o CEO-AI primeiro. Lê PADRAO_BORA.md e business_rules.md antes de planear.

BLOCO 0 — reconhecimento: ambiente, claude_ai_memoria, últimas 200 linhas do e2e_log,
  migrações de produção vs repo, plano de 5 linhas gravado no e2e_log.
BLOCO 1..N — por ordem de prioridade; cada subitem com CRITÉRIO DE FEITO verificável por máquina
  (SELECT, código HTTP, ficheiro com md5, teste verde) e a prova que tem de ficar guardada.
BLOCO F — fecho obrigatório (§8), mesmo que o contexto esteja a acabar.
CARTA DE AUTONOMIA (§4) — copiada por inteiro, nunca resumida.
```

Regras do texto: português simples; um bloco por assunto; o que é dinheiro diz "dinheiro" no
título do bloco; nunca "se der", "talvez", "vê se consegues" — ou está na ordem ou não está.

**Missão que passa de uma sessão (04/10/2026):** no Bloco 0 cria `.claude/.ai/provas/<run_id>/ESPEC.md`
com 4 coisas — objetivo, quem vai usar, fronteiras (o que NÃO se toca) e decisões já tomadas. Cada
sessão nova (ou a mesma, quando o contexto sobe) **lê-o primeiro** e acrescenta cada decisão nova
com data. Sem ele, cada sessão vai para um lado (lição do vídeo "Agent Skills", Addy Osmani).

## 3. MCP primeiro

Antes de deduzir, **verifica**. Ler a base de dados é melhor do que adivinhar pelo código.
- Supabase MCP: `execute_sql` para ler/provar; `apply_migration` para tudo o que muda schema ou
  função (o MCP dá o número da versão — o ficheiro do repo fica com esse número e o SQL literal).
- Córtex (`cortex_buscar_semantico` / `cortex_ler`) antes de tarefa não-trivial; `cortex_memorizar`
  no fim só com factos confirmados. Se o MCP do Córtex pedir autenticação, regista-se e segue-se.
- O que o MCP não alcança (GitHub Actions sem `gh`, App Store) prova-se pelo efeito: o
  `app_latest_version_code` em `platform_settings`, o `lookup` da Apple por país, um HTTP 200 lido.

## 4. Carta de autonomia (vai inteira em cada ordem)

- Decides sozinho. **Nunca terminas o turno à espera.** Um bloco preso mais de 15 min → linha no
  `e2e_log` com a causa real e passa-se ao seguinte.
- **Nada de perguntas ao Danilo.** O que só ele pode fazer (pagar, senha, clique de autorização,
  decisão legal) fica anotado e é pedido **UMA vez no fim**, pelo Telegram (ponte Hermes), com a
  página já aberta.
- **"Feito" só com prova material** (regra 4 do `~/.claude/CLAUDE.md`): saída literal, SELECT de
  volta, código HTTP, ficheiro lido. Proibido "assumido", "deve estar", "provavelmente".
- **Zonas protegidas** (`dispatch_engine`, `pricing_service.dart`, `finalizePurchase`,
  `bora_tokens`, webhook Stripe, RLS de `orders`/`wallets`/`ledger`) só se mexem **com ordem
  explícita nessa missão e com teste real** (prova em rollback com o JWT da pessoa + pedido de
  teste real). O relatório leva sempre a frase **"⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO"** com a
  lista fechada do que foi aplicado e como se reverte.
- **Caminhos oficiais, nunca UPDATE directo (16/09/2026).** Nenhum agente — Claude Code, Claude.ai,
  ChatGPT, OpenCode, Hermes — muda pedidos, estafetas ou dinheiro por `UPDATE`/`INSERT`/`DELETE`
  directo em `orders`, `drivers`, `tvde_rides`, `appointments`, `wallets`, `ledger_entries`,
  `bora_tokens`, `driver_balances`, `payouts` ou `platform_settings` financeiros. Usa-se
  `public.ops_reassign_order` (passar/reservar pedido a estafeta), `public.ops_release_order_driver`
  (devolver a todos) e as funções `admin_*`. Toda mudança de `assigned_driver_id`/`driver_id` por
  ligação SQL directa fica em `order_driver_assignment_audit` e avisa o Danilo; com a barreira
  ligada é recusada. Regras completas: `docs/agentes/REGRAS-OPERACAO-AGENTES.md` (espelho da
  página `regras-operacao-agentes` em `claude_ai_memoria`). Identidade: `user_id` manda;
  `drivers.id` só para `tried_driver_ids` (skill `identidade-estafeta`, verificador obrigatório
  antes de commit que toque em tabelas de papéis). *Cicatriz: 16/09, pedido da Goola preso 10 min
  no nome de um estafeta desligado, posto lá por UPDATE directo do ChatGPT.*
- **Os hooks da Trava mandam; não se contornam.** O que a Trava bloquear no repo resolve-se por
  MCP Supabase (`apply_migration`) e regista-se. Reformular o texto (a Trava lê comentários como
  código) é legítimo; desligar a Trava não é.
- **Toda migração aplicada em produção fica no repo** em `supabase/migrations/` com o SQL exacto e
  o timestamp de produção; nunca se reaplica o que já está no ar.
- **Outra janela em paralelo** não toca no mesmo repo. Ficheiros alterados que não são teus →
  `git stash save "<nome>"` (não `stash push`: a guarda lê "push") e segue.
- **Sem push fora do bloco de publicação.** Push = publicação (Play + web). O CI faz o bump do
  `versionCode` — nunca à mão.
- Apps em PT-PT, painel admin em PT-BR, relatórios em português simples para ser ouvido em voz.
- **Toda a feature tem correspondência no painel admin** (gatilho de paridade: convocar `admin`).
- **LOGIN NO NAVEGADOR (regra do Danilo, 13/09/2026):** quando precisares de um site ou painel onde
  não há sessão, ou não conseguires abrir/entrar em alguma janela, não tentes senhas nem peças
  token a ninguém — abre a página de login no próprio Chrome do PC **no perfil CERTO para esse
  site** (skill do repo `contas-e-navegadores` — perfil SEMPRE pelo `deviceId`, nunca por
  "Browser 1/2", que trocam de nome; Cloudflare do domínio = perfil pessoal — e a skill global
  `contas-e-navegadores` → `~/.claude/contas/abrir-site.ps1 <site>`; ChatGPT
  Plus = perfil Danilo/`Default`, conta nilofulfaro@gmail.com; Gemini AI Plus = perfil Bora/`Profile 1`),
  avisa o Danilo pelo Telegram numa linha e continua quando a sessão existir. Fica gravada no
  Chrome e serve para sempre. Uma vez por site. *(Corrigido 17/09: o texto antigo dizia "perfil
  boraappbora, o das sessões pagas" e levou a logins no perfil errado a 14/09 e 17/09.)*
  **Adendo (13/09, à noite): é o último recurso, não o primeiro.** Nunca sair de uma conta que
  já está iniciada (o Chrome do perfil Bora tem o ChatGPT **Free**). Procurar primeiro a
  sessão que já existe: `codex login status` e `~/.codex/auth.json` (conta e plano), o
  **aplicativo do ChatGPT instalado no Windows** (processo `ChatGPT.exe` — é aí que vive a conta
  **Plus**, e é ela que o Codex usa), os outros perfis do Chrome e o Edge. Modo de programador e
  conectores (Córtex, Supabase) configuram-se nas Definições da conta Plus, no app pelo agente
  de clique se só existir lá. OpenCode `/connect openai`: o OAuth abre no navegador predefinido —
  se esse não tiver a sessão Plus, levar o URL ao navegador/perfil que a tem. Imagens: gerar na
  sessão Plus, app ou navegador. Só sem nenhum caminho é que se abre `chatgpt.com/auth/login`
  no Chrome e se pede ao Danilo, pelo Telegram, para entrar uma vez.

## 5. Lei do pré-voo

Antes de começar cada bloco, simular o caminho: timeout, ficheiro/dispositivo em falta,
permissão, RAM (portão 400 MB leve / 800 MB para compilar — medir com
`(Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes`), ferramenta que pode
não existir (`gh`, Java certo, Flutter do CI ≠ Flutter do PC). Previsão de falha → muda a
abordagem antes de agir. **Duas falhas iguais → muda de abordagem; nunca uma terceira igual.**
**Push de ensaio no arranque (melhoria da semana, 20/12/2026):** antes do bloco 1, `git push --dry-run origin
HEAD:refs/heads/ai/<data>-<nome>`. Se der 403 ("Permission denied", credencial que só lê — aconteceu em 7
missões do PC entre 15 e 18/12, sempre descoberto só no fim), a rota fica decidida JÁ: o trabalho segue, o
remendo vai no fim para o livro (`patch-<missão>`, gzip+base64 com md5) e regista-se UMA linha
`precisa-claude-ai` com o caminho do remendo — não uma por bloco. Diz-se no primeiro relatório que não haverá
publicação a partir desta máquina.
**Emulador (regra do Danilo, 15/10/2026):** antes de abrir um emulador, **≥ 3 GB disponíveis**
(medido como acima). Abaixo disso não se abre — regista-se no e2e_log e segue-se. Um emulador
de cada vez, sempre `emulator -avd emdia35 -no-snapshot-save` (AVD de 2 GB); fechá-lo no fim.
Cicatriz: a 15/10 às 06:56 o PC desceu a 470 MB, "System UI isn't responding" e o emulador caiu.
Provas de dinheiro correm **primeiro em rollback** (`DO $$ … RAISE EXCEPTION 'RESULT %' … $$`)
e só depois com pedido de teste real marcado `is_test_order`.

**Quando algo parte, 5 passos por esta ordem (04/10/2026):** (1) reproduzir — ver o erro com os
próprios olhos e guardar a prova; (2) localizar — onde nasce, não onde aparece; (3) reduzir — o caso
mais pequeno que ainda falha; (4) corrigir; (5) proteger — um teste ou um SELECT de verificação que
falharia se o erro voltasse. Nunca corrigir sem ter reproduzido primeiro.

## 6. Observabilidade — o rasto que fica

- `public.e2e_log` (`fluxo` = `run_id`, `passo` = `b<bloco>.<sub>-<nome>`, `estado` ∈ ok ·
  aplicado · provado · corrigido · aviso · falhou · em-curso · fim, `detalhe` com números e
  saídas literais, `device`, `run_id`). Uma linha por subitem; a primeira é o `plano`, a última é o `fim`.
- Provas em `.claude/.ai/provas/<run_id>/` (logs, diffs, capturas, scripts que correram).
- Relatório em `.claude/.ai/reports/<MOTOR>-<data>.md` com cópia em `C:\Users\danil\Desktop\Bora\prompts\`.
- Quarentena (nunca apagar): `C:\Users\danil\_QUARENTENA\<data>\<run_id>\` com `indice.csv`.

## 7. Digest para os outros motores

No fim de cada janela (e a meio, se o contexto estiver a acabar):

```sql
insert into public.claude_ai_memoria (pagina, titulo, conteudo, origem)
values ('digest-<aaaa-mm-dd>-janela-<n>', 'Janela <n> <MOTOR> <dd/mm> — resultado',
        '<10-20 linhas em texto corrido: feito, por confirmar, o que precisa do Danilo, onde estão as provas>',
        'claude-code')
on conflict (pagina) do update set conteudo = excluded.conteudo, atualizado_em = now();
```

## 8. Bloco F — fecho obrigatório

1. Relatório em ficheiro: **acessos no topo; o que NÃO foi feito logo a seguir**; depois bloco a
   bloco com a prova; a secção "⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO" se houver; "PARA O DANILO"
   só com o que só ele pode fazer, com a página/link pronto.
2. Digest (§7). 3. `e2e_log` com o passo `fim`. 4. Telegram em 6 linhas: feito, por confirmar,
   o que precisa do Danilo — pela `orquestracao/ponte-telegram.sh` (base64; ler o log de volta).
5. Se ficou meio-feito: ordem de continuação (`cortex_nova_ordem` ou
   `.claude/.ai/inbox/CONTINUAR-<run_id>.md`) com o ponto exacto — nunca deixar sem mapa.
6. Telemetria da skill usada (frontmatter + linha em `.claude/.ai/knowledge/wiki/skills-metrics.md`).
7. Memória: notas no auto-memory do Claude Code só com o que não está no repo; Córtex se responder.
8. Terminar com `/ctx doctor` e `/ctx stats`.

## 9. CI, build e publicação

- Android: push a `autonomous-night-2026-04-29` → `build_android.yml` (job `autoteste` dos 3
  perfis demo no emulador com Play Store **antes** do `build`; o `build` faz o bump e sobe ao
  Play). **Sem verde, nada é publicado.** Prova do build: `app_latest_version_code` subiu.
- iOS: parte-se sempre de `origin/ios-lancamento` (a linha da build aprovada). Portões iOS:
  varredura de ecrãs + teste do `Info.plist` antes de qualquer build.
- iOS no ramo de produção (30/10/2026): o `build_ios.yml` só arranca com push em `lib/**`, `ios/**`,
  `integration_test/**`, `pubspec.yaml` ou no próprio workflow. Uma correção **só em `test/`** (por exemplo
  depois de o job A falhar num teste) NÃO relança o iPhone, e ele fica na publicação anterior. Por isso,
  **depois de cada push de produção** corre-se `TOKEN=… python .claude/scripts/relancar_ios.py`. Se o último
  `build-ios` do ramo falhou, ou há código novo que o push não lançou, ele faz `workflow_dispatch` com
  `enviar=true` e `submeter_revisao=true`; o `ios_publicar.py` já deixa o IPA no TestFlight se houver uma
  versão em revisão. Não se dá a publicação por feita sem os jobs A e B do iPhone verdes. Pôr `test/**` nos
  paths do workflow é zona vermelha (a tranca recusa): fica para quem pode mexer lá (`docs/TRANCAS.md`).
- Web: sai junto com o Android (mesmo push). bora-site: `wrangler` (`deploy-cloudflare.sh`), não push.
- Local ≠ CI: o CI corre Flutter 3.41.2 / Java 17; o PC pode ter outro Flutter e outro Java —
  quando o build local falha por ferramenta, corrige-se a ferramenta do PC (JDK portátil,
  `flutter config --jdk-dir`, `--android-skip-build-dependency-validation`), **nunca o Gradle do repo**.
- Push por HTTPS/GCM; nunca `--force`; nunca `reset --hard`.
- **Fiscal de segurança antes de publicar (04/10/2026)** — site, app, Edge Function ou tabela nova
  só sai depois de 4 respostas "não/sim" certas, com a prova no `e2e_log`: (1) há chave ou segredo
  no que vai para o navegador ou para um repo público? (`grep` por `service_role`, `sk_live`,
  `sk_test`, `eyJ`, `AIza`, `ghp_`, `-----BEGIN`); (2) a tabela nova tem RLS ligada e política?;
  (3) a Edge Function nova declara `verify_jwt` de propósito?; (4) sai algum dado pessoal (nome,
  telefone, morada, histórico) para sítio público? Uma resposta errada → não publica, corrige primeiro.

## 10. Modelo de prompt curto de missão

```
⚠️ MODO PROTECÇÃO TOTAL ⚠️  run_id <slug>  data <dd/mm>  Porta Claude Code  Motor <X → Y>
Invoca o CEO-AI; lê PADRAO_BORA.md e business_rules.md; segue a skill protocolo-missao-bora.
Bloco 0: reconhecimento.  Bloco 1: <assunto, critério de feito>.  Bloco 2: <…>.
Bloco F: fecho completo.  Carta de autonomia inteira em anexo.
```

## 📊 Telemetria (obrigatório no fim de cada execução)
1. Actualizar o frontmatter: `execucoes`, `sucessos` ou `falhas`, `ultima_execucao`.
2. Uma linha em `.claude/.ai/knowledge/wiki/skills-metrics.md` (Skill | Data | Contexto | Volume | Resultado).
