-- PROPOSTA (missão fecho-20-12, bloco 6) — NÃO APLICADA. Aplicar só fora das horas dos pedidos
-- (AGENTS.md regra 15: fora de 11:30-14:30 e 18:30-22:30 de Lisboa) e depois de testar numa
-- transação com ROLLBACK.
--
-- MODELO INTERMEDIÁRIO (decisão do Danilo, 20/12/2026; informação vinculativa da AT, processo 30780,
-- de 31/08/2026): em Casa e manutenção, Limpeza e Lavagem do carro, quem passa o recibo verde ao
-- CLIENTE é o prestador, pelo valor total do serviço; a Bora fica só com a comissão (a que já existe)
-- e fatura essa comissão ao prestador (o contabilista, no fim do mês). Entregas (estafeta) ficam
-- como estão. Esta proposta NÃO mexe em preços nem na percentagem da comissão.
--
-- O que cria:
--  1. prestador_recibos_cliente — um recibo (PDF/foto) por serviço concluído, anexado pelo prestador.
--  2. prestador_recibos_cliente_pendentes() — o que o prestador ainda tem de passar ao cliente (para a app).
--  3. prestador_recibo_cliente_anexar(...) — o prestador anexa o ficheiro (já enviado para o bucket recibos-prestador-cliente).
--  4. admin_recibos_cliente_mes(ano, mes) — por prestador: recibos anexados/em falta, total dos serviços e comissão a faturar.
-- NÃO FAZ (fica para a segunda parte, com o "autorizo" por mexer na trava de pagamento): tirar estas 3
-- categorias do aviso do dia 10 e da trava de pagamento semanal por recibo à Bora.

CREATE TABLE IF NOT EXISTS public.prestador_recibos_cliente (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  categoria         text NOT NULL CHECK (categoria IN ('limpeza', 'lavagem', 'casa')),
  booking_id        uuid NOT NULL,
  prestador_user_id uuid NOT NULL,
  valor_total_cents integer NOT NULL CHECK (valor_total_cents >= 0),
  descricao         text,
  pdf_path          text NOT NULL,
  anexado_em        timestamptz NOT NULL DEFAULT now(),
  UNIQUE (categoria, booking_id)
);
CREATE INDEX IF NOT EXISTS prestador_recibos_cliente_prestador_idx
  ON public.prestador_recibos_cliente (prestador_user_id, anexado_em DESC);

ALTER TABLE public.prestador_recibos_cliente ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS prc_prestador_ve_os_seus ON public.prestador_recibos_cliente;
CREATE POLICY prc_prestador_ve_os_seus ON public.prestador_recibos_cliente
  FOR SELECT TO authenticated USING (prestador_user_id = auth.uid());
-- sem policy de escrita: só as funções abaixo (SECURITY DEFINER) escrevem.

-- Bucket próprio (o bucket recibos-verdes só aceita {user_id}/AAAA-MM.ext, o recibo mensal à Bora).
-- Caminho: {user_id}/{categoria}-{booking_id}.{pdf|jpg|jpeg|png}; 10 MB; privado.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('recibos-prestador-cliente', 'recibos-prestador-cliente', false, 10485760,
        ARRAY['application/pdf', 'image/jpeg', 'image/png'])
ON CONFLICT (id) DO NOTHING;
DROP POLICY IF EXISTS rpc_proprio_enviar ON storage.objects;
CREATE POLICY rpc_proprio_enviar ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'recibos-prestador-cliente'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
    AND name ~* '^[0-9a-f-]{36}/(limpeza|lavagem|casa)-[0-9a-f-]{36}\.(pdf|jpe?g|png)$');
DROP POLICY IF EXISTS rpc_proprio_substituir ON storage.objects;
CREATE POLICY rpc_proprio_substituir ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'recibos-prestador-cliente' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text)
  WITH CHECK (bucket_id = 'recibos-prestador-cliente' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
    AND name ~* '^[0-9a-f-]{36}/(limpeza|lavagem|casa)-[0-9a-f-]{36}\.(pdf|jpe?g|png)$');
DROP POLICY IF EXISTS rpc_proprio_ler ON storage.objects;
CREATE POLICY rpc_proprio_ler ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'recibos-prestador-cliente' AND ((storage.foldername(name))[1] = (SELECT auth.uid())::text OR (SELECT public.is_admin())));

