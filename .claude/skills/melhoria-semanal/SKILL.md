---
name: melhoria-semanal
description: "Melhoria da semana (domingos 19:00, tarefa agendada da Claude.ai): placar de 5 números semana vs anterior, causas-raiz e a receita que devia ter apanhado cada erro, até 3 novidades do radar e no máximo 5 mudanças (pelo menos 1 corta ou junta algo velho). Usar quando o Danilo pedir 'melhoria da semana', 'o que melhorou' ou no ciclo semanal."
metadata:
  type: procedural
  category: evolucao
  depends_on: [bora-knowledge, aprender]
  uses_edge_fns: []
  version: 1.0.0
  criada_por: missao organograma-agentes-2026-12-15 (bloco 13)
---

# Melhoria da semana

O sistema melhora-se a si mesmo com o que aconteceu na semana (Bora, Studio, sites, agentes) e com as novidades do
radar. Corre aos domingos às 19:00 de Lisboa (tarefa agendada "Melhoria da semana" da Claude.ai, motor Opus) ou
quando o Danilo pedir. É o ciclo semanal do agente `evolution-engine`: ele analisa as skills; esta skill dá-lhe os
números, as causas e o limite de 5 mudanças.

## Passos (por esta ordem)

1. **Conferir a semana passada** (`melhoria-semanal-historico`): cada mudança da semana anterior melhorou o número
   que prometia? Se piorou, desfaz-se (pedido de revisão a reverter) e escreve-se porquê.
2. **Placar** (`placar.md`): os 5 números desta semana contra a anterior, lidos da vista `public.placar_semanal`
   (ou das consultas de reserva no mesmo ficheiro). Grava a página `placar-semanal`.
3. **Causas-raiz** (`causas-raiz.md`): os erros da semana agrupados por causa, e para cada causa a receita que o
   devia ter apanhado (skill, regra do livro, checklist ou alma de agente) e porque não apanhou.
4. **Radar** (`radar.md`): no máximo 3 novidades grátis ou já pagas que resolvem uma causa ou um número.
5. **Mudanças** (`mudancas.md`): no máximo 5. Cada uma diz que erro ou número resolve. Pelo menos 1 corta ou junta
   algo velho (skill duplicada, regra ultrapassada, rotina que ninguém lê). Zona verde faz-se; o resto é proposta.
6. **Registar**: páginas `melhoria-semanal-historico` (o que se fez e o placar, uma entrada por semana) e
   `melhoria-semanal-propostas` (o que espera decisão); linha no `e2e_log` (fluxo `melhoria-semanal`).
7. **Mensagem ao Danilo** (`mensagem.md`): 3 linhas, pela Claude.ai (portaria-danilo).

## Limites (não se negoceiam)

- Zona verde (skills, almas, checklists, textos, rotinas sem dinheiro): faz e publica pelo pedido de revisão, com o
  Juiz (`juiz-revisor`) e o `skills-doctor` verdes. Código só com teste.
- Dinheiro, preços, comissões, ganhos, Stripe, tokens, carteiras, dispatch, RLS e zonas protegidas: só proposta em
  `melhoria-semanal-propostas`, com o que muda e o número que resolve. O "autorizo" é do Danilo.
- Nada de DDL nas janelas 11:30-14:30 e 18:30-22:30 (o domingo às 19:00 está dentro: migrações ficam no ramo).
- Uma escrita de cada vez; nada de apagar dados de produção.
- Quando o Danilo corrigiu alguma coisa na semana e ainda não está em `erros-aprendidos`, grava-se com a skill
  `aprender` antes de propor mudanças.

## Fontes (recolha diária: nada de novo a construir)

`e2e_log`, `despacho`, `ia_gastos`, `erros-aprendidos`, `docs/TRANCAS.md`, os `digest-*` da semana, `radar_videos`,
`livro_reclamacoes_registo`, `support_tickets`, `support_escalations`, `orders` (sem `is_test_order`).
Ver `fontes.md` para o que cada número usa e o que ainda falta medir.

Referências: `placar.md`, `causas-raiz.md`, `radar.md`, `mudancas.md`, `mensagem.md`, `fontes.md`.
