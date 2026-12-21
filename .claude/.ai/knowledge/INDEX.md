---
tema: indice-cerebro · escopo: projeto · estado: atual · atualizado: 2026-12-21
---

# 🧠 CÉREBRO DO BORA — Índice

> **Entry point.** TODO agente lê este ficheiro **antes** de trabalhar e carrega **só** os
> ficheiros do seu tema — nunca o Cérebro inteiro. Só o agente **`bibliotecario-cerebro`**
> escreve aqui (ver `PROTOCOLO.md`).
>
> **Invariante:** este índice e cada ficheiro carregam **abaixo do limite de leitura (~24 KB)**.
> Se um ficheiro crescer, o Bibliotecário parte-o por sub-tema.

## Como está organizado

```
knowledge/
  INDEX.md            ← estás aqui (índice minúsculo)
  PROTOCOLO.md        ← como ler/escrever no Cérebro
  permanente/         ← factos que valem no tempo
    semantica/        ← regras & factos (o que É verdade)
    episodica/        ← história (o que ACONTECEU)
    procedural/       ← como-fazer & lições (como se FAZ)
  sessao/             ← memória de trabalho efémera (gitignored)
  _arquivo/           ← histórico bruto + mapas de migração (nunca apagar)
```

## Frescura & escopo (ler antes de confiar num facto)
- **Escopo** por bloco: `escopo: projeto` (partilhado) ou `escopo: agente:<nome>`.
- **Estado** por facto: `estado: atual` ou `estado: superado (por X, data)`.
  Um facto `superado` fica na história para contexto — **não** o apliques; segue o `atual`.

---

## 📚 PERMANENTE

### Semântica — regras & factos
| Tema | Ficheiro | Quando ler |
|---|---|---|
| Regras de negócio (ponteiro p/ canónico 192KB) | `permanente/semantica/business-rules.md` | pricing, tokens, fees, dispatch, refund, cancelamento |
| Pricing / tokens / comissões (resumo) + REGRA ÚNICA preços não-parceiros (21/12/2026) | `permanente/semantica/pricing.md` | qualquer cálculo de dinheiro (só leitura); preço de catálogo, robôs de preços, Glovo/Uber |
| DNA — filosofia de decisão do Danilo | `permanente/semantica/dna.md` | dúvida de "como o dono decidiria" |
| 🔴 Zonas protegidas (a Trava, Fase 1) | `permanente/semantica/zonas-protegidas.md` | **antes de editar código/DB** |
| Backend map (tabelas/RPCs/edge fns/triggers/RLS) | `permanente/semantica/backend-map.md` | mexer no Supabase; "o que existe" |
| Vertical LIMPEZA (regras, pagamento, crons, telas, caveats) | `permanente/semantica/vertical-limpeza.md` | qualquer trabalho na limpeza doméstica |
| Vertical MULTIPAPEL (duplo-papel estafeta⇄limpeza, ponte) | `permanente/semantica/multipapel.md` | 2.º papel sem conta nova; my_roles_summary; badges/prefill |
| Exército (elenco de agentes) | `permanente/semantica/exercito.md` | escolher/delegar a um agente |
| 📜 Constituição (10 princípios, índice) | `permanente/semantica/constituicao.md` | topo de contrato de agente; dúvida de princípio |
| 🔁 Loop Registry (5 perguntas + cores + economy) | `permanente/semantica/loops.md` | criar/alterar qualquer loop; watchdog |
| 📸 Estado Vivo (foto da empresa — reescrito) | `permanente/semantica/estado-vivo.md` | precisar da "foto da empresa" |
| 🛎️ Hermes Concierge (rotas + limites) | `permanente/semantica/hermes-concierge.md` | mexer no Hermes/Telegram; governança |
| 🎨 Brand-brain (marca, personas, anti-slop) | `permanente/semantica/brand-brain.md` | qualquer peça de marketing |
| Mapa de fluxos (índice + cliente/estafeta/parceiro/anti-regressão) | `permanente/semantica/mapa-de-fluxos.md` | testes E2E; entender um fluxo ponta-a-ponta |
| 📍 Ponto de retoma — teste E2E delivery-mercado-cash | `permanente/semantica/estado-teste-e2e.md` | retomar o teste E2E sem recomeçar do zero |