-- Serviços concluídos do prestador (as 3 categorias), com o que o recibo precisa.
CREATE OR REPLACE FUNCTION public._prc_servicos_concluidos(p_user uuid, p_desde date)
RETURNS TABLE (categoria text, booking_id uuid, client_user_id uuid, valor_total_cents integer,
               descricao text, concluido_em timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT 'limpeza'::text, b.id, b.client_user_id, b.total_cents::int,
         'Limpeza'::text, COALESCE(b.completed_at, b.scheduled_at)
    FROM cleaning_bookings b JOIN cleaners c ON c.id = b.cleaner_id
   WHERE c.user_id = p_user AND b.status = 'completed'
     AND COALESCE(b.completed_at, b.scheduled_at) >= p_desde
  UNION ALL
  SELECT 'lavagem', b.id, b.client_user_id, b.total_cents::int,
         'Lavagem de carro', COALESCE(b.completed_at, b.scheduled_at)
    FROM carwash_bookings b JOIN washers w ON w.id = b.washer_id
   WHERE w.user_id = p_user AND b.status = 'completed'
     AND COALESCE(b.completed_at, b.scheduled_at) >= p_desde
  UNION ALL
  SELECT 'casa', b.id, b.client_user_id, b.total_cents::int,
         COALESCE(NULLIF(btrim(b.descricao), ''), 'Casa e manutenção'), b.scheduled_at
    FROM casa_pedidos b JOIN casa_profissionais h ON h.id = b.profissional_id
   WHERE h.user_id = p_user AND b.estado IN ('concluido', 'confirmado')
     AND b.scheduled_at >= p_desde
$$;
REVOKE ALL ON FUNCTION public._prc_servicos_concluidos(uuid, date) FROM PUBLIC, anon, authenticated;

-- O que o prestador ainda tem de passar ao cliente. Nome e NIF do cliente vêm de client_billing_profile
-- (só se ele os deu; sem NIF = consumidor final). Só os serviços DESTE prestador.
CREATE OR REPLACE FUNCTION public.prestador_recibos_cliente_pendentes(p_desde date DEFAULT DATE '2026-12-20')
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); v_out jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_sessao' USING ERRCODE = '42501'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'categoria', s.categoria, 'booking_id', s.booking_id,
           'valor_total_cents', s.valor_total_cents, 'descricao', s.descricao,
           'concluido_em', s.concluido_em,
           'cliente_nome', COALESCE(NULLIF(btrim(cb.nome), ''), 'Cliente'),
           'cliente_nif', NULLIF(btrim(cb.nif), '')
         ) ORDER BY s.concluido_em DESC), '[]'::jsonb)
    INTO v_out
    FROM public._prc_servicos_concluidos(v_uid, p_desde) s
    LEFT JOIN client_billing_profile cb ON cb.user_id = s.client_user_id
   WHERE NOT EXISTS (SELECT 1 FROM prestador_recibos_cliente r
                      WHERE r.categoria = s.categoria AND r.booking_id = s.booking_id);
  RETURN v_out;
END $$;
REVOKE ALL ON FUNCTION public.prestador_recibos_cliente_pendentes(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prestador_recibos_cliente_pendentes(date) TO authenticated;

-- O prestador anexa o recibo (o ficheiro já está em recibos-prestador-cliente/<user_id>/<categoria>-<booking_id>.<ext>).
CREATE OR REPLACE FUNCTION public.prestador_recibo_cliente_anexar(p_categoria text, p_booking_id uuid, p_pdf_path text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); s record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_sessao' USING ERRCODE = '42501'; END IF;
  IF p_categoria NOT IN ('limpeza', 'lavagem', 'casa') THEN RAISE EXCEPTION 'categoria_invalida'; END IF;
  IF p_pdf_path IS NULL OR p_pdf_path NOT LIKE (v_uid::text || '/' || p_categoria || '-' || p_booking_id::text || '.%') THEN
    RAISE EXCEPTION 'pdf_caminho_invalido';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'recibos-prestador-cliente' AND name = p_pdf_path) THEN
    RAISE EXCEPTION 'pdf_nao_encontrado';
  END IF;
  SELECT * INTO s FROM public._prc_servicos_concluidos(v_uid, DATE '2026-01-01')
   WHERE categoria = p_categoria AND booking_id = p_booking_id;
  IF s.booking_id IS NULL THEN RAISE EXCEPTION 'sem_permissao'; END IF;
  INSERT INTO prestador_recibos_cliente (categoria, booking_id, prestador_user_id, valor_total_cents, descricao, pdf_path)
  VALUES (p_categoria, p_booking_id, v_uid, s.valor_total_cents, s.descricao, p_pdf_path)
  ON CONFLICT (categoria, booking_id) DO UPDATE SET pdf_path = EXCLUDED.pdf_path, anexado_em = now();
  RETURN jsonb_build_object('ok', true);
