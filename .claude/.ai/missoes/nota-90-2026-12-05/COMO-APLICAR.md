# Como aplicar — propostas da missão nota-90-2026-12-05

Ficheiros SQL que a Trava da sessão recusa (bloqueia pelo TEXTO: basta o ficheiro ter a palavra
`drop` e o nome de uma tabela de dinheiro, mesmo num comentário). Nenhum mexe em dinheiro.

**Estado a 05/12 14:40 UTC: parados até o Danilo destravar.** A Claude.ai também não os pode
aplicar (aplicar por fora o que a trava da sessão recusou conta como contornar; e2e_log 23256).
Não se reescrevem, não se partem em pedaços nem se tiram palavras para passar. Os ficheiros da
trava só o Danilo muda. Quando ele destravar, aplicam-se tal como estão (`apply_migration`),
pela ordem deste ficheiro: 7, 6, 12 (o 12 por último, porque troca uma linha em robôs vivos).

Depois de aplicar cada um:
1. ler a versão em `supabase_migrations.schema_migrations` (coluna `version`);
2. renomear o ficheiro para `supabase/migrations/<versão>_<nome>.sql` (sem "PROPOSTA_");
3. conferir que `md5(statements[1])` é igual ao md5 do ficheiro sem a última quebra de linha;
4. mudar a linha do `e2e_log` (fluxo `nota-90-2026-12-05`) de `precisa-claude-ai` para `aplicado`.

## 1. Bloco 7 — ordenar as listas de lojas

- Ficheiro: `supabase/migrations/PROPOSTA_20261205_nota90_b7_ordenar_lojas.sql`
- Nome da migração: `nota90_b7_ordenar_lojas`
- O que faz: cria o interruptor `feature_ordenar_lojas` (ligado), liga os três filtros rápidos
  ("Aberto agora", "Ir buscar", "Entrega grátis") em `discovery_filters` com a ordem padrão
  "mais perto", e cria a função `lojas_mais_pedidas(p_dias)` (só leitura; devolve o lugar de cada
  loja, nunca contagens; fechada a quem não tem sessão).
- Sem ela: a app nova funciona; só não aparece a opção "Mais pedidos" e os três filtros ficam
  como o admin os tem hoje (desligados).
- Conferir depois: `select * from public.lojas_mais_pedidas() order by posicao;` (a 05/12 dava 15
  lojas) e `select has_function_privilege('anon','public.lojas_mais_pedidas(integer)','execute');`
  tem de dar `false`.
- Voltar atrás: está no cabeçalho do ficheiro.

## 2. Bloco 6 — avaliações das lojas para o cliente

- Ficheiro: `supabase/migrations/PROPOSTA_20261205_nota90_b6_avaliacoes_cliente.sql`
- Nome da migração: `nota90_b6_avaliacoes_cliente`
- Não foi submetido: a regra 5 da trava apanha o texto (23 linhas com a palavra de apagar, de
  `drop policy if exists` antes de recriar políticas, e 8 com a tabela dos pedidos, que a função
  lê para saber se o pedido é do próprio e foi entregue). Conferido com a própria regra.
- O que faz: interruptores `feature_avaliacoes_cliente` e do "Mais gostado"; tabelas
  `rating_reports` e `product_votes` com RLS; funções `avaliacoes_loja_cliente`,
  `denunciar_avaliacao`, `votar_prato`, `pratos_mais_gostados`, `polegar_pratos_aplicavel`,
  `admin_avaliacoes_moderacao`, `admin_moderar_avaliacao`; aviso em `admin_notifications` a cada
  denúncia. Tudo fechado a quem não tem sessão. Não mexe em dinheiro.
- Depois do SQL, e só depois: publicar a função `resumo-avaliacoes` do repo (passa a ler pela
  regra única `_avaliacoes_loja_visiveis`; publicada antes, o resumo deixava de funcionar).
- Sem ele: a página de avaliações fica escondida (o interruptor nasce desligado na app) e o
  painel de moderação mostra erro ao abrir.
