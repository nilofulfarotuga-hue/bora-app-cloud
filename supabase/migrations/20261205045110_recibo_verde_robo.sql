-- Aplicada em produção a 2026-12-05; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261204203000_recibo_verde_robo.sql (igual ao de produção ignorando comentários e espaços).
-- 04/12/2026 · missão acerto-sem-teste-2026-12-04, BLOCO 3 (pedido do Danilo 19:35):
-- o recibo verde do mês passa a ser lido pelo robô de documentos que já existe.
--
--   • quando o prestador envia o recibo (driver_mark_invoice_issued grava recibo_pdf_path e
--     marcado_em), o veredito antigo limpa-se e o banco chama o robô (verificar-documento,
--     corpo { user_id, recibo: { ano, mes } }) pelo _robo_documentos_chamar de sempre;
--   • o robô grava em driver_monthly_invoices.recibo_verificacao (coluna de 15/11, que nunca
--     tinha sido preenchida): estado aprovado | recusado | duvida + motivo em português;
--   • meu_recibo_verde_estado: a app lê o seu próprio estado ("A minha conta");
--   • admin_recibo_verde_decidir / admin_recibo_verde_reverificar: o painel aprova, recusa ou
--     manda ler de novo, com registo em admin_audit_log.
-- Não mexe na trava do recibo nem em acertos: só no estado do recibo.

-- 1) Recibo novo (ou reenviado com o mesmo caminho) → o veredito antigo deixa de valer.
CREATE OR REPLACE FUNCTION public._recibo_verde_robo_limpar()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.recibo_pdf_path IS NOT NULL
     AND NEW.marcado_em IS DISTINCT FROM OLD.marcado_em
     AND NEW.recibo_verificacao IS NOT DISTINCT FROM OLD.recibo_verificacao THEN
    NEW.recibo_verificacao := NULL;
  END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE TRIGGER trg_recibo_verde_robo_limpar
  BEFORE UPDATE ON public.driver_monthly_invoices
  FOR EACH ROW EXECUTE FUNCTION public._recibo_verde_robo_limpar();

-- 2) Recibo com ficheiro e sem veredito → chama o robô (depois do commit, pelo pg_net).
CREATE OR REPLACE FUNCTION public._recibo_verde_robo_chamar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.recibo_pdf_path IS NOT NULL AND NEW.recibo_verificacao IS NULL THEN
    PERFORM public._robo_documentos_chamar(jsonb_build_object(
      'user_id', NEW.user_id,
      'recibo', jsonb_build_object('ano', NEW.ano, 'mes', NEW.mes)));
  END IF;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  INSERT INTO public.e2e_log (fluxo, passo, estado, detalhe, device)
  VALUES ('robo-recibo-verde', 'chamar', 'falhou', left(SQLERRM, 300), 'servidor');
  RETURN NULL;
END
$function$;

CREATE OR REPLACE TRIGGER trg_recibo_verde_robo_chamar
  AFTER INSERT OR UPDATE OF marcado_em, recibo_pdf_path ON public.driver_monthly_invoices
  FOR EACH ROW EXECUTE FUNCTION public._recibo_verde_robo_chamar();

