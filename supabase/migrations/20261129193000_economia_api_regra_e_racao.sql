-- Missao economia-api-2026-11-29 (B1 + B2 + B4 do lado da base de dados).
-- Regra do Danilo (29/11/2026 18:49): o credito da API do Claude e so para o que fala com pessoas
-- (clientes, estafetas, parceiros): Amigo Bora, chat de ajuda, atendente de voz, WhatsApp da Bora e das
-- lojas e o robo do site do Jai. Tudo o que e interno corre nos motores gratis. Nao entra mais dinheiro:
-- o saldo tem de chegar ao proximo credito.
--
-- 1. ia_robos_regra: a classe de cada robo (pessoas, privado, jai, interno). Interno nunca usa o Claude.
--    "privado" = fala com pessoas sobre documentos/NIF e nao tem motor gratis (dados pessoais nunca vao a
--    motores gratis que treinam com o conteudo) -> fica no Haiku.
-- 2. ia_racao: a racao do dia (vazio = automatica: saldo / dias ate ao proximo credito; o que sobra passa ao
--    dia seguinte porque o saldo que fica entra na conta de amanha), a fatia guardada para os clientes e o
--    teto do Haiku de resgate do Emerson (so quando a cadeia gratis inteira falha; aplicado na VPS).
-- 3. ia_claude_pode: passa a seguir a classe e a racao. Clientes nunca ficam sem resposta enquanto houver
--    saldo; o robo do Jai espera pelo dia seguinte quando a racao acaba.
-- 4. ia_conta_de_teste: contas de teste nunca chamam o Claude (as Edge Functions usam a reserva gratis).
-- 5. admin_credito_claude_hoje / admin_ia_racao_gravar: o cartao "Credito Claude" do /admin/motores.
-- 6. motor_chamadas.custo_eur das chamadas ao Claude passa a ser o custo real (o do livro ia_gastos, com
--    os precos de entrada, saida e cache), em vez de tokens x tabela fixa (que dava ~2,3x a Console).

create table if not exists public.ia_robos_regra (
  robo          text primary key,
  classe        text not null check (classe in ('pessoas', 'privado', 'jai', 'interno')),
  nota          text,
  atualizado_em timestamptz not null default now()
);
alter table public.ia_robos_regra enable row level security;
create policy ia_robos_regra_admin_le on public.ia_robos_regra for select to authenticated using (public.is_admin());

insert into public.ia_robos_regra (robo, classe, nota) values
  ('claude-cliente',         'pessoas', 'WhatsApp da Bora e das lojas (VPS)'),
  ('edge-amigo',             'pessoas', 'Amigo Bora'),
  ('edge-assistente',        'pessoas', 'Bora Assistente (compras do cliente)'),
  ('edge-suporte',           'pessoas', 'Chat de ajuda na app'),
  ('edge-suporte-humano',    'pessoas', 'Falar com humano'),
  ('edge-atendente-voz',     'pessoas', 'Atendente de voz do telefone'),
  ('edge-ocr-talao',         'privado', 'Taloes com NIF: sem motor gratis'),
  ('edge-documentos',        'privado', 'Documentos de estafetas: sem motor gratis'),
  ('edge-documentos-previa', 'privado', 'Documentos na hora: sem motor gratis'),
  ('claude-opus',            'jai',     'Robo do site do Jai (texto publico, Opus por regra de 23/11): so dentro da racao'),
  ('claude-decisao',         'interno', 'Emerson, torre, juiz, despachante'),
  ('claude-so-decisao',      'interno', 'Hermes/OmniRoute'),
  ('claude-agente',          'interno', 'Agentes do Hermes'),
  ('claude-volume',          'interno', 'Radares e volume'),
  ('claude-so-volume',       'interno', 'Radares e volume (OmniRoute)'),
  ('claude-dipsy',           'interno', 'Dipsy do PC'),
  ('claude-classificar',     'interno', 'Classificar mensagens'),
  ('edge-decidir',           'interno', 'Decisor em sombra'),
  ('edge-robos',             'interno', 'Robot B'),
  ('edge-admin',             'interno', 'Assistente do painel admin'),
  ('edge-analise-suporte',   'interno', 'Analise semanal do suporte'),
  ('edge-resumo-avaliacoes', 'interno', 'Resumo das avaliacoes'),
  ('edge-etiquetas-menu',    'interno', 'Etiquetas do menu'),
  ('edge-amigo-perfil',      'interno', 'Resumo do perfil em segundo plano')
