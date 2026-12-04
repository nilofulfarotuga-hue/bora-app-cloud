-- Viagem: a Edge viagem-tempos grava aqui os tempos do Google (missão viagem-varios-pedidos-2026-12-03).
-- As chaves dos pontos calculam-se no servidor (_viagem_ponto), as mesmas que _viagem_segundos lê.
-- No máximo de 2 em 2 minutos por estafeta (viagem_estado.tempos_pedidos_em), para não gastar Google.

-- true = pode pedir ao Google agora (e fica marcado); false = pediu há menos de 2 min.
CREATE OR REPLACE FUNCTION public.viagem_tempos_pode_pedir(p_driver uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_antes timestamptz;
BEGIN
  SELECT tempos_pedidos_em INTO v_antes FROM public.viagem_estado WHERE driver_uid = p_driver FOR UPDATE;
  IF v_antes IS NOT NULL AND v_antes > now() - interval '2 minutes' THEN RETURN false; END IF;
  INSERT INTO public.viagem_estado (driver_uid, tempos_pedidos_em) VALUES (p_driver, now())
  ON CONFLICT (driver_uid) DO UPDATE SET tempos_pedidos_em = now();
  RETURN true;
END $$;

-- p_pares: [{o:[lat,lng], oc:3|4, d:[lat,lng], segundos:int, metros:int}]
CREATE OR REPLACE FUNCTION public.viagem_tempos_gravar(p_pares jsonb)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_n integer;
BEGIN
  INSERT INTO public.viagem_tempos (origem, destino, segundos, metros, fonte, atualizado_em)
  SELECT public._viagem_ponto((e->'o'->>0)::double precision, (e->'o'->>1)::double precision,
                              COALESCE((e->>'oc')::int, 4)),
         public._viagem_ponto((e->'d'->>0)::double precision, (e->'d'->>1)::double precision),
         (e->>'segundos')::int, (e->>'metros')::int, 'google', now()
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_pares) = 'array' THEN p_pares ELSE '[]'::jsonb END) e
   WHERE (e->>'segundos') IS NOT NULL
  ON CONFLICT (origem, destino) DO UPDATE
    SET segundos = EXCLUDED.segundos, metros = EXCLUDED.metros, fonte = 'google', atualizado_em = now();
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END $$;

REVOKE ALL ON FUNCTION public.viagem_tempos_pode_pedir(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.viagem_tempos_gravar(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.viagem_tempos_pode_pedir(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.viagem_tempos_gravar(jsonb) TO service_role;
