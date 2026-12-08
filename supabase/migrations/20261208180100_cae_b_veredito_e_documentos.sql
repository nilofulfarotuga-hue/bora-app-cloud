-- Missão cae-cadastro-2026-12-08 · Bloco B (lado do servidor)
-- 1. documentos_verificacoes guarda o que o robô leu do comprovativo (códigos, datas, cessada, morada)
--    e o veredito do código, que é decidido AQUI no servidor e nunca pelo modelo.
-- 2. _atividade_codigos_veredito: a regra pura (papel, ofício, códigos, data do documento).
-- 3. _atividade_veredito_conta: a regra aplicada a todos os papéis de uma pessoa.
-- 4. prestador_documentos: os documentos novos (seguro de acidentes de trabalho, direito a trabalhar,
--    carta de condução, mochila térmica) num balde privado próprio.
-- 5. prestador_regras_definicoes: os interruptores desta missão (exigir_seguro_at, prazo de 30 dias…),
--    editáveis no painel por RPC auditada.

-- ── 1. Colunas novas nas verificações ──────────────────────────────────────────────────────────────
alter table public.documentos_verificacoes
  add column if not exists atividade_data_documento date,
  add column if not exists atividade_data_inicio date,
  add column if not exists atividade_cessada boolean,
  add column if not exists atividade_morada_pt boolean,
  add column if not exists codigo_veredito text,
  add column if not exists codigo_motivo text,
  add column if not exists codigo_motivo_admin text,
  add column if not exists codigo_que_falta text,
  add column if not exists carta_categorias text[],
  add column if not exists pais_documento text,
  add column if not exists extra jsonb;

alter table public.documentos_verificacoes
  add constraint documentos_verificacoes_codigo_veredito_ck
  check (codigo_veredito is null or codigo_veredito in ('certo','errado','duvida','sem_regra'));

-- ── 5. Definições desta missão (tabela própria) ────────────────────────────────────────────────────
create table if not exists public.prestador_regras_definicoes (
  chave       text primary key,
  valor       jsonb not null,
  descricao   text,
  updated_at  timestamptz not null default now(),
  updated_by  uuid
);
alter table public.prestador_regras_definicoes enable row level security;
create policy prestador_regras_definicoes_ler on public.prestador_regras_definicoes for select using (true);
grant select on public.prestador_regras_definicoes to anon, authenticated;

insert into public.prestador_regras_definicoes (chave, valor, descricao) values
  ('exigir_seguro_at', 'true', 'Seguro de acidentes de trabalho obrigatório (DL 159/99 e Lei 98/2009) para estafeta, limpeza, lavagem e Casa.'),
  ('atividade_codigo_prazo_dias', '30', 'Dias que um prestador já aprovado tem para enviar o que falta (código certo, seguro, direito a trabalhar, carta).'),
  ('regra_lembretes_dias', '[1, 7, 21, 27]', 'Dias (desde o primeiro aviso) em que se lembra o prestador aprovado do que falta.'),
  ('regra_aviso_danilo_dias_antes', '3', 'Quantos dias antes do fim do prazo o Danilo é avisado.'),
  ('papeis_seguro_at', '["estafeta","limpeza","lavagem","casa"]', 'Papéis a quem se pede o seguro de acidentes de trabalho.'),
  ('regra_varredura_ativa', 'true', 'Liga a varredura diária dos prestadores aprovados fora da regra (avisos e prazo).')
on conflict (chave) do nothing;

create or replace function public._prestador_regra_def(p_chave text)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  select valor from public.prestador_regras_definicoes where chave = p_chave;
$function$;

create or replace function public.admin_prestador_regras_definir(p_chave text, p_valor jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_antes jsonb;
begin
  perform public._admin_op_guard();
  select valor into v_antes from public.prestador_regras_definicoes where chave = p_chave;
  if not found then raise exception 'chave_desconhecida: %', p_chave; end if;
  update public.prestador_regras_definicoes set valor = p_valor, updated_at = now(), updated_by = auth.uid() where chave = p_chave;
  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'prestador_regra_definir', 'prestador_regras_definicoes', p_chave,
          jsonb_build_object('antes', v_antes, 'depois', p_valor));
  return jsonb_build_object('ok', true, 'chave', p_chave, 'antes', v_antes, 'depois', p_valor);
