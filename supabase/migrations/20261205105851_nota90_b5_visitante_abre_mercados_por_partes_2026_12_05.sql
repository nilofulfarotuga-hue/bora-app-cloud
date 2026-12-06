-- nota-90-2026-12-05, Bloco 5 (entrada sem conta até ao checkout).
-- Quem entra como visitante (sem sessão, papel anon) já lê restaurants e products, mas as funções
-- das lojas grandes por partes (03/12/2026) nasceram fechadas a anon. Resultado: ao abrir o
-- Continente sem conta o servidor respondia 42501 e a app caía no carregamento inteiro (os ~20 mil
-- produtos), o mesmo que fechava a app em telemóveis com pouca memória.
-- Motivo da abertura a anon: app antes do login (visitante), só leitura, sem SECURITY DEFINER nas
-- funções de produtos (correm com as regras do próprio anon, que já lê `products`).
-- `is_partner_open` devolve só aberto/fechado e a que horas abre (informação pública da loja).
grant execute on function public.loja_secoes(text, integer) to anon;
grant execute on function public.loja_secao_pagina(text, text, integer, text, integer) to anon;
grant execute on function public.loja_chave_secao(text, text, text) to anon;
grant execute on function public.loja_produto_json(public.products) to anon;
grant execute on function public.is_partner_open(text, timestamptz) to anon;
