-- Versão final (20261208175254). A primeira versão (20261208175012, voz_tempo_ate_casa_2026_12_08) tirava a zona da
-- média das moradas guardadas; foi substituída por esta, que recebe a zona já em coordenadas. Esta tem o texto inteiro.
-- Missão robos-sabem-tudo-2026-12-08 (pedido da Claude.ai às 17:22, caso real do WhatsApp das 16:57-17:07):
-- "Qual desses é o mais rápido pra chegar em casa?" teve como resposta "daqui não consigo saber". Esta função
-- dá às lojas abertas agora um tempo aproximado até à porta de quem fala, e o robô diz as 2 ou 3 mais rápidas.
--
-- De onde vem o ponto de chegada (nunca se devolve a morada, só de onde veio):
--   1) p_zona dada: coordenadas 'lat,lng' que o voz-cerebro já tirou da zona dita pela pessoa (Google
--      Geocoding, como o pedido-telefone faz), só dentro da zona da Guarda;
--   2) senão, a morada guardada na conta do número que fala (voz_identificar -> client_addresses, a
--      predefinida primeiro);
--   3) sem nenhuma: devolve precisa_zona=true e o robô pergunta a zona da Guarda.
-- Lojas: as abertas agora pela voz_lojas_abertas (a mesma regra da app que a voz_procurar_loja usa:
-- aprovada, ligada, não "em breve", não lista de permissão, não demo).
-- Tempo (minutos, arredondado a 5): preparação da loja (takeaway_default_prep_minutes, 20 se vazio)
--   + muito movimento (busy_extra_minutes se busy_until > agora)
--   + 13 min de espera e recolha pelo estafeta
--   + caminho (linha reta x 1,3, a 24 km/h = 3,25 min por km)
--   + acerto da loja pelo histórico (mediana real dos últimos 60 dias menos o que a conta daria, entre -10 e
--     +15 min, só com 5 ou mais entregas).
-- Calibrado a 08/12/2026 com as 62 entregas de restaurantes dos últimos 90 dias: mediana real 39 min,
-- distância mediana 2 km (a distância quase não pesa; a preparação e a espera pesam). Só leitura.
create or replace function public.voz_tempo_ate_casa(p_tel text default null, p_zona text default null, p_tipo text default 'restaurantes')
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'extensions'
as $function$
declare
  v_tipo   text := lower(coalesce(nullif(btrim(p_tipo), ''), 'restaurantes'));
  v_zona   text := nullif(btrim(coalesce(p_zona, '')), '');
  v_uid    uuid;
  v_lat    double precision;
  v_lng    double precision;
  v_origem text;
  v_lojas  jsonb;
  v_res    jsonb;
