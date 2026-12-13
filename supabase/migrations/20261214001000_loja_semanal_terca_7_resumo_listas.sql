-- Missão loja-semanal-terca-2026-12-13 · parte 7 (Claude.ai/Danilo, 13/12/2026 ~22:50):
-- os cartões das listas (Restaurantes, Supermercados, Lojas) mostravam
-- "40-55 min", "2,50 €" e "Estafeta entrega rápida" nas lojas semanais/diárias.
-- Em vez de uma chamada por loja (entrega_semanal_opcoes), a app faz UMA chamada
-- e recebe o resumo das lojas ligadas: taxa de entrega, dias e horas das janelas.
--
-- Só leitura. Aberta também a anon: as listas aparecem antes do login e o
-- resumo não tem nada de privado (é o que a loja anuncia no cartão).
-- APLICAR FORA DAS HORAS DOS PEDIDOS (regra 15). Desfazer: drop function.

create or replace function public.entrega_semanal_lojas_resumo()
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'restaurant_id', c.restaurant_id,
           'taxa_entrega', round(c.taxa_entrega_cents / 100.0, 2),
           'modo_diario', c.dias_semana is not null,
           'dias', to_jsonb(coalesce(c.dias_semana, array[c.dia_semana])),
           'de', (select min(j->>'inicio') from jsonb_array_elements(c.janelas) j),
           'ate', (select max(j->>'fim') from jsonb_array_elements(c.janelas) j)
         ) order by c.restaurant_id), '[]'::jsonb)
    from public.loja_entrega_semanal c
   where c.ligado;
$$;

revoke all on function public.entrega_semanal_lojas_resumo() from public;
grant execute on function public.entrega_semanal_lojas_resumo() to anon, authenticated, service_role;

comment on function public.entrega_semanal_lojas_resumo() is
  'Resumo das lojas com entrega semanal/diária ligada, para os cartões das listas (uma chamada só).';
