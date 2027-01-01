-- 01/01/2027 — "Reabrir" acerto do estafeta (Danilo: "Sim", 01/01/2027 19:59).
-- A app reabria e depois chamava compute_driver_settlement, que authenticated não pode executar: o acerto ficava
-- reaberto mas com as contas antigas. Dar EXECUTE a authenticated deixaria qualquer estafeta regravar o seu acerto;
-- por isso é admin_reabrir_acerto (só admin) que recalcula. Nenhuma fórmula nem valor muda; nenhum GRANT novo.
-- Vale já em todas as apps: 'recalcular' = false faz a app saltar a segunda chamada.
do $mig$
declare
  d text := pg_get_functiondef('public.admin_reabrir_acerto(text,text,date,text)'::regprocedure);
  a text[] := array[
    $a$  v_n       int := 0;$a$,
    $a$  GET DIAGNOSTICS v_n = ROW_COUNT;$a$,
    $a$'linhas', v_n,$a$,
    $a$'pedido pela app ao servidor a seguir'$a$,
    $a$'recalcular', p_subject_type = 'driver')$a$];
  n text[] := array[
    $n$  v_n       int := 0;
  v_calc    jsonb;$n$,
    $n$  GET DIAGNOSTICS v_n = ROW_COUNT;

  -- 01/01/2027: as contas do estafeta refazem-se aqui, na mesma transação (se falhar, nada fica reaberto).
  IF p_subject_type = 'driver' THEN
    v_calc := public.compute_driver_settlement(p_subject_id::uuid, v_ws, true);
    IF (v_calc ->> 'settlement_id') IS DISTINCT FROM v_id::text THEN
      RAISE EXCEPTION 'recalculo_falhou: o acerto recalculado não é o que foi reaberto';
    END IF;
  END IF;$n$,
    $n$'linhas', v_n, 'valor_novo', v_calc -> 'net_balance',$n$,
    $n$'feito no servidor ao reabrir'$n$,
    $n$'recalcular', false, 'valor_novo', v_calc -> 'net_balance')$n$];
begin
  for i in 1 .. array_length(a, 1) loop
    if (length(d) - length(replace(d, a[i], ''))) / length(a[i]) <> 1 then
      raise exception 'âncora % não aparece exatamente uma vez', i;
    end if;
    d := replace(d, a[i], n[i]);
  end loop;
  execute d;
end $mig$;

-- A guarda do cálculo só conhecia o papel 'admin'; is_admin() é a regra única do painel (papel ou email do Danilo).
-- Muda só quem pode pedir a conta de outra pessoa; a fórmula fica intacta.
do $mig$
declare
  d text := pg_get_functiondef('public.compute_driver_settlement(uuid,timestamptz,boolean)'::regprocedure);
  a text := $a$IF NOT EXISTS (SELECT 1 FROM auth.users
                    WHERE id = v_caller
                      AND raw_app_meta_data->>'role' = 'admin') THEN$a$;
begin
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then
    raise exception 'âncora da guarda não aparece exatamente uma vez';
  end if;
  execute replace(d, a, 'IF NOT public.is_admin() THEN');
end $mig$;
