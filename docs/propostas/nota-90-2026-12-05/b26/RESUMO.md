# B26 · Pedidos à espera — resumo (06/12/2026)

## O que é
Na app do estafeta, ao lado de "Onde há mais pedidos", aparece "Pedidos à espera": a lista dos
pedidos perto (raio 5 km, configurável) que estão à procura de estafeta, com o ganho em número
grande (já com a gorjeta), a distância até à recolha, a distância da entrega e as paragens
(favor com paragem em casa e regresso = 4). Botão "Fico com este".

## Porque é PROPOSTA (mexe no despacho)
O "Fico com este" atribui um pedido a um estafeta fora do motor de ofertas. Zona protegida:
nada foi aplicado em produção (o MCP do Supabase só correu SELECT para ler o esquema e as
funções reais). Quem aplica: Claude.ai/Danilo.

## Ficheiro a aplicar
`supabase/migrations/PROPOSTA_20261206_nota90_b26_pedidos_a_espera.sql`
sha256 `4a6c87de6f8eb8508fdf5d81cc816321d7664881dfb72aeb71ada8d27e7fe1aa` (revisão 07/12; a
versão anterior `a28deb03…` NÃO se aplica: tinha a fuga de GPS/telefone descrita abaixo)

- Revisão 07/12 (segurança): `_pedidos_a_espera_estafeta(uid)` era SECURITY DEFINER e recebia
  qualquer uid; como em produção as funções novas dão EXECUTE a `authenticated` por defeito e o
  PostgREST expõe funções com `_`, um cliente com sessão podia ler GPS e telefone de qualquer
  estafeta. Agora é SECURITY INVOKER e filtra `p_uid = auth.uid()`: só é chamada pelas duas
  funções definer (que lhe passam `auth.uid()`); chamada direta devolve zero linhas para outro
  estafeta. Fechada sem REVOKE. Prova T7 (abaixo).

- Sem DROP e sem REVOKE (só aparecem em comentários). Tudo CREATE OR REPLACE / IF NOT EXISTS /
  ON CONFLICT DO NOTHING. Aplicada duas vezes seguidas na prova: igual.
- Nasce DESLIGADO (`feature_pedidos_a_espera = false`): aplicada, nada muda até o admin ligar.
- Não altera `driver_accept_offer`, `dispatch_*`, `_dispatch_candidatos_online`, preços nem ganhos.

## Como funciona o trinco
`estafeta_fico_com_este(pedido)` faz `SELECT ... FOR UPDATE` na linha do pedido e depois a MESMA
escrita de `driver_accept_offer` (assigned_driver_id, driver_id, status driverAccepted, limpa a
oferta, telefone), com `app.order_transition_source = 'estafeta_fico_com_este'` (o
`order_driver_assignment_audit` regista-o como caminho oficial). Quem chega em segundo espera
pela tranca e recebe `ja_tem_estafeta`.

Decisões:
- Não rouba ofertas: pedido com oferta viva a OUTRO estafeta → `oferecido_a_outro` (+ segundos).
- Não escreve `current_driver_offer_id` antes de aceitar (isso dispararia o push de oferta e uma
  linha falsa em `ofertas_prestador_log`). Por isso não chama `driver_accept_offer` por dentro.
- Quem pode: as mesmas regras de `_dispatch_candidatos_online` (aprovado, não banido, online com
  sinal fresco, papel delivery, sem TVDE ativa, < 3 entregas, favor só livre, carro quando o pedido
  pede, modo demonstração) + NIF/atividade (`_estafeta_fiscal_bloqueado`) + raio.
- `trg_recalc_earnings_on_assign` continua a correr ao atribuir: em pedidos agrupados o ganho pode
  ser recalculado como já acontece hoje no aceitar normal.

## Prova (Postgres 16 local, base descartável)
`bash docs/propostas/nota-90-2026-12-05/b26/correr_prova.sh` → `saida_prova.txt`
- T0–T6 numa sessão, tudo em ROLLBACK: sem sessão = unauthorized; desligado = recusa sem mexer;
  lista certa (ganho 4,60 + 1,00 gorjeta, 0,3 km, 2 paragens; favor 4 paragens; oferta de outro no
  fim); 9 recusas sem mexer no pedido; A fica; repetir = idempotente; B depois = ja_tem_estafeta;
  `driver_accept_offer` (cópia verbatim de produção) continua a funcionar; registo fechado a
  estafetas (RLS sem políticas); painel admin barra estafeta, valida raio 1–20, audita.
- T7 (revisão 07/12, em ROLLBACK, montado como produção: EXECUTE a authenticated + RLS
  `drivers_select_own`): a função auxiliar não é SECURITY DEFINER; cliente e outro estafeta
  recebem 0 linhas do estafeta A (sem e com RLS); A vê-se a si e a lista continua a funcionar.
  Com a versão anterior da PROPOSTA o T7 falha (confirmado).
- **Corrida: 20 rondas com os estafetas A e B em duas ligações reais a acordar no mesmo instante
  (10 sem segurar, 10 a segurar 0,3 s) + 1 ronda de trinco (A segura 2 s, B entra 0,5 s depois e
  espera ~2 s pela tranca). 0 falhas em 21: em todas só um ficou.** Painel depois:
  `{"ficou": 21, "ja_tem_estafeta": 21}`.

## Opcional (fechar EXECUTE a anon)
As funções já recusam sem sessão/admin e a tabela tem RLS sem políticas. Se quiserem também tirar
o EXECUTE a anon (regra "funções novas nascem fechadas a anon"), é um passo à parte, só sobre as
funções NOVAS deste ficheiro (não tira nada que exista hoje):
`revoke execute on function public.estafeta_pedidos_a_espera(), public.estafeta_fico_com_este(text), public.admin_pedidos_a_espera_painel(integer), public.admin_pedidos_a_espera_configurar(boolean, numeric) from public, anon;`
e depois `grant execute ... to authenticated` (já está no ficheiro).

## Depois de aplicar
1. `select key, value from platform_settings where key in ('feature_pedidos_a_espera','pedidos_a_espera_raio_km');` → false, 5.
2. Ligar no painel: Entregas → "Pedidos à espera (estafeta)".
3. Teste real: dois telemóveis de estafeta de teste, um pedido `is_test_order`, os dois carregam
   "Fico com este" → só um fica (o painel mostra 1 "pegou" e 1 "chegou tarde").
4. Reverter: desligar o interruptor (o resto fica inerte).
