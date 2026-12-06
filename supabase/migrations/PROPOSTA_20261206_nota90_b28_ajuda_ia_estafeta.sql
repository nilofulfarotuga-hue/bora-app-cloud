-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B28, 06/12/2026
-- AJUDA POR IA PARA ESTAFETAS: o estafeta pergunta por texto ou voz ("onde deixo
-- o saco?", "o cliente não atende") e recebe a resposta com as regras do Bora e
-- o pedido em curso; passa a uma pessoa quando é preciso.
--
-- Sem DROP, sem REVOKE, sem ALTER FUNCTION: tudo é CREATE TABLE IF NOT EXISTS,
-- CREATE OR REPLACE FUNCTION, políticas só criadas se não existirem
-- (DO $$ ... if not exists $$) e INSERT ... ON CONFLICT DO NOTHING. Aplicar duas
-- vezes dá o mesmo resultado. Não toca em dinheiro, despacho, preços nem RLS
-- de orders/wallets/ledger. Só LÊ orders (o pedido do próprio estafeta).
--
-- O interruptor nasce DESLIGADO (feature_ajuda_ia_estafeta = false): aplicada,
-- nada muda na app nem no servidor até o admin ligar no painel.
--
-- Robô: Edge Function ajuda-estafeta (robo 'edge-ajuda-estafeta', classe
-- 'pessoas', SEMPRE Claude Haiku pelo porteiro ia_claude_pode, cada chamada em
-- ia_gastos). Sem Claude (porteiro diz não, sem crédito, erro) responde a regra
-- escrita que melhor bate com a pergunta (ajuda_estafeta_regra_para), nunca um
-- motor grátis. Limite de perguntas por estafeta por dia (ração por pessoa).
--
-- O que cria:
--   1. platform_settings: feature_ajuda_ia_estafeta (false) e
--      ajuda_ia_estafeta_max_dia (40).
--   2. ia_robos_regra ('edge-ajuda-estafeta','pessoas') e a entrada do robô em
--      claude_robos (Haiku), só se ainda não existir.
--   3. ajuda_estafeta_regras — as regras que o robô usa (editáveis no painel).
--   4. ajuda_estafeta_conversas — cada pergunta e resposta (o estafeta vê as
--      dele; o admin vê todas; só o servidor escreve).
--   5. _ajuda_estafeta_normalizar / ajuda_estafeta_regra_para — a regra escrita
--      que melhor bate com uma pergunta (palavras com fronteira de palavra).
--   6. ajuda_estafeta_contexto(pedido) — o pedido em curso do estafeta, sem
--      nome, telefone nem morada do cliente.
--   7. ajuda_estafeta_passar_humano(conversa, detalhe) — abre uma reclamação
--      (complaints: 'order_issue' com pedido, 'other' sem pedido — as categorias
--      que a tabela já aceita) para a equipa; idempotente.
--   8. ajuda_estafeta_avaliar(conversa, util) — "ajudou / não ajudou".
--   9. admin_ajuda_estafeta_painel / admin_ajuda_estafeta_configurar /
--      admin_ajuda_estafeta_regra_gravar (painel PT-BR, auditado).
-- =============================================================================

-- 1. Interruptor e limite por dia ---------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('feature_ajuda_ia_estafeta', 'false'::jsonb,
        'Ajuda por IA para estafetas (perguntas por texto ou voz, regras do Bora e pedido em curso, passa a pessoa). Desligado = o botão não aparece e o servidor recusa.',
        'estafetas'),
       ('ajuda_ia_estafeta_max_dia', '40'::jsonb,
        'Ajuda por IA para estafetas: máximo de perguntas por estafeta por dia (1 a 200). Passado o limite, a app oferece falar com uma pessoa.',
        'estafetas')
ON CONFLICT (key) DO NOTHING;

-- 2. Robô no porteiro: classe 'pessoas', modelo Haiku ---------------------------
INSERT INTO public.ia_robos_regra (robo, classe, nota)
VALUES ('edge-ajuda-estafeta', 'pessoas', 'Ajuda por IA do estafeta (Haiku)')
ON CONFLICT (robo) DO NOTHING;

UPDATE public.platform_settings
   SET value = value || jsonb_build_object('edge-ajuda-estafeta', jsonb_build_object(
         'nome', 'Ajuda por IA do estafeta (regras do Bora + pedido em curso)',
         'usar', true, 'modelo', 'claude-haiku-5-5', 'prioridade', 1)),
       updated_at = now()
 WHERE key = 'claude_robos'
   AND jsonb_typeof(value) = 'object'
   AND NOT (value ? 'edge-ajuda-estafeta');

-- 3. Regras ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.ajuda_estafeta_regras (
  tema           text PRIMARY KEY CHECK (tema ~ '^[a-z0-9_]{2,40}$'),
  titulo         text NOT NULL CHECK (length(trim(titulo)) BETWEEN 2 AND 80),
  palavras       text[] NOT NULL DEFAULT '{}'::text[],
  resposta       text NOT NULL CHECK (length(trim(resposta)) BETWEEN 10 AND 1200),
  passa_humano   boolean NOT NULL DEFAULT false,
  ativa          boolean NOT NULL DEFAULT true,
  ordem          integer NOT NULL DEFAULT 100,
  atualizado_em  timestamptz NOT NULL DEFAULT now(),
  atualizado_por uuid
);
ALTER TABLE public.ajuda_estafeta_regras ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'ajuda_estafeta_regras' AND policyname = 'ajuda_estafeta_regras_admin_le') THEN
    CREATE POLICY ajuda_estafeta_regras_admin_le ON public.ajuda_estafeta_regras
      FOR SELECT TO authenticated USING (public.is_admin());
  END IF;
