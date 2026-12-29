-- JÁ APLICADA em produção a 29/12/2026 (via MCP). Cópia fiel para o repo.
-- 29/12/2026 (ordem do Danilo): o número da Bora não tem MB Way. Quem deve paga por transferência para o IBAN da empresa,
-- e o aviso de "Já paguei" diz quem, quanto e abre o ecrã dos acertos. Só textos: nenhum valor muda.
CREATE OR REPLACE FUNCTION public.bora_iban_para_cobranca()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT COALESCE((SELECT btrim(regexp_replace(value #>> '{}', '(.{4})', '\1 ', 'g')) FROM platform_settings WHERE key = 'bora_iban_cobranca'), '');
$f$;
REVOKE ALL ON FUNCTION public.bora_iban_para_cobranca() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bora_iban_para_cobranca() TO authenticated, service_role;

DO $m$
DECLARE d text; n text;
BEGIN
  d := pg_get_functiondef('public.driver_minha_conta_estado(uuid)'::regprocedure);
  n := replace(d, $a$'Paga por MB Way e carrega em "Já paguei".'$a$,
    $b$'Paga por transferência para o IBAN ' || public.bora_iban_para_cobranca() || '. O número 937 501 673 não tem MB Way. Depois carrega em "Já paguei".'$b$);
  IF n = d THEN RAISE EXCEPTION 'ancora estado'; END IF;
  EXECUTE n;

  d := pg_get_functiondef('public.meus_ganhos_semana(date,uuid)'::regprocedure);
  n := replace(d, $a$'bora_mbway', public.bora_mbway_para_cobranca()$a$,
    $b$'bora_mbway', public.bora_mbway_para_cobranca(),
    'bora_iban', public.bora_iban_para_cobranca()$b$);
  IF n = d THEN RAISE EXCEPTION 'ancora ganhos'; END IF;
  EXECUTE n;

  d := pg_get_functiondef('public.notify_support_ticket_admin()'::regprocedure);
  n := replace(d, $a$  begin
    perform public.notify_admin_urgent_push($a$,
    $b$  -- 29/12/2026: "Já paguei" da app — diz quem e quanto, e abre os acertos da semana.
  if new.subject = 'Pagamento à Bora (estafeta)' then
    v_resumo := '💶 ' || coalesce(nullif(v_nome, ''), 'Estafeta') || ' diz que já pagou '
      || coalesce(substring(new.question from 'Já paguei ([0-9.,]+ ?€)'), 'à Bora') || E'\n'
      || 'Confere se o dinheiro entrou e marca como recebido em Acertos da semana.'
      || coalesce(' Contacto: ' || nullif(v_tel, '') || '.', '');
    begin
      perform public.notify_admin_urgent_push(
        'pagamento_declarado', v_resumo, 'support_ticket', new.id::text,
        jsonb_build_object('ticket_id', new.id, 'user_id', new.user_id, 'client_name', v_nome,
          'client_phone', v_tel, 'question', new.question, 'subject', new.subject),
        '/admin/acertos-semana');
    exception when others then
      raise notice 'notify_support_ticket_admin (pagamento) erro: %', sqlerrm;
    end;
    return new;
  end if;

  begin
    perform public.notify_admin_urgent_push($b$);
  IF n = d THEN RAISE EXCEPTION 'ancora ticket'; END IF;
  EXECUTE n;
END $m$;