begin
  if coalesce(auth.role(), '') <> 'service_role' and session_user not in ('postgres', 'supabase_admin') then
    raise exception 'voz_tempo_ate_casa: só o servidor';
  end if;
  if v_tipo not in ('restaurantes', 'mercados', 'farmacias', 'lojas', 'festas', 'todas') then v_tipo := 'restaurantes'; end if;

  if v_zona ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*,\s*-?[0-9]+(\.[0-9]+)?\s*$' then
    v_lat := split_part(v_zona, ',', 1)::double precision;
    v_lng := split_part(v_zona, ',', 2)::double precision;
    if v_lat between 40.40 and 40.70 and v_lng between -7.45 and -7.05 then
      v_origem := 'zona dita pela pessoa';
    else
      v_lat := null; v_lng := null;
    end if;
  end if;

  if v_lat is null and v_zona is null and nullif(btrim(coalesce(p_tel, '')), '') is not null then
    begin
      v_uid := nullif(public.voz_identificar(p_tel) ->> 'user_id', '')::uuid;
    exception when others then v_uid := null;
    end;
    if v_uid is not null then
      select a.lat, a.lng into v_lat, v_lng
        from public.client_addresses a
       where a.user_id = v_uid and a.lat is not null and a.lng is not null
       order by coalesce(a.is_default, false) desc, a.updated_at desc nulls last
       limit 1;
      if v_lat is not null then v_origem := 'morada guardada na conta'; end if;
    end if;
  end if;

  if v_lat is null then
    return jsonb_build_object(
      'precisa_zona', true,
      'zona_nao_reconhecida', v_zona is not null,
      'nota', case when v_zona is not null
                   then 'Não reconheci essa zona. Pergunta outra referência perto (rua, bairro ou um sítio conhecido da Guarda).'
                   else 'Não há morada guardada para este número. Pergunta em que zona da Guarda é a entrega e volta a chamar com a zona.' end);
  end if;

  select coalesce(jsonb_agg(x ->> 'nome'), '[]'::jsonb) into v_lojas
    from jsonb_array_elements(public.voz_lojas_abertas(v_tipo) -> 'abertas_agora') x;

  with l as (
    select r.id, r.name, coalesce(r.is_partner, false) parceira,
           coalesce(r.takeaway_default_prep_minutes, 20) prep,
           case when r.busy_until > now() then coalesce(r.busy_extra_minutes, 0) else 0 end ocupado,
           2 * 6371 * asin(sqrt(power(sin(radians(v_lat - r.lat) / 2), 2)
             + cos(radians(r.lat)) * cos(radians(v_lat)) * power(sin(radians(v_lng - r.lng) / 2), 2))) km
      from public.restaurants r
     where r.name in (select jsonb_array_elements_text(v_lojas))
       and r.lat is not null and r.lng is not null
       and r.approval_status = 'approved' and coalesce(r.is_active_admin, true)
       and not coalesce(r.coming_soon, false) and not coalesce(r.so_lista_permissao, false)
       and not public.is_demo_restaurant(r.id)
  ), h as (
    select l.id,
           count(o.*) n,
           percentile_cont(0.5) within group (order by
             extract(epoch from (o.delivered_at - o.created_at)) / 60
             - (l.prep + 13 + 3.25 * 1.3 * 2 * 6371 * asin(sqrt(power(sin(radians(o.dropoff_lat - o.pickup_lat) / 2), 2)
                 + cos(radians(o.pickup_lat)) * cos(radians(o.dropoff_lat)) * power(sin(radians(o.dropoff_lng - o.pickup_lng) / 2), 2))))) delta
      from l join public.orders o on o.restaurant_id = l.id
     where o.status = 'delivered' and o.created_at > now() - interval '60 days'
       and o.delivered_at > o.created_at and o.delivered_at < o.created_at + interval '3 hours'
       and o.scheduled_for is null and not coalesce(o.is_test_order, false)
       and o.pickup_lat is not null and o.dropoff_lat is not null
     group by l.id
  ), t as (
    select l.name, l.parceira, round(l.km::numeric, 1) km,
           (round((l.prep + l.ocupado + 13 + 3.25 * 1.3 * l.km
                   + case when coalesce(h.n, 0) >= 5 then greatest(-10, least(15, h.delta)) else 0 end) / 5) * 5)::int minutos,
           l.ocupado > 0 muito_movimento
      from l left join h on h.id = l.id
  )
  select coalesce(jsonb_agg(jsonb_build_object('nome', t.name, 'minutos_aprox', greatest(t.minutos, 20), 'km', t.km,
                                               'parceira', t.parceira, 'muito_movimento', t.muito_movimento)
                            order by t.minutos, t.km), '[]'::jsonb)
    into v_res from t;

  return jsonb_build_object(
    'origem', v_origem,
    'tipo', v_tipo,
    'agora', to_char(now() at time zone 'Europe/Lisbon', 'HH24:MI'),
    'mais_rapidas_primeiro', v_res,
    'nota', 'Tempo aproximado do pedido até à porta (preparação, estafeta e caminho), arredondado a 5 minutos. '
         || 'Diz as 2 ou 3 primeiras com o tempo ("cerca de 35 minutos"); a app mostra a estimativa exata no carrinho. '
         || 'Nunca digas a morada nem os quilómetros se não perguntarem.');
end;
$function$;

grant execute on function public.voz_tempo_ate_casa(text, text, text) to service_role;