END $$;

-- As regras de partida. Cada uma diz o que a app já faz (botões com o nome que
-- o estafeta vê) e as regras escritas do Bora (business_rules). Onde o Bora não
-- tem regra escrita (por exemplo, quantos minutos esperar à porta), a resposta
-- não inventa um número: manda reportar e a equipa decide. O admin muda o texto
-- no painel sem migração.
INSERT INTO public.ajuda_estafeta_regras (tema, titulo, palavras, resposta, passa_humano, ordem) VALUES
('entregar_saco', 'Onde deixar o saco',
 ARRAY['onde deixo','deixo o saco','deixar o saco','onde ponho','deixar a comida','deixo a comida','deixo o pedido','deixar o pedido','deixar a porta','deixo a porta','entregar o saco','entrego o saco'],
 'Se o pedido diz «Deixar à porta», deixa o saco à porta e tira a foto da entrega na app antes de concluir. Se não diz, entrega em mão ao cliente e pede-lhe o código de 4 dígitos. Se é entrega no apartamento, sobe até à porta. Nunca deixes o saco na rua nem com outra pessoa sem o cliente dizer que pode.',
 false, 10),
('cliente_nao_atende', 'O cliente não atende',
 ARRAY['nao atende','nao responde','nao esta','nao aparece','ninguem abre','ninguem atende','nao abre','cliente ausente','nao desce'],
 'Liga-lhe com o botão «Ligar» do pedido e escreve-lhe no chat do pedido. Espera um pouco à porta. Se continuar sem resposta, toca em «Reportar problema» e escolhe «O cliente não atende / não está»: a equipa vê logo e diz-te o que fazer. Não deixes o pedido à porta se o cliente não pediu «Deixar à porta».',
 true, 20),
('loja_fechada', 'Loja fechada ou sem contacto',
 ARRAY['loja fechada','esta fechada','esta fechado','fechada','fechado','estabelecimento','restaurante nao atende','loja nao atende','ligar a loja','contacto com a loja','contato com a loja','contacto com o restaurante','contato com o restaurante'],
 'Usa o botão «Ligar à loja» no pedido. Se a loja estiver fechada ou ninguém atender, toca em «Reportar problema» e escolhe «A loja está fechada». Espera a resposta da equipa antes de saíres dali.',
 true, 30),
