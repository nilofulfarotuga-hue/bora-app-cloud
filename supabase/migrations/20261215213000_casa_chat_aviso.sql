-- casa-chat-aviso (15/12/2026): o chat dos pedidos de Casa passa a AVISAR e a abrir cedo.
--
-- Problema provado a 15/12: uma linha entrou em casa_mensagens (mensagem admin ao pedido 7d87d9fc)
-- e a cliente nao foi avisada. A tabela nao tinha trigger; so a RPC casa_enviar_mensagem avisava,
-- por isso qualquer outra entrada (painel, SQL, outra RPC) ficava muda. Alem disso o chat so abria
-- com contacto aberto (aceite e pago), logo nunca no estado 'orcamentos'.
--
-- O que faz (nada mexe em precos, comissoes, pagamentos nem RLS de dinheiro):
--  1) trigger AFTER INSERT em casa_mensagens que manda o push (notify-handyman via _casa_notificar,
--     o mesmo mecanismo dos outros avisos da Casa; grava tambem o aviso dentro da app):
--       cliente      -> profissional do pedido; sem profissional (orcamentos) -> os convidados
--       profissional -> cliente
--       admin        -> cliente (e o profissional do pedido, se ja houver)
--     titulo 'Nova mensagem sobre o seu pedido', corpo = inicio da mensagem; bookingId = pedido,
--     por isso o toque abre o pedido (ver main.dart).
--  2) chat aberto tambem no estado 'orcamentos' (o telefone continua a so abrir com contacto
--     aberto: _casa_pode_contactar fica igual). O convidado a orcar e o cliente podem falar.
--  3) casa_enviar_mensagem deixa de avisar por si (o trigger avisa uma vez so, venha a linha de onde vier).
--  4) mensagens por ler: casa_mensagens_por_ler() e casa_marcar_mensagens_lidas(pedido).
--
-- Reverter: DROP TRIGGER casa_mensagens_aviso ON public.casa_mensagens; e repor as definicoes
-- anteriores (20261031065206_casa_03_cliente.sql) de _casa_papel_no_pedido e casa_enviar_mensagem.

-- 1) Quem e o chamador neste pedido: o convidado a orcar (ainda sem profissional) tambem conta.
CREATE OR REPLACE FUNCTION public._casa_papel_no_pedido(p casa_pedidos)
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT CASE
    WHEN p.client_user_id = auth.uid() THEN 'client'
    WHEN p.profissional_id IS NOT NULL
         AND p.profissional_id = (SELECT id FROM casa_profissionais WHERE user_id = auth.uid()) THEN 'handyman'
    WHEN p.profissional_id IS NULL AND p.estado = 'orcamentos'
         AND (SELECT id FROM casa_profissionais WHERE user_id = auth.uid()) = ANY (p.offered_profissional_ids) THEN 'handyman'
    WHEN public.is_admin() THEN 'admin'
  END
$$;

-- 2) Chat aberto: contacto aberto (aceite e pago) OU a fase dos orcamentos.
CREATE OR REPLACE FUNCTION public._casa_chat_aberto(p casa_pedidos)
 RETURNS boolean LANGUAGE sql IMMUTABLE
AS $$
  SELECT public._casa_pode_contactar(p) OR p.estado = 'orcamentos'
$$;

CREATE OR REPLACE FUNCTION public.casa_enviar_mensagem(p_pedido_id uuid, p_texto text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
DECLARE p casa_pedidos; v_papel text; v_id uuid; v_txt text := btrim(COALESCE(p_texto, ''));
BEGIN
  SELECT * INTO p FROM casa_pedidos WHERE id = p_pedido_id;
  v_papel := public._casa_papel_no_pedido(p);
  IF p.id IS NULL OR v_papel IS NULL THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  IF v_papel <> 'admin' AND NOT public._casa_chat_aberto(p) THEN RAISE EXCEPTION 'contacto_fechado'; END IF;
  IF length(v_txt) = 0 OR length(v_txt) > 2000 THEN RAISE EXCEPTION 'mensagem_invalida'; END IF;
  -- O aviso (push + dentro da app) sai do trigger casa_mensagens_aviso.
  INSERT INTO casa_mensagens (pedido_id, sender_role, message) VALUES (p.id, v_papel, v_txt) RETURNING id INTO v_id;
  RETURN jsonb_build_object('id', v_id);
END $$;

-- 3) O aviso, para qualquer linha nova.
CREATE OR REPLACE FUNCTION public._casa_mensagem_aviso()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
DECLARE
  p casa_pedidos;
  r record;
  v_titulo constant text := 'Nova mensagem sobre o seu pedido';
  v_corpo text := left(NEW.message, 120);