on conflict (robo) do nothing;

create table if not exists public.ia_racao (
  id                    int primary key default 1 check (id = 1),
  racao_dia_usd         numeric check (racao_dia_usd is null or racao_dia_usd >= 0),
  reserva_clientes_pct  numeric not null default 50 check (reserva_clientes_pct between 0 and 100),
  emerson_teto_dia_usd  numeric not null default 0.50 check (emerson_teto_dia_usd >= 0),
  atualizado_em         timestamptz not null default now(),
  atualizado_por        uuid
);
alter table public.ia_racao enable row level security;
create policy ia_racao_admin_le on public.ia_racao for select to authenticated using (public.is_admin());
insert into public.ia_racao (id) values (1) on conflict (id) do nothing;

-- Conta de teste? (robo da Google na Play Store, e2e @boraapp.test, demo*@bora.app, e2e_*, ...)
create or replace function public.ia_conta_de_teste(p_user_id uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce(public.is_demo_user(p_user_id), false)
      or p_user_id = 'e3126381-2252-46b8-afc0-71a4134d712d'::uuid
$$;

create or replace function public.ia_claude_pode(p_prioridade integer, p_robo text default null::text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_credito   numeric := coalesce((select (value #>> '{}')::numeric from platform_settings where key = 'claude_credito_atual_usd'), 0);
  v_lido      timestamptz := coalesce((select (value #>> '{}')::timestamptz from platform_settings where key = 'claude_credito_lido_em'), now());
  v_proximo   date := coalesce((select (value #>> '{}')::date from platform_settings where key = 'claude_proximo_credito'), (current_date + 30));
  v_robos     jsonb := coalesce((select value from platform_settings where key = 'claude_robos'), '{}'::jsonb);
  v_hoje_lx   date := (now() at time zone 'Europe/Lisbon')::date;
  v_classe    text;
  v_cfg       record;
  v_gasto     numeric;
  v_gasto_dia numeric;
  v_gasto_jai numeric;
  v_resta     numeric;
  v_dias      int;
  v_auto      numeric;
  v_racao     numeric;
  v_pode      boolean;
  v_motivo    text;
  v_modelo    text;
  v_sem_saldo timestamptz;
  v_ultimo_ok timestamptz;
begin
  select classe into v_classe from ia_robos_regra where robo = p_robo;
  -- robo desconhecido: so conta como "pessoas" se vier como P1; o resto e interno
  v_classe := coalesce(v_classe, case when p_prioridade <= 1 then 'pessoas' else 'interno' end);
  select * into v_cfg from ia_racao where id = 1;

  select coalesce(sum(custo_usd), 0) into v_gasto from ia_gastos where quando >= v_lido and modelo like 'claude-%';
  select coalesce(sum(custo_usd), 0) into v_gasto_dia from ia_gastos
   where (quando at time zone 'Europe/Lisbon')::date = v_hoje_lx and modelo like 'claude-%';
  select coalesce(sum(g.custo_usd), 0) into v_gasto_jai from ia_gastos g join ia_robos_regra r on r.classe = 'jai' and r.robo in (g.robo, g.perfil)
   where (g.quando at time zone 'Europe/Lisbon')::date = v_hoje_lx and g.modelo like 'claude-%';
  v_resta := v_credito - v_gasto;
  v_dias  := greatest(1, v_proximo - v_hoje_lx);
  -- racao automatica: o saldo de hoje (o que sobrou de ontem incluido) a dividir pelos dias que faltam
  v_auto  := greatest(0, v_resta + v_gasto_dia) / v_dias;
  v_racao := coalesce(v_cfg.racao_dia_usd, v_auto);

  v_modelo := coalesce(v_robos -> p_robo ->> 'modelo', case when v_classe = 'jai' then 'claude-opus-5-5'
                       when p_prioridade <= 2 then 'claude-sonnet-5-5' else 'claude-haiku-5-5' end);
  if v_modelo like 'claude-opus%' and v_classe <> 'jai' then v_modelo := 'claude-sonnet-5-5'; end if;   -- Opus so no Jai

  select max(quando) into v_sem_saldo from ia_gastos
   where ok = false and quando > now() - interval '6 hours' and modelo like 'claude-%'
     and (erro ilike '%sem credito%' or erro ilike '%credit balance%' or erro ilike 'http 402%');
  select max(quando) into v_ultimo_ok from ia_gastos
   where ok = true and quando > now() - interval '6 hours' and modelo like 'claude-%';

  if coalesce((v_robos ->> 'ligado')::boolean, true) = false then
    v_pode := false; v_motivo := 'Claude desligado no painel';
  elsif v_classe = 'interno' then
    v_pode := false; v_motivo := 'interno: so motores gratis (regra do Danilo 29/11/2026)';
  elsif public.ia_ultima_conversa_de_teste(p_robo) then
    -- funcao em 20261129200000_economia_api_contas_de_teste_no_porteiro.sql
    v_pode := false; v_motivo := 'conta de teste: so motores gratis';
  elsif p_robo is not null and (v_robos -> p_robo) is not null and coalesce((v_robos -> p_robo ->> 'usar')::boolean, true) = false then
    v_pode := false; v_motivo := 'Claude desligado para este robo';
  elsif v_sem_saldo is not null and (v_ultimo_ok is null or v_ultimo_ok < v_sem_saldo) then
    v_pode := false;
    v_motivo := 'sem credito na API desde ' || to_char(v_sem_saldo at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || ' (tenta outra vez 6 h depois)';
  elsif v_resta <= 0 then
    v_pode := false; v_motivo := 'saldo do Claude acabado: gratis ate ao proximo credito';
  elsif v_classe = 'jai' then
    -- o Jai usa a racao do dia menos a fatia guardada para os clientes; acabou, espera por amanha
    v_pode := v_gasto_jai < v_racao * (1 - v_cfg.reserva_clientes_pct / 100.0) and v_gasto_dia < v_racao;
    v_motivo := case when v_pode then 'Jai dentro da racao de hoje' else 'racao do Jai acabada hoje: espera pelo dia seguinte' end;
  else
    -- pessoas e privado: enquanto houver saldo, nunca ficam sem resposta
    v_pode := true;
    v_motivo := case when v_gasto_dia < v_racao then 'pessoas: dentro da racao de hoje'
                     else 'pessoas: racao de hoje passada, mas clientes nunca ficam sem resposta' end;
  end if;

  return jsonb_build_object('pode', v_pode, 'motivo', v_motivo, 'modelo', v_modelo, 'classe', v_classe,
    'resta_usd', round(v_resta, 4), 'gasto_hoje_usd', round(v_gasto_dia, 4),
    'racao_hoje_usd', round(v_racao, 4), 'racao_automatica_usd', round(v_auto, 4),
    'parte_do_dia_usd', round(v_racao, 4), 'dias_ate_proximo', v_dias);
end;
$function$;

-- Cartao "Credito Claude" do /admin/motores: saldo, racao de hoje, gasto de hoje por robo, dias.
create or replace function public.admin_credito_claude_hoje()
returns jsonb language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $$
declare
  v_estado jsonb;
  v_cfg    record;
  v_hoje   date := (now() at time zone 'Europe/Lisbon')::date;
begin
  if not public.is_admin() then raise exception 'so o administrador'; end if;
  v_estado := public.ia_claude_pode(1, 'edge-amigo');
  select * into v_cfg from public.ia_racao where id = 1;
  return jsonb_build_object(
    'saldo_usd', v_estado -> 'resta_usd',
    'racao_hoje_usd', v_estado -> 'racao_hoje_usd',
    'racao_automatica_usd', v_estado -> 'racao_automatica_usd',
    'racao_fixa_usd', v_cfg.racao_dia_usd,
    'reserva_clientes_pct', v_cfg.reserva_clientes_pct,
    'emerson_teto_dia_usd', v_cfg.emerson_teto_dia_usd,
    'gasto_hoje_usd', v_estado -> 'gasto_hoje_usd',
    'dias_ate_proximo', v_estado -> 'dias_ate_proximo',
    'proximo_credito', (select value #>> '{}' from public.platform_settings where key = 'claude_proximo_credito'),
    'por_robo_hoje', (select coalesce(jsonb_agg(x order by x.usd desc), '[]'::jsonb) from (
        select coalesce(g.perfil, g.robo) as robo, coalesce(r.classe, 'interno') as classe,
               round(sum(g.custo_usd), 4) as usd, count(*) as chamadas
          from public.ia_gastos g
          left join public.ia_robos_regra r on r.robo = coalesce(g.perfil, g.robo)
         where (g.quando at time zone 'Europe/Lisbon')::date = v_hoje and g.modelo like 'claude-%'
         group by 1, 2) x));
end $$;

-- O Danilo muda a racao no painel. p_racao_dia_usd vazio = automatica.
create or replace function public.admin_ia_racao_gravar(p_racao_dia_usd numeric, p_reserva_clientes_pct numeric default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_admin record;
  v_old   jsonb;
begin
  select admin_id, admin_email into v_admin from public._admin_op_guard();
  if p_racao_dia_usd is not null and p_racao_dia_usd < 0 then raise exception 'a racao nao pode ser negativa'; end if;
  if p_reserva_clientes_pct is not null and (p_reserva_clientes_pct < 0 or p_reserva_clientes_pct > 100) then
    raise exception 'a fatia dos clientes vai de 0 a 100';
  end if;
  select to_jsonb(r) into v_old from public.ia_racao r where id = 1;
  update public.ia_racao
     set racao_dia_usd = p_racao_dia_usd,
         reserva_clientes_pct = coalesce(p_reserva_clientes_pct, reserva_clientes_pct),
         atualizado_em = now(), atualizado_por = v_admin.admin_id
   where id = 1;
  perform public.log_admin_action('ia_racao_atualizada', 'ia_racao', null,
    jsonb_build_object('old', v_old, 'racao_dia_usd', p_racao_dia_usd, 'reserva_clientes_pct', p_reserva_clientes_pct));
  return public.admin_credito_claude_hoje();
end $$;

-- motor_chamadas.custo_eur das chamadas ao Claude = custo real do livro ia_gastos (mesma chamada: mesma
-- maquina vps, mesmo modelo, mesmo total de tokens, ate 10 minutos de diferenca). Guarda o valor da Console.
create or replace function public.ia_gastos_custo_real_motor()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.maquina = 'vps' and new.modelo like 'claude-%' and new.custo_usd is not null then
    update public.motor_chamadas m
       set custo_eur = new.custo_usd
     where m.id = (select m2.id from public.motor_chamadas m2
                    where m2.fornecedor = 'claude' and m2.modelo = new.modelo
                      and m2.tokens = coalesce(new.tokens_entrada, 0) + coalesce(new.tokens_saida, 0)
                                    + coalesce(new.tokens_cache_escrita, 0) + coalesce(new.tokens_cache_leitura, 0)
                      and m2.created_at between new.quando - interval '10 minutes' and new.quando + interval '10 minutes'
                    order by abs(extract(epoch from (m2.created_at - new.quando))) limit 1);
  end if;
  return new;
end $$;

create or replace trigger trg_ia_gastos_custo_real_motor
  after insert on public.ia_gastos
  for each row execute function public.ia_gastos_custo_real_motor();

grant select on public.ia_robos_regra to authenticated;
grant select on public.ia_racao to authenticated;
grant execute on function public.admin_credito_claude_hoje() to authenticated;
grant execute on function public.admin_ia_racao_gravar(numeric, numeric) to authenticated;
grant execute on function public.ia_conta_de_teste(uuid) to service_role;