('morada_errada', 'Morada errada ou não encontro a casa',
 ARRAY['morada','endereco','rua errada','casa errada','porta errada','nao encontro','nao acho','sitio errado','numero da porta','numero da casa'],
 'Toca em «Navegar» para ver o ponto no mapa e lê as notas da morada no pedido. Se não encontras a casa, liga ao cliente pelo botão «Ligar». Se a morada estiver mesmo errada, toca em «Reportar problema» e escolhe «A morada está errada».',
 false, 40),
('codigo_entrega', 'Código de entrega',
 ARRAY['codigo','pin','4 digitos','quatro digitos','codigo de entrega'],
 'O cliente vê o código de 4 dígitos no ecrã do pedido dele, na app. Pede-lho e escreve-o em «Código de entrega». Se o código falhar duas vezes, aparece «Entregar sem código»: tiras a foto da entrega e fica registado para a equipa.',
 false, 50),
('dinheiro_troco', 'Pagamento em dinheiro e troco',
 ARRAY['dinheiro','troco','trocos','paga em dinheiro','pagar em dinheiro','notas','cash','numerario'],
 'Num pedido a dinheiro, recebe do cliente o valor que aparece no pedido (já vem tudo somado). O cliente diz na app se paga certo ou de quanto precisa de troco; o troco é contigo, por isso leva algum. Pedidos a dinheiro vão até 40 €. O dinheiro que recebes entra no acerto semanal.',
 false, 60),
('produto_em_falta', 'Falta um produto',
 ARRAY['falta','faltam','em falta','nao ha','esgotado','esgotada','esgotou','acabou','nao tinham','nao tem o produto'],
 'Numa compra feita por ti (mercado ou loja que não é parceira), marca o produto como «Não há» na lista de compras: sai do total do cliente. Noutros pedidos, toca em «Reportar problema» e escolhe «Falta um produto»; a equipa resolve com a loja.',
 false, 70),
('talao_compra', 'Talão e produtos ao quilo',
 ARRAY['talao','taloes','fatura','recibo','balanca','etiqueta','ao quilo','ao kg','peso','pesar'],
 'Quando és tu a pagar na loja, tira a «Foto do talão» na app e confirma o total; depois de gravado, já podes entregar. Produtos ao quilo: toca no preço e escreve o total da etiqueta da balança (a app aceita até 30% de diferença).',
 false, 80),
('ganhos', 'Ganhos, tokens e pagamento',
 ARRAY['ganhei','ganho','ganhos','ganhar','quanto recebo','recebo','pagamento','pagam','acerto','tokens','semana'],
 'Vês tudo em «Ganhos», na barra de baixo: hoje, esta semana e o acerto de cada semana (o cartão «Ganhos de hoje» do início mostra o dia). Cada entrega paga 3,80 € + 0,20 € por km (mais nas lojas parceiras) e dá tokens: +40, ou +50 em loja parceira. O pagamento é semanal, no acerto.',
 false, 90),
('maior_18', 'Artigos para maiores de 18',
 ARRAY['idade','18','maior de idade','menor','documento','cartao de cidadao','identificacao','alcool','cerveja','vinho','tabaco','bebidas'],
 'Pedidos com artigos para maiores de 18 têm o selo +18. Na entrega pede um documento de identificação e confirma na app antes de concluir. Se a pessoa não mostrar documento ou for menor, escolhe recusar: o pedido vai para cancelamento e o suporte trata do resto.',
 false, 100),
('sem_pedidos', 'Não recebo pedidos',
 ARRAY['sem pedidos','nao recebo','nao chegam','nao me chegam','nao aparecem','nao me aparece','nenhum pedido','poucos pedidos','nao entra nada'],
 'Confirma que estás online, com a localização ligada e a app aberta (não a feches no fundo). Vê «Onde há mais pedidos» no início para saber as zonas com mais procura. Se mesmo assim não chega nada, fala com uma pessoa da equipa.',
 false, 110),
('ajuda_carga', 'Compra pesada, preciso de ajuda',
 ARRAY['pesado','pesada','pesados','muitos sacos','muita coisa','nao consigo levar','nao cabe','carregar'],
 'Nas compras de mercado em lojas que não são parceiras, depois de aceitares aparece o botão «Preciso de ajuda» no pedido: chama outro estafeta e quem vier ajudar ganha 4 €. Noutros pedidos, fala com uma pessoa da equipa.',
 false, 120),
