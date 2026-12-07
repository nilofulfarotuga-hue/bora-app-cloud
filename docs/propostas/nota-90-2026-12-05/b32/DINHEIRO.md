# B32 Bora+ — as contas, uma a uma (ISTO MEXE EM PAGAMENTO/DINHEIRO)

Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí"), com os
valores do prompt nota-90 B32. Nada aplicado em produção. Interruptor `feature_bora_mais` nasce `false`.

## Valores (todos em `platform_settings.bora_mais_config`, mudam-se no painel)

| o quê | valor | onde |
|---|---|---|
| mensal | 4,99 € (499 cêntimos), IVA incluído | `preco_mensal_cents` |
| anual | 49,99 € (4999 cêntimos), IVA incluído | `preco_anual_cents` |
| pedido mínimo | 15,00 € de subtotal (1500) | `pedido_minimo_cents` |
| tipos de pedido | `restaurant`, `storeShopping` (restaurantes, mercados, lojas) | `tipos` |
| primeiro mês grátis | DESLIGADO; 30 dias quando ligado, só para quem nunca teve Bora+ | `primeiro_mes_gratis`, `dias_gratis` |
| IVA | 23 % (só para separar o IVA dentro da receita no painel) | `iva_pct` |

Valores de preço lidos na produção a 06/12/2026 (SELECT): `delivery_base_fee_cents` 250,
`delivery_base_distance_km` 4, `delivery_per_km_cents` 50, `apartment_surcharge_total_cents` 150,
`driver_base_fee_cents` 380, `driver_per_km_cents` 20, `partner_visible_commission_pct` 0,10,
`partner_hidden_markup_pct` 0,05, `client_service_fee_pct` 0,05, `non_partner_markup_pct` 0,15,
`non_partner_service_fee_cents` 99, `driver_profit_share_pct` 0,30, `driver_surcharge_cents` 80,
`bag_fee_restaurant_cents` 30, `bag_fee_supermarket_per_bag_cents` 10.

## A regra da entrega grátis

A taxa de entrega é `2,50 € + 0,50 € × (km − 4, se > 4) + 1,50 € se for apartamento`
(`pricing_calculate`, igual para parceiro e não parceiro). O Bora+ tira **só a taxa base**:

    desconto = arredondar( max(0, min(2,50 ; taxa_que_ainda_há − km_a_mais − apartamento)), 2 )

`taxa_que_ainda_há` é a taxa já depois da entrega grátis da própria loja e da do 1.º pedido, por
isso a mesma base nunca sai duas vezes. O desconto sai de `delivery_fee`, de `customer_total` e de
`platform_commission` (exatamente como a entrega grátis do 1.º pedido já faz desde 11/2026).
**`driver_earnings` não é tocado**: o estafeta recebe o mesmo.

## As contas da prova (feitas à mão; a máquina deu o mesmo — `saida_prova.txt`)

### 1. Pedido de 16 € num restaurante parceiro, 3 km (o "Pronto" do bloco)
- entrega: 2,50 (3 km ≤ 4, sem km a mais)
- serviço: 16 × 5 % = 0,80
- parte da loja: 16 × 0,90 / 1,05 = 13,714… → 13,71; markup oculto: 13,71 × 5 % = 0,6855 → 0,69
- comissão Bora: 16 − 13,71 − 0,69 = 1,60
- estafeta: 3,80 + 0,20 × 3 = 4,40
- saco: 0,30
- **sem Bora+ (Bruno)**: total 16 + 0,80 + 2,50 + 0,30 = **19,60**; entrega 2,50; estafeta 4,40
- **com Bora+ (Ana)**: desconto = min(2,50 ; 2,50 − 0 − 0) = 2,50 → entrega **0,00**, total
  19,60 − 2,50 = **17,10**, comissão 1,60 − 2,50 = **−0,90**, estafeta **4,40 (igual)**.
  Linha em `bora_mais_beneficios`: desconto 2,50.

### 2. 16 €, parceiro, 6,3 km, apartamento
- entrega: 2,50 + 0,50 × 2,3 = 1,15 + 1,50 = 5,15
- desconto: min(2,50 ; 5,15 − 1,15 − 1,50) = 2,50 → entrega **2,65**
- total: 16 + 0,80 + 5,15 + 0,30 = 22,25 → **19,75**
- estafeta: 3,80 + 0,20 × 6,3 + 1,00 (apartamento) = **6,06** (igual com e sem Bora+)