end $function$;

-- ── 2. A regra pura do código ──────────────────────────────────────────────────────────────────────
create or replace function public._atividade_papel_rotulo(p_papel text, p_oficio text)
returns text
language sql
stable security definer
set search_path to 'public'
as $function$
  select case p_papel
    when 'estafeta' then 'estafeta'
    when 'limpeza'  then 'limpeza'
    when 'lavagem'  then 'lavagem auto'
    when 'servicos' then 'serviços de cabeleireiro e beleza'
    when 'casa'     then 'Casa & Manutenção' || coalesce(' (' || (select lower(o.nome) from public.casa_oficios o where o.codigo = p_oficio) || ')', '')
    when 'parceiro' then 'loja parceira' || coalesce(' (' || p_oficio || ')', '')
    else p_papel end;
$function$;

-- Normaliza o que o robô leu: só algarismos, 4 algarismos = CIRS, 5 = CAE; sem repetidos.
create or replace function public._atividade_codigos_limpos(p_codigos text[])
returns text[]
language sql
immutable
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce(array_agg(distinct c order by c), '{}'::text[])
    from (select regexp_replace(x, '[^0-9]', '', 'g') as c from unnest(coalesce(p_codigos, '{}'::text[])) x) s
   where c ~ '^[0-9]{4,5}$';
$function$;

create or replace function public._atividade_codigos_veredito(p_papel text, p_oficio text, p_codigos text[], p_data_doc date)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_cod text[] := public._atividade_codigos_limpos(p_codigos);
  v_hit record;
  v_antigo_code text;
  v_falta_code text;
  v_falta_curto text;
  v_rotulo text := public._atividade_papel_rotulo(p_papel, p_oficio);
  v_lidos text;
  v_tem_regras boolean;
  v_motivo text;
  v_admin text;
