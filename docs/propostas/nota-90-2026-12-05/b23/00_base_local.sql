-- B23 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas lidas do esquema de produção por SELECT em information_schema (06/12/2026):
-- restaurants(id text, name text, user_ uuid, user_id uuid, partner_lang text, is_partner bool,
--   approval_status text, is_active_admin bool, produto_destaque_id text) — só as usadas;
-- platform_settings(key text, value jsonb, description, category, updated_at, updated_by, is_secret);
-- admin_audit_log(id, admin_id, admin_email, action, entity_type, entity_id uuid, details, ip_address,
--   created_at, entity_id_text).
-- partner_weekly_report_data é um DUPLO de teste: devolve números CONHECIDOS (a função real de
-- produção tem a mesma assinatura e a mesma forma de resposta; ver
-- supabase/migrations/PROPOSTA_20261205_relatorio_semanal_parceiro.sql).
-- O duplo tem a MESMA guarda da função real (forbidden com sessão que não é admin), para a
-- prova passar pelo mesmo caminho que a Edge Function (service_role, auth.uid() nulo).
-- O LIMIT 15 dos pratos da função real não é exercitado aqui (o duplo só tem 4 pratos);
-- o texto para o modelo avisa que a lista é só dos 15 com mais pedidos.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

-- Duplo de is_admin: na produção lê auth.users; aqui o GUC prova.admin = '1'.
CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT auth.uid() IS NOT NULL AND coalesce(current_setting('prova.admin', true), '') = '1' $$;
GRANT EXECUTE ON FUNCTION public.is_admin() TO anon, authenticated, service_role;

CREATE TABLE public.restaurants (
  id text PRIMARY KEY,
  name text,
  user_ uuid,
  user_id uuid,
  partner_lang text NOT NULL DEFAULT 'pt',
  is_partner boolean,
  approval_status text NOT NULL DEFAULT 'approved',
  is_active_admin boolean NOT NULL DEFAULT true,
  produto_destaque_id text
);
GRANT SELECT ON public.restaurants TO authenticated;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY,
  value jsonb NOT NULL,
  description text,
  category text,
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid,
  is_secret boolean NOT NULL DEFAULT false
);

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id uuid,
  admin_email text,
  action text NOT NULL,
  entity_type text,
  entity_id uuid,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(),
  entity_id_text text
);

INSERT INTO public.restaurants (id, name, user_, is_partner, produto_destaque_id) VALUES
  ('loja-a', 'Sushi Teste', '11111111-1111-1111-1111-111111111111', true, 'p-ramen'),
  ('loja-b', 'Outra Loja',  '22222222-2222-2222-2222-222222222222', true, null);
-- Loja só com user_id (user_ vazio): o dono tem de ser reconhecido pelas duas colunas.
INSERT INTO public.restaurants (id, name, user_, user_id, is_partner) VALUES
  ('loja-c', 'Loja User Id', NULL, '33333333-3333-3333-3333-333333333333', true);

-- Duplo da função de dados do relatório semanal: números conhecidos.
-- p_week_start NULL = semana passada (24/11 a 30/11); outro valor = semana em curso.
CREATE OR REPLACE FUNCTION public.partner_weekly_report_data(p_restaurant_id text, p_week_start timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF p_restaurant_id NOT IN ('loja-a', 'loja-b') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'loja_inexistente');
  END IF;
  IF p_week_start IS NULL THEN
    RETURN jsonb_build_object(
      'ok', true,
      'loja', jsonb_build_object('id', p_restaurant_id, 'nome', 'Sushi Teste', 'idioma', 'pt'),
      'semana', jsonb_build_object('inicio_txt', '24/11', 'fim_txt', '30/11'),
      'pedidos', 12, 'pedidos_semana_anterior', 8,
      'vendas', 340.50, 'parte_loja', 289.43,
      'acerto_liquido', 120.25, 'acerto_sentido', 'bora_pays_partner',
      'pratos', jsonb_build_array(
        jsonb_build_object('product_id', 'p-gyoza',  'nome', 'Gyoza',         'pedidos', 9, 'vistas', 30, 'em_destaque', false),
        jsonb_build_object('product_id', 'p-temaki', 'nome', 'Temaki salmão', 'pedidos', 2, 'vistas', 40, 'em_destaque', false),
        jsonb_build_object('product_id', 'p-ramen',  'nome', 'Ramen',         'pedidos', 1, 'vistas', 50, 'em_destaque', true),
        jsonb_build_object('product_id', 'p-mochi',  'nome', 'Mochi',         'pedidos', 0, 'vistas', 3,  'em_destaque', false)),
      'hora_pico', jsonb_build_object('hora', 20, 'pedidos', 5));
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'loja', jsonb_build_object('id', p_restaurant_id, 'nome', 'Sushi Teste', 'idioma', 'pt'),
    'semana', jsonb_build_object('inicio_txt', '01/12', 'fim_txt', '07/12'),
    'pedidos', 4, 'pedidos_semana_anterior', 12,
    'vendas', 98.00, 'parte_loja', 83.30,
    'acerto_liquido', 0, 'acerto_sentido', 'zero',
    'pratos', '[]'::jsonb, 'hora_pico', null);
END $$;
