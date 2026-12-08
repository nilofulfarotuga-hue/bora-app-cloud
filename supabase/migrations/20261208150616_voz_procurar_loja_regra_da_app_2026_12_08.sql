-- Cópia no repo da migração que a Claude.ai aplicou em produção a 08/12/2026 às 15:06 (versão 20261208150616),
-- guardada pela missão robos-sabem-tudo-2026-12-08 (regra: migração aplicada em produção fica também no repo).
-- 08/12/2026 Claude.ai: o robô só pode falar de lojas que a app mostra ao público.
-- Faltava a mesma regra de descobrir_colecoes: is_active_admin (desligada pela equipa, ex.: Pizza Hut, Lidl),
-- so_lista_permissao (loja escondida/demonstração, ex.: Farmácia Rêgo, A3) e is_demo_restaurant.
create or replace function public.voz_procurar_loja(p_nome text)
 returns table(nome text, tipo text, parceira boolean, disponivel_na_app boolean, horario jsonb, parecenca numeric)
 language plpgsql
 stable security definer
 set search_path to 'public', 'extensions'
as $function$
declare
  q text := lower(extensions.unaccent(trim(coalesce(p_nome, ''))));
  resto text[];
  v_tipo text;
begin
  if length(q) < 2 then return; end if;

  select coalesce(array_agg(w), '{}'::text[]) into resto
    from regexp_split_to_table(regexp_replace(q, '[^a-z0-9 ]', ' ', 'g'), '\s+') w
   where w <> ''
     and w not in ('quais','qual','que','os','as','o','a','e','ha','tem','estao','esta','aberto','abertos','aberta',
                   'abertas','hoje','agora','de','da','do','das','dos','no','na','nos','nas','em','para','guarda','bora',
                   'lista','todos','todas','neste','momento','sao','funcionar','funcionam','ai','aqui','ja','ainda');
  if coalesce(array_length(resto, 1), 0) = 0 then
    v_tipo := 'todas';
  elsif resto <@ array['restaurante','restaurantes','comida','comer','takeaway','refeicao','refeicoes'] then
    v_tipo := 'restaurantes';
  elsif resto <@ array['farmacia','farmacias'] then
    v_tipo := 'farmacias';
  elsif resto <@ array['mercado','mercados','supermercado','supermercados'] then
    v_tipo := 'mercados';
  elsif resto <@ array['loja','lojas','sitio','sitios','estabelecimento','estabelecimentos'] then
    v_tipo := 'todas';
  end if;

  if v_tipo is not null then
    return query
      select r.name::text, r.category::text, coalesce(r.is_partner, false), true,
             to_jsonb(r.business_hours), 1.00::numeric
        from public.restaurants r
        cross join lateral (select public.is_partner_open(r.id, now()) as e) o
       where r.name !~* '(demo|teste)'
         and r.approval_status = 'approved'
         and coalesce(r.is_active_admin, true)
         and not coalesce(r.coming_soon, false)
         and not coalesce(r.so_lista_permissao, false)
         and not public.is_demo_restaurant(r.id)
         and coalesce((o.e ->> 'is_open')::boolean, true)
         and not coalesce(r.pausa_ate > now(), false)
         and (v_tipo = 'todas'
              or (v_tipo = 'restaurantes' and r.category = 'restaurant')
              or (v_tipo = 'farmacias' and r.category = 'pharmacy')
              or (v_tipo = 'mercados' and r.category = 'supermarket'))
       order by coalesce(r.is_partner, false) desc, r.name
       limit 15;
    return;
  end if;

  return query
  with palavras_q as (
    select public.voz_esqueleto(w) as sk from regexp_split_to_table(q, '\s+') w where length(w) >= 3
  ),
  lojas as (
    select r.name, r.category, r.is_partner, r.coming_soon, r.approval_status, r.business_hours,
           lower(extensions.unaccent(r.name)) as n
      from public.restaurants r
     where r.name !~* '(demo|teste)'
       and r.approval_status = 'approved'
       and coalesce(r.is_active_admin, true)
       and not coalesce(r.coming_soon, false)
       and not coalesce(r.so_lista_permissao, false)
       and not public.is_demo_restaurant(r.id)
  ),
  pontos as (
    select l.*,
           greatest(
             extensions.similarity(l.n, q),
             extensions.word_similarity(q, l.n),
             coalesce((
               select max(1 - extensions.levenshtein(public.voz_esqueleto(w), pq.sk)::numeric
                            / greatest(length(public.voz_esqueleto(w)), length(pq.sk), 1))
                 from regexp_split_to_table(l.n, '\s+') w, palavras_q pq
                where length(w) >= 3 and length(pq.sk) >= 2
             ), 0)
           )::numeric as p
      from lojas l
  ),
  com_topo as (select pontos.*, max(pontos.p) over () as topo from pontos)
  select pt.name::text, pt.category::text, coalesce(pt.is_partner, false),
         true,
         to_jsonb(pt.business_hours), round(pt.p, 2)
    from com_topo pt
   where (pt.p >= greatest(0.45, pt.topo - 0.3)) or pt.n like '%' || q || '%'
   order by pt.p desc
   limit 5;
end $function$;
