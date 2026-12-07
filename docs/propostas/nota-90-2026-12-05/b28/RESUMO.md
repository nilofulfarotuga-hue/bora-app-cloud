# B28 · Ajuda por IA para estafetas — resumo (06/12/2026)

## O que é
Na app do estafeta aparece "Tenho uma dúvida" no cartão da entrega em curso e "Ajuda ao estafeta"
no separador Conta. O estafeta pergunta por escrito ou a falar (ditado em pt_PT; o que se dita
envia-se sozinho) — "onde deixo o saco?", "o cliente não atende" — e recebe a resposta com as
regras do Bora e o pedido em curso dele. Cada resposta tem "Ajudou?" e "Falar com uma pessoa"
(em destaque quando a regra o pede, quando o robô não tem regra ou no limite do dia), que abre
uma reclamação para a equipa e oferece o chat do suporte já com a pergunta escrita.

## Como responde
- Edge Function `ajuda-estafeta` (nova, verify_jwt): só estafetas aprovados; interruptor
  `feature_ajuda_ia_estafeta` (nasce **desligado**).
- Robô `edge-ajuda-estafeta`, classe `pessoas`, **sempre Claude Haiku** (`claude-haiku-5-5`
  forçado) pelo porteiro `ia_claude_pode` dentro de `_shared/claude.ts`; cada chamada em
  `ia_gastos`; conta de teste não gasta Claude (regra de 29/11).
- Sem Claude (porteiro diz não, sem crédito, erro, resposta que não se lê): responde a regra
  escrita que bate pelas palavras (`ajuda_estafeta_regra_para`). Nunca um motor grátis.
- Ração por pessoa: `ajuda_ia_estafeta_max_dia` perguntas nas últimas 24 h (40; 1–200 no painel).
- O pedido em curso vai ao Claude SEM nome, telefone nem morada do cliente
  (`ajuda_estafeta_contexto`: estado, loja, pagamento, dinheiro a receber, «Deixar à porta»,
  apartamento, sacos, +18, compra já paga, notas do cliente, favor). As notas do cliente e o
  favor são texto livre: antes de irem ao Claude, `limparDadosPessoais` (logica.ts) apaga
  telefones, emails, códigos postais e a rua com o número da porta («Tocar no 2.º esquerdo» fica).
- App em inglês (B24): a app manda `lingua: 'en'` e o Claude responde em inglês.

## As regras (14, editáveis no painel)
Escritas a partir do que a app já faz (botões com o nome que o estafeta vê) e das regras
escritas (`business_rules`). Onde o Bora NÃO tem regra escrita, a resposta não inventa número:
manda reportar e a equipa decide. **Por decidir pelo Danilo:** quantos minutos o estafeta espera
à porta quando o cliente não atende (hoje: "espera um pouco" + «Reportar problema»).

## Prova das perguntas reais (Postgres 16 local, base descartável)
`bash docs/propostas/nota-90-2026-12-05/b28/correr_prova.sh` → `saida_prova.txt`.
**14 de 14 perguntas na regra certa**, entre elas as 2 reais do suporte da app de estafetas
(05/11 "quanto ganhei hoje?", 26/11 "não consigo contato com o estabelecimento"), os 2 exemplos do
Danilo ("onde deixo o saco?", "o cliente não atende") e 10 situações que a app já trata
(código, morada, troco, produto em falta, loja fechada, +18, sem pedidos, acidente, compra pesada,
cancelar). T1–T10 em ROLLBACK: interruptor false, Haiku sem mexer noutros robôs, fronteira de
palavra ("reportar" não bate em "porta"), regra desligada cala, contexto sem dados do cliente,
cada estafeta só vê as suas conversas e não escreve na tabela, passar a pessoa abre 1 reclamação
(`order_issue` com pedido, `other` sem pedido) e repetir não duplica, "ajudou?" só do próprio,
painel barrado ao estafeta + limite 1–200 + regra nova responde + 2 linhas de auditoria.
Depois do ROLLBACK: `conversas=0 reclamacoes=0 interruptor=false regras=14`.

A prova com o Claude a sério (as mesmas perguntas pela Edge Function) só dá depois de aplicar
e publicar: ver "Depois de aplicar".

## Ficheiro a aplicar (Claude.ai)
`supabase/migrations/PROPOSTA_20261206_nota90_b28_ajuda_ia_estafeta.sql`
- sha256 `df91f83a98c9f6f4cf40d8da94e3d7c0ae5eeb79b491f841e633764530e796f7`
- md5 `80760cb093694a1a6a9a984cc9d986e3`
- Uma parte só (não precisa de cortes). **Sem DROP, sem REVOKE, sem ALTER FUNCTION**: CREATE TABLE
  IF NOT EXISTS, CREATE OR REPLACE FUNCTION (todas novas), políticas dentro de
  `DO $$ ... IF NOT EXISTS (pg_policies) $$`, INSERT ... ON CONFLICT DO NOTHING, e um UPDATE em
  `platform_settings.claude_robos` só quando a chave `edge-ajuda-estafeta` ainda não existe.
  Aplicada duas vezes seguidas na prova: igual.
- Não toca em dinheiro, despacho, preços, `orders` (só lê o pedido do próprio estafeta), nem RLS de
  orders/wallets/ledger. As funções recusam sem sessão; o painel recusa sem admin.

## Depois de aplicar
1. `select key, value from platform_settings where key in ('feature_ajuda_ia_estafeta','ajuda_ia_estafeta_max_dia');` → false, 40.
2. `select count(*) from ajuda_estafeta_regras;` → 14.
3. Publicar a Edge Function `ajuda-estafeta` (skill `deploy-edge-function`, verify_jwt true).
4. Painel: Robôs → "Ajuda por IA (entregador)" → ligar.
5. Prova final: com um estafeta de teste REAL (não conta de teste, essas não gastam Claude) fazer as
   14 perguntas de `prova_b28.sql`; ver no painel o motor "Claude Haiku", o tema e o custo, e em
   `ia_gastos` as linhas do robô `edge-ajuda-estafeta`.
6. Reverter: desligar o interruptor (o resto fica inerte).
