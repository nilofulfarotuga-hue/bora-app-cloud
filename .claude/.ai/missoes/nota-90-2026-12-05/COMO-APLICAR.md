# Como aplicar — propostas da missão nota-90-2026-12-05

Ficheiros SQL que o conector desta sessão recusou (a Trava bloqueia pelo TEXTO: basta o ficheiro
ter a palavra `drop` num comentário e ler a tabela dos pedidos). Nenhum mexe em dinheiro. Estão
prontos a aplicar tal como estão, pelo lado do Claude.ai (MCP Supabase, `apply_migration`).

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
