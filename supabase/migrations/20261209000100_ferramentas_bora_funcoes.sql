-- Ferramentas Bora, parte 2: funções (missão ferramentas-bora-2026-12-08 + adendo do Danilo 08/12 22:20).
-- Definições na tabela ferramentas_definicoes (editáveis no painel "Ferramentas").
-- Minutos por pessoa e por ferramenta Live: grátis do dia + bónus do convite do dia + minutos comprados
-- que ainda sobram (comprados não caducam à meia-noite). Modo poupança: grátis e ilimitado por pessoa
-- (só um teto global por dia contra ataques).
-- Pagar minutos com moedas Bora e creditar o pacote de 1 hora NÃO estão aqui: estão em
-- .claude/.ai/missoes/ferramentas-bora-2026-12-08/PROPOSTA-pagamentos.sql (zona de dinheiro).

alter table public.ferramentas_extras add column if not exists referencia text;
alter table public.ferramentas_extras add column if not exists custo integer;
alter table public.ferramentas_extras add column if not exists avisado boolean not null default false;
alter table public.ferramentas_extras drop constraint if exists ferramentas_extras_origem_check;
alter table public.ferramentas_extras add constraint ferramentas_extras_origem_check check (origem in ('convite', 'moedas', 'pacote', 'admin'));
create unique index if not exists ferramentas_extras_ref on public.ferramentas_extras (origem, user_id, referencia) where referencia is not null;

-- As definições ficam na tabela própria ferramentas_definicoes (as travas não deixam criar chaves novas em
-- platform_settings: só admin_update_setting, que exige sessão admin e só muda chaves que já existem).
alter table public.ferramentas_definicoes add column if not exists ativa boolean not null default true;
insert into public.ferramentas_definicoes (chave, valor, descricao) values
  ('convite_on', 'true', 'Indica um amigo: +minutos para os dois na primeira aula/tradução do amigo'),
  ('convite_minutos', '20', 'Minutos grátis extra (nesse dia) para quem convida e para o amigo'),
  ('pagar_tokens_on', 'false', 'Pagar minutos extra com moedas Bora (autorizado 08/12 22:23; liga-se depois dos testes)'),
  ('tokens_por_minuto', '5', 'Moedas Bora por minuto extra (autorizado: 5; +10 min = 50, +30 min = 150)'),
  ('pacote_on', 'false', 'Pacote de 1 hora pago (autorizado 08/12 22:23; liga-se depois dos testes)'),
  ('pacote_minutos', '60', 'Minutos do pacote pago (autorizado: 60)'),
  ('pacote_preco_cents', '199', 'Preço do pacote em cêntimos (autorizado: 199 = 1,99 €)')
on conflict (chave) do nothing;
-- adendo 08/12: modo poupança ilimitado por pessoa (0 = sem limite); teto global só contra ataques
update public.ferramentas_definicoes set valor = '0', descricao = 'Traduções por dia no modo poupança, por pessoa (0 = ilimitado)', atualizado_em = now()
 where chave = 'traducoes_dia_poupanca' and valor = '300'::jsonb;
update public.ferramentas_definicoes set valor = '50000', descricao = 'Teto de segurança de traduções do modo poupança por dia, somando todos', atualizado_em = now()
 where chave = 'traducoes_dia_total' and valor = '20000'::jsonb;
-- chaves da primeira versão substituídas pelas do adendo (ficam desativadas, não se apagam)
update public.ferramentas_definicoes set ativa = false, descricao = descricao || ' (substituída: ver pagar_tokens_on / pacote_on)'
 where chave in ('compra_ligada', 'compra_minutos_pacote', 'compra_preco_pacote_moedas', 'assinatura_ligada') and ativa;

-- ─── auxiliares ─────────────────────────────────────────────────────────────
create or replace function public._ferr_hoje()
returns date language sql stable as $$ select (now() at time zone 'Europe/Lisbon')::date $$;

create or replace function public._ferr_num(p_chave text, p_padrao numeric)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select case jsonb_typeof(valor)
                            when 'boolean' then case when valor = 'true'::jsonb then 1 else 0 end
                            when 'number' then (valor #>> '{}')::numeric end
                     from public.ferramentas_definicoes where chave = p_chave and ativa), p_padrao);
$$;

