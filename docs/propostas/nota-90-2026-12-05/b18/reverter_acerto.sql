-- B18 · desfaz PROPOSTA_20261206_nota90_b18_destaque_acerto.sql (se um dia tiver sido aplicada).
-- ⚠️ MEXE EM DINHEIRO: só com ordem do Danilo. Corre com psql a partir desta pasta:
--   psql ... -f reverter_acerto.sql
-- 1) Repõe as duas funções de acerto exatamente como estavam em produção a 06/12/2026
--    (_producao_funcoes_acerto.sql: md5 conferido pelo correr_prova.sh).
-- 2) Desliga a cobrança e apaga a função da linha nova.
-- A coluna partner_weekly_settlements.destaque_bora_total FICA (guarda o que já se cobrou;
-- com as funções repostas deixa de ser escrita). O histórico do parceiro e a lista do admin
-- continuam a mostrar essa coluna (só leitura; 0 nas semanas novas).
\set ON_ERROR_STOP 1
begin;
\ir _producao_funcoes_acerto.sql
update public.platform_settings set value = 'false'::jsonb, updated_at = now()
 where key = 'destaque_cobrar_no_acerto';
drop function if exists public._destaque_total_semana(text, timestamptz, timestamptz);
drop function if exists public._destaque_ligar_acerto(text, timestamptz, timestamptz, uuid);
commit;
