# B34 Qualquer prato da Guarda — como aplicar (precisa-claude-ai)

Missão nota-90-2026-12-05, bloco B34 (06/12/2026). **Nada foi aplicado em produção** (nesta sessão o
MCP Supabase só fez SELECT). Não mexe em dinheiro: nenhum preço, taxa, token, carteira ou ledger muda.

## 1. SQL (uma parte só, sem DROP, sem REVOKE sobre o que já existe)

| Ficheiro | md5 | sha256 |
|---|---|---|
| `supabase/migrations/PROPOSTA_20261206_nota90_b34_prato_da_cidade.sql` | `7dac9d5ffe5408fe203c41fe2f0a02ed` | `57a2c62a920ec7d57575f5a62ad7ddc4af2aba3487cb4b75c78ae1e23fce8cc9` |

- Aplicar com `apply_migration` (nome sugerido `nota90_b34_prato_da_cidade`). Idempotente: aplicar duas
  vezes dá o mesmo (provado). Só `insert ... on conflict do nothing`, `create table if not exists`,
  políticas dentro de `DO $$ ... if not exists`, e dois `revoke ... from anon` sobre as DUAS tabelas novas.
- Depois de aplicar: correr o bloco `do $prova$ ... end $prova$;` do cabeçalho (rollback; tem de dar
  `"veredicto": "PASSA"`), guardar o ficheiro com o timestamp de produção em `supabase/migrations/` e
  correr `get_advisors` (as duas tabelas nascem com RLS ligada).
- Prova local (Postgres 16 de deitar fora): `prova_local_saida.txt` — 14 verificações OK, bloco do
  cabeçalho = PASSA, aplicar 2 vezes igual, reverter limpo. Correr outra vez:
  `PGHOST=<socket> PGPORT=<porta> PGUSER=postgres ./02_correr_prova_local.sh`.

## 2. Edge Functions (publicar depois do SQL; skill `deploy-edge-function`)

- `places-proxy`: ação nova `procurar_prato` (pesquisa de texto da Google, só restaurantes, raio de
  25 km da Guarda, cache de 5 min e o mesmo limite de 40 pedidos/min). As outras ações não mudaram.
  `verify_jwt` continua true.
- `client-assistant`: ferramenta nova `prato_na_cidade` (só vai ao modelo com
  `feature_prato_da_cidade` = true), regra 4b no prompt (só com o interruptor), ação nova
  `pedir_prato_cidade` (as apps antigas recebem `pedir_favor` com a descrição já escrita) e registo em
  `prato_cidade_pesquisas`. Sem o SQL, a função segue igual (interruptor lido como desligado). Não há
  chamada nova a modelos: é o mesmo Amigo (Claude, porteiro `ia_claude_pode`, gastos em `ia_gastos`).

## 3. Ligar e provar ("Pronto" do bloco)

1. Painel → Clientes → "Qualquer prato da Guarda" → Ligado (ou Definições → CLIENTE →
   `feature_prato_da_cidade`). Opcional: preço de referência do cozido à portuguesa.
2. Conta de teste, app nova (publicada com este ramo): no Amigo Bora, "quero cozido à portuguesa".
   Esperado: resposta com o restaurante e o preço aproximado, botão "Pedir ao <restaurante>".
3. Tocar no botão: abre o Favor preenchido (local = restaurante com coordenadas, compra = sim,
   estimativa = preço aproximado). Pagar em DINHEIRO, `is_test_order`.
4. Estafeta de teste: aceita, vai ao restaurante; preço real acima do tecto → pedido de aprovação
   (`favor_aprovacoes`) → cliente aprova → compra → entrega. SELECT de volta em `orders`,
   `favor_aprovacoes` e `prato_cidade_pesquisas`; linha `b34-pronto` no e2e_log.

## 4. Fica de fora (registado)

- **Ligação automática de voz ao restaurante**: a central de voz da VPS (`voz/atendente`, Asterisk +
  `central.py`) só atende chamadas, não liga para fora, e a VPS tem 1 CPU e ~330 MB livres. Pôr
  chamadas para fora era peso novo na VPS. O preço real confirma-se no balcão pelo fluxo de aprovação
  do Favor que já existe.

## 5. Reverter

Só desligar: o interruptor no painel. De vez: o bloco `COMO SE REVERTE` do cabeçalho da proposta
(corre-se à mão; apaga as duas tabelas e as três definições).