### 3. Mercado NÃO parceiro, 20 €, 2 km
- entrega 2,50; serviço 0,99; comissão 0,99; saco 0,10
- estafeta: fixo 3,80 + 0,80 + 0,40 = 5,00; lucro Bora = 3,00 (15 %) + 2,50 + 0,99 = 6,49;
  líquido 6,49 − 5,00 = 1,49; 30 % = 0,447 → 0,45; estafeta **5,45**
- sem Bora+: total 20 + 0,99 + 2,50 + 0,10 = 23,59
- com Bora+: entrega **0,00**, total **21,09**, comissão 0,99 − 2,50 = **−1,51**, estafeta **5,45**.
  (Repare: a entrega grátis DA LOJA recalcula e baixa o ganho do estafeta no não parceiro; o Bora+
  não, porque desconta depois do cálculo.)

### 4. Fronteiras
- 14,99 € → abaixo do mínimo → entrega 2,50. 15,00 € certinhos → entrega 0.
- Loja com entrega grátis própria (parceiro, mínimo 10 €), 16 €, 5 km: taxa 3,00, a loja tira a
  base → 0,50; o Bora+ dá min(2,50 ; 0,50 − 0,50) = **0** → fica 0,50 (nada sai duas vezes).
- `sendPackage`, `takeaway`, `carryGroceries`, `errand`: 0 (fora dos tipos).
- Assinatura `por_pagar`: 0. `a_terminar` dentro do período: desconto. Depois do `fim_periodo`: 0.
- Interruptor desligado: o preço é IGUAL ao de antes das propostas (a prova compara o JSON
  inteiro do quote antes e depois).

### 5. A assinatura
- Fatura de 4,99 €: IVA incluído = 499 × 23 / 123 = 93,31 → **0,93 €**; sem IVA 4,06 €.
- A mesma fatura (`stripe_invoice_id`) duas vezes = conta 1 vez (`ON CONFLICT DO NOTHING`).
- Painel do mês na prova: receita 4,99; IVA 0,93; custo de 2 entregas grátis 2 × 2,50 = 5,00;
  saldo 4,99 − 0,93 − 5,00 = **−0,94 €**.
- Anual vs mensal: 12 × 4,99 = 59,88; 59,88 − 49,99 = **9,89 €** de poupança (selo no ecrã).

### 6. Revisão 07/12: nunca cobrar sem dar o Bora+ (assinatura órfã)

O caso: o cliente paga 4,99 € no navegador e a app perde o regresso (app morta, ou volta pelo
site). Antes, ao tocar outra vez em "Assinar", o `bora_mais_iniciar` anulava a linha paga e abria
outra sessão: a subscrição paga ficava presa a uma linha `anulada` que a ronda não conferia e o
painel escondia → 4,99 € por mês sem entrega grátis. Agora:

- **A base**: o `bora_mais_iniciar` só anula um `por_pagar` que nunca chegou à Stripe (sem sessão
  nem subscrição). Com sessão ou subscrição por conferir recusa `por_conferir`; com `falhou`
  recusa `pagamento_em_falta`. Prova 9b: a Carla paga (sessão `cs_carla_1`) → o 2.º iniciar
  recusa, a linha continua `por_pagar`, só há 1 linha dela, a ronda apanha-a; a sessão paga
  sincroniza → `ativa`, desconto 2,50 €, 3.º iniciar `ja_assinante`.
- **A Edge Function** (`assinar`): lê a sessão antiga na Stripe antes de abrir outra. Paga →
  sincroniza (o cliente fica com o que pagou, sem 2.ª cobrança). Aberta → `checkout.sessions.expire`
  primeiro (deixa de poder ser paga); se a Stripe recusar porque foi paga nesse instante, lê outra
  vez e sincroniza. Expirada → anula (`bora_mais_sincronizar` com `status: 'expired'`).
  Subscrição `incomplete` (cartão a pedir confirmação) → cancelada na Stripe antes de abrir outra.
- **A ronda** (`bora_mais_por_conferir`): passa a incluir os `por_pagar` com sessão ou subscrição
  (pago sem a app ver → sincroniza na hora seguinte; expirado → anula) e os `falhou` sempre.
- **A app**: `bora_mais_estado` devolve `por_confirmar`; o Perfil › Bora+ chama `confirmar` ao
  abrir em vez de mostrar "Assinar". `falhou` aparece como "O último pagamento falhou" com
  "Cancelar Bora+" (e sem botão de assinar).
