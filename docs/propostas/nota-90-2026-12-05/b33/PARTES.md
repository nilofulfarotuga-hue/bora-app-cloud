# B33 · partes para aplicar (Claude.ai aplica; nada aplicado ainda)

Ordem, com a impressão digital (md5) de cada ficheiro:

1. `supabase/migrations/PROPOSTA_20261206_nota90_b33_parte1_definicoes_tabelas.sql`
   md5 `f63f4fc2379ff70cdcdfe37b24dcda6d`: as definições (com o interruptor a `false`), o robô
   `edge-lista-barata` no `claude_robos`, e as tabelas `lista_barata_comparacoes`/`lista_barata_fotos`
   com RLS. Não tem DROP. O REVOKE só se aplica às tabelas novas.
2. `supabase/migrations/PROPOSTA_20261206_nota90_b33_parte2_funcoes.sql`
   md5 `d2f1226cc628273fa53929ed2edb8d25`: as funções novas (`lista_mais_barata`,
   `lista_barata_foto_reservar`, `admin_lista_barata_*` e as auxiliares). Só usa CREATE OR REPLACE
   em funções novas. O REVOKE/GRANT só se aplica a elas.
3. Edge Function `supabase/functions/lista-barata-foto` (verify_jwt = true).
4. Prova em produção: `docs/propostas/nota-90-2026-12-05/b33/PROVA_EM_ROLLBACK_b33.sql`
   md5 `66db6660b810410b11c9e6fbb3522ab4`. Trocar `ADMIN_UUID` por um uuid de admin. Acaba
   sempre com o erro `RESULT TUDO CERTO | ...`: é rollback e nada fica escrito.

Para desfazer: `REVERTER_b33.sql` md5 `82d49dbc52e119eec13eee8625633368` (não se aplica junto com as partes).

Prova local: `bash docs/propostas/nota-90-2026-12-05/b33/correr_prova.sh`. Aplica as partes 2 vezes,
dá 72 OK e, depois do rollback, fica `0/false`. A saída está em `saida_prova.txt`.

Depois de aplicar: registar `precisa-claude-ai` como feito, com estes md5, e um passo no `e2e_log`
(fluxo `nota-90-2026-12-05`, passo `b33`). O interruptor fica desligado até o Danilo mandar ligar.