begin
  select exists (select 1 from public.activity_codes_allowed a
                  where a.papel = p_papel and a.accepted
                    and (a.oficio is null or a.oficio = p_oficio or (p_oficio is null and p_papel <> 'casa')))
    into v_tem_regras;
  if not v_tem_regras then
    return jsonb_build_object('estado', 'sem_regra', 'papel', p_papel, 'oficio', p_oficio,
      'motivo_admin', 'Ainda não há códigos definidos para ' || v_rotulo || '. Definir na tela Códigos de atividade (CAE).');
  end if;

  if coalesce(array_length(v_cod, 1), 0) = 0 then
    return jsonb_build_object('estado', 'duvida', 'papel', p_papel, 'oficio', p_oficio,
      'motivo_admin', 'O robô não conseguiu ler nenhum código de atividade no comprovativo.');
  end if;

  -- O código certo (ou aceite) está lá?
  select a.* into v_hit
    from public.activity_codes_allowed a, unnest(v_cod) c
   where a.papel = p_papel and a.accepted and a.nivel in ('certo', 'aceite')
     and (a.oficio is null or a.oficio = p_oficio or (p_oficio is null and p_papel <> 'casa'))
     and ((a.match = 'exato' and a.code = c) or (a.match = 'prefixo' and c like a.code || '%'))
   order by (a.nivel = 'certo') desc, a.ordem
   limit 1;
  if found then
    return jsonb_build_object('estado', 'certo', 'nivel', v_hit.nivel, 'codigo', v_hit.code, 'papel', p_papel, 'oficio', p_oficio,
      'motivo_admin', 'Código ' || v_hit.code || ' (' || coalesce(v_hit.curto_pt, v_hit.label_pt) || ') serve para ' || v_rotulo || '.');
  end if;

  -- O código que se pede a quem não o tem.
  select a.code, coalesce(a.curto_pt, a.label_pt) into v_falta_code, v_falta_curto from public.activity_codes_allowed a
   where a.papel = p_papel and a.accepted and a.nivel = 'certo' and a.match = 'exato'
     and (a.oficio is null or a.oficio = p_oficio or (p_oficio is null and p_papel <> 'casa'))
   order by a.ordem limit 1;
  if v_falta_code is null then
    select a.code, coalesce(a.curto_pt, a.label_pt) into v_falta_code, v_falta_curto from public.activity_codes_allowed a
     where a.papel = p_papel and a.accepted and a.nivel = 'certo'
       and (a.oficio is null or a.oficio = p_oficio or (p_oficio is null and p_papel <> 'casa'))
     order by a.ordem limit 1;
  end if;

  v_lidos := case when array_length(v_cod, 1) = 1 then 'o código ' || v_cod[1]
                  else 'os códigos ' || array_to_string(v_cod[1:array_length(v_cod, 1) - 1], ', ') || ' e ' || v_cod[array_length(v_cod, 1)] end;

  -- Código antigo (Rev.3): vale em comprovativo de antes de 2025.
  select a.code into v_antigo_code
    from public.activity_codes_allowed a, unnest(v_cod) c
   where a.papel = p_papel and a.accepted and a.nivel = 'antigo'
     and (a.oficio is null or a.oficio = p_oficio or (p_oficio is null and p_papel <> 'casa'))
     and ((a.match = 'exato' and a.code = c) or (a.match = 'prefixo' and c like a.code || '%'))
   order by a.ordem limit 1;
  if v_antigo_code is not null then
    if p_data_doc is not null and p_data_doc < date '2025-01-01' then
      return jsonb_build_object('estado', 'certo', 'nivel', 'antigo', 'codigo', v_antigo_code, 'papel', p_papel, 'oficio', p_oficio,
        'motivo_admin', 'Código antigo ' || v_antigo_code || ' (CAE-Rev.3) num comprovativo de ' || to_char(p_data_doc, 'DD/MM/YYYY') || ': aceite.');
    elsif p_data_doc is null then
      return jsonb_build_object('estado', 'duvida', 'nivel', 'antigo', 'codigo', v_antigo_code, 'papel', p_papel, 'oficio', p_oficio,
        'codigo_que_falta', v_falta_code,
        'motivo_admin', 'Código antigo ' || v_antigo_code || ' (CAE-Rev.3) e o robô não leu a data do comprovativo. Só vale se o documento for de antes de 2025.');
    end if;
    -- documento de 2025 em diante com código da Rev.3: cai para "errado" abaixo.
  end if;

  if p_papel = 'parceiro' then
    -- Parceiros: nunca se recusa sozinho; é o Danilo quem fecha parcerias.
    return jsonb_build_object('estado', 'duvida', 'papel', p_papel, 'oficio', p_oficio, 'codigo_que_falta', v_falta_code,
      'motivo_admin', 'Comprovativo com ' || v_lidos || ', que não parece compatível com ' || v_rotulo
        || coalesce('. Esperado algo como ' || v_falta_code || ' (' || v_falta_curto || ')', '') || '.');
  end if;

  if v_falta_code is null then
    return jsonb_build_object('estado', 'duvida', 'papel', p_papel, 'oficio', p_oficio,
      'motivo_admin', 'Comprovativo com ' || v_lidos || ' e sem código certo definido para ' || v_rotulo || '.');
  end if;

  v_motivo := 'O teu comprovativo tem ' || v_lidos
    || case when v_antigo_code is not null then ', que já não existe desde 2025 e não serve'
            when array_length(v_cod, 1) = 1 then ', que não serve'
            else ', que não servem' end
    || ' para ' || v_rotulo || '. No Portal das Finanças, vai a Atividade > Alteração de atividade e acrescenta o CAE '
    || v_falta_code || ' (' || v_falta_curto || '). É grátis e fica feito na hora. '
    || 'Depois envia aqui o comprovativo novo.';
  v_admin := 'Comprovativo com ' || v_lidos || ', que não serve para ' || v_rotulo || '. Falta o CAE ' || v_falta_code
    || ' (' || v_falta_curto || ').';
  return jsonb_build_object('estado', 'errado', 'papel', p_papel, 'oficio', p_oficio, 'codigo_que_falta', v_falta_code,
    'motivo_pt', v_motivo, 'motivo_admin', v_admin);
end $function$;