BEGIN
  SELECT * INTO p FROM casa_pedidos WHERE id = NEW.pedido_id;
  IF p.id IS NULL THEN RETURN NEW; END IF;
  BEGIN
    IF NEW.sender_role <> 'client' THEN
      PERFORM public._casa_notificar(p.client_user_id, 'client', 'casa_status', v_titulo, v_corpo, p.id);
    END IF;
    IF NEW.sender_role <> 'handyman' THEN
      FOR r IN
        SELECT DISTINCT cp.user_id
          FROM casa_profissionais cp
         WHERE cp.user_id IS NOT NULL
           AND (cp.id = p.profissional_id
                -- sem profissional (orcamentos): so a pergunta do cliente chega aos convidados
                OR (NEW.sender_role = 'client' AND p.profissional_id IS NULL
                    AND cp.id = ANY (p.offered_profissional_ids)))
      LOOP
        PERFORM public._casa_notificar(r.user_id, 'handyman', 'casa_status', v_titulo, v_corpo, p.id);
      END LOOP;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    -- Um aviso falhado nunca pode impedir a mensagem de entrar.
    INSERT INTO notification_failures (user_id, kind, source, erro)
    VALUES (p.client_user_id, 'casa_status', '_casa_mensagem_aviso', SQLERRM);
  END;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS casa_mensagens_aviso ON public.casa_mensagens;
CREATE TRIGGER casa_mensagens_aviso
  AFTER INSERT ON public.casa_mensagens
  FOR EACH ROW EXECUTE FUNCTION public._casa_mensagem_aviso();

-- 4) Por ler: um mapa pedido -> n.o de mensagens do outro lado ainda por ler (so os pedidos de quem chama).
CREATE OR REPLACE FUNCTION public.casa_mensagens_por_ler()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  WITH eu AS (SELECT id FROM casa_profissionais WHERE user_id = auth.uid() LIMIT 1),
  meus AS (
    SELECT p.* FROM casa_pedidos p
     WHERE p.client_user_id = auth.uid()
        OR (p.profissional_id IS NOT NULL AND p.profissional_id = (SELECT id FROM eu))
        OR (p.profissional_id IS NULL AND p.estado = 'orcamentos'
            AND (SELECT id FROM eu) = ANY (p.offered_profissional_ids))
  )
  SELECT COALESCE(jsonb_object_agg(x.pedido_id, x.n), '{}'::jsonb)
    FROM (SELECT m.pedido_id, count(*) AS n
            FROM casa_mensagens m JOIN meus p ON p.id = m.pedido_id
           WHERE NOT m.read AND m.sender_role <> public._casa_papel_no_pedido(p)
           GROUP BY m.pedido_id) x
$$;

CREATE OR REPLACE FUNCTION public.casa_marcar_mensagens_lidas(p_pedido_id uuid)
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
DECLARE p casa_pedidos; v_papel text; v_n integer;
BEGIN
  SELECT * INTO p FROM casa_pedidos WHERE id = p_pedido_id;
  v_papel := public._casa_papel_no_pedido(p);
  IF p.id IS NULL OR v_papel IS NULL THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  -- O admin so espreita: nao muda o "lido" de quem e dono da conversa.
  IF v_papel = 'admin' THEN RETURN 0; END IF;
  UPDATE casa_mensagens SET read = true
   WHERE pedido_id = p.id AND NOT read AND sender_role <> v_papel;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END $$;

REVOKE ALL ON FUNCTION public._casa_papel_no_pedido(casa_pedidos) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._casa_chat_aberto(casa_pedidos) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._casa_mensagem_aviso() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.casa_enviar_mensagem(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.casa_mensagens_por_ler() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.casa_marcar_mensagens_lidas(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.casa_enviar_mensagem(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.casa_mensagens_por_ler() TO authenticated;
GRANT EXECUTE ON FUNCTION public.casa_marcar_mensagens_lidas(uuid) TO authenticated;