('cancelar_entrega', 'Cancelar a entrega',
 ARRAY['cancelar','cancelo','desistir','desisto','largar o pedido','nao posso fazer','devolver o pedido'],
 'Antes de recolheres, toca em «Cancelar entrega»: o pedido volta ao sistema e outro estafeta pode aceitá-lo. Depois de recolhido já não dá para cancelar sozinho: fala com uma pessoa da equipa.',
 false, 130),
('acidente', 'Acidente, assalto ou perigo',
 ARRAY['acidente','cai','bati','ferido','ferida','magoei','assalto','assaltaram','roubaram','policia','emergencia','perigo','ameaca'],
 'Primeiro a tua segurança: se há feridos ou perigo, liga já para o 112. Depois toca em «Falar com uma pessoa» aqui em baixo para a equipa saber e tratar do pedido.',
 true, 5)
ON CONFLICT (tema) DO NOTHING;

-- 4. Conversas -------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.ajuda_estafeta_conversas (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_user_id  uuid NOT NULL,
  order_id        text,
  pergunta        text NOT NULL CHECK (length(pergunta) BETWEEN 1 AND 600),
  resposta        text NOT NULL,
  tema            text,
  motor           text NOT NULL CHECK (motor IN ('claude', 'regras', 'sem_regra', 'limite')),
  modelo          text,
  custo_usd       numeric NOT NULL DEFAULT 0,
  passou_humano   boolean NOT NULL DEFAULT false,
  complaint_id    uuid,
  util            boolean,
  criado_em       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ajuda_estafeta_conversas_estafeta_idx
  ON public.ajuda_estafeta_conversas (driver_user_id, criado_em DESC);
CREATE INDEX IF NOT EXISTS ajuda_estafeta_conversas_criado_idx
  ON public.ajuda_estafeta_conversas (criado_em DESC);
ALTER TABLE public.ajuda_estafeta_conversas ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'ajuda_estafeta_conversas' AND policyname = 'ajuda_estafeta_conversas_le') THEN
    CREATE POLICY ajuda_estafeta_conversas_le ON public.ajuda_estafeta_conversas
      FOR SELECT TO authenticated USING (driver_user_id = auth.uid() OR public.is_admin());
  END IF;
END $$;
GRANT SELECT ON public.ajuda_estafeta_conversas TO authenticated;
GRANT SELECT ON public.ajuda_estafeta_regras TO authenticated;
GRANT ALL ON public.ajuda_estafeta_conversas, public.ajuda_estafeta_regras TO service_role;

-- 5. A regra escrita que melhor bate com a pergunta -------------------------------
-- Minúsculas, sem acentos, só letras/números/espaços. Cada palavra-chave conta
-- com fronteira de palavra ("porta" não bate em "reportar") e vale tantos pontos
-- quantas palavras tiver ("deixo o saco" = 3). Empate: a de menor ordem.
CREATE OR REPLACE FUNCTION public._ajuda_estafeta_normalizar(p text)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT trim(regexp_replace(
           regexp_replace(
             translate(lower(coalesce(p, '')),
                       'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'),
             '[^a-z0-9 ]', ' ', 'g'),
           '\s+', ' ', 'g'))
$$;

