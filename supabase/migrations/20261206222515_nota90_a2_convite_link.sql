-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261205_nota90_a2_convite_link.sql (texto igual ao de produção).
-- PROPOSTA — nota-90-2026-12-05 · Adendo 2 · Convite por link
-- "indica um amigo, ganha 5 € em tokens"
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (tokens). NÃO APLICADA. Quem aplica é o
-- dono, tal como está (é idempotente: pode correr duas vezes). Autorização:
-- Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí")
-- e adendo das 10:21, só com estes valores: 1000 tokens (5 €) a quem convida e
-- 1000 tokens (5 €) ao amigo, no 1.º pedido entregue do amigo; teto de 20
-- convites pagos por mês por pessoa. Detalhe, pior caso e reversão em
-- docs/propostas/nota-90-2026-12-05/a2/DINHEIRO.md.
--
-- PORQUÊ
--   1. ERRO DE VALOR. fn_referral_reward_on_first_delivery converte cêntimos em
--      tokens com "/ 5". Com referral_*_reward_cents = 500 paga 100 tokens
--      (0,50 €) em vez de 1000 (5 €). 1 token = 0,005 € (token_value_cents_x100
--      = 50), logo tokens = cêntimos × 100 ÷ 50 = cêntimos × 2.
--      Em produção (SELECT de 05/12/2026) há 8 convites; 1 foi pago assim:
--      100 + 100 tokens em vez de 1000 + 1000. Esta proposta NÃO compensa esse
--      convite antigo (não foi pedido): fica reportado no DINHEIRO.md.
--   2. O link pessoal (https://boraguarda.com/c/<código>) precisa de: contar
--      cliques sem dados pessoais, aplicar o convite sozinho no registo, e de
--      travas contra abuso, porque o prémio passa a valer 10 € por par.
--
-- O QUE FAZ
--   A. Definições novas em platform_settings (nenhuma existente muda de valor):
--        feature_convite_link                 false  interruptor do link (nasce DESLIGADO)
--        referral_max_pagos_mes_por_pessoa    20     teto de convites pagos por mês a quem convida
--        referral_teto_global_mes_cents       0      teto do programa por mês, em cêntimos (0 = sem limite)
--        referral_teto_tokens_por_premio      1000   teto de segurança de um prémio (contra erro de digitação)
--        referral_cliques_max_dia_por_codigo  200    cliques contados por código por dia
--        referral_revisao_acima_de            5      (06/12) a partir de 5 convites pagos à mesma pessoa, cada
--                                                    convite novo dela fica EM REVISÃO até o admin aprovar (0 = sem revisão)
--        referral_mesma_morada_metros         50     (06/12) 1.º pedido do amigo a menos de 50 m de onde quem convida
--                                                    recebe, ou de outro amigo que já contou, NÃO CONTA (0 = não verifica)
--      Continuam a mandar, sem mudar: referral_referrer_reward_cents (500),
--      referral_invited_reward_cents (500), referral_min_first_order_cents
--      (1000 = 10 €), referral_invite_expires_days (30), token_value_cents_x100 (50).
--   B. referral_invites ganha colunas do prémio (premio_estado, premio_motivo,
--      premio_pedido_id, premio_tokens_referrer, premio_tokens_invited,
--      premio_avaliado_at) e duas chaves únicas: um convidado só tem UM convite
--      ativo e só UM convite pago na vida.
--   C. Tabelas novas, com RLS (só o admin lê; só as funções escrevem):
--        referral_antifraude  por convite: origem, impressão do aparelho e do
--                             telemóvel (sha256, nunca o valor em claro)
--        referral_aparelhos   impressões dos aparelhos vistos por conta
--   D. _convite_avaliar(convite, pedido): a ÚNICA função que paga. Regras:
--        · pedido do convidado, entregue, pago, não de teste, sem reembolso nem
--          cancelamento, total ≥ mínimo (senão o convite fica como está e um
--          pedido seguinte que cumpra pode pagar, como hoje);
--        · NÃO CONTA (fica registado com o motivo, não paga, não volta a ser
--          avaliado): o próprio convite, conta de demonstração ou de teste de
--          qualquer dos dois (is_demo_user, a regra que o check-in já usa),
--          o mesmo telemóvel de quem convidou, um
--          telemóvel que já é de outra conta ou já contou noutro convite, um
--          aparelho já visto noutra conta ou que já contou noutro convite;
--        · À ESPERA (não paga agora; volta a ser avaliado no pedido seguinte do
--          convidado ou quando o admin carregar em "Reavaliar"): sem telemóvel
--          válido na ficha, teto do mês da pessoa atingido, teto global
--          atingido, definição em falta ou inválida;
--        · NÃO CONTA também (06/12, correções do revisor): a MESMA MORADA de
--          entrega de quem convida ('mesma_morada') ou de outro amigo que já
--          contou ('morada_repetida'), por coordenadas ou pelo texto;
--        · EM REVISÃO (06/12): passou em tudo, mas quem convida já tem N
--          convites pagos: só paga quando o admin carregar em "Aprovar"
--          (admin_convite_aprovar, com motivo; não fura tetos);
--        · PAGA pela função oficial add_tokens, com a chave única de sempre
--          ('referral-ref-<convite>' e 'referral-inv-<convite>').
--   E. fn_referral_reward_on_first_delivery (gatilho trg_referral_reward em
--      orders, AFTER UPDATE OF status → 'delivered'): corpo novo.
--      DIFF EM PALAVRAS em relação à definição de produção:
--        · as duas guardas do início ficam iguais;
--        · a procura do convite fica igual, mais "OR premio_estado = 'a_espera'"
--          (um convite à espera não caduca enquanto espera);
--        · saem: a leitura do mínimo com valor por defeito 2000, a conversão
--          "/ 5" com valor por defeito 1000, as duas chamadas a add_tokens e os
--          dois UPDATE; tudo isso passa para _convite_avaliar, que lê os
--          valores de platform_settings sem números escritos à mão e converte
--          com token_value_cents_x100;
--        · o "EXCEPTION WHEN OTHERS THEN RAISE WARNING" passa a GUARDAR o erro
--          em order_lifecycle_errors (componente 'referral_reward'); a entrega
--          do pedido nunca falha por causa do prémio.
--   F. client_register_with_referral(text): duas linhas mudam.
--        · "status <> 'expired'" passa a "(status <> 'expired' OR premio_estado
--          = 'nao_conta')": quem foi recusado não tenta outra vez com outro código;
--        · nova recusa 'conta_antiga': quem já tem um pedido entregue não é
--          cliente novo. (No registo, a conta é nova: nada muda para quem usa a app.)
--   G. Funções novas: convite_regras() (o que os ecrãs dizem, lido do servidor),
--      convite_abrir_link() (página pública: valida o código, conta o clique em
--      link_clicks sem IP nem agente), convite_aplicar() (registo pelo link),
--      convite_meu_estado() (ecrã Convidar), admin_convites_funil() e
--      admin_convite_reavaliar() (painel).
--   H. (06/12, correções do revisor) admin_convite_aprovar() (convites EM
--      REVISÃO) e admin_convite_retirar_premio(): quando o pedido do prémio é
--      reembolsado ou cancelado DEPOIS de pago, o funil põe o convite na lista
--      "a retirar" e o admin retira os tokens pela função OFICIAL
--      admin_revoke_token_grant (crédito a crédito; o que já foi gasto fica
--      contado para o dono decidir; o que não tem ligação certa ao prémio fica
--      "por rever à mão" e nunca sai sozinho; pode chamar-se outra vez depois
--      de uma devolução). Não é automático: a única função oficial
--      que retira créditos é a do painel (precisa de admin), e um gatilho novo
--      a escrever em bora_tokens seria mexer na zona protegida dos tokens.
--
-- O INTERRUPTOR feature_convite_link só liga o que o cliente VÊ (link, botões,
-- aplicação automática, contagem de cliques). As travas e os tetos do prémio
-- valem SEMPRE depois de aplicada a proposta: o valor passa de 0,50 € para 5 €
-- e não fica nenhum dia sem teto.
--
-- COMO SE REVERTE (por esta ordem; nada apaga tokens já dados)
--   1. Parar de pagar já, sem SQL: no painel, "Teto por pessoa" a 0 (todos os
--      convites ficam À ESPERA, nada se perde). Com SQL: drop trigger
--      trg_referral_reward on public.orders;
--      Para voltar ao comportamento antigo (com o erro dos 100 tokens e sem
--      tetos): correr docs/propostas/nota-90-2026-12-05/a2/REVERTER_a2.sql, que
--      repõe fn_referral_reward_on_first_delivery e client_register_with_referral
--      (cópia fiel de produção a 05/12/2026).
--   2. Desligar o link: pelo painel (feature_convite_link = false).
--   3. Tirar o resto (funções, tabelas, colunas e definições novas): a parte
--      comentada no fim do REVERTER_a2.sql. Pode ficar tudo: nada antigo as lê.
--   4. O caminho de volta foi corrido na base local (correr_prova.sh, secções
--      "REVERTER").
--   5. Tokens pagos por engano: cada crédito tem source_order_id =
--      'referral-ref-<convite>' ou 'referral-inv-<convite>' em bora_tokens; o
--      dono decide caso a caso (não há estorno automático).

begin;

