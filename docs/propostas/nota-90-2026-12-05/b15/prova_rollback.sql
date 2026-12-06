-- B15 · ensaio LOCAL do bloco "PROVA EM ROLLBACK" que vem comentado no fim da PROPOSTA.
-- O correr_prova.sh tira o bloco do próprio ficheiro da PROPOSTA (variável :bloco) e corre-o aqui
-- numa base limpa, com os interruptores DESLIGADOS como vão estar em produção, e 2 pedidos
-- entregues de 2 clientes. No fim confirma que o bloco não deixou NADA escrito.
\pset format unaligned
\pset tuples_only on

insert into auth.users (id, email, raw_app_meta_data) values
  ('a0000000-0000-0000-0000-00000000000a', 'ana@x.pt', '{}'),
  ('b0000000-0000-0000-0000-00000000000b', 'bruno@x.pt', '{}');
insert into public.restaurants (id, name, category, lat, lng, is_partner, is_active_admin) values
  ('loja-dados', 'Tasca com Dados', 'restaurant', 40.5400, -7.2700, true, true);
insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id, delivered_at, dropoff_lat, dropoff_lng) values
  ('RB-atrasado', now() - interval '80 minutes', 'a0000000-0000-0000-0000-00000000000a', 'delivered', 'restaurant', 'partnerRestaurant', 'loja-dados', now() - interval '20 minutes', 40.5580, -7.2700),
  ('RB-a-horas',  now() - interval '90 minutes', 'b0000000-0000-0000-0000-00000000000b', 'delivered', 'restaurant', 'partnerRestaurant', 'loja-dados', now() - interval '40 minutes', 40.5580, -7.2700);

create temporary table antes as select key, value from public.platform_settings;

\set ON_ERROR_STOP off
\i :bloco
\set ON_ERROR_STOP on

select case when
      (select count(*) from public.bora_tokens) = 0
  and (select count(*) from public.pedido_promessas) = 0
  and (select count(*) from public.garantia_pontualidade_pagamentos) = 0
  and (select count(*) from public.tempos_justos_corridas) = 0
  and (select count(*) from public.in_app_notifications) = 0
  and (select count(*) from public.platform_settings s join antes a using (key) where s.value is distinct from a.value) = 0
  and (select bool_and(value = 'false'::jsonb) from public.platform_settings
        where key in ('feature_tempos_justos', 'feature_garantia_pontualidade'))
  then 'OK  ROLLBACK: depois do bloco não ficou nada escrito (0 tokens, 0 promessas, 0 pagamentos, 0 avisos, definições iguais, interruptores desligados)'
  else 'FALHOU: o bloco de rollback deixou alguma coisa escrita' end as resultado \gset
select :'resultado';
select 1 / (case when :'resultado' like 'OK%' then 1 else 0 end) as confirma;