CREATE OR REPLACE FUNCTION public.ajuda_estafeta_regra_para(p_pergunta text)
RETURNS TABLE (tema text, titulo text, resposta text, passa_humano boolean, pontos integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  WITH q AS (SELECT ' ' || public._ajuda_estafeta_normalizar(p_pergunta) || ' ' AS t),
  pts AS (
    SELECT r.tema, r.titulo, r.resposta, r.passa_humano, r.ordem,
           coalesce(sum(array_length(regexp_split_to_array(n.p, ' '), 1))
                    FILTER (WHERE n.p <> '' AND q.t LIKE '% ' || n.p || ' %'), 0)::int AS pontos
      FROM public.ajuda_estafeta_regras r
      CROSS JOIN q
      LEFT JOIN LATERAL (SELECT public._ajuda_estafeta_normalizar(x) AS p FROM unnest(r.palavras) x) n ON true
     WHERE r.ativa
     GROUP BY r.tema, r.titulo, r.resposta, r.passa_humano, r.ordem
  )
  SELECT tema, titulo, resposta, passa_humano, pontos
    FROM pts WHERE pontos > 0
   ORDER BY pontos DESC, ordem ASC, tema ASC
   LIMIT 1
$$;
GRANT EXECUTE ON FUNCTION public.ajuda_estafeta_regra_para(text) TO authenticated, service_role;

-- 6. O pedido em curso do estafeta (sem nome, telefone nem morada do cliente) ----
CREATE OR REPLACE FUNCTION public.ajuda_estafeta_contexto(p_order_id text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_o   record;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'unauthorized'); END IF;
  IF NOT EXISTS (SELECT 1 FROM drivers d WHERE d.user_id = v_uid AND d.deleted_at IS NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_e_estafeta');
  END IF;
  SELECT o.* INTO v_o FROM orders o
   WHERE o.assigned_driver_id = v_uid::text
     AND o.status NOT IN ('delivered', 'cancelled', 'canceled', 'rejected')
     AND (p_order_id IS NULL OR o.id = p_order_id)
   ORDER BY o.created_at DESC
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', true, 'tem_pedido', false); END IF;
  RETURN jsonb_build_object('ok', true, 'tem_pedido', true, 'pedido', jsonb_strip_nulls(jsonb_build_object(
    'id', v_o.id,
    'codigo', '#' || upper(left(v_o.id, 6)),
    'estado', v_o.status,
    'tipo', v_o.service_type,
    'loja', v_o.vendor_name,
    'loja_parceira', coalesce(v_o.is_partner_store, false),
    'pagamento', v_o.payment_method,
    'dinheiro_a_receber_eur', CASE WHEN v_o.payment_method = 'cash' THEN v_o.cash_total_due END,
    'deixar_a_porta', coalesce(v_o.deixar_a_porta, false),
    'entrega_no_apartamento', coalesce(v_o.apartment_delivery, false),
    'sacos', v_o.bag_count,
    'maior_18', coalesce(v_o.has_age_restricted, false),
    'compra_ja_paga_na_loja', coalesce(v_o.is_purchase_finalized, false),
    'notas_do_cliente', nullif(left(trim(coalesce(v_o.customer_notes, '')), 300), ''),
    'favor', nullif(left(trim(coalesce(v_o.errand_description, '')), 300), ''),
    'teste', coalesce(v_o.is_test_order, false)
  )));
END $$;
GRANT EXECUTE ON FUNCTION public.ajuda_estafeta_contexto(text) TO authenticated, service_role;

-- 7. Passar a uma pessoa (reclamação para a equipa; idempotente) ------------------
CREATE OR REPLACE FUNCTION public.ajuda_estafeta_passar_humano(p_conversa uuid, p_detalhe text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_c   public.ajuda_estafeta_conversas%ROWTYPE;
  v_id  uuid;
  v_ped text;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'unauthorized'); END IF;
  SELECT * INTO v_c FROM ajuda_estafeta_conversas WHERE id = p_conversa FOR UPDATE;
  IF NOT FOUND OR v_c.driver_user_id <> v_uid THEN
    RETURN jsonb_build_object('ok', false, 'error', 'conversa_nao_e_tua');
  END IF;
  IF v_c.passou_humano AND v_c.complaint_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'complaint_id', v_c.complaint_id, 'ja_estava', true);
  END IF;
  -- O pedido só segue junto se ainda for deste estafeta.
  SELECT o.id INTO v_ped FROM orders o
   WHERE o.id = v_c.order_id AND o.assigned_driver_id = v_uid::text;
  INSERT INTO complaints (reporter_id, reporter_role, category, subject, body, related_order_id)
  VALUES (v_uid, 'driver', CASE WHEN v_ped IS NOT NULL THEN 'order_issue' ELSE 'other' END,
          'Estafeta: ajuda por IA passou a pessoa',
          'Pergunta: ' || v_c.pergunta || E'\nResposta do robô: ' || left(v_c.resposta, 2000)
          || coalesce(E'\nTema: ' || v_c.tema, '')
          || coalesce(E'\nDetalhe do estafeta: ' || nullif(left(trim(p_detalhe), 500), ''), ''),
          v_ped)
  RETURNING id INTO v_id;
  UPDATE ajuda_estafeta_conversas SET passou_humano = true, complaint_id = v_id WHERE id = v_c.id;
  RETURN jsonb_build_object('ok', true, 'complaint_id', v_id, 'ja_estava', false);
END $$;
GRANT EXECUTE ON FUNCTION public.ajuda_estafeta_passar_humano(uuid, text) TO authenticated;

-- 8. "Ajudou?" -----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.ajuda_estafeta_avaliar(p_conversa uuid, p_util boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_uid uuid := auth.uid(); v_n int;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'unauthorized'); END IF;
  UPDATE ajuda_estafeta_conversas SET util = p_util
   WHERE id = p_conversa AND driver_user_id = v_uid;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN RETURN jsonb_build_object('ok', false, 'error', 'conversa_nao_e_tua'); END IF;
  RETURN jsonb_build_object('ok', true);
END $$;
GRANT EXECUTE ON FUNCTION public.ajuda_estafeta_avaliar(uuid, boolean) TO authenticated;

-- 9. Painel admin (PT-BR) ---------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_ajuda_estafeta_painel(p_dias integer DEFAULT 7)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_dias int := least(greatest(coalesce(p_dias, 7), 1), 90);
  v_desde timestamptz := now() - make_interval(days => v_dias);
BEGIN
  IF NOT public.is_admin() THEN RETURN jsonb_build_object('ok', false, 'error', 'forbidden'); END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'dias', v_dias,
    'ligado', coalesce((SELECT value #>> '{}' FROM platform_settings WHERE key = 'feature_ajuda_ia_estafeta'), 'false') = 'true',
    'max_dia', coalesce((SELECT (value #>> '{}')::int FROM platform_settings WHERE key = 'ajuda_ia_estafeta_max_dia'), 40),
    'totais', (SELECT jsonb_build_object(
        'perguntas', count(*),
        'claude', count(*) FILTER (WHERE motor = 'claude'),
        'regras', count(*) FILTER (WHERE motor = 'regras'),
        'sem_regra', count(*) FILTER (WHERE motor = 'sem_regra'),
        'limite', count(*) FILTER (WHERE motor = 'limite'),
        'passou_humano', count(*) FILTER (WHERE passou_humano),
        'ajudou', count(*) FILTER (WHERE util IS TRUE),
        'nao_ajudou', count(*) FILTER (WHERE util IS FALSE),
        'estafetas', count(DISTINCT driver_user_id),
        'custo_usd', round(coalesce(sum(custo_usd), 0), 4))
       FROM ajuda_estafeta_conversas WHERE criado_em >= v_desde),
    'regras', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'tema', r.tema, 'titulo', r.titulo, 'palavras', to_jsonb(r.palavras), 'resposta', r.resposta,
        'passa_humano', r.passa_humano, 'ativa', r.ativa, 'ordem', r.ordem,
        'atualizado_em', to_char(r.atualizado_em AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'))
        ORDER BY r.ordem, r.tema) FROM ajuda_estafeta_regras r), '[]'::jsonb),
    'ultimas', coalesce((SELECT jsonb_agg(x ORDER BY x->>'ordem_ts' DESC) FROM (
        SELECT jsonb_build_object(
          'ordem_ts', c.criado_em,
          'quando', to_char(c.criado_em AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'),
          'estafeta', coalesce(nullif(trim(d.name), ''), left(c.driver_user_id::text, 8)),
          'pedido', CASE WHEN c.order_id IS NOT NULL THEN '#' || upper(left(c.order_id, 6)) END,
          'pergunta', c.pergunta, 'resposta', c.resposta, 'tema', c.tema, 'motor', c.motor,
          'passou_humano', c.passou_humano, 'util', c.util, 'custo_usd', c.custo_usd) AS x
          FROM ajuda_estafeta_conversas c
          LEFT JOIN drivers d ON d.user_id = c.driver_user_id
         WHERE c.criado_em >= v_desde
         ORDER BY c.criado_em DESC
         LIMIT 300) s), '[]'::jsonb)
  );
END $$;
GRANT EXECUTE ON FUNCTION public.admin_ajuda_estafeta_painel(integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_ajuda_estafeta_configurar(p_ligado boolean DEFAULT NULL, p_max_dia integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RETURN jsonb_build_object('ok', false, 'error', 'forbidden'); END IF;
  IF p_max_dia IS NOT NULL AND (p_max_dia < 1 OR p_max_dia > 200) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'max_dia_fora_de_1_a_200');
  END IF;
  IF p_ligado IS NOT NULL THEN
    INSERT INTO platform_settings (key, value, category, updated_at, updated_by)
    VALUES ('feature_ajuda_ia_estafeta', to_jsonb(p_ligado), 'estafetas', now(), auth.uid())
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now(), updated_by = auth.uid();
  END IF;
  IF p_max_dia IS NOT NULL THEN
    INSERT INTO platform_settings (key, value, category, updated_at, updated_by)
    VALUES ('ajuda_ia_estafeta_max_dia', to_jsonb(p_max_dia), 'estafetas', now(), auth.uid())
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now(), updated_by = auth.uid();
  END IF;
  PERFORM public.log_admin_action('ajuda_ia_estafeta_configurada', 'platform_settings', 'feature_ajuda_ia_estafeta',
    jsonb_build_object('ligado', p_ligado, 'max_dia', p_max_dia));
  RETURN jsonb_build_object('ok', true);
END $$;
GRANT EXECUTE ON FUNCTION public.admin_ajuda_estafeta_configurar(boolean, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_ajuda_estafeta_regra_gravar(
  p_tema text, p_titulo text, p_palavras text[], p_resposta text,
  p_passa_humano boolean DEFAULT false, p_ativa boolean DEFAULT true, p_ordem integer DEFAULT 100)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_antes jsonb; v_tema text := lower(trim(coalesce(p_tema, '')));
BEGIN
  IF NOT public.is_admin() THEN RETURN jsonb_build_object('ok', false, 'error', 'forbidden'); END IF;
  IF v_tema !~ '^[a-z0-9_]{2,40}$' THEN RETURN jsonb_build_object('ok', false, 'error', 'tema_invalido'); END IF;
  IF length(trim(coalesce(p_titulo, ''))) NOT BETWEEN 2 AND 80 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'titulo_invalido');
  END IF;
  IF length(trim(coalesce(p_resposta, ''))) NOT BETWEEN 10 AND 1200 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'resposta_invalida');
  END IF;
  SELECT to_jsonb(r) INTO v_antes FROM ajuda_estafeta_regras r WHERE r.tema = v_tema;
  INSERT INTO ajuda_estafeta_regras (tema, titulo, palavras, resposta, passa_humano, ativa, ordem, atualizado_em, atualizado_por)
  VALUES (v_tema, trim(p_titulo),
          coalesce((SELECT array_agg(DISTINCT lower(trim(x))) FROM unnest(p_palavras) x WHERE trim(x) <> ''), '{}'::text[]),
          trim(p_resposta), coalesce(p_passa_humano, false), coalesce(p_ativa, true), coalesce(p_ordem, 100),
          now(), auth.uid())
  ON CONFLICT (tema) DO UPDATE SET
    titulo = EXCLUDED.titulo, palavras = EXCLUDED.palavras, resposta = EXCLUDED.resposta,
    passa_humano = EXCLUDED.passa_humano, ativa = EXCLUDED.ativa, ordem = EXCLUDED.ordem,
    atualizado_em = now(), atualizado_por = auth.uid();
  PERFORM public.log_admin_action('ajuda_ia_estafeta_regra_gravada', 'ajuda_estafeta_regras', v_tema,
    jsonb_build_object('antes', v_antes, 'tema', v_tema, 'ativa', p_ativa));
  RETURN jsonb_build_object('ok', true, 'tema', v_tema);
END $$;
GRANT EXECUTE ON FUNCTION public.admin_ajuda_estafeta_regra_gravar(text, text, text[], text, boolean, boolean, integer) TO authenticated;