-- 3) A app lê o estado do SEU recibo (sem NIF nem nome lidos — o robô nunca os guarda).
CREATE OR REPLACE FUNCTION public.meu_recibo_verde_estado(p_ano integer, p_mes integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN auth.uid() IS NULL THEN jsonb_build_object('ok', false, 'error', 'sem_sessao')
    ELSE coalesce((
      SELECT jsonb_build_object(
               'ok', true,
               'marcado', m.marcado_em IS NOT NULL,
               'tem_ficheiro', m.recibo_pdf_path IS NOT NULL,
               'estado', CASE
                           WHEN m.recibo_pdf_path IS NULL THEN 'sem_ficheiro'
                           WHEN m.recibo_verificacao IS NULL THEN 'a_ler'
                           ELSE coalesce(m.recibo_verificacao ->> 'estado', 'duvida') END,
               'motivo_pt', m.recibo_verificacao ->> 'motivo_pt',
               'problemas', coalesce(m.recibo_verificacao -> 'problemas', '[]'::jsonb),
               'por', m.recibo_verificacao ->> 'por',
               'conferido_em', m.recibo_verificacao ->> 'conferido_em')
        FROM public.driver_monthly_invoices m
       WHERE m.user_id = auth.uid() AND m.ano = p_ano AND m.mes = p_mes),
      jsonb_build_object('ok', true, 'marcado', false, 'tem_ficheiro', false, 'estado', 'sem_recibo'))
  END
$function$;

-- 4) Painel: aprovar ou recusar à mão (fica por cima do robô, com quem e porquê).
CREATE OR REPLACE FUNCTION public.admin_recibo_verde_decidir(p_user_id uuid, p_ano integer, p_mes integer,
                                                             p_aprovar boolean, p_motivo text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_antes jsonb;
  v_motivo text := nullif(btrim(coalesce(p_motivo, '')), '');
  v_nova jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF p_aprovar IS NULL THEN RAISE EXCEPTION 'decisao_em_falta'; END IF;
  IF NOT p_aprovar AND v_motivo IS NULL THEN RAISE EXCEPTION 'motivo_em_falta'; END IF;
  SELECT m.recibo_verificacao INTO v_antes FROM public.driver_monthly_invoices m
   WHERE m.user_id = p_user_id AND m.ano = p_ano AND m.mes = p_mes AND m.recibo_pdf_path IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'sem_recibo'; END IF;

  v_nova := jsonb_build_object(
    'ok', p_aprovar,
    'estado', CASE WHEN p_aprovar THEN 'aprovado' ELSE 'recusado' END,
    'problemas', CASE WHEN p_aprovar THEN '[]'::jsonb ELSE jsonb_build_array(v_motivo) END,
    'motivo_pt', CASE WHEN p_aprovar THEN coalesce(v_motivo, 'Recibo verde confirmado pela equipa. Obrigado!')
                      ELSE v_motivo || ' Passa um recibo novo e envia outra vez.' END,
    'por', 'admin', 'admin_id', auth.uid(), 'conferido_em', now(),
    'robo', v_antes);
  UPDATE public.driver_monthly_invoices SET recibo_verificacao = v_nova
   WHERE user_id = p_user_id AND ano = p_ano AND mes = p_mes;

  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id, entity_id_text, details)
  VALUES (auth.uid(), CASE WHEN p_aprovar THEN 'recibo_verde_aprovado' ELSE 'recibo_verde_recusado' END,
          'driver_monthly_invoices', p_user_id, p_user_id::text || ' ' || p_ano || '-' || lpad(p_mes::text, 2, '0'),
          jsonb_build_object('motivo', v_motivo, 'antes', v_antes));
  RETURN jsonb_build_object('ok', true, 'verificacao', v_nova);
END
$function$;

-- 5) Painel: mandar o robô ler de novo.
CREATE OR REPLACE FUNCTION public.admin_recibo_verde_reverificar(p_user_id uuid, p_ano integer, p_mes integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_req bigint;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  UPDATE public.driver_monthly_invoices SET recibo_verificacao = NULL
   WHERE user_id = p_user_id AND ano = p_ano AND mes = p_mes AND recibo_pdf_path IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'sem_recibo'; END IF;
  v_req := public._robo_documentos_chamar(jsonb_build_object(
    'user_id', p_user_id, 'recibo', jsonb_build_object('ano', p_ano, 'mes', p_mes)));
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id, entity_id_text, details)
  VALUES (auth.uid(), 'recibo_verde_reverificar', 'driver_monthly_invoices', p_user_id,
          p_user_id::text || ' ' || p_ano || '-' || lpad(p_mes::text, 2, '0'), jsonb_build_object('pedido', v_req));
  RETURN jsonb_build_object('ok', true, 'pedido', v_req);
END
$function$;

REVOKE ALL ON FUNCTION public._recibo_verde_robo_limpar() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._recibo_verde_robo_chamar() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.meu_recibo_verde_estado(integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_recibo_verde_decidir(uuid, integer, integer, boolean, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_recibo_verde_reverificar(uuid, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.meu_recibo_verde_estado(integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_recibo_verde_decidir(uuid, integer, integer, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_recibo_verde_reverificar(uuid, integer, integer) TO authenticated;
