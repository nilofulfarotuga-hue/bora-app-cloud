-- PROPOSTA 21/12/2026 — missão recibo-ao-cliente-2026-12-21 (Claude Code no PC).
-- COMO APLICAR: a Claude.ai aplica por MCP (apply_migration, nome recibo_ao_cliente), fora das 11:30-14:30 e
-- 18:30-22:30, e depois copia para supabase/migrations/<versão>_recibo_ao_cliente.sql (a bora-tranca recusa ao
-- PC escrever esta migração na pasta das migrações). PROVAS: no fim do ficheiro.
-- Só objetos NOVOS: tabelas, funções, gatilhos, uma política de storage e uma tarefa do cron. Sem DROP, sem
-- CREATE OR REPLACE de funções que já existem. Não mexe em preços, comissões, ganhos nem Stripe; os avisos nunca
-- travam o fecho de um serviço (gatilhos com EXCEPTION que só regista).
-- Autorização do Danilo (21/12 08:59): avisos, pedido de NIF, autorização do prestador, envio do recibo ao cliente.
-- ORDEM (revisão do Juiz, 21/12): a exigência da autorização NASCE DESLIGADA. Depois de aplicar: 1) a app mostra
-- o ecrã e a faixa "Autorizar" a todos os prestadores aprovados; 2) painel → "Avisar por notificação";
-- 3) só quando a maioria tiver autorizado, ligar "Exigir a autorização" no painel (fecho mensal). Ligar logo
-- parava todas as ofertas de Limpeza, Lavagem e Casa, porque ainda ninguém autorizou.