### Episódica — história
| Tema | Ficheiro | Quando ler |
|---|---|---|
| Bugs resolvidos (sagas + causa-raiz) — inclui abertos, marcados ABERTO (ex.: #25, fecho do "parceiro chama estafeta"); #26 loja fechada publicado a 05/10 (versionCode 650) | `permanente/episodica/bugs-resolvidos.md` | antes de "corrigir" algo já corrigido; antes de ligar ou mexer no "parceiro chama estafeta" |
| Decisões arquiteturais | `permanente/episodica/decisoes.md` | refactors, mudanças de estrutura |
| Auditoria 360° (5 P0 + placar admin) | `permanente/episodica/auditoria-360.md` | prioridades de produto/gaps |
| 🕵️ Diário 2026-07-15 caça-mentiras (executor inventava, juiz não julgava; loop religado com Juiz mecânico) | `permanente/episodica/diario-2026-07-15-caca-mentiras.md` | antes de mexer no carteiro/Juiz/e2e_log; regra: prova = git+disco |

### Procedural — como-fazer & lições
| Tema | Ficheiro | Quando ler |
|---|---|---|
| Convenções (ambiente, git, MCP, Windows) | `permanente/procedural/convencoes.md` | build/push/MCP/encoding |
| 🧮 Decision Brain (checklist de score 0–16) | `permanente/procedural/decision-brain.md` | CEO-AI/maestro antes de decisão não-trivial |
| Lições (cresce com o tempo) | `permanente/procedural/licoes/` | evitar repetir erros |
| ↳ CRLF em scripts `.sh` (Windows) | `permanente/procedural/licoes/licao-crlf-sh-eol.md` | criar hooks/scripts bash |
| ↳ Não enfraquecer asserções (Juiz) | `permanente/procedural/licoes/licao-asserts-weakened.md` | consertar teste/código sob teste |
| ↳ anti_trapaca em branch longa: usar `--base` da sessão | `permanente/procedural/licoes/licao-anti-trapaca-base-stale.md` | correr o Juiz nesta branch |
| ↳ `context.watch` em getter chamado por callback → crash | `permanente/procedural/licoes/licao-context-watch-getter.md` | Flutter/Provider: getters vs callbacks |
| ↳ Policy de Storage não pode ler `auth.users` (usar claim JWT) | `permanente/procedural/licoes/licao-storage-policy-auth-users.md` | criar/editar policies de storage.objects; upload 400 opaco |
| ↳ cron que dispara ordem na fila a cada sinal = spam por construção | `permanente/procedural/licoes/licao-spam-ordens-autoreferencial.md` | desenhar/religar qualquer agente reativo (evolution-engine e futuros) |
| ↳ 5 causas-raiz de robustez do loop autónomo (pipe SSH, rate-limit falso, RAM/lock, juiz mudo, timeout) | `permanente/procedural/licoes/licao-robustez-loop-autonomo-2026-07-13.md` | mexer no carteiro/executor headless/Juiz |
| ↳ `[skip ci]` no commit de cima salta o build do push inteiro | `permanente/procedural/licoes/licao-skip-ci-no-commit-de-cima.md` | antes de empurrar um commit de relatório/documentos por cima de código |
| ↳ "Autorizo tudo" é a ordem, não a chave (não abre a Trava nem o classificador do Claude Code) | `permanente/procedural/licoes/licao-autorizo-tudo-e-a-ordem-nao-a-chave.md` | a Trava ou o classificador recusam com a ordem do Danilo já dada; push de produção recusado |
| ↳ DELETE/UPDATE sem política RLS devolve 204 e muda ZERO linhas | `permanente/procedural/licoes/licao-apagar-sem-politica-devolve-204.md` | botões de apagar/editar no painel; antes de dizer "apagado" ou registar na auditoria |
| ↳ Autoteste Android: emulador do CI em UTC vs. hora de Lisboa (de verão falha das 08h às 10h) | `permanente/procedural/licoes/licao-autoteste-android-relogio-utc.md` | autoteste falha em `botao-ver-carrinho`; escolher a hora de um envio para produção |
| ↳ Faixa horizontal em `Row` de largura fixa transborda → autoteste cai com "Multiple exceptions" | `permanente/procedural/licoes/licao-esqueleto-row-largura-fixa-transborda.md` | faixas/carrosséis/esqueletos na UI; autoteste CI com "Multiple exceptions (2)" |
| ↳ `Supabase.initialize` em teste liga `app_links`: passa no Windows, cai no macOS | `permanente/procedural/licoes/licao-supabase-em-teste-liga-app-links.md` | testes Flutter que arrancam o Supabase; iOS cai num teste que passa no PC |
| ↳ iPhone só se publica sozinho com push em `lib/`/`ios/`/`integration_test/`/`pubspec.yaml` | `permanente/procedural/licoes/licao-ios-so-arranca-com-lib-ios-pubspec.md` | depois de push só de testes/docs que tem de chegar ao iPhone |
| ↳ Juiz: `PHANTOM_FIX` em falso quando a avaria é do arnês de teste | `permanente/procedural/licoes/licao-juiz-phantom-fix-em-arnes-de-teste.md` | o Juiz rejeita um conserto só de `test/`; nunca trocar `--task` |
| ↳ `snapSizes` com lista nova em cada build cancela o arrasto do dedo (`DraggableScrollableSheet` compara por identidade); `tester.drag` não apanha | `permanente/procedural/licoes/licao-snapsizes-lista-nova-cancela-arrasto.md` | gavetas/folhas arrastáveis (`DraggableScrollableSheet`); testar arrasto num ecrã que se redesenha |
| Aprovador-vermelho — conhecimento de triagem (Balde A/B) | `permanente/procedural/aprovador-vermelho-triagem.md` | antes de triar a fila `robot_suggestions`; staleness de item Balde B não é bug |
| ↳ Aprovador-vermelho — histórico de corridas ATIVO (2026-07-24 em diante) | `permanente/procedural/aprovador-vermelho-historico-corridas.md` | ver detalhe de uma corrida recente (corridas 2026-07-20/21 movidas para arquivo em 2026-07-27 por tamanho) |
| ↳ Aprovador-vermelho — anomalia backoff exponencial do script gatilho | `permanente/procedural/aprovador-vermelho-anomalia-backoff-script.md` | investigar disparos repetidos do FALLBACK 30MIN / deploy de `hermes-aprovador-vermelho.sh` (partido de `aprovador-vermelho-triagem.md` em 2026-07-27) |
| ↳ Aprovador-vermelho — histórico arquivado (2026-07-20 a 2026-07-21) | `permanente/procedural/aprovador-vermelho-historico-corridas-arquivo-2026-07-20-a-21.md` | só para auditoria histórica; não precisa para triagem ativa (partido em 2026-07-27 por tamanho) |
| ↳ Aprovador-vermelho — histórico arquivado (2026-07-18 a 2026-07-19) | `permanente/procedural/aprovador-vermelho-historico-corridas-arquivo-2026-07-18-a-19.md` | só para auditoria histórica; não precisa para triagem ativa (partido em 2026-07-24 por tamanho) |
| ↳ Aprovador-vermelho — histórico arquivado (2026-07-10 a 2026-07-16, lotes fechados) | `permanente/procedural/aprovador-vermelho-historico-corridas-arquivo-2026-07-ate-16.md` | só para auditoria histórica; não precisa para triagem ativa (partido em 2026-07-21 por tamanho) |
| ⛔ Modo de trabalho 2026-07-15 — [superado: fila religada na mesma noite c/ Juiz mecânico] mas a REGRA DE PROVA fica: git/disco, nunca `e2e_log` | `permanente/procedural/modo-de-trabalho-2026-07-15.md` | antes de tocar carteiro/campainha/VPS ou confiar em `e2e_log` |

---

## 🗂️ Fontes canónicas (fora do Cérebro, referenciadas por ele)
| Fonte | Ficheiro | Papel |
|---|---|---|
| Regras de negócio (verdade dos números) | `.claude/.ai/business_rules.md` (192 KB) | ler por secção, nunca inteiro |
| Trava determinística (Fase 1) | `.claude/HOOKS.md` | o que está bloqueado e porquê |
| Auditoria 360° (relatório completo) | `audits/AUDITORIA_PARIDADE_360_2026-07-01.md` | detalhe por superfície |
| Memória partilhada dos agentes | `.claude/agents/agent-memory.md` | regras de comportamento dos agentes |
| Skill CEO-AI (orquestrador) | `.claude/skills/ceo-ai/SKILL.md` | identidade, prioridades, workflow |

## 🔗 Espelho Obsidian
O vault (`C:\Users\danil\Desktop\Bora`) é espelhado pelo agente **`obsidian-sync`** (unidirecional,
SHA256). **Não** construir sync nova aqui.
