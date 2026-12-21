---
name: weekly-market-prices
description: "PARADA desde 21/12/2026 (não correr): lia o continente.pt, que bloqueia robôs, e baixava preços. A regra dos preços está em agentes/mercados/regra-unica-precos.md."
metadata:
  type: data
  category: market
  depends_on: bora-knowledge
  uses_edge_fns: []
  version: 1.0.0
  versao: 1.0
  execucoes: 0
  sucessos: 0
  falhas: 0
  ultima_execucao: null
  criada_por: pre-telemetria (rollout 2026-07-10)
---

# Weekly Market Prices

> **PARADA a 21/12/2026. Não correr.** O continente.pt bloqueia robôs desde 23/11 e este método baixava preços, contra a ordem do
> Danilo. Vale `.claude/skills/agentes/mercados/regra-unica-precos.md`. O texto abaixo é só arquivo.

Gere o ciclo semanal de **preços** de mercado. Não inventa scraping novo — orquestra o
método **confirmado** para o Continente e reporta. **Preço só de fonte oficial da loja.**

## Pré-requisitos (LER bora-knowledge ANTES de agir)
1. `bora-knowledge/knowledge/05-business-rules.md` (preço puro, markup runtime)
2. `bora-knowledge/knowledge/07-database-key-tables.md`
3. `bora-knowledge/knowledge/10-protected-zones.md` (preço/pricing intocáveis)

## Regras de preço (críticas)
- **SÓ Continente** tem método confirmado (Product-Show + JSON-LD, segunda-feira, **3.5s/req**).
- `auchan.pt` e `pingodoce.pt`: `robots.txt` **proíbe** scraping SFCC → **bloqueados** (anotado).
- Mercadona/Lidl/Intermarché: preço por fonte própria (fora desta skill por agora).
- **NUNCA** usar preço de Uber Eats / Glovo. Glovo÷1.15 é só fallback de *importação* inicial, não update.

## Ambiente
`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `BORA_ADMIN_USER_ID`.

## Uso
```bash
python scripts/check_cron_health.py                                  # estado dos pg_cron de preço
python scripts/run_continente_update.py --limit 50                   # dry-run (Product-Show, 3.5s/req)
python scripts/run_continente_update.py --commit                     # grava preços (só Continente)
python scripts/price_diff_report.py --snapshot-before before.csv     # compara antes/depois
```

## Modos
- **DEFAULT (dry-run)**: resolve preços do site oficial, mostra `antigo → novo`, NÃO grava.
- **`--commit`**: `UPDATE products SET price=:p, last_updated=:ts WHERE id=:id` (só Continente)
  + `admin_audit_log`. Rate limit obrigatório (`--rate`, default 3.5s).

## Salvaguardas
- Só `restaurant_id='continente-guarda'`. Outros mercados → recusa + nota de bloqueio.
- Só toca `price` (e `last_updated`); nunca markup, nunca comissões.
- Rate limit cortês obrigatório. `price_diff_report` para auditar antes de aplicar em massa.

## 📊 Telemetria (obrigatório no fim de cada execução)

No fim de cada execução desta skill:
1. Atualiza o frontmatter deste ficheiro: incrementa `execucoes` e `sucessos` OU `falhas`; atualiza `ultima_execucao` (YYYY-MM-DD).
2. Acrescenta UMA linha à tabela de `.claude/.ai/knowledge/wiki/skills-metrics.md` (Skill | Data | Contexto | Volume | Resultado).
O evolution-engine lê essa tabela: falhas/execucoes > 30% → candidata a reescrita; 90 dias sem uso → candidata a arquivo.