-- ════════════════════════════════════════════════════════════════════════════
-- A. Definições
-- ════════════════════════════════════════════════════════════════════════════
insert into public.platform_settings (key, value, description, category) values
  ('feature_convite_link', 'false'::jsonb,
   'Convite por link (boraguarda.com/c/<código>): liga o link pessoal, os botões de partilha, a aplicação automática do convite no registo e a contagem de cliques. Desligado, o ecrã Convidar fica como era (só o código).',
   'cliente'),
  ('referral_max_pagos_mes_por_pessoa', '20'::jsonb,
   'Convites pagos por mês (mês de Lisboa) a cada pessoa que convida. Acima disto o convite fica À ESPERA. Tem de ser 1 ou mais para pagar; com 0 o programa fica em pausa (ninguém é pago, todos ficam À ESPERA).',
   'referral'),
  ('referral_teto_global_mes_cents', '0'::jsonb,
   'Teto do programa de convites por mês, em cêntimos (soma dos dois prémios). 0 = sem limite. Acima disto os convites ficam À ESPERA.',
   'referral'),
  ('referral_teto_tokens_por_premio', '1000'::jsonb,
   'Teto de segurança: nenhum prémio de convite passa destes tokens, mesmo que o valor em cêntimos seja escrito errado. Para subir o prémio é preciso subir também este teto.',
   'referral'),
  ('referral_cliques_max_dia_por_codigo', '200'::jsonb,
   'Cliques no link de convite contados por código por dia (acima disto deixa de contar; não bloqueia o link).',
   'referral'),
  -- correções do revisor (06/12/2026): antifraude sem SMS
  ('referral_revisao_acima_de', '5'::jsonb,
   'Convites pagos (desde sempre) a cada pessoa a partir dos quais cada convite novo dela fica EM REVISÃO: só é pago depois de o admin carregar em "Aprovar" no painel (os tetos e as regras continuam a valer). 0 = sem revisão.',
   'referral'),
  ('referral_mesma_morada_metros', '50'::jsonb,
   'Antifraude: o 1.º pedido do amigo entregue a menos destes metros de uma morada de entrega de quem convidou, ou de outro amigo que já contou, NÃO CONTA. 0 = não verifica a morada.',
   'referral')
on conflict (key) do nothing;

-- ════════════════════════════════════════════════════════════════════════════
-- B. referral_invites: colunas do prémio e chaves únicas
-- ════════════════════════════════════════════════════════════════════════════
alter table public.referral_invites
  add column if not exists premio_estado text,
  add column if not exists premio_motivo text,
  add column if not exists premio_pedido_id text,
  add column if not exists premio_tokens_referrer integer,
  add column if not exists premio_tokens_invited integer,
  add column if not exists premio_avaliado_at timestamptz,
  -- correções do revisor (06/12/2026): aprovação do admin (convites EM
  -- REVISÃO) e prémio retirado depois de o pedido ser reembolsado/cancelado.
  -- Quem aprovou/retirou fica só na auditoria (admin_audit_log): estas colunas
  -- são lidas também por quem convidou (regra de acesso que já existia).
  add column if not exists premio_aprovado_at timestamptz,
  add column if not exists premio_retirado_at timestamptz,
  add column if not exists premio_retirado_detalhe jsonb;

-- Sem DROP (06/12/2026): a regra só se cria se ainda não existir.
do $$
begin
  if not exists (select 1 from pg_constraint
                  where conrelid = 'public.referral_invites'::regclass
                    and conname = 'referral_invites_premio_estado_check') then
    alter table public.referral_invites
      add constraint referral_invites_premio_estado_check
      check (premio_estado is null or premio_estado in ('pago', 'a_espera', 'nao_conta', 'revisao'));
  end if;
end $$;

-- Os convites já pagos ficam com o estado e os tokens que realmente receberam
-- (lidos de bora_tokens; hoje é 1 convite, 100 + 100).
update public.referral_invites i
   set premio_estado = 'pago',
       premio_tokens_referrer = coalesce((select t.amount from public.bora_tokens t
                                           where t.source_order_id = 'referral-ref-' || i.id::text
                                             and t.role = 'client'), 0),
       premio_tokens_invited = coalesce((select t.amount from public.bora_tokens t
                                          where t.source_order_id = 'referral-inv-' || i.id::text
                                            and t.role = 'client'), 0),
       premio_avaliado_at = i.reward_paid_at
 where i.reward_paid_at is not null
   and i.premio_estado is null;

-- Um convidado só tem UM convite ativo (fecha a corrida de dois registos ao
-- mesmo tempo) e só UM convite pago na vida.
create unique index if not exists uq_referral_invites_invited_ativo
  on public.referral_invites (invited_user_id)
  where invited_user_id is not null and status in ('signed_up', 'first_order_done');
create unique index if not exists uq_referral_invites_invited_pago
  on public.referral_invites (invited_user_id)
  where invited_user_id is not null and reward_paid_at is not null;
create index if not exists idx_referral_invites_pagos
  on public.referral_invites (reward_paid_at)
  where reward_paid_at is not null;

-- ════════════════════════════════════════════════════════════════════════════
-- C. Tabelas do antifraude (só o admin lê; só as funções escrevem)
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.referral_antifraude (
  invite_id       uuid primary key references public.referral_invites(id) on delete cascade,
  origem          text not null default 'codigo'
                    check (origem in ('codigo', 'link_android', 'link_web', 'link_ios')),
  aparelho_hash   text,
  telemovel_hash  text,
  contou          boolean not null default false,
  created_at      timestamptz not null default now()
);
-- O mesmo telemóvel e o mesmo aparelho só contam UMA vez na vida.
create unique index if not exists uq_referral_antifraude_telemovel
  on public.referral_antifraude (telemovel_hash) where contou and telemovel_hash is not null;
create unique index if not exists uq_referral_antifraude_aparelho
  on public.referral_antifraude (aparelho_hash) where contou and aparelho_hash is not null;
create index if not exists idx_referral_antifraude_aparelho
  on public.referral_antifraude (aparelho_hash) where aparelho_hash is not null;

create table if not exists public.referral_aparelhos (
  aparelho_hash  text not null,
  user_id        uuid not null references auth.users(id) on delete cascade,
  visto_em       timestamptz not null default now(),
  primary key (aparelho_hash, user_id)
);
create index if not exists idx_referral_aparelhos_user on public.referral_aparelhos (user_id);

alter table public.referral_antifraude enable row level security;
alter table public.referral_aparelhos enable row level security;
-- Sem DROP (06/12/2026): cada política só se cria se ainda não existir.
do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                    and tablename = 'referral_antifraude' and policyname = 'referral_antifraude_select_admin') then
    create policy referral_antifraude_select_admin on public.referral_antifraude
      for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public'
                    and tablename = 'referral_aparelhos' and policyname = 'referral_aparelhos_select_admin') then
    create policy referral_aparelhos_select_admin on public.referral_aparelhos
      for select to authenticated using (public.is_admin());
  end if;
end $$;
revoke all on public.referral_antifraude, public.referral_aparelhos from anon, authenticated;
grant select on public.referral_antifraude, public.referral_aparelhos to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- Ajudantes (internos)
-- ════════════════════════════════════════════════════════════════════════════

