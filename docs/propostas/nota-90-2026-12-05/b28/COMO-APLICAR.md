# B28 · como aplicar (precisa-claude-ai)

Quem aplica: Claude.ai pelo MCP do Supabase (`apply_migration`), projeto `ojykpzwqrtusfeakzrna`.
Nada disto foi aplicado em produção por esta sessão (o MCP só correu SELECT para ler o esquema).

1. Confirmar a impressão digital do ficheiro do ramo `ai/2026-12-06-nota-90-b28`:
   `supabase/migrations/PROPOSTA_20261206_nota90_b28_ajuda_ia_estafeta.sql`
   sha256 `df91f83a98c9f6f4cf40d8da94e3d7c0ae5eeb79b491f841e633764530e796f7`,
   md5 `80760cb093694a1a6a9a984cc9d986e3`.
2. `apply_migration` com o nome `nota90_b28_ajuda_ia_estafeta` e o conteúdo do ficheiro inteiro
   (uma parte só; não tem DROP, REVOKE nem ALTER FUNCTION, não deve pedir confirmação).
3. Copiar o ficheiro para `supabase/migrations/<timestamp de produção>_nota90_b28_ajuda_ia_estafeta.sql`.
4. Verificar:
   - `select key, value from platform_settings where key in ('feature_ajuda_ia_estafeta','ajuda_ia_estafeta_max_dia');` → `false`, `40`
   - `select count(*) from ajuda_estafeta_regras;` → `14`
   - `select tema from ajuda_estafeta_regra_para('onde deixo o saco?');` → `entregar_saco`
   - `select value->'edge-ajuda-estafeta'->>'modelo' from platform_settings where key='claude_robos';` → `claude-haiku-5-5`
   - `select classe from ia_robos_regra where robo='edge-ajuda-estafeta';` → `pessoas`
5. Publicar a Edge Function `supabase/functions/ajuda-estafeta` (verify_jwt = true).
6. O interruptor fica desligado até o painel o ligar (Robôs → "Ajuda por IA (entregador)").