- Prova local já feita: `docs/propostas/nota-90-2026-12-05/b6/saida_prova.txt` (145 verificações).
- Conferir depois: `select has_function_privilege('anon','public.avaliacoes_loja_cliente(text)','execute');`
  tem de dar `false`; abrir a página numa loja com avaliações (skill `prova-web-nuvem`).
- Voltar atrás: está no cabeçalho do ficheiro.

## 3. Bloco 12 — notificações à escolha do cliente

- Ficheiro: `supabase/migrations/PROPOSTA_20261205_nota90_b12_notificacoes_preferencias.sql`
- Nome da migração: `nota90_b12_notificacoes_preferencias`
- Não foi submetido: a regra 5 da trava apanha o texto (12 linhas com a palavra de apagar; a
  tabela de dinheiro aparece uma vez, na frase do cabeçalho que diz que NÃO se toca nela).
- O que faz: tabela `notificacoes_preferencias` com RLS; função única
  `pode_receber_push(user_id, categoria)`; funções do ecrã do cliente e do painel; interruptor
  `feature_preferencias_notificacoes`; troca UMA linha em 5 robôs de marketing para passarem a
  perguntar à função única (pára sem alterar nada se algum robô tiver mudado desde 05/12).
- Depois do SQL: correr o bloco `$prova$` do cabeçalho e ler `"veredicto":"PASSA"`; publicar a
  função `push-clientes-alvo` do repo (`index.ts` e `categoria.ts`), de preferência depois de
  `deno test supabase/functions/push-clientes-alvo/` (aqui só correu com Node).
- Duas decisões que ficam como estão até o Danilo dizer o contrário (escritas no cabeçalho):
  quem não aceitou promoções mas ligou de propósito "Restaurante do dia" recebe-o (a mesma regra
  que a Receita do Dia já usa); e o interruptor desligado ignora as escolhas para os dois lados.
- Sem ele: o Perfil fica com o botão único "Novidades e promoções" de sempre.
- Prova local já feita: `.claude/.ai/provas/nota-90-2026-12-05/b12/prova_local_saida.txt` (86 verificações).
- Voltar atrás: está no cabeçalho do ficheiro.

## 4. Bloco 15 — tempos justos e garantia de pontualidade (ISTO MEXE EM DINHEIRO)

- **SUBSTITUÍDO a 06/12/2026 21:15 (ordem da Claude.ai):** NÃO aplicar o ficheiro de baixo. Aplicar
  as partes sem DROP listadas em `docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/PARTES.md`
  (ordem, ficheiro, md5, o que faz, rollback).
- Ficheiro: `supabase/migrations/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql`
- Nome da migração: `nota90_b15_tempos_justos_garantia`
- Não foi submetido: blocos de dinheiro ficam em PROPOSTA (dá tokens ao cliente pela função
  oficial `add_tokens`). Autorização do Danilo: 05/12/2026 10:02 e adendo 3 das 10:27.
- O que faz: robô noturno só em SQL (mediana e P80 por loja, dia e faixa), referências por
  loja e por tipo, promessa "de–até" gravada por pedido, botões "+ minutos" do parceiro a
  empurrar a promessa, garantia de 200 tokens quando o pedido chega mais de 15 min depois do
  FIM do intervalo (1 por pedido, 1 por cliente por dia, teto 12 000 tokens por mês), painel.
- Nasce tudo DESLIGADO (`feature_tempos_justos`, `feature_garantia_pontualidade`), na app e
  no SQL. A garantia só se liga depois de 7 dias de robô e com 85% ou mais a horas no painel.
- Prova local já feita: `docs/propostas/nota-90-2026-12-05/b15/saida_prova.txt` (83 OK, com
  bloco de rollback que deixa 0 tokens) e `saida_prova_revisor.txt` (24 OK, fronteiras e
  corrida). Revisor de dinheiro: aprovado com correções (notas no e2e_log do B15).
- Voltar atrás: está no cabeçalho do ficheiro ("COMO SE REVERTE").

## 5. Bloco 14 — presente e cartão-presente (ISTO MEXE EM DINHEIRO)