- **Pagamento em falta** (`past_due`): `daPessoa` e `cancelar` aceitam `falhou`. Cancelar = cancela
  JÁ na Stripe (não há período pago a manter) e anula as faturas abertas (`invoices.voidInvoice`):
  a Stripe deixa de tentar cobrar. `assinar` com `falhou` responde `pagamento_em_falta` (nunca uma
  2.ª subscrição enquanto a 1.ª ainda cobra). Prova 9b: `past_due` → `falhou`, desconto 0,
  iniciar recusa, ronda confere; `canceled` → `terminada` e pode voltar a assinar.
- **O painel**: uma linha `anulada` que tenha subscrição na Stripe aparece sempre na lista (e no CSV).

Contas: quem paga 4,99 € tem a entrega grátis (2,50 € por pedido ≥ 15 €) desde a ronda seguinte ou
do momento em que abre o Perfil; nenhuma pessoa tem duas subscrições a cobrar ao mesmo tempo; a
fatura `in_carla_1` conta 1 vez.

### 7. Revisão 07/12 (2.ª): o painel conta só o que é real e a cobrança não parece órfã

- **Pedido cancelado, rejeitado ou reembolsado** (`orders.status` cancelled/rejected ou
  `payment_status` refunded/cancelled*): a linha em `bora_mais_beneficios` fica (histórico), mas
  sai do custo e da contagem do mês (`bora_mais_beneficio_conta`). Prova 9c: o pedido grátis
  cancelado e o reembolsado tiram 2 × 2,50 = **5,00 €** ao custo e 2 entregas à contagem.
- **Fatura reembolsada ou disputa perdida na Stripe**: a Edge Function lê as faturas com
  `expand: ['data.charge.dispute']` e manda `reembolsado_cents` = `amount_refunded` + valor da
  disputa `lost`, nunca acima do pago. A base guarda em `bora_mais_pagamentos.reembolsado_cents`
  (a fatura continua a contar uma vez). Receita do mês = pago − devolvido; IVA na mesma proporção:
  4,99 € devolvidos → receita −4,99, IVA −0,93 (prova 9c). Novo número no painel: "Reembolsos e
  disputas". Limite: a ronda só confere assinaturas vivas/por pagar/falhadas; um reembolso feito
  depois de a assinatura estar `terminada` só entra se alguém sincronizar essa assinatura.
- **Aviso falso no sininho**: o `stripe-webhook` (não tocado) grava `pagamento_sem_etiqueta`
  'high' para cada fatura da assinatura (o payment_intent não tem draft_id nem order_id). Um
  gatilho `BEFORE INSERT` em `admin_notifications` reclassifica SÓ quando o cliente Stripe é de uma
  assinatura Bora+ E a descrição é de fatura de assinatura ("Subscription …"): passa a
  `bora_mais_cobranca`, gravidade 'low', sem ligação a /admin/orphans, com "Não é pagamento órfão:
  não reembolsar". Outro cliente, ou outro pagamento do mesmo cliente, continua órfão (prova 9c).
  A página /admin/orphans lê `payment_drafts` e não os avisos: não muda.

## Onde o dinheiro passa (e o que não muda)

- **Cobrança**: Stripe Checkout em modo assinatura, na conta escolhida por
  `stripeParaNovoPagamento` (a mesma dos pedidos: hoje `stripe_conta_nao_tvde = "empresa"`), preço
  `tax_behavior: inclusive`. Só cartão (a Stripe não faz débitos recorrentes por MB WAY).
- **Ledger**: `post_order_to_ledger` não muda. No parceiro, a loja e a comissão saem do subtotal
  (a entrega não entra) → iguais. No não parceiro a comissão vem de `platform_commission`; quando o
  desconto a põe negativa, não se escreve linha de comissão (como já acontece com a entrega grátis
  do 1.º pedido). `apply_order_financial_split` só usa o subtotal → igual. `ledger_entries` não é
  tocado.
- **Receita das assinaturas**: fica em `bora_mais_pagamentos` (não no ledger dos pedidos); o
  custo em `bora_mais_beneficios`. As duas aparecem no painel e no CSV.
- **Não muda**: `pricing_calculate`, `pricing_calculate_loja`, `pricing_service.dart`, despacho,
  `finalizePurchase`, `bora_tokens`, `stripe-webhook`, RLS de orders/wallets/ledger.

## Reverter
1. Já, sem migração: painel › Dinheiro › Bora+ › desligar (ou
   `select admin_bora_mais_configurar(false, null);`). Desconto 0 no pedido seguinte.
2. Tirar o código das duas funções: `EXECUTE` da definição guardada em
   `bkp_b32_funcoes_20261206` (uma linha por função).
3. As assinaturas pagas cancelam-se na Stripe (ou pela ação `cancelar` da Edge Function).
