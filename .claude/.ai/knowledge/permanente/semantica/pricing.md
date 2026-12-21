---
tema: pricing · escopo: projeto · estado: atual · atualizado: 2026-12-21
id: pricing
tipo: service
origem: [.claude/.ai/business_rules.md, lib/services/pricing_service.dart]
ultima_confirmacao: 2026-07-08
zona: vermelha
confianca: auto
---

# 💶 Pricing / Tokens / Comissões — resumo operacional

> Resumo de LEITURA. A verdade final está em `.claude/.ai/business_rules.md` e no código
> 🔴 protegido (`pricing_service.dart`, RPCs `pricing_*`). Não recalcular à mão nos ecrãs.

## Entrega — `estado: atual`
- Base: **€2,50 até 4 km** + **€0,50/km** acima.
- Markup: **15% não-parceiro** / **10+5+5% parceiro**.
- Cash: **máximo €40** por pedido (trigger `enforce_cash_payment_limit`).
- Sacos: restaurante **€0,30** fixo · mercado **€0,10/unidade**.
- A entrega €2,50 até 4 km é a taxa de ENTREGA e continua válida; não confundir com a taxa de
  serviço do não-parceiro (abaixo).

## Preços de catálogo não-parceiro — REGRA ÚNICA — `estado: atual` (2026-12-21)
Fonte: página `regra-unica-precos-nao-parceiros` do livro (`claude_ai_memoria`, atualizada
2026-12-21 09:00 UTC; ordem do Danilo 21/12 09:32, 09:34 e 09:56); cópia no repo em
`.claude/skills/agentes/mercados/regra-unica-precos.md`. Valores lidos por SELECT a 2026-12-21:
`non_partner_markup_pct = 0.15`, `non_partner_service_fee_cents = 99`. Vale sobre qualquer outra
página, skill ou comentário.
- `products.price` = base **SEM** margem. O cliente vê **base × 1,15**. Taxa de serviço
  não-parceiro **€0,99**.
- Referência: o que o cliente vê = preço da **Glovo** na Guarda (Continente, Auchan, McDonald's,
  Burger King) ou da **Uber Eats** (Intermarché). Base = maior valor cujo ×1,15 não passa o preço
  da plataforma.
- **Nunca baixar** (nenhum robô baixa um preço); **só subir** — para a plataforma, ou para o talão
  quando no balcão se paga mais que a base (o talão manda).
- Prateleira do estafeta = `products.preco_balcao_real` (vazio = `price`); o robô do talão
  corrige-a para cima e para baixo; trigger `trg_products_zzzz_robo_nao_baixa` impede robôs de baixar.
- Tamanho diferente nunca muda preço · subida >50% fica por confirmar · robô que lê zero = ERRO ·
  não se contorna bloqueio de site (continente.pt desde 23/11/2026).
- Farmácias parceiras: regra própria, seguem a Glovo nos dois sentidos.
- Mudar regra, margem ou taxas = "autorizo" do Danilo.
- **Já NÃO valem** (`estado: superado (por esta regra, 2026-12-21)`): 21% (×0,8261), 18% (08/09),
  taxa de serviço €2,50 do não-parceiro, "20 cêntimos abaixo da Glovo" (05/09), "preço puro do
  site oficial", Continente/Uber ×0,85. Marcados em `episodica/decisoes.md`,
  `semantica/business-rules.md`, `procedural/estado-atual-consolidado.md` e no canónico
  `.claude/.ai/business_rules.md` (§2.2, §27.2.1, §27.7).

## Comissão parceiro 10+5+5 — `estado: atual` (Batch D)
- **10%** `partner_commission_visible` (parceiro paga no settlement).
- **5%** `partner_markup_hidden` (embutido no preço; cliente não vê).
- **5%** `partner_service_fee_client` / `service_fee` (visível no recibo do cliente).

## Estafeta — `estado: atual`
- **€3,80 + €0,20/km** · bónus **€0,80** (storeShopping/carry/send) · **+€3** stacked parceiro.
- Partilha **30%** do lucro líquido Bora (não-parceiro).

## Tokens — `estado: atual`
- Driver **+40** normal / **+50 = entrega de loja parceira** (não é stacking). Cliente
  **3 tokens por €** — `GREATEST(1, ROUND(valor×3))`.
- **100 tokens = €0,50** · máx **50%** de desconto. DB `bora_tokens`, trigger `trg_award_tokens_on_delivery`.
- **Delivery e Limpeza atribuem tokens; TVDE e marcações NÃO.** A **Limpeza passou a atribuir
  tokens em prod (2026-07-06)** dentro da função `_cleaning_complete` (role `'cleaner'`), ver
  `semantica/vertical-limpeza.md`. ~~Limpeza tem proposta pendente
  `supabase/PROPOSTA_20260706_cleaning_tokens.sql`~~ — **estado: superado (proposta descartada;
  aplicado em prod, 2026-07-06)**.
- ✅ **Contradição resolvida (2026-07-06, commit `4d34a2a`):** `business_rules.md` §4.2 corrigido —
  a regra certa é "3 tokens por €" (o código, `ROUND(price×3)`). — Facto anterior "cliente ganha
  3% do valor": **estado: superado (por correção do §4.2, 2026-07-06)**.

## Onde o dinheiro é forçado no servidor
Ledger append-only + `enforce_financial_immutability` (orders_financial_lock) + `_enforce_refund_cap`.
Editar qualquer um disto = 🔴 bloqueado pela Trava (ver `zonas-protegidas.md`).
