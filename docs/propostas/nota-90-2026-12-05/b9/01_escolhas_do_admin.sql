-- B9 · o que o admin grava no painel ENTRE a 1.ª e a 2.ª aplicação da PROPOSTA.
-- A prova confere depois que a 2.ª aplicação não desfez nada disto.
\set ON_ERROR_STOP on

-- Como a app: liga-se como authenticator, veste "authenticated", é o admin.
set session authorization authenticator;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);

-- Aba "Lojas da terra": desmarca o Fuku Sushi.
update public.descobrir_lojas_da_terra set da_terra = false where restaurant_id = 'fuku-sushi-guarda';
-- Aba "Listas prontas": muda o título de uma lista e cria outra.
update public.listas_prontas set titulo = 'Pequeno-almoço da casa' where slug = 'pequeno-almoco';
insert into public.listas_prontas (slug, titulo, ordem, itens)
values ('lanche-da-tarde', 'Lanche da tarde', 5, '[{"nome":"Pão de forma","pesquisa":"pão de forma","unidades":3}]'::jsonb);

reset role;
reset session authorization;
select set_config('request.jwt.claim.sub', '', false);

-- Aba "Coleções": em produção grava-se por admin_update_setting (que esta base
-- de brincar não tem); aqui o mesmo efeito, direto.
update public.platform_settings
   set value = jsonb_set(value, '{novos_no_bora,dias}', '45'::jsonb)
 where key = 'descobrir_colecoes';
