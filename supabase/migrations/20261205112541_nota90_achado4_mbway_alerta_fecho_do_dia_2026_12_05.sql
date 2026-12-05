-- nota-90-2026-12-05, achado-4 (segunda parte): no fecho do dia (corrida da meia-noite, que olha
-- para ontem) o alerta sai sempre que um cliente acabou o dia sem conseguir pagar, mesmo com uma
-- só falha (05, 06 e 10 de novembro ficavam calados com a regra dos 3 pagamentos).
-- Troca só a condição dentro de mbway_alerta_falhas(date); o resto fica como na migração anterior.
do $m$
declare
  v_def text := pg_get_functiondef('public.mbway_alerta_falhas(date)'::regprocedure);
  v_de text := 'or r.falhadas >= 2) then';
  v_para text := 'or r.falhadas >= 2' || chr(10)
    || '             -- Fecho do dia: um cliente que acabou o dia sem conseguir pagar conta sempre.' || chr(10)
    || '             or (v_dia < v_hoje and r.clientes_sem_pagar >= 1)) then';
begin
  if position('Fecho do dia' in v_def) > 0 then
    return;
  end if;
  if position(v_de in v_def) = 0 then
    raise exception 'mbway_alerta_falhas: condicao esperada nao encontrada';
  end if;
  execute replace(v_def, v_de, v_para);
end
$m$;
