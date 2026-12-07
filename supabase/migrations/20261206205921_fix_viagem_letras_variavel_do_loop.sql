-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261206210000_fix_viagem_letras_variavel_do_loop.sql (igual ao de produção ignorando comentários e espaços).
-- 06/12/2026 (aplicada em produção pela Claude.ai com "eu autorizo" do Danilo).
-- _viagem_letras: a variável do FOR é nova dentro do laço; fora dele ficava NULL,
-- a letra ia NULL e viagem_do_estafeta / cliente_viagem_do_pedido davam sempre 400.
CREATE OR REPLACE FUNCTION public._viagem_letras(p_uid uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_letras constant text[] := ARRAY['A','B','C','D','E','F','G','H'];
  v_cores  constant text[] := ARRAY['#2563EB','#9333EA','#DB2777','#0F766E','#B45309','#4B5563','#0369A1','#BE123C'];
  r record;
  v_usadas text[];
  v_idx int;
BEGIN
  IF p_uid IS NULL THEN RETURN; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('viagem_letras:' || p_uid::text));
  FOR r IN
    SELECT f.id FROM public._fila_pedidos_ativos(p_uid) f
     WHERE NOT EXISTS (SELECT 1 FROM public.viagem_pedidos vp
                        WHERE vp.order_id = f.id AND vp.driver_uid = p_uid)
     ORDER BY f.aceite, f.id
  LOOP
    SELECT COALESCE(array_agg(vp.letra), '{}') INTO v_usadas
      FROM public.viagem_pedidos vp
      JOIN public._fila_pedidos_ativos(p_uid) f ON f.id = vp.order_id
     WHERE vp.driver_uid = p_uid;
    v_idx := NULL;
    FOR k IN 1..array_length(v_letras, 1) LOOP
      IF NOT (v_letras[k] = ANY (v_usadas)) THEN v_idx := k; EXIT; END IF;
    END LOOP;
    v_idx := COALESCE(v_idx, array_length(v_letras, 1));
    INSERT INTO public.viagem_pedidos (order_id, driver_uid, letra, cor, atribuido_em)
    VALUES (r.id, p_uid, v_letras[v_idx], v_cores[v_idx], now())
    ON CONFLICT (order_id) DO UPDATE
      SET driver_uid = EXCLUDED.driver_uid, letra = EXCLUDED.letra,
          cor = EXCLUDED.cor, atribuido_em = now();
  END LOOP;
END $function$;