-- Inteiro de uma definição. Sem valor por defeito: se a chave não existir ou
-- não for um inteiro devolve NULL e quem chama recusa-se a pagar.
create or replace function public._convite_cfg_int(p_key text)
returns integer
language sql stable security definer
set search_path to 'public'
as $fn$
  select case when (s.value #>> '{}') ~ '^-?[0-9]{1,9}$' then (s.value #>> '{}')::integer end
    from public.platform_settings s
   where s.key = p_key
$fn$;

-- Telemóvel português em 9 dígitos, ou NULL. A mesma limpeza de
-- _checkin_telemovel_confirmado (o check-in diário usa a mesma regra).
create or replace function public._convite_tel_norm(p_phone text)
returns text
language sql immutable
set search_path to 'public'
as $fn$
  select case when t ~ '^9[0-9]{8}$' then t end
    from (select case
                   when s like '00351%' then substr(s, 6)
                   when length(s) > 9 and s like '351%' then substr(s, 4)
                   else s
                 end as t
            from (select regexp_replace(regexp_replace(coalesce(p_phone, ''), '[[:space:]().-]', '', 'g'), '^\+', '') as s) a
         ) b
$fn$;

create or replace function public._convite_hash(p_valor text)
returns text
language sql immutable
set search_path to 'public'
as $fn$
  select case when p_valor is null or p_valor = '' then null
              else encode(sha256(convert_to(p_valor, 'UTF8')), 'hex') end
$fn$;

-- Código de convite em maiúsculas, ou NULL se não tiver o formato de um código.
create or replace function public._convite_codigo_norm(p_codigo text)
returns text
language sql immutable
set search_path to 'public'
as $fn$
  select case when c ~ '^[A-Z0-9][A-Z0-9-]{2,31}$' then c end
    from (select upper(trim(coalesce(p_codigo, ''))) as c) a
$fn$;

-- Identificador do aparelho enviado pela app: só letras, números, "_" e "-",
-- de 16 a 128 caracteres. Devolve a impressão (sha256) ou NULL.
create or replace function public._convite_aparelho_hash(p_aparelho text)
returns text
language sql immutable
set search_path to 'public'
as $fn$
  select case when coalesce(p_aparelho, '') ~ '^[A-Za-z0-9_-]{16,128}$'
              then public._convite_hash('aparelho:' || p_aparelho) end
$fn$;

-- Os valores do programa, todos lidos de platform_settings. 'ok' = false e a
-- lista 'falta' quando alguma definição do PRÉMIO falta ou é inválida.
create or replace function public._convite_valores()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $fn$
declare
  v_min          integer := public._convite_cfg_int('referral_min_first_order_cents');
  v_dias         integer := public._convite_cfg_int('referral_invite_expires_days');
  v_ref_cents    integer := public._convite_cfg_int('referral_referrer_reward_cents');
  v_inv_cents    integer := public._convite_cfg_int('referral_invited_reward_cents');
  v_x100         integer := public._convite_cfg_int('token_value_cents_x100');
  v_teto_premio  integer := public._convite_cfg_int('referral_teto_tokens_por_premio');
  v_max_mes      integer := public._convite_cfg_int('referral_max_pagos_mes_por_pessoa');
  v_teto_global  integer := public._convite_cfg_int('referral_teto_global_mes_cents');
  v_revisao      integer := public._convite_cfg_int('referral_revisao_acima_de');
  v_metros       integer := public._convite_cfg_int('referral_mesma_morada_metros');
  v_ativo        boolean;
  v_falta        text[] := '{}';
  v_ref_tokens   integer;
  v_inv_tokens   integer;
begin
  select lower(s.value #>> '{}') = 'true' into v_ativo
    from public.platform_settings s where s.key = 'feature_convite_link';

  if v_min is null or v_min < 0 then v_falta := array_append(v_falta, 'referral_min_first_order_cents'::text); end if;
  if v_ref_cents is null or v_ref_cents < 0 then v_falta := array_append(v_falta, 'referral_referrer_reward_cents'::text); end if;
  if v_inv_cents is null or v_inv_cents < 0 then v_falta := array_append(v_falta, 'referral_invited_reward_cents'::text); end if;
  if v_x100 is null or v_x100 <= 0 then v_falta := array_append(v_falta, 'token_value_cents_x100'::text); end if;
  if v_teto_premio is null or v_teto_premio <= 0 then v_falta := array_append(v_falta, 'referral_teto_tokens_por_premio'::text); end if;
  if v_max_mes is null or v_max_mes <= 0 then v_falta := array_append(v_falta, 'referral_max_pagos_mes_por_pessoa'::text); end if;
  if v_teto_global is null or v_teto_global < 0 then v_falta := array_append(v_falta, 'referral_teto_global_mes_cents'::text); end if;
  if v_revisao is null or v_revisao < 0 then v_falta := array_append(v_falta, 'referral_revisao_acima_de'::text); end if;
  if v_metros is null or v_metros < 0 then v_falta := array_append(v_falta, 'referral_mesma_morada_metros'::text); end if;

  if array_length(v_falta, 1) is null then
    -- tokens = cêntimos × 100 ÷ token_value_cents_x100 (50 → cêntimos × 2),
    -- arredondado para baixo e nunca acima do teto de segurança.
    v_ref_tokens := least(v_ref_cents::bigint * 100 / v_x100, v_teto_premio)::integer;
    v_inv_tokens := least(v_inv_cents::bigint * 100 / v_x100, v_teto_premio)::integer;
  end if;

  return jsonb_build_object(
    'ok', array_length(v_falta, 1) is null,
    'falta', to_jsonb(v_falta),
    'ativo', coalesce(v_ativo, false),
    'minimo_cents', v_min,
    'validade_dias', v_dias,
    'x100', v_x100,
    'premio_convida_tokens', v_ref_tokens,
    'premio_amigo_tokens', v_inv_tokens,
    'premio_convida_cents', case when v_ref_tokens is not null then (v_ref_tokens::bigint * v_x100 / 100)::integer end,
    'premio_amigo_cents', case when v_inv_tokens is not null then (v_inv_tokens::bigint * v_x100 / 100)::integer end,
    'max_mes_por_pessoa', v_max_mes,
    'teto_global_mes_cents', v_teto_global,
    'revisao_acima_de', v_revisao,
    'mesma_morada_metros', v_metros);
end;
$fn$;

-- Antifraude (06/12/2026): duas moradas de entrega são "o mesmo sítio"? Pelas
-- coordenadas (a menos de p_metros, conta plana: chega para 50 m) ou, sem
-- coordenadas, pelo texto da morada normalizado (minúsculas, sem pontuação nem
-- espaços repetidos; só textos com 8 letras ou mais). Sem dados, não é.
create or replace function public._convite_mesmo_sitio(
  p_lat1 numeric, p_lng1 numeric, p_mor1 text,
  p_lat2 numeric, p_lng2 numeric, p_mor2 text, p_metros integer)
returns boolean
language sql immutable
set search_path to 'public'
as $fn$
  select case
    when coalesce(p_metros, 0) <= 0 then false
    when p_lat1 is not null and p_lng1 is not null and p_lat2 is not null and p_lng2 is not null then
      111320.0 * sqrt(power((p_lat1 - p_lat2)::float8, 2)
                      + power(((p_lng1 - p_lng2)::float8) * cos(radians(((p_lat1 + p_lat2) / 2)::float8)), 2))
        <= p_metros
    else coalesce(
      length(regexp_replace(lower(coalesce(p_mor1, '')), '[^a-z0-9à-ÿ]+', '', 'g')) >= 8
      and regexp_replace(lower(coalesce(p_mor1, '')), '[^a-z0-9à-ÿ]+', '', 'g')
        = regexp_replace(lower(coalesce(p_mor2, '')), '[^a-z0-9à-ÿ]+', '', 'g'), false)
  end
$fn$;

create or replace function public._convite_registar_aparelho(p_user uuid, p_aparelho_hash text)
returns void
language plpgsql security definer
set search_path to 'public'
as $fn$
begin
  if p_user is null or p_aparelho_hash is null then return; end if;
  -- no máximo 10 aparelhos guardados por conta
  if (select count(*) from public.referral_aparelhos a where a.user_id = p_user) >= 10 then return; end if;
  insert into public.referral_aparelhos (aparelho_hash, user_id)
  values (p_aparelho_hash, p_user)
  on conflict (aparelho_hash, user_id) do nothing;
end;
$fn$;

-- Escreve o desfecho de uma avaliação que NÃO pagou.
create or replace function public._convite_marcar(p_invite uuid, p_estado text, p_motivo text, p_pedido text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
begin
  update public.referral_invites
     set premio_estado = p_estado,
         premio_motivo = p_motivo,
         premio_pedido_id = coalesce(p_pedido, premio_pedido_id),
         premio_avaliado_at = now(),
         -- "não conta" é definitivo: o convite sai de 'signed_up' para o
         -- estado 'expired' que as apps antigas já conhecem.
         status = case when p_estado = 'nao_conta' then 'expired' else status end
   where id = p_invite;
  return jsonb_build_object('estado', p_estado, 'motivo', p_motivo);
end;
$fn$;

-- ════════════════════════════════════════════════════════════════════════════
-- D. A única função que paga o prémio de um convite
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public._convite_avaliar(p_invite_id uuid, p_order_id text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_inv         public.referral_invites;
  v_af          public.referral_antifraude;
  v_ord         record;
  v_pedido      text;
  v_val         jsonb;
  v_total_cents integer;
  v_tel         text;
  v_tel_hash    text;
  v_mes_ini     timestamptz;
  v_pagos_mes   integer;
  v_gasto_mes   bigint;
  v_x100        integer;
  v_ref_tokens  integer;
  v_inv_tokens  integer;
  v_pago_ref    integer := 0;
  v_pago_inv    integer := 0;
begin
  -- Tranca o convite: dois pedidos do mesmo convidado entregues ao mesmo tempo
  -- avaliam um de cada vez.
  select * into v_inv from public.referral_invites where id = p_invite_id for update;
  if not found then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'convite_inexistente');
  end if;
  if v_inv.reward_paid_at is not null or v_inv.status <> 'signed_up'
     or v_inv.premio_estado in ('pago', 'nao_conta') or v_inv.invited_user_id is null then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'ja_tratado');
  end if;
  if coalesce(v_inv.premio_estado, '') not in ('a_espera', 'revisao') and v_inv.expires_at <= now() then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'convite_expirado');
  end if;

  -- O pedido: o que o gatilho entrega, ou (reavaliação pelo admin) o que ficou
  -- guardado quando o convite passou a "à espera".
  v_pedido := coalesce(p_order_id, case when v_inv.premio_estado in ('a_espera', 'revisao') then v_inv.premio_pedido_id end);
  if v_pedido is null then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'sem_pedido');
  end if;
  select o.id, o.user_id, o.status, o.is_test_order, o.payment_status, o.refund_status,
         o.refunded_at, o.cancelled_at, o.customer_total, o.final_total, o.total,
         o.dropoff_lat, o.dropoff_lng, o.dropoff_address
    into v_ord
    from public.orders o where o.id = v_pedido;
  if not found then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'pedido_inexistente');
  end if;
  if v_ord.user_id is distinct from v_inv.invited_user_id then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'pedido_de_outra_pessoa');
  end if;
  if v_ord.status is distinct from 'delivered' then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'pedido_nao_entregue');
  end if;
  if coalesce(v_ord.is_test_order, false) then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'pedido_de_teste');
  end if;
  if v_ord.payment_status is distinct from 'paid' then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'pedido_nao_pago');
  end if;
  if v_ord.refund_status is not null or v_ord.refunded_at is not null or v_ord.cancelled_at is not null then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'pedido_reembolsado_ou_cancelado');
  end if;

  v_val := public._convite_valores();
  if (v_val ->> 'ok')::boolean is not true then
    return public._convite_marcar(v_inv.id, 'a_espera', 'definicao_em_falta', v_ord.id);
  end if;
  v_x100       := (v_val ->> 'x100')::integer;
  v_ref_tokens := (v_val ->> 'premio_convida_tokens')::integer;
  v_inv_tokens := (v_val ->> 'premio_amigo_tokens')::integer;

  -- o mesmo total que a função antiga usava
  v_total_cents := coalesce(
    round(coalesce(v_ord.customer_total, v_ord.final_total, v_ord.total, 0)::numeric * 100), 0);
  if v_total_cents < (v_val ->> 'minimo_cents')::integer then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'abaixo_do_minimo');
  end if;

  -- ── antifraude: o que NÃO CONTA ───────────────────────────────────────────
  if v_inv.referrer_user_id = v_inv.invited_user_id then
    return public._convite_marcar(v_inv.id, 'nao_conta', 'proprio_convite', v_ord.id);
  end if;
  -- Conta de demonstração ou de teste (a mesma regra do check-in diário:
  -- is_demo_user) nunca recebe prémio nem faz ninguém receber.
  if public.is_demo_user(v_inv.referrer_user_id) or public.is_demo_user(v_inv.invited_user_id) then
    return public._convite_marcar(v_inv.id, 'nao_conta', 'conta_demo', v_ord.id);
  end if;

  insert into public.referral_antifraude (invite_id) values (v_inv.id)
  on conflict (invite_id) do nothing;
  select * into v_af from public.referral_antifraude where invite_id = v_inv.id for update;

  select public._convite_tel_norm(u.phone) into v_tel from public.users u where u.id = v_inv.invited_user_id;
  if v_tel is null then
    return public._convite_marcar(v_inv.id, 'a_espera', 'sem_telemovel', v_ord.id);
  end if;
  v_tel_hash := public._convite_hash('tel:' || v_tel);

  if exists (select 1 from public.users u
              where u.id = v_inv.referrer_user_id and public._convite_tel_norm(u.phone) = v_tel) then
    return public._convite_marcar(v_inv.id, 'nao_conta', 'mesmo_telemovel', v_ord.id);
  end if;
  if exists (select 1 from public.users u
              where u.id <> v_inv.invited_user_id and public._convite_tel_norm(u.phone) = v_tel)
     or exists (select 1 from public.referral_antifraude a
                 where a.contou and a.telemovel_hash = v_tel_hash and a.invite_id <> v_inv.id) then
    return public._convite_marcar(v_inv.id, 'nao_conta', 'telemovel_repetido', v_ord.id);
  end if;

  if v_af.aparelho_hash is not null and (
       exists (select 1 from public.referral_aparelhos d
                where d.aparelho_hash = v_af.aparelho_hash and d.user_id <> v_inv.invited_user_id)
       or exists (select 1 from public.referral_antifraude a
                   where a.contou and a.aparelho_hash = v_af.aparelho_hash and a.invite_id <> v_inv.id)) then
    return public._convite_marcar(v_inv.id, 'nao_conta', 'mesmo_aparelho', v_ord.id);
  end if;

  -- A mesma morada de entrega (06/12/2026): o pedido do amigo vai para onde
  -- quem convidou já recebeu pedidos, ou para onde outro amigo que já contou
  -- recebeu o pedido do prémio.
  if exists (select 1 from public.orders o
              where o.user_id = v_inv.referrer_user_id and o.status = 'delivered'
                and public._convite_mesmo_sitio(v_ord.dropoff_lat, v_ord.dropoff_lng, v_ord.dropoff_address,
                                                o.dropoff_lat, o.dropoff_lng, o.dropoff_address,
                                                (v_val ->> 'mesma_morada_metros')::integer)) then
    return public._convite_marcar(v_inv.id, 'nao_conta', 'mesma_morada', v_ord.id);
  end if;
  if exists (select 1 from public.referral_invites i
               join public.orders o on o.id = i.premio_pedido_id
              where i.id <> v_inv.id and i.premio_estado = 'pago'
                and public._convite_mesmo_sitio(v_ord.dropoff_lat, v_ord.dropoff_lng, v_ord.dropoff_address,
                                                o.dropoff_lat, o.dropoff_lng, o.dropoff_address,
                                                (v_val ->> 'mesma_morada_metros')::integer)) then
    return public._convite_marcar(v_inv.id, 'nao_conta', 'morada_repetida', v_ord.id);
  end if;

  -- ── tetos: o que fica À ESPERA ────────────────────────────────────────────
  -- Tranca a linha de quem convida: dois convidados dele entregues ao mesmo
  -- tempo contam um de cada vez para o teto do mês.
  perform 1 from public.referral_codes c where c.user_id = v_inv.referrer_user_id for update;
  v_mes_ini := date_trunc('month', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon';

  select count(*) into v_pagos_mes
    from public.referral_invites i
   where i.referrer_user_id = v_inv.referrer_user_id and i.reward_paid_at >= v_mes_ini;
  if v_pagos_mes >= (v_val ->> 'max_mes_por_pessoa')::integer then
    return public._convite_marcar(v_inv.id, 'a_espera', 'teto_mensal_pessoa', v_ord.id);
  end if;

  if (v_val ->> 'teto_global_mes_cents')::integer > 0 then
    -- um prémio de cada vez em todo o programa enquanto houver teto global
    perform pg_advisory_xact_lock(hashtext('convite_teto_global'));
    select coalesce(sum((coalesce(i.premio_tokens_referrer, 0) + coalesce(i.premio_tokens_invited, 0))::bigint
                        * v_x100 / 100), 0)
      into v_gasto_mes
      from public.referral_invites i
     where i.reward_paid_at >= v_mes_ini;
    if v_gasto_mes + ((v_ref_tokens + v_inv_tokens)::bigint * v_x100 / 100)
         > (v_val ->> 'teto_global_mes_cents')::integer then
      return public._convite_marcar(v_inv.id, 'a_espera', 'teto_global', v_ord.id);
    end if;
  end if;

  -- ── revisão (06/12/2026): a partir de N convites pagos à mesma pessoa,
  -- cada convite novo dela só é pago depois de o admin o aprovar no painel
  -- (admin_convite_aprovar). Passou por todas as regras e tetos acima.
  if (v_val ->> 'revisao_acima_de')::integer > 0
     and v_inv.premio_aprovado_at is null
     and (select count(*) from public.referral_invites i
           where i.referrer_user_id = v_inv.referrer_user_id and i.premio_estado = 'pago')
         >= (v_val ->> 'revisao_acima_de')::integer then
    return public._convite_marcar(v_inv.id, 'revisao', 'acima_de_n_convites', v_ord.id);
  end if;

  -- ── paga, pela função oficial, com a chave única por convite ──────────────
  if v_ref_tokens > 0 then
    if public.add_tokens(v_inv.referrer_user_id, 'client', v_ref_tokens, 'referral-ref-' || v_inv.id::text) is not null then
      v_pago_ref := v_ref_tokens;
    end if;
  end if;
  if v_inv_tokens > 0 then
    if public.add_tokens(v_inv.invited_user_id, 'client', v_inv_tokens, 'referral-inv-' || v_inv.id::text) is not null then
      v_pago_inv := v_inv_tokens;
    end if;
  end if;

  update public.referral_invites
     set status = 'first_order_done', first_order_at = now(), reward_paid_at = now(),
         premio_estado = 'pago', premio_motivo = null, premio_pedido_id = v_ord.id,
         premio_tokens_referrer = v_pago_ref, premio_tokens_invited = v_pago_inv,
         premio_avaliado_at = now()
   where id = v_inv.id;

  update public.referral_antifraude
     set contou = true, telemovel_hash = v_tel_hash
   where invite_id = v_inv.id;

  update public.referral_codes
     set invites_completed = invites_completed + 1,
         total_earned_cents = total_earned_cents + (v_pago_ref::bigint * v_x100 / 100)::integer
   where user_id = v_inv.referrer_user_id;

  return jsonb_build_object('estado', 'pago', 'tokens_convida', v_pago_ref, 'tokens_amigo', v_pago_inv);
end;
$fn$;

-- ════════════════════════════════════════════════════════════════════════════
-- E. O gatilho da entrega (a função inteira, com o corpo novo)
-- ════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.fn_referral_reward_on_first_delivery()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_invite public.referral_invites;
  v_erro TEXT;
  v_estado TEXT;
BEGIN
  IF NEW.status <> 'delivered' OR OLD.status = 'delivered' THEN RETURN NEW; END IF;
  IF NEW.user_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_invite FROM public.referral_invites
  WHERE invited_user_id = NEW.user_id AND status = 'signed_up'
    AND (expires_at > now() OR premio_estado IN ('a_espera', 'revisao')) LIMIT 1;
  IF v_invite.id IS NULL THEN RETURN NEW; END IF;

  -- Regras, tetos e pagamento (pela add_tokens) vivem em _convite_avaliar.
  PERFORM public._convite_avaliar(v_invite.id, NEW.id);

  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- O prémio nunca faz falhar a entrega: tudo o que esta função fez é desfeito
  -- (nenhum crédito fica a meio) e o erro fica guardado para o admin.
  GET STACKED DIAGNOSTICS v_erro = MESSAGE_TEXT, v_estado = RETURNED_SQLSTATE;
  BEGIN
    INSERT INTO public.order_lifecycle_errors (order_id, component, error_message, context)
    VALUES (NEW.id, 'referral_reward', v_erro,
            jsonb_build_object('sqlstate', v_estado, 'invited_user_id', NEW.user_id));
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'fn_referral_reward falhou (%) e o registo do erro tambem falhou (%)', v_erro, SQLERRM;
  END;
  RETURN NEW;
END;
$function$;

-- ════════════════════════════════════════════════════════════════════════════
-- F. O registo com código (a função inteira; mudam duas coisas, ver cabeçalho)
-- ════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.client_register_with_referral(p_referral_code text)
 RETURNS referral_invites
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user UUID := auth.uid();
  v_referrer_id UUID;
  v_invite public.referral_invites;
  v_expires_days INT;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
  IF p_referral_code IS NULL OR length(trim(p_referral_code)) = 0 THEN RAISE EXCEPTION 'code_required'; END IF;
  SELECT user_id INTO v_referrer_id FROM public.referral_codes WHERE code = trim(p_referral_code);
  IF v_referrer_id IS NULL THEN RAISE EXCEPTION 'invalid_referral_code'; END IF;
  IF v_referrer_id = v_user THEN RAISE EXCEPTION 'cannot_self_refer'; END IF;
  IF EXISTS (SELECT 1 FROM public.referral_invites
             WHERE invited_user_id = v_user AND (status <> 'expired' OR premio_estado = 'nao_conta')) THEN
    RAISE EXCEPTION 'already_referred';
  END IF;
  -- Quem já tem um pedido entregue não é cliente novo.
  IF EXISTS (SELECT 1 FROM public.orders o
             WHERE o.user_id = v_user AND o.status = 'delivered'
               AND COALESCE(o.is_test_order, false) = false) THEN
    RAISE EXCEPTION 'conta_antiga';
  END IF;
  SELECT COALESCE((public.get_setting('referral_invite_expires_days'))::int, 30) INTO v_expires_days;
  INSERT INTO public.referral_invites
    (referrer_user_id, invited_user_id, status, signed_up_at, expires_at)
  VALUES (v_referrer_id, v_user, 'signed_up', now(), now() + (v_expires_days || ' days')::interval)
  RETURNING * INTO v_invite;
  UPDATE public.referral_codes SET invites_sent = invites_sent + 1
  WHERE user_id = v_referrer_id;
  RETURN v_invite;
END;
$function$;

-- ════════════════════════════════════════════════════════════════════════════
-- G. Funções para as apps, a página pública e o painel
-- ════════════════════════════════════════════════════════════════════════════

-- O que os ecrãs dizem (prémio, mínimo, validade): lido do servidor, os mesmos
-- números que _convite_avaliar usa. Aberta a anon: o ecrã de criar conta
-- mostra-a ANTES do login.
create or replace function public.convite_regras()
returns jsonb
language sql stable security definer
set search_path to 'public'
as $fn$
  select jsonb_build_object(
           'ativo', v -> 'ativo',
           'premio_convida_tokens', v -> 'premio_convida_tokens',
           'premio_amigo_tokens', v -> 'premio_amigo_tokens',
           'premio_convida_cents', v -> 'premio_convida_cents',
           'premio_amigo_cents', v -> 'premio_amigo_cents',
           'minimo_cents', v -> 'minimo_cents',
           'validade_dias', v -> 'validade_dias',
           'max_mes_por_pessoa', v -> 'max_mes_por_pessoa')
    from (select public._convite_valores() as v) a
$fn$;

-- Página pública boraguarda.com/c/<código>: diz se o código existe, devolve o
-- primeiro nome de quem convidou e o prémio, e conta o clique. Não guarda IP,
-- agente do navegador nem a hora: só código, plataforma e o dia (Lisboa).
-- Aberta a anon: é uma página pública, antes de haver conta.
create or replace function public.convite_abrir_link(p_codigo text, p_plataforma text default 'outro')
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_val     jsonb := public._convite_valores();
  v_codigo  text := public._convite_codigo_norm(p_codigo);
  v_plat    text := case when lower(coalesce(p_plataforma, '')) in ('android', 'ios') then lower(p_plataforma) else 'outro' end;
  v_dono    uuid;
  v_nome    text;
  v_dia     timestamptz := date_trunc('day', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon';
  v_max     integer := public._convite_cfg_int('referral_cliques_max_dia_por_codigo');
begin
  if (v_val ->> 'ativo')::boolean is not true then
    return jsonb_build_object('ativo', false, 'valido', false);
  end if;
  if v_codigo is null then
    return jsonb_build_object('ativo', true, 'valido', false);
  end if;
  select c.user_id into v_dono from public.referral_codes c where upper(c.code) = v_codigo limit 1;
  if v_dono is null then
    return jsonb_build_object('ativo', true, 'valido', false);
  end if;

  if v_max is not null and v_max > 0
     and (select count(*) from public.link_clicks k
           where k.origin = 'convite' and k.page = '/c/' || v_codigo and k.created_at >= v_dia) < v_max then
    insert into public.link_clicks (origin, page, platform, created_at)
    values ('convite', '/c/' || v_codigo, v_plat, v_dia);
  end if;

  select nullif(left(split_part(trim(coalesce(u.name, '')), ' ', 1), 24), '') into v_nome
    from public.users u where u.id = v_dono;

  return jsonb_build_object(
    'ativo', true, 'valido', true, 'codigo', v_codigo, 'primeiro_nome', v_nome,
    'premio_amigo_tokens', v_val -> 'premio_amigo_tokens',
    'premio_amigo_cents', v_val -> 'premio_amigo_cents',
    'minimo_cents', v_val -> 'minimo_cents');
end;
$fn$;

-- Registo pelo link (ou pelo código escrito) na app nova. Reutiliza a função
-- oficial client_register_with_referral e guarda a origem e a impressão do
-- aparelho. Nunca lança por recusa de negócio: devolve o motivo para a app o
-- dizer com simpatia.
create or replace function public.convite_aplicar(p_codigo text, p_aparelho text default null, p_origem text default 'codigo')
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_user    uuid := auth.uid();
  v_codigo  text := public._convite_codigo_norm(p_codigo);
  v_origem  text := case when p_origem in ('codigo', 'link_android', 'link_web', 'link_ios') then p_origem else 'codigo' end;
  v_hash    text := public._convite_aparelho_hash(p_aparelho);
  v_code    text;
  v_invite  public.referral_invites;
  v_msg     text;
begin
  if v_user is null then raise exception 'unauthorized' using errcode = '42501'; end if;
  if (public._convite_valores() ->> 'ativo')::boolean is not true then
    return jsonb_build_object('ok', false, 'motivo', 'desligado');
  end if;
  if v_codigo is null then
    return jsonb_build_object('ok', false, 'motivo', 'codigo_invalido');
  end if;
  select c.code into v_code from public.referral_codes c where upper(c.code) = v_codigo limit 1;
  if v_code is null then
    return jsonb_build_object('ok', false, 'motivo', 'codigo_invalido');
  end if;

  begin
    v_invite := public.client_register_with_referral(v_code);
  exception
    when unique_violation then
      return jsonb_build_object('ok', false, 'motivo', 'ja_tem_convite');
    when others then
      get stacked diagnostics v_msg = message_text;
      if v_msg = 'cannot_self_refer' then return jsonb_build_object('ok', false, 'motivo', 'proprio_codigo'); end if;
      if v_msg = 'already_referred' then return jsonb_build_object('ok', false, 'motivo', 'ja_tem_convite'); end if;
      if v_msg = 'conta_antiga' then return jsonb_build_object('ok', false, 'motivo', 'conta_antiga'); end if;
      if v_msg = 'invalid_referral_code' then return jsonb_build_object('ok', false, 'motivo', 'codigo_invalido'); end if;
      raise;
  end;

  insert into public.referral_antifraude (invite_id, origem, aparelho_hash)
  values (v_invite.id, v_origem, v_hash)
  on conflict (invite_id) do nothing;
  perform public._convite_registar_aparelho(v_user, v_hash);

  return jsonb_build_object('ok', true, 'invite_id', v_invite.id);
end;
$fn$;

-- Ecrã "Convidar amigos": o código, o estado e as regras, numa chamada.
create or replace function public.convite_meu_estado(p_aparelho text default null)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_user  uuid := auth.uid();
  v_code  public.referral_codes;
  v_res   jsonb;
begin
  if v_user is null then raise exception 'unauthorized' using errcode = '42501'; end if;
  v_code := public.client_get_or_create_referral_code();
  perform public._convite_registar_aparelho(v_user, public._convite_aparelho_hash(p_aparelho));

  select jsonb_build_object(
           'codigo', v_code.code,
           'amigos_entraram', count(*),
           'primeiros_pedidos', count(*) filter (where i.premio_estado = 'pago' or i.status = 'first_order_done'),
           'a_espera', count(*) filter (where i.premio_estado in ('a_espera', 'revisao')),
           'nao_contaram', count(*) filter (where i.premio_estado = 'nao_conta'),
           'tokens_ganhos', coalesce(sum(i.premio_tokens_referrer), 0))
    into v_res
    from public.referral_invites i
   where i.referrer_user_id = v_user and i.invited_user_id is not null;

  return v_res || jsonb_build_object('regras', public.convite_regras());
end;
$fn$;

-- Painel: o funil do programa, por pessoa, e os convites a precisar de atenção.
create or replace function public.admin_convites_funil(p_dias integer default 30)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_dias    integer := least(greatest(coalesce(p_dias, 30), 1), 3650);
  v_desde   timestamptz := now() - make_interval(days => v_dias);
  v_mes_ini timestamptz := date_trunc('month', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon';
  v_val     jsonb := public._convite_valores();
  v_x100    integer := coalesce((v_val ->> 'x100')::integer, 0);
  v_totais  jsonb;
  v_pessoas jsonb;
  v_atencao jsonb;
  v_retirar jsonb;
begin
  perform public._admin_op_guard();

  select jsonb_build_object(
           'cliques', (select count(*) from public.link_clicks k where k.origin = 'convite' and k.created_at >= v_desde),
           'contas_criadas', count(*) filter (where i.invited_user_id is not null),
           'primeiros_pedidos', count(*) filter (where i.premio_pedido_id is not null or i.first_order_at is not null),
           'pagos', count(*) filter (where i.premio_estado = 'pago'),
           'a_espera', count(*) filter (where i.premio_estado = 'a_espera'),
           'nao_contam', count(*) filter (where i.premio_estado = 'nao_conta'),
           'em_revisao', count(*) filter (where i.premio_estado = 'revisao'),
           'retirados', count(*) filter (where i.premio_retirado_at is not null),
           'tokens_pagos', coalesce(sum(coalesce(i.premio_tokens_referrer, 0) + coalesce(i.premio_tokens_invited, 0)), 0),
           'cents_pagos', coalesce(sum((coalesce(i.premio_tokens_referrer, 0) + coalesce(i.premio_tokens_invited, 0))::bigint * v_x100 / 100), 0))
    into v_totais
    from public.referral_invites i
   where i.created_at >= v_desde;

  select coalesce(jsonb_agg(p order by (p ->> 'contas_criadas')::int desc, (p ->> 'cliques')::int desc), '[]'::jsonb)
    into v_pessoas
    from (
      select jsonb_build_object(
               'user_id', c.user_id, 'codigo', c.code, 'nome', u.name,
               'cliques', (select count(*) from public.link_clicks k
                            where k.origin = 'convite' and k.page = '/c/' || upper(c.code) and k.created_at >= v_desde),
               'contas_criadas', count(i.id) filter (where i.invited_user_id is not null),
               'primeiros_pedidos', count(i.id) filter (where i.premio_pedido_id is not null or i.first_order_at is not null),
               'pagos', count(i.id) filter (where i.premio_estado = 'pago'),
               'a_espera', count(i.id) filter (where i.premio_estado = 'a_espera'),
               'nao_contam', count(i.id) filter (where i.premio_estado = 'nao_conta'),
               'tokens_pagos', coalesce(sum(coalesce(i.premio_tokens_referrer, 0) + coalesce(i.premio_tokens_invited, 0)), 0)) as p
        from public.referral_codes c
        left join public.users u on u.id = c.user_id
        left join public.referral_invites i on i.referrer_user_id = c.user_id and i.created_at >= v_desde
       group by c.user_id, c.code, u.name
       order by count(i.id) desc
       limit 200
    ) t;

  select coalesce(jsonb_agg(a order by (a ->> 'avaliado_em') desc), '[]'::jsonb)
    into v_atencao
    from (
      select jsonb_build_object(
               'invite_id', i.id, 'estado', i.premio_estado, 'motivo', i.premio_motivo,
               'pedido_id', i.premio_pedido_id, 'avaliado_em', i.premio_avaliado_at,
               'codigo', c.code, 'quem_convidou', ru.name, 'convidado', iu.name,
               'origem', f.origem) as a
        from public.referral_invites i
        left join public.referral_codes c on c.user_id = i.referrer_user_id
        left join public.users ru on ru.id = i.referrer_user_id
        left join public.users iu on iu.id = i.invited_user_id
        left join public.referral_antifraude f on f.invite_id = i.id
       where i.premio_estado in ('a_espera', 'nao_conta', 'revisao')
       order by i.premio_avaliado_at desc nulls last
       limit 100
    ) t;

  -- Prémios pagos cujo pedido foi depois reembolsado, cancelado ou deixou de
  -- estar entregue: o admin retira-os com "Retirar prémio"
  -- (admin_convite_retirar_premio, pela função oficial admin_revoke_token_grant).
  -- Sem selo definitivo (3.a ronda do revisor, 06/12/2026): um convite já
  -- retirado VOLTA à lista se a família do prémio tiver linhas por usar novas
  -- (ex.: devolução de um pedido cancelado depois) ou gastos em pedidos ainda
  -- por fechar ("devolução possível"). Cada linha traz as contas do prémio.
  select coalesce(jsonb_agg(a order by (a ->> 'avaliado_em') desc), '[]'::jsonb)
    into v_retirar
    from (
      select jsonb_build_object(
               'invite_id', i.id, 'pedido_id', i.premio_pedido_id, 'avaliado_em', i.premio_avaliado_at,
               'pedido_estado', o.status, 'reembolso', o.refund_status,
               'codigo', c.code, 'quem_convidou', ru.name, 'convidado', iu.name,
               'tokens_convida', i.premio_tokens_referrer, 'tokens_amigo', i.premio_tokens_invited,
               'retirado_em', i.premio_retirado_at) || k.contas as a
        from public.referral_invites i
        left join public.orders o on o.id = i.premio_pedido_id
        left join public.referral_codes c on c.user_id = i.referrer_user_id
        left join public.users ru on ru.id = i.referrer_user_id
        left join public.users iu on iu.id = i.invited_user_id
        cross join lateral (select public._convite_premio_contas(i.id) as contas) k
       where i.premio_estado = 'pago' and i.premio_pedido_id is not null
         and (o.id is null or o.status is distinct from 'delivered'
              or o.refund_status is not null or o.refunded_at is not null or o.cancelled_at is not null)
         and (i.premio_retirado_at is null
              or (k.contas ->> 'tokens_por_usar')::int > 0
              or (k.contas ->> 'tokens_devolucao_possivel')::int > 0)
       order by i.premio_avaliado_at desc nulls last
       limit 100
    ) t;

  return jsonb_build_object(
    'dias', v_dias,
    'totais', v_totais,
    'mes', jsonb_build_object(
      'pagos', (select count(*) from public.referral_invites i where i.reward_paid_at >= v_mes_ini),
      'cents_pagos', (select coalesce(sum((coalesce(i.premio_tokens_referrer, 0) + coalesce(i.premio_tokens_invited, 0))::bigint * v_x100 / 100), 0)
                        from public.referral_invites i where i.reward_paid_at >= v_mes_ini)),
    'valores', v_val,
    'por_pessoa', v_pessoas,
    'atencao', v_atencao,
    'a_retirar', v_retirar);
end;
$fn$;

-- Painel: voltar a avaliar um convite que ficou À ESPERA (teto, telemóvel em
-- falta, definição em falta). Passa pelas MESMAS regras e tetos; só paga se
-- agora couber.
create or replace function public.admin_convite_reavaliar(p_invite_id uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_res jsonb;
begin
  perform public._admin_op_guard();
  if p_invite_id is null then raise exception 'convite_obrigatorio'; end if;
  v_res := public._convite_avaliar(p_invite_id, null);
  perform public.log_admin_action('convite_reavaliar'::text, 'referral_invite'::text, p_invite_id::text, v_res);
  return v_res;
end;
$fn$;

-- Painel (06/12/2026): aprovar um convite EM REVISÃO (acima de N convites pagos
-- à mesma pessoa). Fica escrito quem aprovou e quando; depois passa pelas
-- MESMAS regras e tetos de _convite_avaliar: a aprovação só tira a revisão,
-- nunca fura um teto nem o antifraude.
create or replace function public.admin_convite_aprovar(p_invite_id uuid, p_motivo text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_res   jsonb;
begin
  perform public._admin_op_guard();
  if p_invite_id is null then raise exception 'convite_obrigatorio'; end if;
  if p_motivo is null or length(trim(p_motivo)) < 3 then raise exception 'motivo_obrigatorio'; end if;
  update public.referral_invites
     set premio_aprovado_at = now()
   where id = p_invite_id and premio_estado = 'revisao';
  if not found then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'nao_esta_em_revisao');
  end if;
  v_res := public._convite_avaliar(p_invite_id, null);
  perform public.log_admin_action('convite_aprovar'::text, 'referral_invite'::text, p_invite_id::text,
                                  v_res || jsonb_build_object('motivo_admin', trim(p_motivo)));
  return v_res;
end;
$fn$;

-- Painel (06/12/2026): retirar o prémio de um convite pago (o pedido do amigo
-- foi reembolsado ou cancelado depois, ou o admin viu fraude). O convite
-- continua "pago" (ninguém volta a ser pago por ele).
--
-- 3.a ronda do revisor de dinheiro (06/12/2026): PREFERE NÃO RETIRAR A RETIRAR
-- MAL. Em produção, gastar PARTE de um crédito marca a linha INTEIRA is_used e
-- cria uma linha NOVA com o resto (o "troco"), sem source_order_id; e
-- devolver_tokens_do_pedido devolve numa linha nova. O prémio segue-se pela
-- "família" de cada crédito 'referral-ref-<convite>' e 'referral-inv-<convite>',
-- mas SÓ por ligação CERTA, escrita em pedido_tokens_gastos:
--   * troco: a linha mãe tem registo em pedido_tokens_gastos (gasto pelo
--     servidor, consumir_tokens_do_pedido); o troco é a ÚNICA linha da mesma
--     pessoa, papel e validade, sem source_order_id, nascida no instante do
--     gasto e que vale exatamente amount - o que lá foi gasto. Havendo duas
--     candidatas iguais, nenhuma é ligada;
--   * devolução: a linha devolvido_token_id dos gastos da linha mãe.
-- Uma linha da família gasta SEM registo (consume_tokens da app antiga) não se
-- segue: o troco dela pode ser de outra linha nascida no mesmo instante (os
-- tokens do pedido entregue e o prémio nascem no mesmo UPDATE, com a mesma
-- validade). Esses tokens contam como POR REVER À MÃO (número e lista para o
-- painel), nunca como gastos nem como retirados, e nada deles sai sozinho.
-- Sem selo definitivo: cada chamada retira só as linhas da família ainda por
-- usar e dentro da validade (idempotente) e pode repetir-se quando uma
-- devolução posterior criar uma linha nova da família. O funil volta a pôr o
-- convite na lista "a retirar" enquanto houver linhas por usar ou gastos em
-- pedidos ainda por fechar ("devolução possível").
-- Tudo sai pela função OFICIAL admin_revoke_token_grant; nada se escreve à mão
-- em bora_tokens e não há gatilho novo nela (zona protegida).

-- As linhas da família do prémio de um convite, cada uma com a conta dela:
-- prémio = por_usar + expirado + retirado + gasto + gasto_aberto + por_rever
create or replace function public._convite_premio_linhas(p_invite_id uuid)
returns table (token_id uuid, user_id uuid, amount integer, criado_em timestamptz, usado_em timestamptz,
               por_usar integer, expirado integer, retirado integer, gasto integer,
               gasto_aberto integer, por_rever integer)
language sql stable security definer
set search_path to 'public'
as $fn$
  with recursive familia(id) as (
    select r.id
      from public.bora_tokens r
     where r.role = 'client'
       and r.source_order_id in ('referral-ref-' || p_invite_id::text, 'referral-inv-' || p_invite_id::text)
    union
    select x.id
      from familia a
      join public.bora_tokens m on m.id = a.id
      cross join lateral (
        -- troco certo: só de uma mãe com registo do gasto, e só se for único
        select c.id
          from public.bora_tokens c
         where coalesce(m.is_used, false) and m.used_at is not null
           and exists (select 1 from public.pedido_tokens_gastos g0 where g0.token_id = m.id)
           and c.user_id = m.user_id and c.role = m.role and c.expires_at = m.expires_at
           and c.source_order_id is null and c.created_at = m.used_at and c.id <> m.id
           and c.amount = m.amount - (select sum(g1.quantidade)::integer from public.pedido_tokens_gastos g1
                                       where g1.token_id = m.id)
           and (select count(*) from public.bora_tokens c2
                 where c2.user_id = m.user_id and c2.role = m.role and c2.expires_at = m.expires_at
                   and c2.source_order_id is null and c2.created_at = m.used_at and c2.id <> m.id
                   and c2.amount = c.amount) = 1
        union all
        -- devolução de um pedido que gastou a mãe
        select g2.devolvido_token_id
          from public.pedido_tokens_gastos g2
         where g2.token_id = m.id and g2.devolvido_token_id is not null
      ) x
  ),
  l as (
    select t.id, t.user_id, t.amount, t.created_at, t.used_at, t.expires_at,
           coalesce(t.is_used, false) as usado,
           exists (select 1 from public.admin_audit_log a
                    where a.action = 'tokens_revoke' and a.entity_id = t.user_id
                      and a.details ->> 'token_id' = t.id::text) as revogado,
           (select sum(g.quantidade)::integer from public.pedido_tokens_gastos g where g.token_id = t.id) as q
      from public.bora_tokens t
     where t.id in (select f.id from familia f)
  )
  select l.id, l.user_id, l.amount, l.created_at, l.used_at,
         -- por usar e dentro da validade: é o que se retira
         case when not l.usado and l.expires_at > now() then l.amount else 0 end,
         -- passou a validade (por usar, ou devolução que já chegou expirada)
         case when not l.usado and l.expires_at <= now() then l.amount else 0 end
           + coalesce((select sum(g.quantidade)::integer from public.pedido_tokens_gastos g
                        where g.token_id = l.id and g.devolucao_resultado = 'expirado'), 0),
         -- retirado pela função oficial (auditoria 'tokens_revoke' desta linha)
         case when l.usado and l.revogado and l.q is null then l.amount else 0 end,
         -- gasto com registo num pedido já fechado (entregue ou cancelado)
         coalesce((select sum(g.quantidade)::integer
                     from public.pedido_tokens_gastos g
                     left join public.orders o on o.id = g.order_id
                    where g.token_id = l.id and g.devolvido_em is null
                      and (o.status in ('delivered', 'cancelled') or o.cancelled_at is not null)), 0),
         -- gasto com registo num pedido ainda por fechar (devolução possível)
         coalesce((select sum(g.quantidade)::integer
                     from public.pedido_tokens_gastos g
                     left join public.orders o on o.id = g.order_id
                    where g.token_id = l.id and g.devolvido_em is null
                      and not coalesce(o.status in ('delivered', 'cancelled') or o.cancelled_at is not null, false)), 0),
         -- por rever à mão: gasto sem registo (app antiga), ou troco sem ligação certa
         case
           when l.usado and not l.revogado and l.q is null then l.amount
           when l.usado and l.q is not null and l.amount - l.q > 0
                and not exists (select 1 from public.bora_tokens c
                                 where c.id in (select f.id from familia f)
                                   and c.user_id = l.user_id and c.source_order_id is null
                                   and c.created_at = l.used_at and c.id <> l.id
                                   and c.amount = l.amount - l.q)
             then l.amount - l.q
           else 0
         end
    from l
   order by l.created_at, l.id;
$fn$;

-- As contas do prémio de um convite (o que o painel mostra).
create or replace function public._convite_premio_contas(p_invite_id uuid)
returns jsonb
language sql stable security definer
set search_path to 'public'
as $fn$
  select jsonb_build_object(
           'tokens_premio', coalesce(sum(l.amount) filter (where t.source_order_id is not null), 0),
           'tokens_por_usar', coalesce(sum(l.por_usar), 0),
           'tokens_retirados', coalesce(sum(l.retirado), 0),
           'tokens_gastos', coalesce(sum(l.gasto + l.gasto_aberto), 0),
           'tokens_devolucao_possivel', coalesce(sum(l.gasto_aberto), 0),
           'tokens_por_rever', coalesce(sum(l.por_rever), 0),
           'tokens_expirados', coalesce(sum(l.expirado), 0),
           'por_rever', coalesce(jsonb_agg(jsonb_build_object(
                                   'token_id', l.token_id, 'user_id', l.user_id, 'tokens', l.por_rever,
                                   'linha_tokens', l.amount, 'usado_em', l.usado_em)
                                 order by l.criado_em, l.token_id)
                               filter (where l.por_rever > 0), '[]'::jsonb))
    from public._convite_premio_linhas(p_invite_id) l
    join public.bora_tokens t on t.id = l.token_id;
$fn$;

create or replace function public.admin_convite_retirar_premio(p_invite_id uuid, p_motivo text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_inv     public.referral_invites;
  v_t       record;
  v_agora   integer := 0;
  v_linhas  integer := 0;
  v_res     jsonb;
begin
  perform public._admin_op_guard();
  if p_invite_id is null then raise exception 'convite_obrigatorio'; end if;
  if p_motivo is null or length(trim(p_motivo)) < 3 then raise exception 'motivo_obrigatorio'; end if;
  select * into v_inv from public.referral_invites where id = p_invite_id for update;
  if not found then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'convite_inexistente');
  end if;
  if v_inv.premio_estado is distinct from 'pago' then
    return jsonb_build_object('estado', 'ignorado', 'motivo', 'nao_foi_pago');
  end if;

  -- tranca as linhas por usar das pessoas que receberam o prémio (as mesmas
  -- que um gasto em curso tranca), para nada se partir a meio da conta
  perform 1
     from public.bora_tokens t
    where t.role = 'client' and coalesce(t.is_used, false) = false
      and t.user_id in (select r.user_id from public.bora_tokens r
                         where r.role = 'client'
                           and r.source_order_id in ('referral-ref-' || v_inv.id::text,
                                                     'referral-inv-' || v_inv.id::text))
    for update of t;

  -- só sai o que está por usar, dentro da validade e ligado ao prémio com certeza
  for v_t in
    select l.token_id, l.por_usar from public._convite_premio_linhas(v_inv.id) l where l.por_usar > 0
  loop
    perform public.admin_revoke_token_grant(v_t.token_id, 'convite ' || v_inv.id::text || ': ' || trim(p_motivo));
    v_agora := v_agora + v_t.por_usar;
    v_linhas := v_linhas + 1;
  end loop;

  v_res := public._convite_premio_contas(v_inv.id) || jsonb_build_object(
             'estado', case when v_linhas > 0 or v_inv.premio_retirado_at is null then 'retirado' else 'nada_a_retirar' end,
             'tokens_retirados_agora', v_agora,
             'linhas_retiradas', v_linhas,
             'motivo', trim(p_motivo));
  if v_linhas = 0 and v_inv.premio_retirado_at is not null then
    return v_res;   -- nada de novo: não se escreve outra retirada
  end if;
  -- o histórico das retiradas (soma em tokens_retirados), não um selo final
  update public.referral_invites
     set premio_retirado_at = now(),
         premio_retirado_detalhe = (v_res - 'por_rever')
           || jsonb_build_object('historico',
                coalesce(premio_retirado_detalhe -> 'historico', '[]'::jsonb)
                || jsonb_build_array(jsonb_build_object('em', now(), 'tokens', v_agora, 'motivo', trim(p_motivo))))
   where id = v_inv.id;
  perform public.log_admin_action('convite_retirar_premio'::text, 'referral_invite'::text, v_inv.id::text, v_res);
  return v_res;
end;
$fn$;

-- ════════════════════════════════════════════════════════════════════════════
-- GRANTS: tudo nasce fechado; abre-se só o que as apps chamam
-- ════════════════════════════════════════════════════════════════════════════
revoke all on function public._convite_cfg_int(text) from public, anon, authenticated;
revoke all on function public._convite_tel_norm(text) from public, anon, authenticated;
revoke all on function public._convite_hash(text) from public, anon, authenticated;
revoke all on function public._convite_codigo_norm(text) from public, anon, authenticated;
revoke all on function public._convite_aparelho_hash(text) from public, anon, authenticated;
revoke all on function public._convite_valores() from public, anon, authenticated;
revoke all on function public._convite_registar_aparelho(uuid, text) from public, anon, authenticated;
revoke all on function public._convite_marcar(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public._convite_mesmo_sitio(numeric, numeric, text, numeric, numeric, text, integer) from public, anon, authenticated;
revoke all on function public._convite_avaliar(uuid, text) from public, anon, authenticated;
revoke all on function public._convite_premio_linhas(uuid) from public, anon, authenticated;
revoke all on function public._convite_premio_contas(uuid) from public, anon, authenticated;
-- fn_referral_reward_on_first_delivery e client_register_with_referral já
-- existem em produção: sem REVOKE sobre elas (06/12/2026). CREATE OR REPLACE
-- guarda as permissões de produção, que já estão fechadas (SELECT de 06/12:
-- a primeira só postgres/service_role; a segunda postgres/service_role/authenticated).
grant execute on function public._convite_cfg_int(text), public._convite_tel_norm(text),
  public._convite_hash(text), public._convite_codigo_norm(text), public._convite_aparelho_hash(text),
  public._convite_valores(), public._convite_registar_aparelho(uuid, text),
  public._convite_marcar(uuid, text, text, text), public._convite_avaliar(uuid, text),
  public._convite_mesmo_sitio(numeric, numeric, text, numeric, numeric, text, integer),
  public._convite_premio_linhas(uuid), public._convite_premio_contas(uuid) to service_role;

grant execute on function public.client_register_with_referral(text) to authenticated, service_role;

revoke all on function public.convite_aplicar(text, text, text) from public, anon;
grant execute on function public.convite_aplicar(text, text, text) to authenticated, service_role;
revoke all on function public.convite_meu_estado(text) from public, anon;
grant execute on function public.convite_meu_estado(text) to authenticated, service_role;
revoke all on function public.admin_convites_funil(integer) from public, anon;
grant execute on function public.admin_convites_funil(integer) to authenticated, service_role;
revoke all on function public.admin_convite_reavaliar(uuid) from public, anon;
grant execute on function public.admin_convite_reavaliar(uuid) to authenticated, service_role;
revoke all on function public.admin_convite_aprovar(uuid, text) from public, anon;
grant execute on function public.admin_convite_aprovar(uuid, text) to authenticated, service_role;
revoke all on function public.admin_convite_retirar_premio(uuid, text) from public, anon;
grant execute on function public.admin_convite_retirar_premio(uuid, text) to authenticated, service_role;

-- Abertas a anon DE PROPÓSITO (motivo): convite_regras é mostrada no ecrã de
-- criar conta, antes do login; convite_abrir_link é chamada pela página pública
-- boraguarda.com/c/<código>. Nenhuma devolve dados além do primeiro nome de
-- quem convidou e dos valores públicos do programa.
revoke all on function public.convite_regras() from public;
grant execute on function public.convite_regras() to anon, authenticated, service_role;
revoke all on function public.convite_abrir_link(text, text) from public;
grant execute on function public.convite_abrir_link(text, text) to anon, authenticated, service_role;

commit;

-- ════════════════════════════════════════════════════════════════════════════
-- PROVA EM ROLLBACK (comentada; para correr DEPOIS de aplicar, tal como está)
-- Escolhe um pedido real entregue e pago, finge que o cliente dele foi
-- convidado por outra pessoa, avalia duas vezes e DESFAZ TUDO com o erro final.
-- O resultado vem na mensagem do erro: "RESULT ...". Não fica nada escrito.
-- Espera-se: 1.a = pago com 1000 + 1000; 2.a = ignorado/ja_tratado; +1000 e
-- +1000 em bora_tokens; pedido de teste = ignorado/pedido_de_teste.
-- ════════════════════════════════════════════════════════════════════════════
-- do $prova$
-- declare
--   v_pedido text; v_amigo uuid; v_convida uuid; v_invite uuid; v_teste text;
--   v_r1 jsonb; v_r2 jsonb; v_r3 jsonb := null;
--   v_antes_c bigint; v_antes_a bigint; v_depois_c bigint; v_depois_a bigint;
-- begin
--   -- um pedido entregue, pago, a sério, acima do mínimo, de um cliente com
--   -- telemóvel válido que mais nenhuma conta usa e que nunca teve convite
--   select o.id, o.user_id into v_pedido, v_amigo
--     from public.orders o
--     join public.users u on u.id = o.user_id
--    where o.status = 'delivered' and o.payment_status = 'paid'
--      and coalesce(o.is_test_order, false) = false
--      and o.refund_status is null and o.refunded_at is null and o.cancelled_at is null
--      and round(coalesce(o.customer_total, o.final_total, o.total, 0)::numeric * 100)
--            >= public._convite_cfg_int('referral_min_first_order_cents')
--      and public._convite_tel_norm(u.phone) is not null
--      and not public.is_demo_user(o.user_id)
--      and not exists (select 1 from public.users x
--                       where x.id <> u.id and public._convite_tel_norm(x.phone) = public._convite_tel_norm(u.phone))
--      and not exists (select 1 from public.referral_invites i where i.invited_user_id = o.user_id)
--      and not exists (select 1 from public.referral_invites i join public.orders x on x.id = i.premio_pedido_id
--                       where i.premio_estado = 'pago'
--                         and public._convite_mesmo_sitio(o.dropoff_lat, o.dropoff_lng, o.dropoff_address,
--                                                         x.dropoff_lat, x.dropoff_lng, x.dropoff_address,
--                                                         public._convite_cfg_int('referral_mesma_morada_metros')))
--    order by o.created_at desc limit 1;
--   select c.user_id into v_convida
--     from public.referral_codes c
--    where c.user_id <> v_amigo and not public.is_demo_user(c.user_id)
--      and not exists (select 1 from public.orders x, public.orders p
--                       where p.id = v_pedido and x.user_id = c.user_id and x.status = 'delivered'
--                         and public._convite_mesmo_sitio(p.dropoff_lat, p.dropoff_lng, p.dropoff_address,
--                                                         x.dropoff_lat, x.dropoff_lng, x.dropoff_address,
--                                                         public._convite_cfg_int('referral_mesma_morada_metros')))
--      and (coalesce(public._convite_cfg_int('referral_revisao_acima_de'), 0) = 0
--           or (select count(*) from public.referral_invites i
--                where i.referrer_user_id = c.user_id and i.premio_estado = 'pago')
--              < public._convite_cfg_int('referral_revisao_acima_de'))
--    order by c.created_at limit 1;
--   if v_pedido is null or v_convida is null then
--     raise exception 'RESULT sem candidatos para a prova (pedido=%, quem convida=%)', v_pedido, v_convida;
--   end if;
--
--   select coalesce(sum(amount), 0) into v_antes_c from public.bora_tokens where user_id = v_convida and role = 'client';
--   select coalesce(sum(amount), 0) into v_antes_a from public.bora_tokens where user_id = v_amigo and role = 'client';
--
--   insert into public.referral_invites (referrer_user_id, invited_user_id, status, signed_up_at, expires_at)
--   values (v_convida, v_amigo, 'signed_up', now(), now() + interval '30 days')
--   returning id into v_invite;
--
--   -- recusa: um pedido de teste do mesmo cliente não paga (se existir algum)
--   select o.id into v_teste from public.orders o
--    where o.user_id = v_amigo and o.status = 'delivered' and o.is_test_order limit 1;
--   if v_teste is not null then v_r3 := public._convite_avaliar(v_invite, v_teste); end if;
--
--   v_r1 := public._convite_avaliar(v_invite, v_pedido);
--   v_r2 := public._convite_avaliar(v_invite, v_pedido);
--
--   select coalesce(sum(amount), 0) into v_depois_c from public.bora_tokens where user_id = v_convida and role = 'client';
--   select coalesce(sum(amount), 0) into v_depois_a from public.bora_tokens where user_id = v_amigo and role = 'client';
--
--   raise exception 'RESULT 1.a=% | 2.a=% | pedido de teste=% | tokens de quem convida: +% | tokens do amigo: +%',
--     v_r1, v_r2, coalesce(v_r3::text, '(o cliente não tem pedidos de teste)'),
--     v_depois_c - v_antes_c, v_depois_a - v_antes_a;
-- end
-- $prova$;
