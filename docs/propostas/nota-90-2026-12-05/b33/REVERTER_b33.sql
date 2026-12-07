-- B33 · REVERTER (NÃO se aplica com as partes; só para desfazer o B33 inteiro).
-- Tira SÓ o que as partes 1 e 2 criaram. Não mexe em nada que já existia antes do B33
-- (catálogo, pedidos, carteira, tokens, ledger, outras definições, outros robôs).
-- Primeiro passo, sempre: desligar no painel (ou a linha 1 daqui). O resto é opcional.

update public.platform_settings set value = 'false'::jsonb, updated_at = now()
 where key = 'feature_lista_mais_barata';

-- Só se for para apagar o B33 de vez (perde o histórico de comparações; fazer backup antes:
-- create table public.bkp_lista_barata_comparacoes_AAAAMMDD as table public.lista_barata_comparacoes;)
drop function if exists public.admin_lista_barata_definir(boolean, text[], integer, numeric, integer, integer);
drop function if exists public.admin_lista_barata_lista(integer, integer);
drop function if exists public.admin_lista_barata_resumo(integer);
drop function if exists public.lista_barata_foto_reservar();
drop function if exists public.lista_mais_barata(jsonb, text);
drop function if exists public._lista_barata_preco_cents(numeric, boolean);
drop function if exists public._lista_barata_km(double precision, double precision, double precision, double precision);
drop function if exists public._lista_barata_palavras(text);
drop function if exists public._lista_barata_tamanho(text);
drop table if exists public.lista_barata_fotos;
drop table if exists public.lista_barata_comparacoes;
delete from public.platform_settings
 where key in ('feature_lista_mais_barata', 'lista_barata_lojas', 'lista_barata_taxa_loja_extra_cents',
               'lista_barata_max_km_entre_lojas', 'lista_barata_max_itens',
               'lista_barata_comparacoes_por_dia', 'lista_barata_fotos_por_dia');
update public.platform_settings set value = value - 'edge-lista-barata', updated_at = now()
 where key = 'claude_robos' and value ? 'edge-lista-barata';