-- Os papéis com regra de código de uma pessoa (sem TVDE), com o ofício quando conta.
create or replace function public._atividade_papeis_regra(p_uid uuid)
returns table(papel text, oficio text)
language sql
stable security definer
set search_path to 'public'
as $function$
  select distinct x.papel, x.oficio from (
    select 'estafeta'::text as papel, null::text as oficio
      from public.drivers d
     where d.user_id = p_uid and d.deleted_at is null and coalesce(d.approval_status, '') <> 'rejected'
       and coalesce(d.vehicle_type, '') <> 'carro_passageiros'
    union all
    select 'limpeza', null from public.cleaners c where c.user_id = p_uid and c.approval_status <> 'rejected'
    union all
    select 'lavagem', null from public.washers w where w.user_id = p_uid and w.approval_status <> 'rejected'
    union all
    select 'servicos', s.category from public.service_providers s where s.user_id = p_uid and s.approval_status <> 'rejected'
    union all
    select 'casa', po.oficio
      from public.casa_profissionais h
      join public.casa_profissional_oficios po on po.profissional_id = h.id
     where h.user_id = p_uid and h.approval_status <> 'rejected'
       and coalesce(po.estado, '') <> 'rejected'
  ) x;
$function$;

-- 3. A regra aplicada à pessoa: errado se algum papel estiver errado; dúvida se algum estiver em dúvida.
create or replace function public._atividade_veredito_conta(p_uid uuid, p_codigos text[], p_data_doc date,
                                                            p_cessada boolean default null, p_morada_pt boolean default null)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  r record;
  v jsonb;
  det jsonb := '[]'::jsonb;
  n_err int := 0;
  n_duv int := 0;
  n_ok int := 0;
  primeiro_err jsonb;
  primeiro_duv jsonb;
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and p_uid is distinct from auth.uid() and not public.is_admin() then
    raise exception 'sem_permissao' using errcode = '42501';
  end if;

  if coalesce(p_cessada, false) then
    return jsonb_build_object('estado', 'errado', 'cessada', true,
      'motivo_pt', 'A tua atividade está fechada nas Finanças. No Portal das Finanças, vai a Atividade > Reinício de atividade, '
                   || 'reabre a atividade e envia aqui o comprovativo novo.',
      'motivo_admin', 'Atividade cessada nas Finanças.', 'detalhes', det);
  end if;

  for r in select * from public._atividade_papeis_regra(p_uid) loop
    v := public._atividade_codigos_veredito(r.papel, r.oficio, p_codigos, p_data_doc);
    det := det || jsonb_build_array(v);
    if v ->> 'estado' = 'errado' then n_err := n_err + 1; primeiro_err := coalesce(primeiro_err, v);
    elsif v ->> 'estado' = 'duvida' then n_duv := n_duv + 1; primeiro_duv := coalesce(primeiro_duv, v);
    elsif v ->> 'estado' = 'certo' then n_ok := n_ok + 1;
    end if;
  end loop;

  if n_err > 0 then
    return jsonb_build_object('estado', 'errado', 'codigo_que_falta', primeiro_err ->> 'codigo_que_falta',
      'motivo_pt', primeiro_err ->> 'motivo_pt',
      'motivo_admin', (select string_agg(distinct d ->> 'motivo_admin', ' ') from jsonb_array_elements(det) d where d ->> 'estado' = 'errado'),
      'detalhes', det);
  end if;
  if n_duv > 0 then
    return jsonb_build_object('estado', 'duvida', 'codigo_que_falta', primeiro_duv ->> 'codigo_que_falta',
      'motivo_admin', (select string_agg(distinct d ->> 'motivo_admin', ' ') from jsonb_array_elements(det) d where d ->> 'estado' = 'duvida'),
      'detalhes', det);
  end if;
  if n_ok = 0 then
    return jsonb_build_object('estado', 'sem_regra', 'motivo_admin', 'Pessoa sem papel com regra de código (ex.: só TVDE).', 'detalhes', det);
  end if;
  if p_morada_pt is false then
    return jsonb_build_object('estado', 'duvida', 'motivo_admin', 'A morada fiscal do comprovativo não parece ser em Portugal.', 'detalhes', det);
  end if;
  return jsonb_build_object('estado', 'certo',
    'motivo_admin', (select string_agg(distinct d ->> 'motivo_admin', ' ') from jsonb_array_elements(det) d), 'detalhes', det);