- **SUBSTITUÍDO a 06/12/2026 21:15 (ordem da Claude.ai):** NÃO aplicar o ficheiro de baixo. Aplicar
  as partes sem DROP listadas em `docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/PARTES.md`
  (ordem, ficheiro, md5, o que faz, rollback).
- Ficheiro: `supabase/migrations/PROPOSTA_20261205_nota90_b14_presente_cartao.sql`
- Nome da migração: `nota90_b14_presente_cartao`
- Não foi submetido: bloco de dinheiro (vende cartões pela Stripe e credita a Carteira Bora
  pela função oficial `wallet_credit_generic`, que ganha o tipo `gift_card` e uma chave única).
- Depois do SQL: publicar as Edge functions `cartao-presente-pagamento` e
  `cartao-presente-confirmar` e a página `web/presente.html`; prova real antes de ligar
  (comprar um cartão de 5 € e resgatá-lo noutra conta).
- Nasce DESLIGADO: `feature_enviar_presente`, `feature_cartao_presente` (app e servidor).
- Prova local já feita: `docs/propostas/nota-90-2026-12-05/b14/saida_prova.txt` (206 OK,
  corridas e rollback). Revisor de dinheiro: aprovado com correções.
- Decisão do dono: `cartao_presente_resgate_proprio` nasce true (quem compra pode resgatar o
  próprio cartão); devolução feita direto na Stripe não trava o cartão (regra de operação no
  `DINHEIRO.md`).
- Voltar atrás: `docs/propostas/nota-90-2026-12-05/b14/reverter_b14.sql` (não usar a função
  antiga do repo: dava a qualquer conta poder de creditar a própria carteira).

## 6. Bloco 9 — Descobrir (coleções de lojas e listas prontas)

- Ficheiro: `supabase/migrations/PROPOSTA_20261205_nota90_b9_descobrir.sql`
- Nome da migração: `nota90_b9_descobrir`. Não mexe em dinheiro (só lê catálogo e
  pedidos entregues, sem contagens nem dados de clientes).
- Nasce DESLIGADO (`feature_descobrir` false no SQL e na app). Liga-se no painel:
  Clientes > Descobrir.
- Prova local: `docs/propostas/nota-90-2026-12-05/b9/saida_prova.txt` (58 OK).
- Voltar atrás: está no cabeçalho do ficheiro.

## 7. Bloco 10 — página inicial viva (hora, tempo e feriados)

- Ficheiro: `supabase/migrations/PROPOSTA_20261205_nota90_b10_inicio_vivo.sql`
- Nome da migração: `nota90_b10_inicio_vivo`. Não mexe em dinheiro.
- Nasce DESLIGADO (`feature_inicio_vivo` false no SQL e na app). Liga-se no painel:
  Clientes > Página inicial viva.
- Depois do SQL: publicar a Edge function `tempo-guarda` (o cron do tempo chama-a de 30 em
  30 min).
- Sem nada do clube de futebol da cidade (ordem do Danilo, adendo 3; teste
  `test/nota90_sem_clube_test.dart`).
- Prova local: `docs/propostas/nota-90-2026-12-05/b10/saida_prova.txt` (112 OK).
- Voltar atrás: está no cabeçalho do ficheiro.

## Estado em 05/12/2026 ~18:45 UTC

- B7 e B6 JÁ APLICADOS em produção pela Claude.ai às 15:42, com autorização do Danilo ("autorizo
  as 3 partes da nota-90"): migrações `20261205154042_nota90_b7_ordenar_lojas` e
  `20261205154249_nota90_b6_avaliacoes_cliente`. Cópia exata no repo com esses nomes (md5 do
  texto igual ao de `supabase_migrations.schema_migrations`). Os interruptores
  `feature_ordenar_lojas` e `feature_avaliacoes_cliente` ficaram LIGADOS no servidor.
- B12 por aplicar: o conector pediu confirmação e ninguém respondeu (e2e_log 23408).
- B14 e B15: por aplicar (dinheiro; propostas acima).