END $$;
REVOKE ALL ON FUNCTION public.prestador_recibo_cliente_anexar(text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prestador_recibo_cliente_anexar(text, uuid, text) TO authenticated;

-- Painel admin / fecho mensal: por prestador, serviços do mês, recibos anexados/em falta, total e comissão a faturar.
-- A comissão vem da diferença total − ganho do prestador já gravada em cada serviço (nada se recalcula aqui).
CREATE OR REPLACE FUNCTION public.admin_recibos_cliente_mes(p_ano int, p_mes int)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_ini date := make_date(p_ano, p_mes, 1); v_fim date := (make_date(p_ano, p_mes, 1) + interval '1 month')::date; v_out jsonb;
BEGIN
  -- revisão do Juiz 20/12: a Edge fecho-mensal-contabilista chama com a chave de serviço (auth.uid() vazio);
  -- aceita-a como as irmãs do fecho mensal (20260929120000_fecho_mensal.sql) e a ligação direta como postgres.
  IF NOT (public.is_admin() OR coalesce(auth.jwt()->>'role','') = 'service_role' OR session_user = 'postgres') THEN
    RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501';
  END IF;
  WITH serv AS (
    SELECT 'limpeza'::text categoria, c.user_id prestador, c.name nome, b.id booking_id, b.total_cents::int total,
           (b.total_cents - COALESCE(b.cleaner_earnings_cents, b.total_cents))::int comissao
      FROM cleaning_bookings b JOIN cleaners c ON c.id = b.cleaner_id
     WHERE b.status = 'completed' AND COALESCE(b.completed_at, b.scheduled_at) >= v_ini AND COALESCE(b.completed_at, b.scheduled_at) < v_fim
    UNION ALL
    SELECT 'lavagem', w.user_id, w.name, b.id, b.total_cents::int,
           (b.total_cents - COALESCE(b.washer_earnings_cents, b.total_cents))::int
      FROM carwash_bookings b JOIN washers w ON w.id = b.washer_id
     WHERE b.status = 'completed' AND COALESCE(b.completed_at, b.scheduled_at) >= v_ini AND COALESCE(b.completed_at, b.scheduled_at) < v_fim
    UNION ALL
    SELECT 'casa', h.user_id, h.name, b.id, b.total_cents::int,
           (b.total_cents - COALESCE(b.ganho_cents, b.total_cents))::int
      FROM casa_pedidos b JOIN casa_profissionais h ON h.id = b.profissional_id
     WHERE b.estado IN ('concluido', 'confirmado') AND b.scheduled_at >= v_ini AND b.scheduled_at < v_fim
  )
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'nome'), '[]'::jsonb) INTO v_out FROM (
    SELECT jsonb_build_object(
             'prestador_user_id', s.prestador, 'nome', s.nome, 'categoria', s.categoria,
             'servicos', count(*), 'total_cents', sum(s.total), 'comissao_a_faturar_cents', sum(s.comissao),
             'recibos_anexados', count(r.id), 'recibos_em_falta', count(*) - count(r.id)) x
      FROM serv s LEFT JOIN prestador_recibos_cliente r ON r.categoria = s.categoria AND r.booking_id = s.booking_id
     GROUP BY s.prestador, s.nome, s.categoria) t;
  RETURN jsonb_build_object('ano', p_ano, 'mes', p_mes, 'prestadores', v_out);
END $$;
REVOKE ALL ON FUNCTION public.admin_recibos_cliente_mes(int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_recibos_cliente_mes(int, int) TO authenticated, service_role;