end $function$;

-- ── 4. Documentos novos do prestador ───────────────────────────────────────────────────────────────
create table if not exists public.prestador_documentos (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users(id) on delete cascade,
  tipo          text not null check (tipo in ('seguro_acidentes_trabalho','direito_trabalhar','carta_conducao','mochila_termica')),
  storage_path  text not null,
  validade      date,
  estado        text not null default 'em_analise' check (estado in ('em_analise','ok','recusado','substituido')),
  motivo        text,
  enviado_em    timestamptz not null default now(),
  decidido_em   timestamptz,
  decidido_por  uuid,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists prestador_documentos_user_ix on public.prestador_documentos (user_id, tipo, estado);
alter table public.prestador_documentos enable row level security;
create policy prestador_documentos_proprio_ler on public.prestador_documentos for select
  using (user_id = (select auth.uid()) or public.is_admin());
grant select on public.prestador_documentos to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('prestador-documentos', 'prestador-documentos', false, 15728640,
        array['image/jpeg','image/png','image/webp','image/heic','application/pdf'])
on conflict (id) do nothing;

create policy prestador_documentos_proprio_enviar on storage.objects for insert to authenticated
  with check (bucket_id = 'prestador-documentos' and (storage.foldername(name))[1] = ((select auth.uid()))::text);
create policy prestador_documentos_proprio_ler_obj on storage.objects for select to authenticated
  using (bucket_id = 'prestador-documentos' and (((storage.foldername(name))[1] = ((select auth.uid()))::text) or public.is_admin()));

create or replace function public.prestador_documento_enviar(p_tipo text, p_storage_path text, p_validade date default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_path text := btrim(coalesce(p_storage_path, ''));
begin
  if v_uid is null then raise exception 'sem_sessao' using errcode = '42501'; end if;
  if p_tipo not in ('seguro_acidentes_trabalho','direito_trabalhar','carta_conducao','mochila_termica') then
    raise exception 'tipo_invalido';
  end if;
  if v_path = '' or split_part(v_path, '/', 1) <> v_uid::text or v_path like '%..%' then
    raise exception 'caminho_invalido';
  end if;
  update public.prestador_documentos set estado = 'substituido', updated_at = now()
   where user_id = v_uid and tipo = p_tipo and estado in ('em_analise', 'ok', 'recusado');
  insert into public.prestador_documentos (user_id, tipo, storage_path, validade)
  values (v_uid, p_tipo, v_path, p_validade) returning id into v_id;
  if not public.is_demo_user(v_uid) then
    perform public._robo_documentos_chamar(jsonb_build_object('user_id', v_uid, 'campo', 'prestador_documentos.' || p_tipo));
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function public.admin_prestador_documento_decidir(p_id uuid, p_acao text, p_motivo text default null, p_validade date default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v public.prestador_documentos;
  v_motivo text := nullif(btrim(coalesce(p_motivo, '')), '');
begin
  perform public._admin_op_guard();
  select * into v from public.prestador_documentos where id = p_id;
  if not found then raise exception 'nao_existe'; end if;
  if p_acao not in ('ok', 'recusado') then raise exception 'acao_invalida'; end if;
  if p_acao = 'recusado' and v_motivo is null then raise exception 'motivo_obrigatorio'; end if;
  update public.prestador_documentos
     set estado = p_acao, motivo = v_motivo, validade = coalesce(p_validade, validade),
         decidido_em = now(), decidido_por = auth.uid(), updated_at = now()
   where id = p_id;
  perform public.log_admin_action('prestador_documento_' || p_acao, 'prestador_documentos', p_id::text,
    jsonb_build_object('tipo', v.tipo, 'user_id', v.user_id, 'motivo', v_motivo));
  if p_acao = 'recusado' then
    perform public._provider_atividade_avisar(v.user_id, 'Documento a corrigir',
      v_motivo || '. Abre a app Bora e envia de novo em "O que falta na tua conta".');
  end if;
  return jsonb_build_object('ok', true);
end $function$;