-- =====================================================================================================
-- 0. Base: serviços concluídos das 3 categorias, com o valor a confirmar marcado
-- =====================================================================================================
-- valor_por_confirmar = o prestador ganha mais do que o cliente pagou (desconto, check-in, plano, equipa):
-- a missão manda NÃO mostrar valor nesses e reportar à Claude.ai.
CREATE OR REPLACE FUNCTION public._prc_servicos_v2(p_user uuid, p_desde date)
RETURNS TABLE (categoria text, booking_id uuid, prestador_user_id uuid, prestador_nome text, client_user_id uuid,
               valor_total_cents integer, descricao text, concluido_em timestamptz, valor_por_confirmar boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT 'limpeza'::text, b.id, c.user_id, c.name, b.client_user_id, b.total_cents::int,
         'Limpeza'::text, COALESCE(b.completed_at, b.scheduled_at),
         (COALESCE(b.cleaner_earnings_cents, 0) > COALESCE(b.total_cents, 0)
          OR COALESCE(b.checkin_premio_cents, 0) > 0 OR COALESCE(b.recurring_discount_cents, 0) > 0
          OR b.plan_id IS NOT NULL OR COALESCE(b.team_size, 1) > 1)
    FROM cleaning_bookings b JOIN cleaners c ON c.id = b.cleaner_id
   WHERE (p_user IS NULL OR c.user_id = p_user) AND b.status = 'completed' AND NOT COALESCE(b.is_test_order, false)
     AND b.scheduled_at >= (p_desde::timestamp AT TIME ZONE 'Europe/Lisbon')
  UNION ALL
  SELECT 'lavagem', b.id, w.user_id, w.name, b.client_user_id, b.total_cents::int,
         'Lavagem de carro', COALESCE(b.completed_at, b.done_at, b.scheduled_at),
         (COALESCE(b.washer_earnings_cents, 0) > COALESCE(b.total_cents, 0) OR COALESCE(b.checkin_premio_cents, 0) > 0)
    FROM carwash_bookings b JOIN washers w ON w.id = b.washer_id
   WHERE (p_user IS NULL OR w.user_id = p_user) AND b.status = 'completed' AND NOT COALESCE(b.is_test_order, false)
     AND COALESCE(b.completed_at, b.done_at, b.created_at) >= (p_desde::timestamp AT TIME ZONE 'Europe/Lisbon')
  UNION ALL
  SELECT 'casa', b.id, h.user_id, h.name, b.client_user_id, b.total_cents::int,
         COALESCE(NULLIF(btrim(b.descricao), ''), 'Casa e manutenção'), COALESCE(b.done_at, b.scheduled_at),
         (COALESCE(b.ganho_cents, 0) > COALESCE(b.total_cents, 0))
    FROM casa_pedidos b JOIN casa_profissionais h ON h.id = b.profissional_id
   WHERE (p_user IS NULL OR h.user_id = p_user) AND b.estado IN ('concluido', 'confirmado')
     AND NOT COALESCE(b.is_test_order, false)
     AND b.scheduled_at >= (p_desde::timestamp AT TIME ZONE 'Europe/Lisbon')
$$;
REVOKE ALL ON FUNCTION public._prc_servicos_v2(uuid, date) FROM PUBLIC, anon, authenticated;

-- Prazo: até ao 5.º dia útil SEGUINTE ao serviço (art. 36.º CIVA). Lembrete: 3.º dia útil seguinte.
CREATE OR REPLACE FUNCTION public._recibo_cliente_dia(p_concluido timestamptz, p_n integer)
RETURNS date LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT public._recibo_dia_util(((p_concluido AT TIME ZONE 'Europe/Lisbon')::date + 1), p_n)
$$;
REVOKE ALL ON FUNCTION public._recibo_cliente_dia(timestamptz, integer) FROM PUBLIC, anon, authenticated;

-- Push + notificação dentro da app (sem email). Nunca levanta erro.
CREATE OR REPLACE FUNCTION public._recibo_cliente_push(p_user uuid, p_kind text, p_titulo text, p_corpo text, p_ref text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_url text; v_srk text;
BEGIN
  IF p_user IS NULL OR public.is_demo_user(p_user) THEN RETURN; END IF;
  PERFORM public._push_in_app_notification(p_user, p_kind, p_titulo, p_corpo, p_ref);
  BEGIN
    SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1;
    SELECT decrypted_secret INTO v_srk FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;
    IF v_url IS NOT NULL AND v_srk IS NOT NULL THEN
      PERFORM net.http_post(
        url := v_url || '/functions/v1/notify-admin-message',
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_srk, 'Content-Type', 'application/json'),
        body := jsonb_build_object('targetUserId', p_user::text, 'title', p_titulo, 'body', p_corpo,
                                   'kind', p_kind, 'relatedId', COALESCE(p_ref, '')));
    ELSE
      INSERT INTO notification_failures (user_id, kind, source, erro)
      VALUES (p_user, p_kind, '_recibo_cliente_push', 'vault project_url/service_role_key em falta');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO notification_failures (user_id, kind, source, erro) VALUES (p_user, p_kind, '_recibo_cliente_push', SQLERRM);
  END;
END $$;
REVOKE ALL ON FUNCTION public._recibo_cliente_push(uuid, text, text, text, text) FROM PUBLIC, anon, authenticated;

-- =====================================================================================================
-- 1. Autorização à vista (bloco 1)
-- =====================================================================================================
CREATE TABLE IF NOT EXISTS public.prestador_autorizacao_definicoes (
  id             smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  exigir         boolean NOT NULL DEFAULT false,   -- nasce DESLIGADO (revisão do Juiz 21/12)
  versao         text NOT NULL,
  texto_completo text NOT NULL,
  atualizado_em  timestamptz NOT NULL DEFAULT now(),
  atualizado_por uuid
);
ALTER TABLE public.prestador_autorizacao_definicoes ENABLE ROW LEVEL SECURITY;   -- só por funções
INSERT INTO public.prestador_autorizacao_definicoes (id, exigir, versao, texto_completo) VALUES (1, false, 'v1-2026-12-21',
'Autorização de intermediação — Bora (versão v1, 21/12/2026)

1. O serviço é teu. Tu prestas o serviço ao cliente, em teu nome, e passas-lhe a fatura-recibo pelo valor total do serviço, até ao 5.º dia útil seguinte (art. 36.º do Código do IVA). Se o cliente pedir fatura com NIF, o NIF dele vai no recibo; se não pedir, é consumidor final.

2. Autorizas a Bora a, em teu nome: divulgar os teus serviços na app, marcar os serviços com os clientes e receber dos clientes o pagamento do serviço.

3. A Bora fica só com a comissão da intermediação e passa-te a fatura dessa comissão.

4. Vês sempre o preço antes de aceitar um trabalho e só aceitas se concordares com ele.

5. Esta autorização fica registada com a tua conta, a versão deste texto, a data e a hora.')
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.prestador_autorizacoes (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid NOT NULL,
  versao     text NOT NULL,
  aceite_em  timestamptz NOT NULL DEFAULT now(),
  plataforma text,
  UNIQUE (user_id, versao)
);
ALTER TABLE public.prestador_autorizacoes ENABLE ROW LEVEL SECURITY;   -- só por funções

-- Categorias em que a pessoa é prestador aprovado.
CREATE OR REPLACE FUNCTION public._prestador_categorias(p_user uuid)
RETURNS text[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT array_remove(ARRAY[
    CASE WHEN EXISTS (SELECT 1 FROM cleaners WHERE user_id = p_user AND approval_status = 'approved') THEN 'limpeza' END,
    CASE WHEN EXISTS (SELECT 1 FROM washers WHERE user_id = p_user AND approval_status = 'approved') THEN 'lavagem' END,
    CASE WHEN EXISTS (SELECT 1 FROM casa_profissionais WHERE user_id = p_user AND approval_status = 'approved') THEN 'casa' END
  ], NULL)
$$;
REVOKE ALL ON FUNCTION public._prestador_categorias(uuid) FROM PUBLIC, anon, authenticated;

-- true = pode receber trabalhos novos (interruptor desligado, ou autorizou a versão atual).
CREATE OR REPLACE FUNCTION public._prestador_autorizado(p_user uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT COALESCE((SELECT NOT d.exigir OR EXISTS (SELECT 1 FROM prestador_autorizacoes a
                                                  WHERE a.user_id = p_user AND a.versao = d.versao)
                     FROM prestador_autorizacao_definicoes d WHERE d.id = 1), true)
$$;
REVOKE ALL ON FUNCTION public._prestador_autorizado(uuid) FROM PUBLIC, anon, authenticated;

-- O que a app do prestador lê ao abrir: tem de mostrar o ecrã? com que texto?
CREATE OR REPLACE FUNCTION public.prestador_autorizacao_estado()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); d record; a record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_sessao' USING ERRCODE = '42501'; END IF;
  SELECT * INTO d FROM prestador_autorizacao_definicoes WHERE id = 1;
  SELECT * INTO a FROM prestador_autorizacoes WHERE user_id = v_uid AND versao = d.versao;
  RETURN jsonb_build_object(
    'exigir', COALESCE(d.exigir, false), 'versao', d.versao, 'texto_completo', d.texto_completo,
    'autorizado', a.id IS NOT NULL, 'aceite_em', a.aceite_em,
    'categorias', to_jsonb(public._prestador_categorias(v_uid)),
    -- O ecrã aparece a todo o prestador aprovado que ainda não autorizou, com o interruptor ligado ou
    -- desligado: assim todos autorizam ANTES de o painel passar a exigir (senão ninguém recebia trabalhos).
    'mostrar', d.versao IS NOT NULL AND a.id IS NULL
               AND cardinality(COALESCE(public._prestador_categorias(v_uid), '{}'::text[])) > 0);
END $$;
REVOKE ALL ON FUNCTION public.prestador_autorizacao_estado() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prestador_autorizacao_estado() TO authenticated;

CREATE OR REPLACE FUNCTION public.prestador_autorizacao_aceitar(p_versao text, p_plataforma text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); v_atual text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_sessao' USING ERRCODE = '42501'; END IF;
  SELECT versao INTO v_atual FROM prestador_autorizacao_definicoes WHERE id = 1;
  IF p_versao IS DISTINCT FROM v_atual THEN RAISE EXCEPTION 'versao_desatualizada'; END IF;
  INSERT INTO prestador_autorizacoes (user_id, versao, plataforma) VALUES (v_uid, p_versao, left(p_plataforma, 20))
  ON CONFLICT (user_id, versao) DO NOTHING;
  RETURN jsonb_build_object('ok', true, 'versao', p_versao,
    'aceite_em', (SELECT aceite_em FROM prestador_autorizacoes WHERE user_id = v_uid AND versao = p_versao));
END $$;
REVOKE ALL ON FUNCTION public.prestador_autorizacao_aceitar(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prestador_autorizacao_aceitar(text, text) TO authenticated;

-- Aviso por notificação aos prestadores já aprovados que ainda não autorizaram (correr 1 vez depois de aplicar).
CREATE OR REPLACE FUNCTION public.admin_prestador_autorizacao_avisar()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE r record; n int := 0;
BEGIN
  IF NOT (public.is_admin() OR session_user = 'postgres' OR COALESCE(auth.jwt()->>'role','') = 'service_role') THEN
    RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501';
  END IF;
  FOR r IN SELECT DISTINCT u.user_id FROM (
             SELECT user_id FROM cleaners WHERE approval_status = 'approved'
             UNION SELECT user_id FROM washers WHERE approval_status = 'approved'
             UNION SELECT user_id FROM casa_profissionais WHERE approval_status = 'approved') u
           WHERE u.user_id IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM prestador_autorizacoes a JOIN prestador_autorizacao_definicoes d
                              ON d.id = 1 AND a.versao = d.versao WHERE a.user_id = u.user_id) LOOP
    PERFORM public._recibo_cliente_push(r.user_id, 'prestador_autorizacao', 'Autoriza a Bora a cobrar por ti',
      'Abre a app e carrega em Autorizo. Os trabalhos que já aceitaste seguem normalmente.',
      'autorizacao');
    n := n + 1;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'avisados', n);
END $$;
REVOKE ALL ON FUNCTION public.admin_prestador_autorizacao_avisar() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_prestador_autorizacao_avisar() TO authenticated;

-- Interruptor do painel: exigir ou não a autorização.
CREATE OR REPLACE FUNCTION public.admin_prestador_autorizacao_definir(p_exigir boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF NOT (public.is_admin() OR session_user = 'postgres') THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  UPDATE prestador_autorizacao_definicoes SET exigir = COALESCE(p_exigir, true), atualizado_em = now(), atualizado_por = auth.uid()
   WHERE id = 1;
  RETURN jsonb_build_object('ok', true, 'exigir', COALESCE(p_exigir, true));
END $$;
REVOKE ALL ON FUNCTION public.admin_prestador_autorizacao_definir(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_prestador_autorizacao_definir(boolean) TO authenticated;

-- -----------------------------------------------------------------------------------------------------
-- 1b. Sem autorização não recebe trabalhos NOVOS (o único sítio onde se toca em funções que já existem).
-- As 3 escolhas de profissional já filtram "papel desligado" com aceita_papel(...); junta-se ao lado o
-- _prestador_autorizado(...). Mesma técnica da migração recibo_bora_sem_casa_limpeza_lavagem: troca de texto
-- conferida (se o texto não for o esperado, não muda nada e dá erro). Trabalhos já aceites e pagamentos: intocados.
-- Interruptor do painel desligado (exigir=false) → _prestador_autorizado dá sempre true → tudo como antes.
-- -----------------------------------------------------------------------------------------------------
do $mig$
declare
  r record; v_def text; v_novo text;
begin
  for r in select * from (values
      ('public._cleaning_next_offer(uuid)', 'public.aceita_papel(c.user_id, ''cleaner'')'),
      ('public._carwash_next_offer(uuid)',  'public.aceita_papel(w.user_id, ''washer'')'),
      ('public._casa_elegiveis(uuid)',      'public.aceita_papel(c.user_id, ''handyman'')')) t(fn, alvo) loop
    v_def := pg_get_functiondef(r.fn::regprocedure);
    if position('_prestador_autorizado' in v_def) > 0 then continue; end if;
    if (length(v_def) - length(replace(v_def, r.alvo, ''))) / length(r.alvo) <> 1 then
      raise exception 'texto inesperado em %: nada mudado', r.fn;
    end if;
    v_novo := replace(v_def, r.alvo,
      r.alvo || ' AND public._prestador_autorizado(' || split_part(split_part(r.alvo, '(', 2), ',', 1) || ')');
    execute v_novo;
  end loop;
end
$mig$;

-- =====================================================================================================
-- 2. NIF do cliente gravado NAQUELE serviço (bloco 4)
-- =====================================================================================================
CREATE TABLE IF NOT EXISTS public.servico_fatura_nif (
  categoria      text NOT NULL CHECK (categoria IN ('limpeza', 'lavagem', 'casa')),
  booking_id     uuid NOT NULL,
  client_user_id uuid NOT NULL,
  nif            text CHECK (nif IS NULL OR nif ~ '^[0-9]{9}$'),
  nome           text,
  criado_em      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (categoria, booking_id)
);
ALTER TABLE public.servico_fatura_nif ENABLE ROW LEVEL SECURITY;   -- só por funções

CREATE OR REPLACE FUNCTION public._prc_cliente_do_servico(p_categoria text, p_booking_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT CASE p_categoria
    WHEN 'limpeza' THEN (SELECT client_user_id FROM cleaning_bookings WHERE id = p_booking_id)
    WHEN 'lavagem' THEN (SELECT client_user_id FROM carwash_bookings WHERE id = p_booking_id)
    WHEN 'casa'    THEN (SELECT client_user_id FROM casa_pedidos WHERE id = p_booking_id)
  END
$$;
REVOKE ALL ON FUNCTION public._prc_cliente_do_servico(text, uuid) FROM PUBLIC, anon, authenticated;

-- O cliente grava "fatura com NIF" (ou consumidor final: p_nif null) no serviço que acabou de marcar.
-- Depois de o prestador anexar o recibo já não muda.
CREATE OR REPLACE FUNCTION public.cliente_servico_fatura_gravar(p_categoria text, p_booking_id uuid,
                                                               p_nif text DEFAULT NULL, p_nome text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); v_nif text := NULLIF(regexp_replace(COALESCE(p_nif, ''), '\D', '', 'g'), '');
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_sessao' USING ERRCODE = '42501'; END IF;
  IF p_categoria NOT IN ('limpeza', 'lavagem', 'casa') THEN RAISE EXCEPTION 'categoria_invalida'; END IF;
  IF public._prc_cliente_do_servico(p_categoria, p_booking_id) IS DISTINCT FROM v_uid THEN
    RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501';
  END IF;
  IF v_nif IS NOT NULL AND v_nif !~ '^[0-9]{9}$' THEN RAISE EXCEPTION 'nif_invalido'; END IF;
  IF EXISTS (SELECT 1 FROM prestador_recibos_cliente r WHERE r.categoria = p_categoria AND r.booking_id = p_booking_id) THEN
    RAISE EXCEPTION 'recibo_ja_passado';
  END IF;
  INSERT INTO servico_fatura_nif (categoria, booking_id, client_user_id, nif, nome)
  VALUES (p_categoria, p_booking_id, v_uid, v_nif, NULLIF(btrim(COALESCE(p_nome, '')), ''))
  ON CONFLICT (categoria, booking_id) DO UPDATE SET nif = EXCLUDED.nif, nome = EXCLUDED.nome, criado_em = now();
  RETURN jsonb_build_object('ok', true, 'nif', v_nif);
END $$;
REVOKE ALL ON FUNCTION public.cliente_servico_fatura_gravar(text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cliente_servico_fatura_gravar(text, uuid, text, text) TO authenticated;

-- Nome e NIF do recibo: o do serviço manda; serviços antigos (sem linha) usam o perfil de faturação;
-- sem nome de faturação, o nome da conta (users.name); só no fim "Cliente".
CREATE OR REPLACE FUNCTION public._prc_cliente_fatura(p_categoria text, p_booking_id uuid, p_client uuid)
RETURNS TABLE (nome text, nif text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT COALESCE(NULLIF(btrim(sf.nome), ''), NULLIF(btrim(cb.nome), ''), NULLIF(btrim(u.name), ''), 'Cliente'),
         CASE WHEN sf.booking_id IS NOT NULL THEN NULLIF(btrim(sf.nif), '') ELSE NULLIF(btrim(cb.nif), '') END
    FROM (SELECT 1) x
    LEFT JOIN servico_fatura_nif sf ON sf.categoria = p_categoria AND sf.booking_id = p_booking_id
    LEFT JOIN client_billing_profile cb ON cb.user_id = p_client
    LEFT JOIN users u ON u.id = p_client
$$;
REVOKE ALL ON FUNCTION public._prc_cliente_fatura(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================================================
-- 3. Lista do prestador, versão 2 (bloco 3): prazo, nome da conta, valor por confirmar
-- =====================================================================================================
CREATE OR REPLACE FUNCTION public.prestador_recibos_cliente_pendentes_v2(p_desde date DEFAULT DATE '2026-12-20')
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); v_out jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_sessao' USING ERRCODE = '42501'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'categoria', s.categoria, 'booking_id', s.booking_id,
           'valor_total_cents', CASE WHEN s.valor_por_confirmar THEN NULL ELSE s.valor_total_cents END,
           'valor_por_confirmar', s.valor_por_confirmar,
           'descricao', s.descricao, 'concluido_em', s.concluido_em,
           'prazo', public._recibo_cliente_dia(s.concluido_em, 5),
           'cliente_nome', f.nome, 'cliente_nif', f.nif
         ) ORDER BY s.concluido_em DESC), '[]'::jsonb)
    INTO v_out
    FROM public._prc_servicos_v2(v_uid, GREATEST(p_desde, DATE '2026-12-20')) s
    CROSS JOIN LATERAL public._prc_cliente_fatura(s.categoria, s.booking_id, s.client_user_id) f
   WHERE NOT EXISTS (SELECT 1 FROM prestador_recibos_cliente r
                      WHERE r.categoria = s.categoria AND r.booking_id = s.booking_id);
  RETURN v_out;
END $$;
REVOKE ALL ON FUNCTION public.prestador_recibos_cliente_pendentes_v2(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prestador_recibos_cliente_pendentes_v2(date) TO authenticated;

-- =====================================================================================================
-- 4. Avisos do recibo (bloco 2): ao concluir, lembrete no 3.º dia útil e no dia do prazo
-- =====================================================================================================
CREATE TABLE IF NOT EXISTS public.prestador_recibo_avisos (
  categoria  text NOT NULL,
  booking_id uuid NOT NULL,
  tipo       text NOT NULL CHECK (tipo IN ('concluido', 'lembrete_3', 'lembrete_prazo')),
  enviado_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (categoria, booking_id, tipo)
);
ALTER TABLE public.prestador_recibo_avisos ENABLE ROW LEVEL SECURITY;   -- só por funções

-- Um aviso de um serviço (no máximo uma vez por tipo). Devolve true se saiu agora.
CREATE OR REPLACE FUNCTION public._recibo_cliente_avisar(p_categoria text, p_booking_id uuid, p_tipo text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE s record; f record; v_prazo date; v_titulo text; v_corpo text; v_valor text;
BEGIN
  SELECT * INTO s FROM public._prc_servicos_v2(NULL, DATE '2026-12-20') x
   WHERE x.categoria = p_categoria AND x.booking_id = p_booking_id;
  IF s.booking_id IS NULL OR s.prestador_user_id IS NULL THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM prestador_recibos_cliente r WHERE r.categoria = p_categoria AND r.booking_id = p_booking_id) THEN
    RETURN false;
  END IF;
  INSERT INTO prestador_recibo_avisos (categoria, booking_id, tipo) VALUES (p_categoria, p_booking_id, p_tipo)
  ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN false; END IF;
  SELECT * INTO f FROM public._prc_cliente_fatura(p_categoria, p_booking_id, s.client_user_id);
  v_prazo := public._recibo_cliente_dia(s.concluido_em, 5);
  v_valor := CASE WHEN s.valor_por_confirmar THEN NULL
                  ELSE replace(to_char(s.valor_total_cents / 100.0, 'FM999990.00'), '.', ',') || ' €' END;
  v_titulo := CASE p_tipo WHEN 'concluido' THEN 'Passa o recibo ao cliente'
                          WHEN 'lembrete_3' THEN 'Falta passar um recibo'
                          ELSE 'Hoje é o último dia do recibo' END;
  v_corpo := CASE WHEN v_valor IS NULL
                  THEN 'Passa o recibo a ' || f.nome || ', até ' || to_char(v_prazo, 'DD/MM') || '. A equipa confirma-te o valor.'
                  ELSE 'Passa o recibo de ' || v_valor || ' a ' || f.nome || ', até ' || to_char(v_prazo, 'DD/MM') || '.' END;
  PERFORM public._recibo_cliente_push(s.prestador_user_id, 'recibo_cliente', v_titulo, v_corpo,
                                      p_categoria || ':' || p_booking_id::text);
  RETURN true;
END $$;
REVOKE ALL ON FUNCTION public._recibo_cliente_avisar(text, uuid, text) FROM PUBLIC, anon, authenticated;

-- Gatilhos ao concluir. Nunca travam o fecho (qualquer erro só fica em notification_failures).
CREATE OR REPLACE FUNCTION public._recibo_cliente_ao_concluir()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_cat text := TG_ARGV[0];
BEGIN
  BEGIN
    PERFORM public._recibo_cliente_avisar(v_cat, NEW.id, 'concluido');
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO notification_failures (user_id, kind, source, erro)
    VALUES (NULL, 'recibo_cliente', '_recibo_cliente_ao_concluir:' || v_cat, SQLERRM);
  END;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION public._recibo_cliente_ao_concluir() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_recibo_cliente_limpeza AFTER UPDATE OF status ON public.cleaning_bookings
  FOR EACH ROW WHEN (NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed')
  EXECUTE FUNCTION public._recibo_cliente_ao_concluir('limpeza');
CREATE TRIGGER trg_recibo_cliente_lavagem AFTER UPDATE OF status ON public.carwash_bookings
  FOR EACH ROW WHEN (NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed')
  EXECUTE FUNCTION public._recibo_cliente_ao_concluir('lavagem');
CREATE TRIGGER trg_recibo_cliente_casa AFTER UPDATE OF estado ON public.casa_pedidos
  FOR EACH ROW WHEN (NEW.estado IN ('concluido', 'confirmado') AND OLD.estado NOT IN ('concluido', 'confirmado'))
  EXECUTE FUNCTION public._recibo_cliente_ao_concluir('casa');

-- Lembretes diários (só se ainda faltar o recibo): 3.º dia útil e o próprio dia do prazo.
CREATE OR REPLACE FUNCTION public.recibo_cliente_lembretes_correr()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE s record; v_hoje date := (now() AT TIME ZONE 'Europe/Lisbon')::date; n3 int := 0; np int := 0;
BEGIN
  FOR s IN SELECT x.* FROM public._prc_servicos_v2(NULL, DATE '2026-12-20') x
            WHERE NOT EXISTS (SELECT 1 FROM prestador_recibos_cliente r
                               WHERE r.categoria = x.categoria AND r.booking_id = x.booking_id) LOOP
    IF public._recibo_cliente_dia(s.concluido_em, 5) = v_hoje THEN
      IF public._recibo_cliente_avisar(s.categoria, s.booking_id, 'lembrete_prazo') THEN np := np + 1; END IF;
    ELSIF public._recibo_cliente_dia(s.concluido_em, 3) = v_hoje THEN
      IF public._recibo_cliente_avisar(s.categoria, s.booking_id, 'lembrete_3') THEN n3 := n3 + 1; END IF;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'dia', v_hoje, 'lembrete_3', n3, 'lembrete_prazo', np);
END $$;
REVOKE ALL ON FUNCTION public.recibo_cliente_lembretes_correr() FROM PUBLIC, anon, authenticated;

-- 09:00 e 10:00 UTC; só corre às 10h de Lisboa (inverno e verão), como o aviso-recibos-estafetas.
SELECT cron.schedule('recibo-cliente-lembretes', '0 9,10 * * *',
  $c$ SELECT public.recibo_cliente_lembretes_correr() WHERE extract(hour FROM (now() AT TIME ZONE 'Europe/Lisbon')) = 10; $c$);

-- =====================================================================================================
-- 5. O recibo chega ao cliente (bloco 5)
-- =====================================================================================================
-- O cliente daquele serviço lê o ficheiro; o prestador e o admin já leem pela política rpc_proprio_ler.
CREATE OR REPLACE FUNCTION public._prc_cliente_pode_ler(p_nome text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM prestador_recibos_cliente r
                  WHERE r.pdf_path = p_nome
                    AND public._prc_cliente_do_servico(r.categoria, r.booking_id) = auth.uid())
$$;
REVOKE ALL ON FUNCTION public._prc_cliente_pode_ler(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._prc_cliente_pode_ler(text) TO authenticated;

CREATE POLICY rpc_cliente_ler ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'recibos-prestador-cliente' AND public._prc_cliente_pode_ler(name));

-- Detalhe do serviço: há recibo? Só o cliente do serviço, o prestador ou o admin.
CREATE OR REPLACE FUNCTION public.servico_recibo_cliente(p_categoria text, p_booking_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); r record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_sessao' USING ERRCODE = '42501'; END IF;
  SELECT * INTO r FROM prestador_recibos_cliente x WHERE x.categoria = p_categoria AND x.booking_id = p_booking_id;
  IF r.id IS NULL THEN RETURN jsonb_build_object('tem', false); END IF;
  IF NOT (public._prc_cliente_do_servico(p_categoria, p_booking_id) = v_uid OR r.prestador_user_id = v_uid OR public.is_admin()) THEN
    RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('tem', true, 'pdf_path', r.pdf_path, 'anexado_em', r.anexado_em,
                            'valor_total_cents', r.valor_total_cents, 'descricao', r.descricao);
END $$;
REVOKE ALL ON FUNCTION public.servico_recibo_cliente(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.servico_recibo_cliente(text, uuid) TO authenticated;

-- Ao anexar: notificação ao cliente e email se for um email verdadeiro (nunca os internos).
CREATE OR REPLACE FUNCTION public._recibo_cliente_ao_anexar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_cli uuid; v_to text; v_url text; v_key text; v_srk text; v_hdr jsonb; v_cat text;
BEGIN
  BEGIN
    v_cli := public._prc_cliente_do_servico(NEW.categoria, NEW.booking_id);
    v_cat := CASE NEW.categoria WHEN 'limpeza' THEN 'limpeza' WHEN 'lavagem' THEN 'lavagem do carro' ELSE 'serviço de casa' END;
    PERFORM public._recibo_cliente_push(v_cli, 'recibo_do_servico', 'O teu recibo chegou',
      'O profissional passou o recibo da tua ' || v_cat || '. Vê-o no detalhe do serviço.',
      NEW.categoria || ':' || NEW.booking_id::text);
    SELECT u.email INTO v_to FROM auth.users u WHERE u.id = v_cli;
    IF v_to ~ '^[^\s@]+@[^\s@]+\.[A-Za-z]{2,}$'
       AND v_to !~* '@whatsapp' AND v_to !~* '@telefone\.boraguarda\.com$' AND v_to !~* '\.invalid$'
       AND NOT public.is_demo_email(v_to) AND NOT public.is_demo_user(v_cli) THEN
      SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1;
      SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'sb_secret_backend' LIMIT 1;
      SELECT decrypted_secret INTO v_srk FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;
      v_hdr := CASE WHEN v_key IS NOT NULL THEN jsonb_build_object('apikey', v_key, 'Content-Type', 'application/json')
                    WHEN v_srk IS NOT NULL THEN jsonb_build_object('apikey', v_srk, 'Authorization', 'Bearer ' || v_srk,
                                                                   'Content-Type', 'application/json') END;
      IF v_url IS NOT NULL AND v_hdr IS NOT NULL THEN
        PERFORM net.http_post(
          url := v_url || '/functions/v1/agentes-email-enviar', headers := v_hdr,
          body := jsonb_build_object('agente', 'suporte', 'para', v_to,
                    'assunto', 'O recibo do teu serviço chegou',
                    'texto', 'Olá! O profissional que fez a tua ' || v_cat || ' já passou o recibo. '
                             || 'Abre a app Bora, vai ao detalhe do serviço e carrega em "Ver recibo" para o descarregar.',
                    'idempotencia', 'recibo-cliente-' || NEW.categoria || '-' || NEW.booking_id::text));
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO notification_failures (user_id, kind, source, erro)
    VALUES (v_cli, 'recibo_do_servico', '_recibo_cliente_ao_anexar', SQLERRM);
  END;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION public._recibo_cliente_ao_anexar() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_recibo_cliente_ao_anexar AFTER INSERT ON public.prestador_recibos_cliente
  FOR EACH ROW EXECUTE FUNCTION public._recibo_cliente_ao_anexar();

-- =====================================================================================================
-- 6. Painel admin (bloco 6)
-- =====================================================================================================
CREATE OR REPLACE FUNCTION public.admin_prestadores_recibo_estado()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_hoje date := (now() AT TIME ZONE 'Europe/Lisbon')::date; d record; v_out jsonb;
BEGIN
  IF NOT (public.is_admin() OR session_user = 'postgres') THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  SELECT * INTO d FROM prestador_autorizacao_definicoes WHERE id = 1;
  WITH pessoas AS (
    SELECT user_id, name, 'limpeza'::text cat FROM cleaners WHERE approval_status = 'approved'
    UNION ALL SELECT user_id, name, 'lavagem' FROM washers WHERE approval_status = 'approved'
    UNION ALL SELECT user_id, name, 'casa' FROM casa_profissionais WHERE approval_status = 'approved'
  ), p AS (
    SELECT user_id, min(name) nome, array_agg(DISTINCT cat ORDER BY cat) categorias FROM pessoas
     WHERE user_id IS NOT NULL GROUP BY user_id
  ), s AS (
    SELECT x.*, r.id recibo_id, r.pdf_path, r.anexado_em, public._recibo_cliente_dia(x.concluido_em, 5) prazo
      FROM public._prc_servicos_v2(NULL, DATE '2026-12-20') x
      LEFT JOIN prestador_recibos_cliente r ON r.categoria = x.categoria AND r.booking_id = x.booking_id
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'user_id', p.user_id, 'nome', p.nome, 'categorias', to_jsonb(p.categorias),
           'autorizado_em', a.aceite_em, 'versao', a.versao,
           'recibos_passados', (SELECT count(*) FROM s WHERE s.prestador_user_id = p.user_id AND s.recibo_id IS NOT NULL),
           'a_vencer', (SELECT count(*) FROM s WHERE s.prestador_user_id = p.user_id AND s.recibo_id IS NULL AND s.prazo >= v_hoje),
           'em_atraso', (SELECT count(*) FROM s WHERE s.prestador_user_id = p.user_id AND s.recibo_id IS NULL AND s.prazo < v_hoje),
           'valor_por_confirmar', (SELECT count(*) FROM s WHERE s.prestador_user_id = p.user_id AND s.recibo_id IS NULL AND s.valor_por_confirmar),
           'recibos', COALESCE((SELECT jsonb_agg(jsonb_build_object('categoria', s.categoria, 'booking_id', s.booking_id,
                                  'pdf_path', s.pdf_path, 'anexado_em', s.anexado_em, 'valor_total_cents', s.valor_total_cents,
                                  'prazo', s.prazo) ORDER BY s.anexado_em DESC)
                                  FROM s WHERE s.prestador_user_id = p.user_id AND s.recibo_id IS NOT NULL), '[]'::jsonb)
         ) ORDER BY (a.aceite_em IS NOT NULL), p.nome), '[]'::jsonb)
    INTO v_out
    FROM p LEFT JOIN prestador_autorizacoes a ON a.user_id = p.user_id AND a.versao = d.versao;
  RETURN jsonb_build_object('exigir', d.exigir, 'versao', d.versao, 'hoje', v_hoje, 'prestadores', v_out);
END $$;
REVOKE ALL ON FUNCTION public.admin_prestadores_recibo_estado() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_prestadores_recibo_estado() TO authenticated;

-- =====================================================================================================
-- PROVAS (21/12/2026 08:16 Lisboa, Claude Code no PC, execute_sql numa transação que acaba em RAISE → nada ficou)
-- =====================================================================================================
-- Ensaio 1 (todo o ficheiro menos a 1b e com o aviso/email trocados por uma tabela temporária, porque a trava do
-- modo automático recusa ler o vault e DO+EXECUTE no servidor):
--   prestador de casa 4f61dd31: antes mostrar=true autorizado=false; versão errada → versao_desatualizada;
--   aceitar → aceite_em gravado; depois mostrar=false, _prestador_autorizado=true; outro prestador continua false.
--   NIF: intruso → sem_permissao; "12345" → nif_invalido; "123 456 789" → gravado 123456789 com o nome do serviço.
--   Recibo: antes {tem:false}; depois de anexar o cliente vê o pdf_path e pode ler o ficheiro; intruso → sem_permissao
--   e não lê o ficheiro; mudar o NIF depois do recibo → recibo_ja_passado; email iria (gmail, verdadeiro).
--   Prazos: concluído sáb 19/12 → 28/12; dom 20/12 → 28/12; qua 23/12 → 31/12 (25/12 e 1/1 feriados).
--   Painel: 10 prestadores aprovados; avisar → 9 notificações (os que não autorizaram).
--   Ensaio 6 (depois da revisão do Juiz): exigir nasce false; mostrar=true para aprovado sem autorizar com
--   exigir=false; _prestador_autorizado=true com exigir=false; avisar conta os não autorizados com exigir=false.
--   cron 'recibo-cliente-lembretes' '0 9,10 * * *'; lembretes de hoje: 0 (nenhum serviço desde 20/12 no 3.º dia).
--   Nota: no ensaio o admin_prestadores_recibo_estado deixou o "intruso" ver porque o MCP liga como postgres
--   (session_user='postgres'); pela app (authenticator) só is_admin() passa.
-- Ensaio 2: interruptor ligado → false; desligado → true. Aviso "concluido" do serviço de casa f26ae774 (20/12):
--   "Passa o recibo ao cliente" / "Passa o recibo de 25,00 € a <nome>, até 28/12." ao prestador certo; repetido → não sai;
--   lembrete_3 → "Falta passar um recibo".
-- 1b sem ensaio: o texto-alvo aparece exatamente 1 vez em cada função (_cleaning_next_offer, _carwash_next_offer,
--   _casa_elegiveis), lido por SELECT a 21/12.
-- Casos de valor por confirmar (o prestador ganha mais do que o cliente pagou), ambos antes de 20/12, fora da lista:
--   limpeza ffa77ebf (26/11) total 24 € ganho 40,80 € desconto recorrente 24 €; limpeza b41b8bec (16/12) total 27 €
--   ganho 33,60 € prémio check-in 12 €. A Claude.ai decide o valor do recibo destes tipos antes de os mostrar.
