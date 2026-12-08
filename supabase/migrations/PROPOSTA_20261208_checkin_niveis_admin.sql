-- PROPOSTA (não aplicada) — missão checkin-niveis-2026-12-08, para a Claude.ai aplicar por MCP.
-- Registada no e2e_log fluxo 'checkin-niveis-08-12' com estado 'precisa-claude-ai'.
-- Não mexe em preços, comissões nem dinheiro: só leitura para o painel, permissões e o aviso.

-- 1) Painel admin: pedidos válidos e prêmios esperando pedido, por cliente
--    (lista de clientes do check-in em AdminCheckinScreen).
CREATE OR REPLACE FUNCTION public.admin_checkin_pedidos(p_user_ids uuid[])
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'admin_required' USING ERRCODE = '42501';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_object_agg(u.uid::text, jsonb_build_object(
      'validos', u.validos,
      'espera', COALESCE((SELECT jsonb_agg(jsonb_build_object(
          'vale_id', v.id, 'titulo', v.titulo, 'valor_cents', v.valor_cents,
          'pedidos_precisos', public._checkin_pedidos_precisos(v.tipo, v.valor_cents),
          'pedidos_faltam', GREATEST(public._checkin_pedidos_precisos(v.tipo, v.valor_cents) - u.validos, 0),
          'esperar_ate', v.esperar_ate) ORDER BY v.emitido_em)
        FROM public.checkin_premios_vales v WHERE v.user_id = u.uid AND v.estado = 'a_espera_pedido'), '[]'::jsonb)))
    FROM (SELECT DISTINCT x AS uid, public._checkin_pedidos_validos(x) AS validos
            FROM unnest(p_user_ids[1:200]) x) u), '{}'::jsonb);
END
$f$;
REVOKE ALL ON FUNCTION public.admin_checkin_pedidos(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_checkin_pedidos(uuid[]) TO authenticated;

-- 2) Segurança: as funções internas novas de 08/12 estão abertas a qualquer pessoa com sessão
--    (has_function_privilege('authenticated', ...) = true). Com _checkin_pedidos_validos(uid)
--    um cliente consegue saber quantos pedidos outro cliente fez. As irmãs antigas
--    (ex.: _checkin_precisa_pedido, migração 20261110200100) já estão fechadas assim.
REVOKE ALL ON FUNCTION public._checkin_niveis() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._checkin_pedidos_validos(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._checkin_pedidos_precisos(text, integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._checkin_vale_elegivel(uuid, text, integer) FROM PUBLIC, anon, authenticated;

-- 3) O aviso "falta um pedido" ao guardar um prêmio (_checkin_escada_chegou) e a chave
--    precisa_pedido de _checkin_estado_marcos ainda usam a regra antiga (1 pedido pago de
--    qualquer valor). Com a regra nova, "precisa de pedido" = ainda não tem nem os pedidos do
--    nível pequeno. (A app nova já usa pedidos_faltam e ignora precisa_pedido.)
CREATE OR REPLACE FUNCTION public._checkin_precisa_pedido(p_uid uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT public._checkin_cfg_bool('checkin_marco_exige_pedido_pago', true)
     AND CASE WHEN COALESCE((public._checkin_niveis() ->> 'ativo')::boolean, true)
              THEN public._checkin_pedidos_validos(p_uid) < GREATEST((public._checkin_niveis() ->> 'pedidos_pequeno')::int, 1)
              ELSE NOT public._checkin_teve_pedido_pago(p_uid, public._checkin_cfg_int('checkin_marco_pedido_pago_dias', 30)) END
$f$;
REVOKE ALL ON FUNCTION public._checkin_precisa_pedido(uuid) FROM PUBLIC, anon, authenticated;
-- (em _checkin_estado_marcos, trocar o cálculo de v_tem_ped/precisa_pedido por
--  NOT public._checkin_precisa_pedido(p_uid) — não reescrito aqui para não tocar o resto da função.)
