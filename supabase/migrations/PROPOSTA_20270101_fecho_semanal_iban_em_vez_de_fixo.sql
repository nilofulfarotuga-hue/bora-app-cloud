-- PROPOSTA (fecho-2-semanas B-2, 01/01/2027). NÃO APLICADA: é a Claude.ai que revê e aplica.
-- O "Fecho da semana - acertos" mandava pagar a uma loja por "MB Way +351271…", o telefone FIXO dela:
-- weekly_closeout_compile usava restaurants.phone quando mbway_phone estava vazio.
--   1) nas lojas, subject_phone só fica com um número que recebe MB Way; havendo IBAN e sendo a Bora a
--      pagar, não se usa o telefone da loja (o painel e o CSV leem a mesma coluna e ficam certos);
--   2) o resumo "to_pay" passa a levar o IBAN das lojas, para a Edge weekly-closeout-digest (v10) o mostrar.
-- Só texto: net_cents, direction e breakdown ficam iguais. Semanas com recibo já enviado não mudam.
-- Ordem: aplicar ANTES de publicar a Edge v10, e antes de segunda 04/01/2027 às 00:20 (próximo fecho).
-- Voltar atrás: repor weekly_closeout_compile com a definição anterior e apagar _mbway_que_serve.

create or replace function public._mbway_que_serve(p_numero text)
returns text language sql immutable set search_path to '' as $f$
  -- Devolve o número tal como veio se pode receber MB Way (telemóvel PT, ou estrangeiro com indicativo).
  select case
           when n ~ '^\d{9}$' then case when n like '9%' then btrim(p_numero) end
           when n ~ '^(\+|00)\d{8,15}$' then btrim(p_numero)
         end
    from (select regexp_replace(regexp_replace(coalesce(p_numero, ''), '[^0-9+]', '', 'g'),
                                '^(\+|00)?351(?=\d{9}$)', '') as n) t
$f$;
revoke all on function public._mbway_que_serve(text) from public, anon, authenticated;
grant execute on function public._mbway_que_serve(text) to service_role;

do $mig$
declare
  v_def text := pg_get_functiondef('public.weekly_closeout_compile(date)'::regprocedure);
  v_tel_antes constant text := $a$COALESCE(NULLIF(r.mbway_phone,''), r.phone),$a$;
  v_tel_depois constant text := $a$COALESCE(public._mbway_que_serve(r.mbway_phone),
                  CASE WHEN COALESCE(s.net_balance,0) > 0 AND btrim(COALESCE(r.iban,'')) <> '' THEN NULL -- paga-se pelo IBAN
                       ELSE public._mbway_que_serve(r.phone) END),$a$;
  v_res_antes constant text := $a$'mbway',subject_phone,'type',subject_type) ORDER BY abs(net_cents) DESC)
                        FROM weekly_digest_log WHERE week_start_at::date=v_ws AND direction='bora_pays')$a$;
  v_res_depois constant text := $a$'mbway',subject_phone,'type',subject_type,
                          'iban', CASE WHEN subject_type = 'partner' THEN
                            (SELECT NULLIF(btrim(r.iban),'') FROM restaurants r
                              WHERE r.id::text = subject_id OR r.user_id::text = subject_id
                              ORDER BY (r.id::text = subject_id) DESC LIMIT 1) END) ORDER BY abs(net_cents) DESC)
                        FROM weekly_digest_log WHERE week_start_at::date=v_ws AND direction='bora_pays')$a$;
begin
  -- Se a função mudou entretanto, para aqui em vez de estragar.
  if (length(v_def) - length(replace(v_def, v_tel_antes, ''))) / length(v_tel_antes) <> 1
     or (length(v_def) - length(replace(v_def, v_res_antes, ''))) / length(v_res_antes) <> 1 then
    raise exception 'weekly_closeout_compile mudou: rever a PROPOSTA_20270101 antes de aplicar';
  end if;
  execute replace(replace(v_def, v_tel_antes, v_tel_depois), v_res_antes, v_res_depois);
end $mig$;
