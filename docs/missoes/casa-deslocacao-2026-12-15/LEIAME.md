# casa-deslocacao (15/12/2026)

Regra do Danilo (15/12/2026, já autorizada): "mesmo esquema da limpeza". Os pedidos de Casa
passam a cobrar deslocação pela estrada desde o centro da Guarda: 0 até 10 km, 8 € até 15 km,
depois 15 € + 1 €/km, máximo 32 km. Caso real: pedido 7d87d9fc no Rochoso, 23,8 km = 24 €.

## Servidor (POR APLICAR — Claude.ai, fora das horas dos pedidos)

`.claude/.ai/missoes/casa-deslocacao-2026-12-15/PROPOSTA-casa-deslocacao.sql` (com COMO APLICAR e PROVAS).
A bora-tranca recusou o Write em `supabase/migrations/` e o classificador recusou a 2.ª tentativa
(ver `docs/TRANCAS.md`); por isso a migração vive na pasta das propostas, como manda a casa, e ao
aplicar copia-se para `supabase/migrations/20261215223000_casa_deslocacao.sql`.

- 6 chaves `casa_travel_*` (mesmos valores da limpeza, separadas): free_km 10, tier1_max_km 15,
  tier1_cents 800, tier2_base_cents 1500, per_km_cents 100, max_km 32. Editáveis no painel
  (Casa → Configurações → "Deslocação").
- `casa_travel_fee(lat, lng)`: a mesma conta da `cleaning_travel_fee`; km de estrada por
  `cleaning_road_km` (a grelha de estradas é geografia, partilhada).
- `casa_pedidos.deslocacao_cents` (dentro do `total_cents`) e `deslocacao_km`.
- `casa_criar_pedido`: calcula ao criar (preço fixo e orçamento), soma ao total, recusa acima do
  máximo (`fora_da_area`). Pedidos já criados não mudam.
- Deslocação INTEIRA para o profissional, sem comissão: `_casa_confirmar` tira a % só a
  (total − deslocação); o "ganhas X €" em `_casa_proxima_oferta`, `casa_minhas_ofertas`,
  `_casa_pedido_json`, `casa_aceitar_orcamento`, `casa_pagamento_confirmado` conta com isso.
- `casa_aceitar_orcamento`: total = orçamento do trabalho + deslocação + extras.
- `casa_desistir` (volta aos orçamentos) mantém a deslocação no total; `admin_casa_exportar`
  (ganhos) leva a coluna.

## App

- Cliente (PT-PT): o assistente pede `casa_travel_fee` quando a morada tem coordenadas e mostra
  "Deslocação (23,8 km de estrada) + 24,00 €" no resumo, somada ao total indicativo; no orçamento
  a nota "soma-se ao orçamento que escolheres"; acima do máximo mostra o aviso e não deixa pedir.
  No acompanhamento: linha da deslocação; cada orçamento mostra o total com ela ("150,00 € do
  trabalho + 24,00 € de deslocação"); aceitar usa o total.
- Profissional: na oferta de preço fixo "inclui 24,00 € de deslocação" por baixo do ganho; no
  convite "Deslocação do cliente: 24,00 € — soma-se ao teu orçamento e é toda tua"; no ecrã do
  orçamento a caixa fixa da deslocação (não se tira) e o diálogo de envio soma os dois; no trabalho
  o ganho diz que inclui a deslocação.
- Painel admin (PT-BR): ficha do pedido com a linha "Deslocação (23,8 km de estrada, vai inteira
  ao profissional)"; configurações com a secção "Deslocação (mesmo esquema da limpeza)" e as chaves
  `casa_travel_*` editáveis (RPC `admin_casa_guardar_definicao`, já existente).

## Provas

- `prova_pglite.mjs` + `base_de_prova.sql` (definições de produção de 15/12 copiadas) → `prova_pglite_saida.txt`: 33/33.
  Correr com PGlite 0.2.17 (a 0.3.x estoira nas exceções do plpgsql):
  `node prova_pglite.mjs <pasta node_modules> base_de_prova.sql ../../../.claude/.ai/missoes/casa-deslocacao-2026-12-15/PROPOSTA-casa-deslocacao.sql`
- `test/casa_deslocacao_test.dart` (modelo, textos, cliente, profissional, painel, texto da proposta).
- Falta (depende da migração aplicada): pedido de teste real no Rochoso a mostrar 24 € na app e no painel.