create or replace function public._ferr_txt(p_chave text, p_padrao text)
returns text language sql stable security definer set search_path = public as $$
  select coalesce((select valor #>> '{}' from public.ferramentas_definicoes where chave = p_chave and ativa), p_padrao);
$$;

create or replace function public._ferr_base(p_ferr text)
returns integer language sql stable security definer set search_path = public as $$
  select ((case p_ferr when 'professora' then public._ferr_num('minutos_dia_professora', 10)
                       else public._ferr_num('minutos_dia_tradutor_premium', 10) end) * 60)::integer;
$$;

-- segundos gastos num dia numa ferramenta Live: cada ligação conta pelo menos 60 s
create or replace function public._ferr_segundos(p_user uuid, p_ferr text, p_dia date default null)
returns integer language sql stable security definer set search_path = public as $$
  select coalesce(sum(greatest(segundos, 60)), 0)::integer from public.ferramentas_uso
   where user_id = p_user and ferramenta = p_ferr and dia = coalesce(p_dia, public._ferr_hoje());
$$;

create or replace function public._ferr_segundos_total()
returns integer language sql stable security definer set search_path = public as $$
  select coalesce(sum(greatest(segundos, 60)), 0)::integer from public.ferramentas_uso
   where ferramenta in ('professora', 'tradutor_premium') and dia = public._ferr_hoje();
$$;

-- minutos comprados (moedas ou pacote) que ainda sobram antes de hoje: comprados menos o que se gastou
-- acima do grátis + convite em cada dia anterior
create or replace function public._ferr_comprado(p_user uuid, p_ferr text)
returns integer language sql stable security definer set search_path = public as $$
  select greatest(0,
    coalesce((select sum(segundos) from public.ferramentas_extras
               where user_id = p_user and ferramenta = p_ferr and origem in ('moedas', 'pacote', 'admin')), 0)
    - coalesce((select sum(greatest(0, d.seg - public._ferr_base(p_ferr) - coalesce(c.bonus, 0)))
                  from (select dia, sum(greatest(segundos, 60)) seg from public.ferramentas_uso
                         where user_id = p_user and ferramenta = p_ferr and dia < public._ferr_hoje() group by dia) d
                  left join (select dia, sum(segundos) bonus from public.ferramentas_extras
                              where user_id = p_user and ferramenta = p_ferr and origem = 'convite' group by dia) c on c.dia = d.dia), 0)
  )::integer;
$$;

create or replace function public._ferr_limite(p_user uuid, p_ferr text)
returns integer language sql stable security definer set search_path = public as $$
  select public._ferr_base(p_ferr)
       + coalesce((select sum(segundos) from public.ferramentas_extras
                    where user_id = p_user and ferramenta = p_ferr and origem = 'convite' and dia = public._ferr_hoje()), 0)::integer
       + public._ferr_comprado(p_user, p_ferr);
$$;

create or replace function public._ferr_pedidos(p_user uuid)
returns integer language sql stable security definer set search_path = public as $$
  select coalesce(sum(pedidos), 0)::integer from public.ferramentas_uso
   where user_id = p_user and ferramenta = 'tradutor_poupanca' and dia = public._ferr_hoje();
$$;

create or replace function public._ferr_user(p_entrada text)
returns uuid language sql stable security definer set search_path = public as $$
  select user_id from public.ferramentas_entradas where entrada_hash = p_entrada and not revogada;
$$;

-- estado completo de uma pessoa (o que as páginas e o Bora App mostram). O saldo de moedas só se LÊ,
-- pela função que já existe (get_user_tokens).
create or replace function public._ferr_estado(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_nome text; v_cod text; v_saldo integer; v_bonus jsonb;
begin
  select nullif(split_part(coalesce(name, ''), ' ', 1), '') into v_nome from public.users where id = p_user;
  select code into v_cod from public.referral_codes where user_id = p_user limit 1;
  v_saldo := coalesce(public.get_user_tokens(p_user), 0);
  select jsonb_build_object('minutos', (segundos / 60), 'ferramenta', ferramenta) into v_bonus
    from public.ferramentas_extras where user_id = p_user and origem = 'convite' and not avisado and dia = public._ferr_hoje()
   order by id limit 1;
  return jsonb_build_object(
    'ok', true,
    'nome', v_nome,
    'bloqueado', exists (select 1 from public.ferramentas_bloqueios where user_id = p_user and ativo),
    'professora', jsonb_build_object(
      'ligada', public._ferr_num('professora_ligada', 1) = 1,
      'segundos_hoje', public._ferr_segundos(p_user, 'professora'),
      'limite_segundos', public._ferr_limite(p_user, 'professora')),
    'tradutor_premium', jsonb_build_object(
      'ligado', public._ferr_num('tradutor_ligado', 1) = 1,
      'segundos_hoje', public._ferr_segundos(p_user, 'tradutor_premium'),
      'limite_segundos', public._ferr_limite(p_user, 'tradutor_premium')),
    'tradutor_poupanca', jsonb_build_object(
      'ligado', public._ferr_num('tradutor_ligado', 1) = 1,
      'pedidos_hoje', public._ferr_pedidos(p_user),
      'limite_pedidos', public._ferr_num('traducoes_dia_poupanca', 0)::integer),
    -- 'usaveis' (só metade do saldo) é calculado pela função de pagar (proposta de dinheiro)
    'tokens', jsonb_build_object('saldo', v_saldo),
    'pagar_tokens', jsonb_build_object(
      'ligado', public._ferr_num('pagar_tokens_on', 0) = 1,
      'tokens_por_minuto', public._ferr_num('tokens_por_minuto', 5)::integer,
      'opcoes', jsonb_build_array(10, 30)),
    'pacote', jsonb_build_object(
      'ligado', public._ferr_num('pacote_on', 0) = 1,
      'minutos', public._ferr_num('pacote_minutos', 60)::integer,
      'preco_cents', public._ferr_num('pacote_preco_cents', 199)::integer),
    'convite', jsonb_build_object(
      'ligado', public._ferr_num('convite_on', 1) = 1,
      'minutos', public._ferr_num('convite_minutos', 20)::integer,
      'codigo', v_cod,
      'link', case when v_cod is not null then 'https://boraguarda.com/c/' || v_cod end),
    'bonus', v_bonus,
    'emdia_ligado', public._ferr_num('emdia_ligado', 1) = 1
  );
end $$;

-- ─── convite: +minutos para os dois na primeira aula ou tradução do amigo ────
-- Não é dinheiro (só minutos). Regras anti-abuso do convite que já existe: convite com o amigo
-- registado, quem convida diferente, máximo referral_max_pagos_mes_por_pessoa por mês para quem
-- convida, nenhum aparelho em comum (referral_aparelhos), nenhuma rede em comum nas entradas das
-- ferramentas, e convite que o antifraude marcou como "não conta" fica fora. Um bónus por amigo, para sempre.
create or replace function public._ferr_bonus_convite(p_user uuid, p_ferr text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare i record; v_seg integer; v_mes integer; v_max integer; v_ferr text;
begin
  if public._ferr_num('convite_on', 1) = 0 then return null; end if;
  if exists (select 1 from public.ferramentas_uso where user_id = p_user) then return null; end if;
  select * into i from public.referral_invites
   where invited_user_id = p_user and referrer_user_id is not null and referrer_user_id <> p_user and signed_up_at is not null
   order by signed_up_at limit 1;
  if i.id is null then return null; end if;
  if exists (select 1 from public.ferramentas_extras where origem = 'convite' and referencia = i.id::text) then return null; end if;
  if exists (select 1 from public.referral_antifraude where invite_id = i.id and contou = false) then return null; end if;
  if exists (select 1 from public.referral_aparelhos a join public.referral_aparelhos b on b.aparelho_hash = a.aparelho_hash
              where a.user_id = p_user and b.user_id = i.referrer_user_id) then return null; end if;
  if p_ip is not null and exists (select 1 from public.ferramentas_entradas where user_id = i.referrer_user_id and ip = p_ip) then return null; end if;
  select coalesce((select (value #>> '{}')::integer from public.platform_settings where key = 'referral_max_pagos_mes_por_pessoa'), 20) into v_max;
  select count(*) into v_mes from public.ferramentas_extras
   where origem = 'convite' and user_id = i.referrer_user_id and referencia like 'quem-convida:%'
     and criado_em >= date_trunc('month', now() at time zone 'Europe/Lisbon');
  if v_mes >= v_max then return null; end if;
  v_seg := (public._ferr_num('convite_minutos', 20) * 60)::integer;
  v_ferr := case when p_ferr = 'professora' then 'professora' else 'tradutor_premium' end;
  insert into public.ferramentas_extras (user_id, ferramenta, segundos, origem, referencia)
  values (p_user, v_ferr, v_seg, 'convite', i.id::text),
         (i.referrer_user_id, v_ferr, v_seg, 'convite', 'quem-convida:' || i.id::text)
  on conflict do nothing;
  return jsonb_build_object('minutos', v_seg / 60, 'ferramenta', v_ferr);
end $$;

-- ─── Bora App (cliente com sessão) ──────────────────────────────────────────
create or replace function public.ferramentas_criar_bilhete(p_tipo text default 'link')
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_user uuid := auth.uid(); v_cod text; v_recentes integer; v_exp timestamptz;
begin
  if v_user is null then raise exception 'sem sessao' using errcode = '42501'; end if;
  if p_tipo not in ('link', 'codigo') then raise exception 'tipo invalido'; end if;
  select count(*) into v_recentes from public.ferramentas_bilhetes where user_id = v_user and criado_em > now() - interval '1 hour';
  if v_recentes >= 30 then return jsonb_build_object('ok', false, 'motivo', 'muitos_bilhetes'); end if;
  if p_tipo = 'link' then
    v_cod := encode(gen_random_bytes(16), 'hex');
    v_exp := now() + interval '5 minutes';
  else
    v_cod := lpad(((('x' || encode(gen_random_bytes(4), 'hex'))::bit(32)::bigint % 1000000))::text, 6, '0');
    v_exp := now() + interval '10 minutes';
    update public.ferramentas_bilhetes set expira_em = now()
     where user_id = v_user and tipo = 'codigo' and usado_em is null and expira_em > now();
  end if;
  insert into public.ferramentas_bilhetes (bilhete_hash, user_id, tipo, expira_em)
  values (encode(digest('ferramentas-bilhete:' || v_cod, 'sha256'), 'hex'), v_user, p_tipo, v_exp);
  return jsonb_build_object('ok', true, 'bilhete', v_cod, 'tipo', p_tipo, 'expira_em', v_exp);
end $$;

create or replace function public.ferramentas_meu_uso()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null then
    return jsonb_build_object('ok', true, 'sem_sessao', true,
      'professora', jsonb_build_object('ligada', public._ferr_num('professora_ligada', 1) = 1),
      'tradutor_premium', jsonb_build_object('ligado', public._ferr_num('tradutor_ligado', 1) = 1),
      'emdia_ligado', public._ferr_num('emdia_ligado', 1) = 1);
  end if;
  return public._ferr_estado(v_user);
end $$;

-- ─── Edge Function `ferramentas` (service_role) ─────────────────────────────
create or replace function public.ferramentas_trocar_bilhete(p_bilhete text, p_entrada text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare b public.ferramentas_bilhetes; v_falhas integer;
begin
  if length(coalesce(p_bilhete, '')) <> 64 or length(coalesce(p_entrada, '')) <> 64 then
    return jsonb_build_object('ok', false, 'motivo', 'formato');
  end if;
  select count(*) into v_falhas from public.ferramentas_tentativas
   where p_ip is not null and ip = p_ip and criado_em > now() - interval '1 hour';
  if v_falhas >= 10 then return jsonb_build_object('ok', false, 'motivo', 'muitas_tentativas'); end if;
  update public.ferramentas_bilhetes set usado_em = now()
   where bilhete_hash = p_bilhete and usado_em is null and expira_em > now()
   returning * into b;
  if b.bilhete_hash is null then
    insert into public.ferramentas_tentativas (ip) values (p_ip);
    return jsonb_build_object('ok', false, 'motivo', 'bilhete');
  end if;
  insert into public.ferramentas_entradas (entrada_hash, user_id, como, ip)
  values (p_entrada, b.user_id, case b.tipo when 'link' then 'bilhete' else 'codigo' end, p_ip)
  on conflict (entrada_hash) do update set user_id = excluded.user_id, revogada = false, vista_em = now(), ip = excluded.ip;
  return public._ferr_estado(b.user_id);
end $$;

create or replace function public.ferramentas_entrar_user(p_user uuid, p_entrada text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if p_user is null or length(coalesce(p_entrada, '')) <> 64 then return jsonb_build_object('ok', false, 'motivo', 'formato'); end if;
  insert into public.ferramentas_entradas (entrada_hash, user_id, como, ip) values (p_entrada, p_user, 'senha', p_ip)
  on conflict (entrada_hash) do update set user_id = excluded.user_id, revogada = false, vista_em = now(), ip = excluded.ip;
  return public._ferr_estado(p_user);
end $$;

create or replace function public.ferramentas_estado(p_entrada text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_user uuid := public._ferr_user(p_entrada); v_e jsonb;
begin
  if v_user is null then return jsonb_build_object('ok', false, 'motivo', 'sem_conta'); end if;
  update public.ferramentas_entradas set vista_em = now() where entrada_hash = p_entrada;
  v_e := public._ferr_estado(v_user);
  -- o aviso do bónus do convite aparece uma vez
  update public.ferramentas_extras set avisado = true where user_id = v_user and origem = 'convite' and not avisado;
  return v_e;
end $$;

create or replace function public.ferramentas_sair(p_entrada text)
returns jsonb language sql security definer set search_path = public as $$
  update public.ferramentas_entradas set revogada = true where entrada_hash = p_entrada;
  select jsonb_build_object('ok', true);
$$;

create or replace function public.ferramentas_pedir_sessao(p_entrada text, p_ferr text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_user uuid := public._ferr_user(p_entrada); v_usado integer; v_limite integer; v_total integer; v_teto integer;
        v_sessoes integer; v_id uuid; v_restante integer; v_bonus jsonb;
begin
  if v_user is null then return jsonb_build_object('ok', false, 'motivo', 'sem_conta'); end if;
  if p_ferr not in ('professora', 'tradutor_premium') then return jsonb_build_object('ok', false, 'motivo', 'ferramenta'); end if;
  if public._ferr_num(case p_ferr when 'professora' then 'professora_ligada' else 'tradutor_ligado' end, 1) = 0 then
    return jsonb_build_object('ok', false, 'motivo', 'desligado');
  end if;
  if exists (select 1 from public.ferramentas_bloqueios where user_id = v_user and ativo) then
    return jsonb_build_object('ok', false, 'motivo', 'bloqueado');
  end if;
  perform pg_advisory_xact_lock(hashtext('ferramentas:' || v_user::text));
  v_bonus := public._ferr_bonus_convite(v_user, p_ferr, p_ip);
  v_usado := public._ferr_segundos(v_user, p_ferr);
  v_limite := public._ferr_limite(v_user, p_ferr);
  if v_usado >= v_limite then
    return jsonb_build_object('ok', false, 'motivo', 'limite_dia', 'segundos_hoje', v_usado, 'limite_segundos', v_limite);
  end if;
  v_total := public._ferr_segundos_total();
  v_teto := (public._ferr_num('minutos_dia_total', 600) * 60)::integer;
  if v_total >= v_teto then return jsonb_build_object('ok', false, 'motivo', 'limite_total'); end if;
  select count(*) into v_sessoes from public.ferramentas_uso
   where user_id = v_user and dia = public._ferr_hoje() and ferramenta in ('professora', 'tradutor_premium');
  if v_sessoes >= public._ferr_num('sessoes_dia_pessoa', 40) then
    return jsonb_build_object('ok', false, 'motivo', 'limite_sessoes');
  end if;
  insert into public.ferramentas_uso (user_id, ferramenta, ip) values (v_user, p_ferr, p_ip) returning id into v_id;
  v_restante := least(v_limite - v_usado, v_teto - v_total);
  return jsonb_build_object('ok', true, 'sessao', v_id,
    'restante_segundos', v_restante,
    'sessao_segundos', greatest(60, least(v_restante, (public._ferr_num('minutos_sessao_max', 30) * 60)::integer)),
    'segundos_hoje', v_usado, 'limite_segundos', v_limite, 'bonus', v_bonus,
    'modelo', public._ferr_txt(case p_ferr when 'professora' then 'modelo_live_professora' else 'modelo_live_tradutor' end, 'models/gemini-4-live'));
end $$;

create or replace function public.ferramentas_pulso(p_entrada text, p_sessao uuid, p_segundos integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_user uuid := public._ferr_user(p_entrada); s public.ferramentas_uso; v_add integer; v_usado integer; v_limite integer;
        v_total integer; v_teto integer;
begin
  if v_user is null then return jsonb_build_object('ok', false, 'motivo', 'sem_conta'); end if;
  select * into s from public.ferramentas_uso where id = p_sessao and user_id = v_user and ferramenta <> 'tradutor_poupanca' for update;
  if s.id is null then return jsonb_build_object('ok', false, 'motivo', 'sessao'); end if;
  v_add := least(greatest(coalesce(p_segundos, 0), 0), 120, ceil(extract(epoch from now() - s.ultimo_pulso_em))::integer + 5);
  update public.ferramentas_uso set segundos = segundos + v_add, ultimo_pulso_em = now() where id = s.id;
  v_usado := public._ferr_segundos(v_user, s.ferramenta);
  v_limite := public._ferr_limite(v_user, s.ferramenta);
  v_total := public._ferr_segundos_total();
  v_teto := (public._ferr_num('minutos_dia_total', 600) * 60)::integer;
  return jsonb_build_object('ok', true,
    'restante_segundos', greatest(0, least(v_limite - v_usado, v_teto - v_total)),
    'segundos_hoje', v_usado, 'limite_segundos', v_limite,
    'desligado', public._ferr_num(case s.ferramenta when 'professora' then 'professora_ligada' else 'tradutor_ligado' end, 1) = 0);
end $$;

-- modo poupança: conta uma tradução por texto (antes de a Edge Function chamar o modelo)
create or replace function public.ferramentas_contar_traducao(p_entrada text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_user uuid := public._ferr_user(p_entrada); v_id uuid; v_pedidos integer; v_limite integer; v_total integer;
begin
  if v_user is null then return jsonb_build_object('ok', false, 'motivo', 'sem_conta'); end if;
  if public._ferr_num('tradutor_ligado', 1) = 0 then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  if exists (select 1 from public.ferramentas_bloqueios where user_id = v_user and ativo) then
    return jsonb_build_object('ok', false, 'motivo', 'bloqueado');
  end if;
  perform pg_advisory_xact_lock(hashtext('ferramentas:' || v_user::text));
  perform public._ferr_bonus_convite(v_user, 'tradutor_poupanca', p_ip);
  v_pedidos := public._ferr_pedidos(v_user);
  v_limite := public._ferr_num('traducoes_dia_poupanca', 0)::integer;
  if v_limite > 0 and v_pedidos >= v_limite then
    return jsonb_build_object('ok', false, 'motivo', 'limite_dia', 'pedidos_hoje', v_pedidos, 'limite_pedidos', v_limite);
  end if;
  select coalesce(sum(pedidos), 0) into v_total from public.ferramentas_uso where ferramenta = 'tradutor_poupanca' and dia = public._ferr_hoje();
  if v_total >= public._ferr_num('traducoes_dia_total', 50000) then return jsonb_build_object('ok', false, 'motivo', 'limite_total'); end if;
  select id into v_id from public.ferramentas_uso where user_id = v_user and ferramenta = 'tradutor_poupanca' and dia = public._ferr_hoje() limit 1;
  if v_id is null then
    insert into public.ferramentas_uso (user_id, ferramenta, pedidos, ip) values (v_user, 'tradutor_poupanca', 1, p_ip);
  else
    update public.ferramentas_uso set pedidos = pedidos + 1, ultimo_pulso_em = now() where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'pedidos_hoje', v_pedidos + 1, 'limite_pedidos', v_limite,
    'modelo', public._ferr_txt('modelo_texto_poupanca', 'models/gemini-2.5-flash-lite'));
end $$;

create or replace function public.ferramentas_ler_progresso(p_entrada text, p_ferr text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_user uuid := public._ferr_user(p_entrada); p public.ferramentas_progresso;
begin
  if v_user is null then return jsonb_build_object('ok', false, 'motivo', 'sem_conta'); end if;
  select * into p from public.ferramentas_progresso where user_id = v_user and ferramenta = p_ferr;
  return jsonb_build_object('ok', true, 'dados', coalesce(p.dados, '{}'::jsonb), 'atualizado_em', p.atualizado_em);
end $$;

create or replace function public.ferramentas_guardar_progresso(p_entrada text, p_ferr text, p_dados jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_user uuid := public._ferr_user(p_entrada); v_em timestamptz;
begin
  if v_user is null then return jsonb_build_object('ok', false, 'motivo', 'sem_conta'); end if;
  if p_ferr not in ('professora', 'tradutor') or jsonb_typeof(coalesce(p_dados, 'null')) <> 'object' then
    return jsonb_build_object('ok', false, 'motivo', 'formato');
  end if;
  insert into public.ferramentas_progresso (user_id, ferramenta, dados) values (v_user, p_ferr, p_dados)
  on conflict (user_id, ferramenta) do update set dados = excluded.dados, atualizado_em = now()
  returning atualizado_em into v_em;
  return jsonb_build_object('ok', true, 'atualizado_em', v_em);
end $$;

-- ─── painel admin (PT-BR) ───────────────────────────────────────────────────
create or replace function public.admin_ferramentas_resumo(p_dias integer default 14)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_live numeric; v_txt numeric; v_dias integer := greatest(1, least(coalesce(p_dias, 14), 90));
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  v_live := public._ferr_num('custo_minuto_live_usd', 0.03);
  v_txt := public._ferr_num('custo_traducao_texto_usd', 0.00004);
  return jsonb_build_object(
    'hoje', public._ferr_hoje(),
    'pessoas_total', (select count(distinct user_id) from public.ferramentas_entradas),
    'bloqueados', (select count(*) from public.ferramentas_bloqueios where ativo),
    'definicoes', (select coalesce(jsonb_agg(jsonb_build_object('chave', chave, 'valor', valor, 'descricao', descricao, 'atualizado_em', atualizado_em) order by chave), '[]'::jsonb)
                     from public.ferramentas_definicoes where ativa),
    'dias', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'dia', d.dia::date,
        'pessoas', coalesce(x.pessoas, 0),
        'professora_min', round(coalesce(x.prof, 0) / 60.0, 1),
        'tradutor_premium_min', round(coalesce(x.trad, 0) / 60.0, 1),
        'tradutor_poupanca_pedidos', coalesce(x.poup, 0),
        'custo_usd', round(coalesce(x.prof + x.trad, 0) / 60.0 * v_live + coalesce(x.poup, 0) * v_txt, 2),
        'convites', coalesce(e.convites, 0),
        'moedas_gastas', coalesce(e.moedas, 0),
        'pacotes', coalesce(e.pacotes, 0)
      ) order by d.dia desc), '[]'::jsonb)
      from generate_series(public._ferr_hoje() - (v_dias - 1), public._ferr_hoje(), interval '1 day') as d(dia)
      left join (select dia, count(distinct user_id) pessoas,
                        sum(case when ferramenta = 'professora' then greatest(segundos, 60) else 0 end) prof,
                        sum(case when ferramenta = 'tradutor_premium' then greatest(segundos, 60) else 0 end) trad,
                        sum(case when ferramenta = 'tradutor_poupanca' then pedidos else 0 end) poup
                   from public.ferramentas_uso group by dia) x on x.dia = d.dia::date
      left join (select dia, count(*) filter (where origem = 'convite') convites,
                        coalesce(sum(custo) filter (where origem = 'moedas'), 0) moedas,
                        count(*) filter (where origem = 'pacote') pacotes
                   from public.ferramentas_extras group by dia) e on e.dia = d.dia::date
    )
  );
end $$;

create or replace function public.admin_ferramentas_pessoas(p_limite integer default 100)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(r order by r.ultimo_uso desc nulls last), '[]'::jsonb) from (
    select e.user_id, u.name as nome,
           round(coalesce((select sum(greatest(s.segundos, 60)) from public.ferramentas_uso s where s.user_id = e.user_id and s.ferramenta = 'professora' and s.dia > public._ferr_hoje() - 7), 0) / 60.0, 1) as professora_min_7d,
           round(coalesce((select sum(greatest(s.segundos, 60)) from public.ferramentas_uso s where s.user_id = e.user_id and s.ferramenta = 'tradutor_premium' and s.dia > public._ferr_hoje() - 7), 0) / 60.0, 1) as tradutor_premium_min_7d,
           coalesce((select sum(s.pedidos) from public.ferramentas_uso s where s.user_id = e.user_id and s.ferramenta = 'tradutor_poupanca' and s.dia > public._ferr_hoje() - 7), 0) as poupanca_pedidos_7d,
           (select max(s.ultimo_pulso_em) from public.ferramentas_uso s where s.user_id = e.user_id) as ultimo_uso,
           exists (select 1 from public.ferramentas_bloqueios b where b.user_id = e.user_id and b.ativo) as bloqueado
      from (select distinct user_id from public.ferramentas_entradas) e
      left join public.users u on u.id = e.user_id
     limit greatest(1, least(coalesce(p_limite, 100), 500))) r);
end $$;

-- Só chaves ferramentas_*. Os valores de preço autorizados (5 moedas/min, 60 min por 199 cêntimos)
-- não se mudam pelo painel: só se ligam/desligam os interruptores.
create or replace function public.admin_ferramentas_definir(p_chave text, p_valor jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_antes jsonb;
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  if p_chave in ('tokens_por_minuto', 'pacote_minutos', 'pacote_preco_cents') then
    raise exception 'preco autorizado pelo Danilo: so muda com novo autorizo';
  end if;
  select valor into v_antes from public.ferramentas_definicoes where chave = p_chave and ativa;
  if not found then raise exception 'chave desconhecida: %', p_chave; end if;
  if jsonb_typeof(v_antes) = 'boolean' then
    if jsonb_typeof(p_valor) <> 'boolean' then raise exception 'tem de ser true/false'; end if;
  elsif jsonb_typeof(v_antes) = 'string' then
    if jsonb_typeof(p_valor) <> 'string' or (p_valor #>> '{}') !~ '^models/[a-z0-9.-]+$' then raise exception 'modelo invalido'; end if;
  elsif jsonb_typeof(p_valor) <> 'number' or (p_valor #>> '{}')::numeric < 0 then
    raise exception 'valor tem de ser um numero >= 0';
  end if;
  update public.ferramentas_definicoes set valor = p_valor, atualizado_em = now() where chave = p_chave;
  perform public.log_admin_action('ferramentas_definir'::text, 'ferramentas_definicoes'::text, p_chave,
    jsonb_build_object('antes', v_antes, 'depois', p_valor));
  return jsonb_build_object('ok', true, 'chave', p_chave, 'valor', p_valor);
end $$;

create or replace function public.admin_ferramentas_bloquear(p_user uuid, p_bloquear boolean, p_motivo text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  insert into public.ferramentas_bloqueios (user_id, motivo, ativo) values (p_user, coalesce(p_motivo, ''), coalesce(p_bloquear, false))
  on conflict (user_id) do update set motivo = excluded.motivo, ativo = excluded.ativo;
  perform public.log_admin_action('ferramentas_bloquear'::text, 'ferramentas_bloqueios'::text, p_user::text,
    jsonb_build_object('bloqueado', p_bloquear, 'motivo', p_motivo));
  return jsonb_build_object('ok', true);
end $$;

-- ─── permissões ─────────────────────────────────────────────────────────────
revoke all on function public._ferr_num(text, numeric) from public, anon, authenticated;
revoke all on function public._ferr_txt(text, text) from public, anon, authenticated;
revoke all on function public._ferr_base(text) from public, anon, authenticated;
revoke all on function public._ferr_segundos(uuid, text, date) from public, anon, authenticated;
revoke all on function public._ferr_segundos_total() from public, anon, authenticated;
revoke all on function public._ferr_comprado(uuid, text) from public, anon, authenticated;
revoke all on function public._ferr_limite(uuid, text) from public, anon, authenticated;
revoke all on function public._ferr_pedidos(uuid) from public, anon, authenticated;
revoke all on function public._ferr_user(text) from public, anon, authenticated;
revoke all on function public._ferr_estado(uuid) from public, anon, authenticated;
revoke all on function public._ferr_bonus_convite(uuid, text, text) from public, anon, authenticated;
revoke all on function public.ferramentas_criar_bilhete(text) from public, anon;
revoke all on function public.ferramentas_meu_uso() from public;
revoke all on function public.ferramentas_trocar_bilhete(text, text, text) from public, anon, authenticated;
revoke all on function public.ferramentas_entrar_user(uuid, text, text) from public, anon, authenticated;
revoke all on function public.ferramentas_estado(text) from public, anon, authenticated;
revoke all on function public.ferramentas_sair(text) from public, anon, authenticated;
revoke all on function public.ferramentas_pedir_sessao(text, text, text) from public, anon, authenticated;
revoke all on function public.ferramentas_pulso(text, uuid, integer) from public, anon, authenticated;
revoke all on function public.ferramentas_contar_traducao(text, text) from public, anon, authenticated;
revoke all on function public.ferramentas_ler_progresso(text, text) from public, anon, authenticated;
revoke all on function public.ferramentas_guardar_progresso(text, text, jsonb) from public, anon, authenticated;
revoke all on function public.admin_ferramentas_resumo(integer) from public, anon;
revoke all on function public.admin_ferramentas_pessoas(integer) from public, anon;
revoke all on function public.admin_ferramentas_definir(text, jsonb) from public, anon;
revoke all on function public.admin_ferramentas_bloquear(uuid, boolean, text) from public, anon;
grant execute on function public.ferramentas_criar_bilhete(text) to authenticated;
grant execute on function public.ferramentas_meu_uso() to anon, authenticated;
grant execute on function public.ferramentas_trocar_bilhete(text, text, text) to service_role;
grant execute on function public.ferramentas_entrar_user(uuid, text, text) to service_role;
grant execute on function public.ferramentas_estado(text) to service_role;
grant execute on function public.ferramentas_sair(text) to service_role;
grant execute on function public.ferramentas_pedir_sessao(text, text, text) to service_role;
grant execute on function public.ferramentas_pulso(text, uuid, integer) to service_role;
grant execute on function public.ferramentas_contar_traducao(text, text) to service_role;
grant execute on function public.ferramentas_ler_progresso(text, text) to service_role;
grant execute on function public.ferramentas_guardar_progresso(text, text, jsonb) to service_role;
grant execute on function public.admin_ferramentas_resumo(integer) to authenticated;
grant execute on function public.admin_ferramentas_pessoas(integer) to authenticated;
grant execute on function public.admin_ferramentas_definir(text, jsonb) to authenticated;
grant execute on function public.admin_ferramentas_bloquear(uuid, boolean, text) to authenticated;

-- 08/12 22:45: o gemini-2.5-flash-lite já não está disponível para contas novas (404 da Google); o modo poupança
-- passa ao gemini-3.5-flash-lite (provado: traduz em 0,4-0,8 s com ~130 tokens por frase).
update public.ferramentas_definicoes set valor = '"models/gemini-3.5-flash-lite"', atualizado_em = now()
 where chave = 'modelo_texto_poupanca' and valor = '"models/gemini-2.5-flash-lite"'::jsonb;
