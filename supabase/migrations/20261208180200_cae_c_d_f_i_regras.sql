-- Missão cae-cadastro-2026-12-08 · Blocos B (alvos), C (decisão e avisos), D (botão Aprovar),
-- F (aprovados fora da regra: prazo de 30 dias) e I (parceiros).
-- Regra de ouro: o robô e este código NUNCA aprovam ninguém. Só o Danilo aprova.

-- ── Rótulos dos parceiros em português e o código lido no motivo ──────────────────────────────────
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
    when 'parceiro' then 'loja parceira' || coalesce(' (' || case p_oficio when 'restaurant' then 'restaurante'
                                                                          when 'supermarket' then 'supermercado'
                                                                          when 'pharmacy' then 'farmácia'
                                                                          when 'store' then 'loja'
                                                                          else p_oficio end || ')', '')
    else p_papel end;
$function$;

-- ── B. O veredito de um alvo concreto (a Edge chama isto) ─────────────────────────────────────────
create or replace function public._atividade_veredito_alvo(p_uid uuid, p_papel text, p_ref text, p_codigos text[],
                                                           p_data_doc date, p_cessada boolean, p_morada_pt boolean)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_cat text;
  v jsonb;
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and p_uid is distinct from auth.uid() and not public.is_admin() then
    raise exception 'sem_permissao' using errcode = '42501';
  end if;
  if p_papel = 'parceiro' then
    select r.category into v_cat from public.restaurants r where r.id::text = p_ref;
    if coalesce(p_cessada, false) then
      return jsonb_build_object('estado', 'duvida', 'motivo_admin', 'Atividade da loja parece cessada nas Finanças.');
    end if;
    v := public._atividade_codigos_veredito('parceiro', v_cat, p_codigos, p_data_doc);
    if v ->> 'estado' = 'errado' then v := v || jsonb_build_object('estado', 'duvida'); end if; -- parceiro: nunca recusa
    return v;
  end if;
  return public._atividade_veredito_conta(p_uid, p_codigos, p_data_doc, p_cessada, p_morada_pt);
end $function$;

-- ── B. O que o robô olha: mais os documentos novos e os dos parceiros ─────────────────────────────
create or replace function public._robo_documentos_alvos(p_user_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v jsonb := '[]'::jsonb;
  r record;
  a record;
  pend boolean;
  papel_principal text;
begin
  pend := exists (select 1 from public.drivers where user_id = p_user_id and deleted_at is null and approval_status = 'pending')
       or exists (select 1 from public.cleaners where user_id = p_user_id and approval_status = 'pending')
       or exists (select 1 from public.washers where user_id = p_user_id and approval_status = 'pending')
       or exists (select 1 from public.service_providers where user_id = p_user_id and approval_status = 'pending');
  papel_principal := coalesce((select x.papel from public._atividade_papeis_regra(p_user_id) x order by x.papel limit 1),
                              (public._provider_atividade_papeis(p_user_id))[1], 'prestador');

  select documento_path into a from public.provider_atividade where user_id = p_user_id and documento_path is not null;
  if found then
    v := public._robo_documentos_somar(v, public._robo_documentos_item(
      coalesce((public._provider_atividade_papeis(p_user_id))[1], 'prestador'),
      'provider_atividade.documento_path', 'comprovativo_atividade_AT', a.documento_path, 'provider-atividade'));
  end if;

  for r in select vehicle_type, registration_selfie_url, document_photo_url, vehicle_photo_url, vehicle_doc_url
             from public.drivers
            where user_id = p_user_id and deleted_at is null and coalesce(approval_status, '') <> 'rejected'
  loop
    declare p text := case when r.vehicle_type = 'carro_passageiros' then 'motorista_tvde' else 'estafeta' end;
    begin
      v := public._robo_documentos_somar(v, public._robo_documentos_item(p, 'drivers.registration_selfie_url', 'selfie', r.registration_selfie_url, 'driver-documents'));
      v := public._robo_documentos_somar(v, public._robo_documentos_item(p, 'drivers.document_photo_url', 'documento_identificacao', r.document_photo_url, 'driver-documents'));
      v := public._robo_documentos_somar(v, public._robo_documentos_item(p, 'drivers.vehicle_photo_url', 'foto_veiculo', r.vehicle_photo_url, 'driver-documents'));
      v := public._robo_documentos_somar(v, public._robo_documentos_item(p, 'drivers.vehicle_doc_url', 'documento_veiculo', r.vehicle_doc_url, 'driver-documents'));
    end;
  end loop;

  for r in select docs from public.cleaners where user_id = p_user_id and approval_status <> 'rejected' loop
    v := public._robo_documentos_somar(v, public._robo_documentos_item('limpeza', 'cleaners.docs.id_doc', 'documento_identificacao',
           case when jsonb_typeof(r.docs -> 'id_doc') = 'string' then r.docs ->> 'id_doc' end, 'cleaner-documents'));
  end loop;

  for r in select docs from public.washers where user_id = p_user_id and approval_status <> 'rejected' loop
    v := public._robo_documentos_somar(v, public._robo_documentos_item('lavagem', 'washers.docs.id_doc', 'documento_identificacao',
           case when jsonb_typeof(r.docs -> 'id_doc') = 'string' then r.docs ->> 'id_doc' end, 'washer-documents'));
    v := public._robo_documentos_somar(v, public._robo_documentos_item('lavagem', 'washers.docs.driving_license', 'carta_conducao',
           case when jsonb_typeof(r.docs -> 'driving_license') = 'string' then r.docs ->> 'driving_license' end, 'washer-documents'));
  end loop;

  -- 08/12/2026: documentos novos (seguro de acidentes de trabalho, direito a trabalhar, carta, mochila).
  for r in select tipo, storage_path from public.prestador_documentos
            where user_id = p_user_id and estado in ('em_analise', 'ok', 'recusado')
  loop
    v := public._robo_documentos_somar(v, public._robo_documentos_item(papel_principal, 'prestador_documentos.' || r.tipo,
           r.tipo, r.storage_path, 'prestador-documentos'));
  end loop;

  -- 08/12/2026: documentos das lojas parceiras do dono (o robô só lê e diz; nunca recusa um parceiro).
  for r in select id, activity_doc_url, owner_doc_url, iban_doc_url, infarmed_alvara_url, infarmed_registo_url, category
             from public.restaurants where user_id = p_user_id and coalesce(is_partner, false)
  loop
    v := public._robo_documentos_somar(v, public._robo_documentos_item('parceiro', 'restaurants.activity_doc_url', 'comprovativo_atividade_AT', r.activity_doc_url, 'restaurant-documents') || jsonb_build_object('ref', r.id::text));
    v := public._robo_documentos_somar(v, public._robo_documentos_item('parceiro', 'restaurants.owner_doc_url', 'documento_identificacao', r.owner_doc_url, 'restaurant-documents') || jsonb_build_object('ref', r.id::text));
    v := public._robo_documentos_somar(v, public._robo_documentos_item('parceiro', 'restaurants.iban_doc_url', 'comprovativo_iban', r.iban_doc_url, 'restaurant-documents') || jsonb_build_object('ref', r.id::text));
    if r.category = 'pharmacy' then
      v := public._robo_documentos_somar(v, public._robo_documentos_item('parceiro', 'restaurants.infarmed_alvara_url', 'alvara_infarmed', r.infarmed_alvara_url, 'restaurant-documents') || jsonb_build_object('ref', r.id::text));
      v := public._robo_documentos_somar(v, public._robo_documentos_item('parceiro', 'restaurants.infarmed_registo_url', 'registo_infarmed', r.infarmed_registo_url, 'restaurant-documents') || jsonb_build_object('ref', r.id::text));
    end if;
  end loop;

  return jsonb_build_object('pendente', pend, 'nome_conta', public._robo_documentos_nome_conta(p_user_id),
                            'nif_conta', public._robo_documentos_nif_conta(p_user_id), 'alvos', v);
end
$function$;

-- ── I. Parceiros: colunas novas e o que falta antes de abrir ao público ───────────────────────────
alter table public.restaurants
  add column if not exists iban_doc_url text,
  add column if not exists infarmed_alvara_url text,
  add column if not exists infarmed_registo_url text,
  add column if not exists certidao_permanente_codigo text,
  add column if not exists socios jsonb not null default '[]'::jsonb,
  add column if not exists socios_declarado_em timestamptz;

comment on column public.restaurants.socios is
  'Sócios com 25% ou mais (como a Uber Eats): [{"nome","percentagem","doc_url"}]. socios_declarado_em marca a declaração (lista entregue ou "não há sócios com 25% ou mais").';

create or replace function public._parceiro_documentos_em_falta(p_row jsonb)
returns text[]
language sql
immutable
set search_path to 'public', 'pg_temp'
as $function$
  with x as (
    select regexp_replace(coalesce(p_row ->> 'nif', ''), '[^0-9]', '', 'g') ~ '^[5679]' as empresa,
           coalesce(p_row ->> 'category', '') as cat,
           coalesce(p_row -> 'socios', '[]'::jsonb) as socios
  )
  select array(select f from unnest(array[
    case when x.empresa and nullif(btrim(coalesce(p_row ->> 'certidao_permanente_codigo', '')), '') is null
                        and nullif(btrim(coalesce(p_row ->> 'activity_doc_url', '')), '') is null
         then 'certidao_permanente' end,
    case when not x.empresa and nullif(btrim(coalesce(p_row ->> 'activity_doc_url', '')), '') is null
         then 'comprovativo_atividade' end,
    case when nullif(btrim(coalesce(p_row ->> 'iban_doc_url', '')), '') is null then 'comprovativo_iban' end,
    case when nullif(btrim(coalesce(p_row ->> 'owner_doc_url', '')), '') is null then 'documento_dono' end,
    case when x.empresa and (nullif(p_row ->> 'socios_declarado_em', '') is null
                             or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(x.socios) = 'array' then x.socios else '[]'::jsonb end) s
                                         where nullif(btrim(coalesce(s ->> 'doc_url', '')), '') is null))
         then 'socios_25' end,
    case when x.cat = 'pharmacy' and nullif(btrim(coalesce(p_row ->> 'infarmed_alvara_url', '')), '') is null then 'alvara_infarmed' end,
    case when x.cat = 'pharmacy' and nullif(btrim(coalesce(p_row ->> 'infarmed_registo_url', '')), '') is null then 'registo_infarmed' end
  ]) f where f is not null)
  from x;
$function$;

create or replace function public._parceiro_falta_rotulo(p_chave text)
returns text
language sql
immutable
set search_path to 'public', 'pg_temp'
as $function$
  select case p_chave
    when 'certidao_permanente' then 'Certidão permanente da empresa (ou o código de acesso), com o código de atividade da loja'
    when 'comprovativo_atividade' then 'Comprovativo de atividade aberta nas Finanças, com o código de atividade da loja'
    when 'comprovativo_iban' then 'Comprovativo do IBAN emitido pelo banco, com o nome do titular'
    when 'documento_dono' then 'Documento de identificação do dono ou do gerente'
    when 'socios_25' then 'Documento de identificação de cada sócio com 25% ou mais (ou a declaração de que não há)'
    when 'alvara_infarmed' then 'Alvará da farmácia emitido pelo INFARMED'
    when 'registo_infarmed' then 'Registo no INFARMED para dispensa ao domicílio ou pela Internet'
    else p_chave end;
$function$;

create or replace function public.fn_conformidade_abrir_loja_parceira()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_falta text[];
  v_docs  text[];
  v_obrig boolean := coalesce((public.get_setting('conformidade_ativacao_obrigatoria') #>> '{}')::boolean, true);
  v_abre  boolean;
begin
  if not coalesce(NEW.is_partner, false)
     or NEW.approval_status is distinct from 'approved'
     or coalesce(NEW.coming_soon, false) then
    return NEW;
  end if;
  if TG_OP = 'INSERT' then
    v_abre := true;
  else
    v_abre := coalesce(OLD.coming_soon, false) and not coalesce(NEW.coming_soon, false);
  end if;
  if not v_abre then
    return NEW;
  end if;
  v_falta := public._conformidade_em_falta(to_jsonb(NEW));
  -- 08/12/2026 (cae-cadastro, bloco I): documentos da loja (atividade/certidão, IBAN, dono, sócios, INFARMED).
  v_docs := public._parceiro_documentos_em_falta(to_jsonb(NEW));
  v_falta := v_falta || v_docs;
  if array_length(v_falta, 1) > 0 then
    if v_obrig and coalesce(current_setting('bora.forcar_ativacao', true), '') <> '1' then
      raise exception 'conformidade_incompleta: faltam %', array_to_string(v_falta, ', ')
        using hint = 'Antes de abrir a loja parceira ao público: nome legal, NIF, morada, IBAN, data de nascimento (só pessoa singular), autocertificação (DAC7), comprovativo de atividade ou certidão permanente, comprovativo do IBAN, documento do dono e dos sócios com 25% ou mais, e na farmácia o alvará e o registo do INFARMED.';
    else
      raise notice 'conformidade_incompleta (nao bloqueante): restaurants % faltam %', NEW.id, array_to_string(v_falta, ', ');
    end if;
  end if;
  return NEW;
end;
$function$;

-- O que falta a uma loja (app do parceiro e painel). Lojas não-parceiras ficam de fora.
create or replace function public.parceiro_documentos_estado(p_restaurant_id text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  r public.restaurants;
  faltas text[];
  itens jsonb := '[]'::jsonb;
  dv record;
  c text;
begin
  select * into r from public.restaurants where id::text = p_restaurant_id;
  if not found then raise exception 'loja_nao_encontrada'; end if;
  if not (public.is_admin() or r.user_id = auth.uid()) then raise exception 'sem_permissao' using errcode = '42501'; end if;
  if not coalesce(r.is_partner, false) then
    return jsonb_build_object('parceiro', false, 'itens', itens);
  end if;
  faltas := public._parceiro_documentos_em_falta(to_jsonb(r));
  foreach c in array array['certidao_permanente','comprovativo_atividade','comprovativo_iban','documento_dono','socios_25','alvara_infarmed','registo_infarmed'] loop
    if c in ('alvara_infarmed', 'registo_infarmed') and r.category <> 'pharmacy' then continue; end if;
    if c = 'certidao_permanente' and regexp_replace(coalesce(r.nif, ''), '[^0-9]', '', 'g') !~ '^[5679]' then continue; end if;
    if c = 'comprovativo_atividade' and regexp_replace(coalesce(r.nif, ''), '[^0-9]', '', 'g') ~ '^[5679]' then continue; end if;
    if c = 'socios_25' and regexp_replace(coalesce(r.nif, ''), '[^0-9]', '', 'g') !~ '^[5679]' then continue; end if;
    select d.decisao, d.motivo_pt, d.codigo_veredito, d.codigo_motivo_admin, d.codigos_atividade into dv
      from public.documentos_verificacoes d
     where d.user_id = r.user_id and d.revertido_em is null
       and d.campo = case c when 'certidao_permanente' then 'restaurants.activity_doc_url'
                            when 'comprovativo_atividade' then 'restaurants.activity_doc_url'
                            when 'comprovativo_iban' then 'restaurants.iban_doc_url'
                            when 'documento_dono' then 'restaurants.owner_doc_url'
                            when 'alvara_infarmed' then 'restaurants.infarmed_alvara_url'
                            when 'registo_infarmed' then 'restaurants.infarmed_registo_url' else '-' end
     order by d.id desc limit 1;
    itens := itens || jsonb_build_array(jsonb_build_object(
      'chave', c, 'rotulo', public._parceiro_falta_rotulo(c),
      'estado', case when c = any(faltas) then 'falta'
                     when dv.decisao = 'errado' then 'falta'
                     when dv.decisao = 'ok' and coalesce(dv.codigo_veredito, 'certo') = 'certo' then 'ok'
                     else 'analise' end,
      'robo', case when dv.decisao is null then null else jsonb_build_object(
                'decisao', dv.decisao, 'motivo', dv.motivo_pt, 'codigo_veredito', dv.codigo_veredito,
                'codigo_motivo_admin', dv.codigo_motivo_admin, 'codigos', to_jsonb(dv.codigos_atividade)) end));
    dv := null;
  end loop;
  return jsonb_build_object('parceiro', true, 'restaurant_id', r.id, 'categoria', r.category,
    'empresa', regexp_replace(coalesce(r.nif, ''), '[^0-9]', '', 'g') ~ '^[5679]',
    'faltas', to_jsonb(faltas), 'itens', itens, 'aberta', not coalesce(r.coming_soon, false),
    'socios', coalesce(r.socios, '[]'::jsonb), 'socios_declarado_em', r.socios_declarado_em);
end $function$;

-- O parceiro envia os documentos da loja (caminho no balde restaurant-documents, pasta do próprio).
create or replace function public.parceiro_documento_enviar(p_restaurant_id text, p_campo text, p_valor text, p_socios jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  r public.restaurants;
  v text := nullif(btrim(coalesce(p_valor, '')), '');
begin
  select * into r from public.restaurants where id::text = p_restaurant_id;
  if not found then raise exception 'loja_nao_encontrada'; end if;
  if not (public.is_admin() or r.user_id = auth.uid()) then raise exception 'sem_permissao' using errcode = '42501'; end if;
  if p_campo not in ('activity_doc_url','owner_doc_url','iban_doc_url','infarmed_alvara_url','infarmed_registo_url',
                     'certidao_permanente_codigo','socios') then
    raise exception 'campo_invalido';
  end if;
  if p_campo = 'socios' then
    if p_socios is null or jsonb_typeof(p_socios) <> 'array' then raise exception 'socios_invalidos'; end if;
    update public.restaurants set socios = p_socios, socios_declarado_em = now() where id = r.id;
  elsif p_campo = 'certidao_permanente_codigo' then
    if v is null or v !~ '^[0-9]{4}-[0-9]{4}-[0-9]{4}$' then raise exception 'codigo_certidao_invalido'; end if;
    update public.restaurants set certidao_permanente_codigo = v where id = r.id;
  else
    if v is null or (not public.is_admin() and split_part(v, '/', 1) <> auth.uid()::text) then raise exception 'caminho_invalido'; end if;
    execute format('update public.restaurants set %I = $1 where id = $2', p_campo) using v, r.id;
    if r.user_id is not null and not public.is_demo_user(r.user_id) then
      perform public._robo_documentos_chamar(jsonb_build_object('user_id', r.user_id, 'campo', 'restaurants.' || p_campo));
    end if;
  end if;
  return jsonb_build_object('ok', true);
end $function$;

-- ── C. Aplicar o veredito: código errado → motivo exato ao candidato + linha ao Danilo ────────────
create or replace function public.robo_documentos_aplicar(p_id bigint)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v public.documentos_verificacoes;
  cfg jsonb := public._robo_documentos_cfg();
  al jsonb;
  at_row public.provider_atividade;
  admin_id uuid;
  faltas text[];
  corpo text;
  nome text;
  texto_lembrete text;
  v_codigo_errado boolean;
begin
  select * into v from public.documentos_verificacoes where id = p_id;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if v.modo <> 'ativo' or not public._robo_documentos_age() then
    return jsonb_build_object('ok', true, 'acao', 'nenhuma', 'porque', 'sombra');
  end if;
  if v.revertido_em is not null or v.acao <> 'nenhuma' then
    return jsonb_build_object('ok', true, 'acao', 'nenhuma', 'porque', 'ja_tratado');
  end if;
  if public.is_demo_user(v.user_id) then
    return jsonb_build_object('ok', true, 'acao', 'nenhuma', 'porque', 'demo');
  end if;
  al := public._robo_documentos_alvos(v.user_id);
  nome := coalesce(al ->> 'nome_conta', 'Um prestador');
  v_codigo_errado := v.campo = 'provider_atividade.documento_path' and v.codigo_veredito = 'errado';

  -- Parceiros: o robô só lê e diz (parceiro_documentos_estado). Nunca recusa uma loja.
  if v.campo like 'restaurants.%' then
    return jsonb_build_object('ok', true, 'acao', 'nenhuma', 'porque', 'parceiro');
  end if;

  -- A linha ao Danilo quando o código não serve (quem é e porquê), sem repetir em menos de 3 dias.
  if v_codigo_errado and v.decisao = 'errado'
     and not exists (select 1 from public.lembretes_danilo
                      where origem = 'robo-codigo-atividade' and link = v.user_id::text and created_at > now() - interval '3 days') then
    perform public.notify_admin_urgent_push('robo_codigo_atividade',
      nome || E': código de atividade errado\n' || coalesce(v.codigo_motivo_admin, v.motivo_pt),
      'provider_atividade', v.user_id::text, jsonb_build_object('user_id', v.user_id), '/admin/codigos-atividade');
    insert into public.lembretes_danilo (texto, link, quando, origem, urgente)
    values (nome || ': ' || coalesce(v.codigo_motivo_admin, 'código de atividade errado') || ' O robô já lhe disse o que fazer.',
            v.user_id::text, now(), 'robo-codigo-atividade', false);
  end if;

  -- Documentos novos (seguro, direito a trabalhar, carta, mochila): valem para candidatos E aprovados.
  if v.campo like 'prestador_documentos.%' then
    if v.decisao = 'errado' and coalesce(v.confianca, 0) >= coalesce((cfg ->> 'confianca_min')::numeric, 0.85) then
      update public.prestador_documentos
         set estado = 'recusado', motivo = v.motivo_pt, decidido_em = now(), updated_at = now()
       where user_id = v.user_id and tipo = substr(v.campo, length('prestador_documentos.') + 1)
         and storage_path = v.path and estado in ('em_analise', 'ok');
      corpo := v.motivo_pt || ' Abre a app Bora e envia de novo em "O que falta na tua conta".';
      perform public._provider_atividade_avisar(v.user_id, 'Documento a corrigir', corpo);
      perform public._robo_documentos_email(v.user_id, 'Bora: falta enviares o documento certo', 'Olá! ' || corpo);
      update public.documentos_verificacoes set acao = 'pedido' where id = p_id;
      return jsonb_build_object('ok', true, 'acao', 'pedido');
    end if;
    if v.validade is not null then
      update public.prestador_documentos set validade = v.validade, updated_at = now()
       where user_id = v.user_id and storage_path = v.path and validade is null;
    end if;
    return jsonb_build_object('ok', true, 'acao', 'nenhuma');
  end if;

  if not coalesce((al ->> 'pendente')::boolean, false) then
    return jsonb_build_object('ok', true, 'acao', 'nenhuma', 'porque', 'nao_pendente');
  end if;

  if v.decisao = 'errado' and coalesce(v.confianca, 0) >= coalesce((cfg ->> 'confianca_min')::numeric, 0.85) then
    if v.campo = 'provider_atividade.documento_path' then
      select * into at_row from public.provider_atividade where user_id = v.user_id;
      if at_row.documento_path is distinct from v.path or at_row.atividade_status <> 'em_analise' then
        return jsonb_build_object('ok', true, 'acao', 'nenhuma', 'porque', 'estado_mudou');
      end if;
      admin_id := public._robo_documentos_admin_uid();
      if admin_id is null then return jsonb_build_object('ok', false, 'erro', 'sem_admin'); end if;
      perform set_config('request.jwt.claim.sub', admin_id::text, true);
      perform set_config('bora.agente', 'robo-documentos', true);
      -- Código errado: o aviso sai com o motivo exato e o caminho nas Finanças (não o texto genérico).
      perform public.admin_provider_atividade_decidir(v.user_id, 'recusar', v.motivo_pt, not v_codigo_errado);
      perform set_config('bora.agente', '', true);
      perform set_config('request.jwt.claim.sub', '', true);
      update public.documentos_verificacoes set acao = 'recusado' where id = p_id;
      if v_codigo_errado then
        perform public._provider_atividade_avisar(v.user_id, 'Falta o código de atividade certo', v.motivo_pt);
      end if;
      faltas := public._robo_documentos_faltas(v.user_id);
      corpo := 'Olá! ' || v.motivo_pt || ' ' || public._robo_documentos_texto_pedido(faltas);
    else
      faltas := public._robo_documentos_faltas(v.user_id);
      corpo := v.motivo_pt || case when coalesce(array_length(faltas, 1), 0) > 0
                then ' Falta também: ' || public._robo_documentos_juntar(faltas) || '.' else '' end
               || ' Abre a app Bora e envia de novo em "Falta enviar".';
      perform public._provider_atividade_avisar(v.user_id, 'Documento a corrigir na tua candidatura', corpo);
      update public.documentos_verificacoes set acao = 'pedido' where id = p_id;
      corpo := 'Olá! ' || corpo;
    end if;
    perform public._robo_documentos_email(v.user_id, 'Bora: falta enviares o documento certo para aprovarmos a tua conta', corpo);
    return jsonb_build_object('ok', true, 'acao', case when v.campo = 'provider_atividade.documento_path' then 'recusado' else 'pedido' end);
  end if;

  if v.decisao = 'ok' and public._robo_documentos_pronto(v.user_id) then
    texto_lembrete := nome || ' tem tudo certo, falta só aprovares.';
    if not exists (select 1 from public.lembretes_danilo
                    where origem = 'robo-documentos' and link = v.user_id::text and created_at > now() - interval '3 days') then
      perform public.notify_admin_urgent_push('robo_documentos_pronto',
        nome || E' tem tudo certo\nFalta só aprovares. O robô não aprova nada.',
        'provider_atividade', v.user_id::text, jsonb_build_object('user_id', v.user_id), '/admin/documentos-robo');
      insert into public.lembretes_danilo (texto, link, quando, origem, urgente)
      values (texto_lembrete, v.user_id::text, now(), 'robo-documentos', false);
      return jsonb_build_object('ok', true, 'acao', 'nenhuma', 'pronto_para_aprovar', true);
    end if;
  end if;
  return jsonb_build_object('ok', true, 'acao', 'nenhuma');
end
$function$;

-- ── F. O que falta a uma pessoa (candidato ou já aprovado) ────────────────────────────────────────
-- Itens: codigo_atividade, seguro_acidentes_trabalho, direito_trabalhar, carta_conducao, mochila_termica.
-- estado: falta | analise | ok. Um item "analise" não conta como falta (o robô ou o Danilo ainda vão ver).
create or replace function public._prestador_regra_itens(p_uid uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  itens jsonb := '[]'::jsonb;
  papeis text[];
  pa public.provider_atividade;
  dv record;
  d record;
  r record;
  v_cods text;
  v_ue text[] := array['AT','BE','BG','CY','CZ','DE','DK','EE','ES','FI','FR','GR','HR','HU','IE','IT','LT','LU','LV','MT','NL','PL','RO','SE','SI','SK','IS','LI','NO','CH'];
  v_seg_papeis jsonb := coalesce(public._prestador_regra_def('papeis_seguro_at'), '["estafeta","limpeza","lavagem","casa"]'::jsonb);
  v_exigir_seguro boolean := coalesce((public._prestador_regra_def('exigir_seguro_at') #>> '{}')::boolean, true);
  v_precisa_carta text;  -- null = não precisa; 'mota' | 'carro' | 'B'
  v_idade int;
  v_cats text[];
  v_id_tipo text;
  v_id_pais text;
begin
  select array_agg(distinct x.papel) into papeis from public._atividade_papeis_regra(p_uid) x;
  if papeis is null then return itens; end if;

  -- 1. Código de atividade certo.
  select * into pa from public.provider_atividade where user_id = p_uid;
  select string_agg(distinct a.code || ' (' || coalesce(a.curto_pt, a.label_pt) || ')', ' ou ')
    into v_cods
    from public.activity_codes_allowed a, public._atividade_papeis_regra(p_uid) x
   where a.papel = x.papel and a.nivel = 'certo' and a.accepted and a.match = 'exato'
     and (a.oficio is null or a.oficio = x.oficio);
  if pa.documento_path is null then
    itens := itens || jsonb_build_array(jsonb_build_object('chave', 'codigo_atividade',
      'rotulo', 'Comprovativo de atividade aberta nas Finanças', 'estado', 'falta',
      'detalhe', 'Precisas de atividade aberta nas Finanças com o CAE ' || coalesce(v_cods, 'certo para o teu trabalho') || '.'));
  else
    select d2.codigo_veredito, d2.codigo_motivo, d2.codigos_atividade, d2.decisao, d2.motivo_pt, d2.tipo_detectado into dv
      from public.documentos_verificacoes d2
     where d2.user_id = p_uid and d2.campo = 'provider_atividade.documento_path' and d2.path = pa.documento_path
       and d2.revertido_em is null and d2.modelo is not null
     order by d2.id desc limit 1;
    itens := itens || jsonb_build_array(jsonb_build_object('chave', 'codigo_atividade',
      'rotulo', 'Código de atividade (CAE) certo nas Finanças',
      'estado', case when pa.atividade_status = 'recusada' then 'falta'
                     when dv.codigo_veredito = 'errado' then 'falta'
                     when dv.decisao = 'errado' and dv.tipo_detectado not in ('comprovativo_atividade_AT', 'certidao_permanente') then 'falta'
                     when dv.codigo_veredito = 'certo' then 'ok'
                     else 'analise' end,
      'detalhe', case when dv.codigo_veredito = 'errado' then dv.codigo_motivo
                      when dv.decisao = 'errado' and dv.tipo_detectado not in ('comprovativo_atividade_AT', 'certidao_permanente') then dv.motivo_pt
                      when pa.atividade_status = 'recusada' then coalesce(pa.motivo, 'O comprovativo foi recusado.') || ' Envia um comprovativo novo.'
                      when dv.codigo_veredito = 'certo' then 'Lemos: ' || array_to_string(dv.codigos_atividade, ', ') || '.'
                      else 'Precisas do CAE ' || coalesce(v_cods, 'certo') || '. Estamos a ver o teu comprovativo.' end,
      'codigos', to_jsonb(coalesce(dv.codigos_atividade, '{}'::text[]))));
    dv := null;
  end if;

  -- 2. Seguro de acidentes de trabalho (obrigatório para independentes).
  if v_exigir_seguro and exists (select 1 from unnest(papeis) p where v_seg_papeis ? p) then
    select pd.estado, pd.validade, pd.motivo into d from public.prestador_documentos pd
     where pd.user_id = p_uid and pd.tipo = 'seguro_acidentes_trabalho' and pd.estado <> 'substituido'
     order by pd.enviado_em desc limit 1;
    if not found and exists (select 1 from public.casa_documentos cd join public.casa_profissionais h on h.id = cd.profissional_id
                              where h.user_id = p_uid and cd.tipo = 'seguro_acidentes' and cd.estado = 'approved'
                                and (cd.validade is null or cd.validade >= current_date)) then
      itens := itens || jsonb_build_array(jsonb_build_object('chave', 'seguro_acidentes_trabalho',
        'rotulo', 'Seguro de acidentes de trabalho', 'estado', 'ok', 'detalhe', 'Aprovado na Casa & Manutenção.'));
    else
      itens := itens || jsonb_build_array(jsonb_build_object('chave', 'seguro_acidentes_trabalho',
        'rotulo', 'Seguro de acidentes de trabalho (trabalhador independente)',
        'estado', case when d.estado is null or d.estado = 'recusado' then 'falta'
                       when d.validade is not null and d.validade < current_date then 'falta'
                       when d.estado = 'ok' then 'ok' else 'analise' end,
        'detalhe', case when d.estado is null then 'É obrigatório por lei para quem trabalha por conta própria. Envia a apólice ou o certificado da seguradora.'
                        when d.estado = 'recusado' then d.motivo
                        when d.validade is not null and d.validade < current_date then 'O teu seguro acabou a ' || to_char(d.validade, 'DD/MM/YYYY') || '. Envia o novo.'
                        when d.validade is not null then 'Válido até ' || to_char(d.validade, 'DD/MM/YYYY') || '.'
                        else null end,
        'validade', d.validade));
    end if;
    d := null;
  end if;

  -- 3. Direito a trabalhar: pelo documento de identificação que o robô leu.
  select d3.tipo_detectado, d3.pais_documento into v_id_tipo, v_id_pais
    from public.documentos_verificacoes d3
   where d3.user_id = p_uid and d3.revertido_em is null and d3.tipo_documento_esperado = 'documento_identificacao'
     and d3.tipo_detectado is not null
   order by d3.id desc limit 1;
  if v_id_tipo = 'passaporte' and coalesce(v_id_pais, '') <> 'PT'
     or (v_id_tipo = 'cartao_cidadao' and v_id_pais = any(v_ue)) then
    select pd.estado, pd.validade, pd.motivo into d from public.prestador_documentos pd
     where pd.user_id = p_uid and pd.tipo = 'direito_trabalhar' and pd.estado <> 'substituido'
     order by pd.enviado_em desc limit 1;
    itens := itens || jsonb_build_array(jsonb_build_object('chave', 'direito_trabalhar',
      'rotulo', case when v_id_pais = any(v_ue) then 'Certificado de registo de cidadão da UE'
                     else 'Documento que te dá direito a trabalhar em Portugal' end,
      'estado', case when d.estado is null or d.estado = 'recusado' then 'falta'
                     when d.validade is not null and d.validade < current_date then 'falta'
                     when d.estado = 'ok' then 'ok' else 'analise' end,
      'detalhe', case when d.estado = 'recusado' then d.motivo
                      when d.estado is null and v_id_pais = any(v_ue) then 'Como o teu documento é de outro país da UE, precisas também do certificado de registo de cidadão da UE.'
                      when d.estado is null then 'O passaporte sozinho não chega: envia o título de residência da AIMA, o certificado CPLP, a proteção temporária ou o comprovativo de renovação.'
                      else null end));
    d := null;
  end if;

  -- 4. Carta de condução (estafeta de mota ou carro; lavagem: carta B).
  for r in select vehicle_type, birth_date from public.drivers
            where user_id = p_uid and deleted_at is null and coalesce(approval_status, '') <> 'rejected'
              and vehicle_type in ('motorcycle', 'car') loop
    v_precisa_carta := case when r.vehicle_type = 'motorcycle' then 'mota' else 'carro' end;
    v_idade := case when r.birth_date is null then null else extract(year from age(current_date, r.birth_date))::int end;
  end loop;
  if v_precisa_carta is null and 'lavagem' = any(papeis) then v_precisa_carta := 'B'; end if;
  if v_precisa_carta is not null then
    -- a carta pode ter sido enviada noutro sítio (ex.: no lugar do documento do veículo): vale o que o robô leu
    select d4.carta_categorias into v_cats from public.documentos_verificacoes d4
     where d4.user_id = p_uid and d4.revertido_em is null and d4.carta_categorias is not null
       and (d4.tipo_documento_esperado = 'carta_conducao' or d4.tipo_detectado = 'carta_conducao')
       and (d4.validade is null or d4.validade >= current_date)
     order by d4.id desc limit 1;
    select pd.estado, pd.validade, pd.motivo into d from public.prestador_documentos pd
     where pd.user_id = p_uid and pd.tipo = 'carta_conducao' and pd.estado <> 'substituido'
     order by pd.enviado_em desc limit 1;
    if d.estado is null and v_precisa_carta = 'B'
       and exists (select 1 from public.washers w where w.user_id = p_uid and jsonb_typeof(w.docs -> 'driving_license') = 'string') then
      d.estado := 'em_analise';
    end if;
    itens := itens || jsonb_build_array(jsonb_build_object('chave', 'carta_conducao',
      'rotulo', 'Carta de condução',
      'estado', case when (d.estado is null and v_cats is null) or d.estado = 'recusado' then 'falta'
                     when d.validade is not null and d.validade < current_date then 'falta'
                     when v_cats is not null and v_precisa_carta = 'mota'
                          and not (v_cats && array['A1','A2','A'] or ('B' = any(v_cats) and coalesce(v_idade, 0) >= 25)) then 'falta'
                     when v_cats is not null and v_precisa_carta in ('carro', 'B') and not ('B' = any(v_cats)) then 'falta'
                     when d.estado = 'ok' or v_cats is not null then 'ok' else 'analise' end,
      'detalhe', case when d.estado = 'recusado' then d.motivo
                      when v_precisa_carta = 'mota' then 'Para mota: carta A1, A2 ou A (com a B, só até 125 cc e a partir dos 25 anos).'
                      else 'Precisas de carta B válida.' end,
      'categorias', to_jsonb(v_cats)));
    d := null;
  end if;

  -- 5. Mochila térmica (estafetas).
  if 'estafeta' = any(papeis) then
    select pd.estado, pd.motivo into d from public.prestador_documentos pd
     where pd.user_id = p_uid and pd.tipo = 'mochila_termica' and pd.estado <> 'substituido'
     order by pd.enviado_em desc limit 1;
    itens := itens || jsonb_build_array(jsonb_build_object('chave', 'mochila_termica',
      'rotulo', 'Foto da mochila térmica',
      'estado', case when d.estado is null or d.estado = 'recusado' then 'falta' when d.estado = 'ok' then 'ok' else 'analise' end,
      'detalhe', case when d.estado = 'recusado' then d.motivo
                      else 'Tira uma foto da mochila aberta, a mostrar o isolamento, com o teu documento de identificação ao lado.' end));
  end if;

  return itens;
end $function$;

-- ── F. Prazos dos aprovados fora da regra ─────────────────────────────────────────────────────────
create table if not exists public.prestador_regra_prazos (
  user_id            uuid primary key references auth.users(id) on delete cascade,
  faltas             jsonb not null default '[]'::jsonb,
  primeiro_aviso_em  timestamptz,
  prazo_ate          date,
  lembretes_dias     integer[] not null default '{}',
  danilo_avisado_em  timestamptz,
  bloqueado_desde    timestamptz,
  resolvido_em       timestamptz,
  updated_at         timestamptz not null default now()
);
alter table public.prestador_regra_prazos enable row level security;
create policy prestador_regra_prazos_ler on public.prestador_regra_prazos for select
  using (user_id = (select auth.uid()) or public.is_admin());
grant select on public.prestador_regra_prazos to authenticated;

create or replace function public._prestador_regra_aprovado(p_uid uuid)
returns boolean
language sql
stable security definer
set search_path to 'public'
as $function$
  select exists (select 1 from public.drivers where user_id = p_uid and deleted_at is null and approval_status = 'approved'
                   and coalesce(vehicle_type, '') <> 'carro_passageiros')
      or exists (select 1 from public.cleaners where user_id = p_uid and approval_status = 'approved')
      or exists (select 1 from public.washers where user_id = p_uid and approval_status = 'approved')
      or exists (select 1 from public.service_providers where user_id = p_uid and approval_status = 'approved')
      or exists (select 1 from public.casa_profissionais where user_id = p_uid and approval_status = 'approved');
$function$;

-- true se a pessoa já passou o prazo e ainda tem coisas em falta (não pode ficar online).
create or replace function public._prestador_regra_bloqueado(p_uid uuid)
returns boolean
language sql
stable security definer
set search_path to 'public'
as $function$
  select coalesce((select p.prazo_ate < current_date and p.resolvido_em is null
                          and jsonb_array_length(p.faltas) > 0
                     from public.prestador_regra_prazos p where p.user_id = p_uid), false)
     and not public.is_demo_user(p_uid);
$function$;

create or replace function public.prestador_regra_varrer(p_avisar boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  u uuid;
  itens jsonb;
  v_faltas jsonb;
  p public.prestador_regra_prazos;
  v_prazo_dias int := coalesce((public._prestador_regra_def('atividade_codigo_prazo_dias') #>> '{}')::int, 30);
  v_dias int[] := coalesce((select array_agg(x::int) from jsonb_array_elements_text(public._prestador_regra_def('regra_lembretes_dias')) x), array[1,7,21,27]);
  v_antes int := coalesce((public._prestador_regra_def('regra_aviso_danilo_dias_antes') #>> '{}')::int, 3);
  v_dia int;
  v_lista text;
  v_nome text;
  n_avisos int := 0;
  n_fora int := 0;
  n_ok int := 0;
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and not public.is_admin() then
    raise exception 'sem_permissao' using errcode = '42501';
  end if;
  if not coalesce((public._prestador_regra_def('regra_varredura_ativa') #>> '{}')::boolean, true) then
    return jsonb_build_object('ok', true, 'parado', true);
  end if;

  for u in
    select distinct x.u from (
      select user_id as u from public.drivers where deleted_at is null and approval_status = 'approved' and coalesce(vehicle_type, '') <> 'carro_passageiros'
      union select user_id from public.cleaners where approval_status = 'approved'
      union select user_id from public.washers where approval_status = 'approved'
      union select user_id from public.service_providers where approval_status = 'approved'
      union select user_id from public.casa_profissionais where approval_status = 'approved'
      union select user_id from public.prestador_regra_prazos where resolvido_em is null
    ) x
    where x.u is not null and not public.is_demo_user(x.u)
  loop
    itens := public._prestador_regra_itens(u);
    select coalesce(jsonb_agg(i), '[]'::jsonb) into v_faltas from jsonb_array_elements(itens) i where i ->> 'estado' = 'falta';
    select * into p from public.prestador_regra_prazos where user_id = u;

    if jsonb_array_length(v_faltas) = 0 or not public._prestador_regra_aprovado(u) then
      if found and p.resolvido_em is null then
        update public.prestador_regra_prazos set faltas = v_faltas, resolvido_em = now(), updated_at = now() where user_id = u;
      end if;
      n_ok := n_ok + 1;
      continue;
    end if;

    n_fora := n_fora + 1;
    if not found then
      insert into public.prestador_regra_prazos (user_id, faltas) values (u, v_faltas) returning * into p;
    elsif p.resolvido_em is not null then
      -- voltou a faltar alguma coisa (ex.: seguro caducou): novo prazo
      update public.prestador_regra_prazos set faltas = v_faltas, resolvido_em = null, primeiro_aviso_em = null,
             prazo_ate = null, lembretes_dias = '{}', danilo_avisado_em = null, bloqueado_desde = null, updated_at = now()
       where user_id = u returning * into p;
    else
      update public.prestador_regra_prazos set faltas = v_faltas, updated_at = now() where user_id = u returning * into p;
    end if;

    if not coalesce(p_avisar, true) then continue; end if;

    if p.primeiro_aviso_em is null then
      update public.prestador_regra_prazos set primeiro_aviso_em = now(), prazo_ate = current_date + v_prazo_dias, updated_at = now()
       where user_id = u returning * into p;
    end if;
    v_dia := (current_date - (p.primeiro_aviso_em at time zone 'Europe/Lisbon')::date) + 1;
    select string_agg('- ' || (i ->> 'rotulo') || coalesce(': ' || nullif(i ->> 'detalhe', ''), ''), E'\n') into v_lista
      from jsonb_array_elements(v_faltas) i;

    if v_dia = any(v_dias) and not (v_dia = any(p.lembretes_dias)) and p.prazo_ate >= current_date then
      perform public._provider_atividade_avisar(u,
        case when v_dia = 1 then 'A tua conta precisa de documentos' else 'Lembrete: faltam documentos na tua conta' end,
        'A lei pede: ' || (select string_agg(i ->> 'rotulo', ', ') from jsonb_array_elements(v_faltas) i)
        || '. Tens até ' || to_char(p.prazo_ate, 'DD/MM/YYYY') || '. Toca aqui para enviar em "O que falta na tua conta".');
      perform public._robo_documentos_email(u, 'Bora: documentos em falta na tua conta (até ' || to_char(p.prazo_ate, 'DD/MM/YYYY') || ')',
        E'Olá!\n\nPara continuares a trabalhar na Bora, a lei pede estes documentos:\n' || v_lista
        || E'\n\nTens até ' || to_char(p.prazo_ate, 'DD/MM/YYYY')
        || E'. Abre a app Bora, vai a "O que falta na tua conta" e envia cada um. Depois desta data, sem os documentos, a conta fica sem poder ficar online.\n\nEquipa Bora');
      update public.prestador_regra_prazos set lembretes_dias = array_append(lembretes_dias, v_dia), updated_at = now() where user_id = u;
      n_avisos := n_avisos + 1;
    end if;

    if p.prazo_ate - current_date <= v_antes and p.prazo_ate >= current_date and p.danilo_avisado_em is null then
      v_nome := coalesce(public._robo_documentos_nome_conta(u), 'Um prestador');
      insert into public.lembretes_danilo (texto, link, quando, origem, urgente)
      values (v_nome || ': o prazo dos documentos acaba a ' || to_char(p.prazo_ate, 'DD/MM/YYYY') || '. Falta: '
              || (select string_agg(i ->> 'rotulo', ', ') from jsonb_array_elements(v_faltas) i) || '.',
              u::text, now(), 'regra-prazo-documentos', false);
      perform public.notify_admin_urgent_push('regra_prazo_documentos',
        v_nome || E': prazo dos documentos acaba a ' || to_char(p.prazo_ate, 'DD/MM/YYYY'),
        'prestador_regra_prazos', u::text, jsonb_build_object('user_id', u), '/admin/codigos-atividade');
      update public.prestador_regra_prazos set danilo_avisado_em = now() where user_id = u;
    end if;

    if p.prazo_ate < current_date and p.bloqueado_desde is null then
      update public.prestador_regra_prazos set bloqueado_desde = now() where user_id = u;
      perform public._provider_atividade_avisar(u, 'Não podes ficar online',
        'O prazo para enviares os documentos acabou. Envia o que falta em "O que falta na tua conta" e voltas a poder trabalhar.');
    end if;
  end loop;

  insert into public.e2e_log (fluxo, passo, estado, detalhe, device)
  values ('regra-prazo-documentos', 'varrer', 'ok', 'fora=' || n_fora || ' ok=' || n_ok || ' avisos=' || n_avisos
          || ' avisar=' || coalesce(p_avisar, true), 'servidor');
  return jsonb_build_object('ok', true, 'fora_da_regra', n_fora, 'em_regra', n_ok, 'avisos', n_avisos);
end $function$;

-- ── F. Ninguém fica online depois do prazo (exceto o admin no painel) ─────────────────────────────
create or replace function public.fn_prestador_regra_online()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_liga boolean;
begin
  if TG_TABLE_NAME in ('drivers', 'service_providers') then
    v_liga := coalesce((to_jsonb(NEW) ->> 'is_online')::boolean, false)
              and not coalesce((to_jsonb(OLD) ->> 'is_online')::boolean, false);
  else
    v_liga := coalesce((to_jsonb(NEW) ->> 'is_active')::boolean, false)
              and not coalesce((to_jsonb(OLD) ->> 'is_active')::boolean, false);
  end if;
  if not v_liga or NEW.user_id is null or public.is_admin() then return NEW; end if;
  if public._prestador_regra_bloqueado(NEW.user_id) then
    raise exception 'DOCUMENTOS_EM_FALTA: O prazo para enviares os documentos acabou. Envia o que falta em "O que falta na tua conta" e voltas a poder ficar online.'
      using errcode = 'P0001', hint = 'Envia os documentos em falta (código de atividade, seguro, direito a trabalhar, carta).';
  end if;
  return NEW;
end $function$;

create trigger trg_prestador_regra_online before update of is_online on public.drivers
  for each row execute function public.fn_prestador_regra_online();
create trigger trg_prestador_regra_online before update of is_online on public.service_providers
  for each row execute function public.fn_prestador_regra_online();
create trigger trg_prestador_regra_online before update of is_active on public.cleaners
  for each row execute function public.fn_prestador_regra_online();
create trigger trg_prestador_regra_online before update of is_active on public.washers
  for each row execute function public.fn_prestador_regra_online();
create trigger trg_prestador_regra_online before update of is_active on public.casa_profissionais
  for each row execute function public.fn_prestador_regra_online();

-- ── D. O botão Aprovar recusa quem tem o código errado (a exceção do admin continua) ───────────────
create or replace function public.admin_provider_atividade_decidir(p_user_id uuid, p_acao text, p_motivo text default null::text, p_avisar boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_row    public.provider_atividade;
  v_antes  text;
  v_depois text;
  v_motivo text := nullif(trim(coalesce(p_motivo, '')), '');
  v_aviso  jsonb := null;
  v_titulo text;
  v_corpo  text;
  v_cod    record;
begin
  if not public.is_admin() then raise exception 'admin_required' using errcode = '42501'; end if;
  if p_user_id is null then raise exception 'user_obrigatorio'; end if;
  if coalesce(array_length(public._provider_atividade_papeis(p_user_id), 1), 0) = 0
     and not exists (select 1 from public.provider_atividade where user_id = p_user_id) then
    raise exception 'nao_e_prestador';
  end if;
  v_row := public._provider_atividade_garantir(p_user_id);
  v_antes := v_row.atividade_status;
  v_depois := case p_acao
                when 'aprovar'       then 'aprovada'
                when 'recusar'       then 'recusada'
                when 'em_analise'    then 'em_analise'
                when 'pedir_de_novo' then 'por_enviar'
                else null end;
  if v_depois is null then raise exception 'acao_invalida: %', p_acao; end if;
  if p_acao = 'aprovar' and v_row.documento_path is null then raise exception 'sem_documento'; end if;
  if p_acao in ('recusar', 'pedir_de_novo') and v_motivo is null then raise exception 'motivo_obrigatorio'; end if;

  -- 08/12/2026 (cae-cadastro, bloco D): não se aprova um comprovativo com o código de atividade errado.
  -- Exceção do admin: admin_aprovar_prestador_excecao (marca bora.excecao_atividade só para esta pessoa).
  if p_acao = 'aprovar' and coalesce(current_setting('bora.excecao_atividade', true), '') <> p_user_id::text then
    select d.codigo_veredito, d.codigo_motivo_admin into v_cod
      from public.documentos_verificacoes d
     where d.user_id = p_user_id and d.campo = 'provider_atividade.documento_path' and d.path = v_row.documento_path
       and d.revertido_em is null and d.codigo_veredito is not null
     order by d.id desc limit 1;
    if v_cod.codigo_veredito = 'errado' then
      raise exception 'codigo_atividade_errado: %', coalesce(v_cod.codigo_motivo_admin, 'O comprovativo não tem o código de atividade certo para este papel.')
        using hint = 'Peça ao prestador o comprovativo com o CAE certo, ou use "Aprovar mesmo assim (exceção do admin)".';
    end if;
  end if;

  update public.provider_atividade
     set atividade_status = v_depois,
         decidido_em  = case when p_acao in ('aprovar', 'recusar') then now() else null end,
         decidido_por = case when p_acao in ('aprovar', 'recusar') then auth.uid() else null end,
         motivo       = v_motivo,
         updated_at   = now()
   where user_id = p_user_id
  returning * into v_row;

  perform public._provider_atividade_evento(p_user_id, 'decisao_' || p_acao, v_antes, v_depois, v_motivo,
    auth.uid(), 'admin', jsonb_build_object('via', coalesce(current_setting('bora.agente', true), 'painel')));
  perform public.log_admin_action('provider_atividade_' || p_acao, 'provider_atividade'::text, p_user_id::text,
    jsonb_build_object('antes', v_antes, 'depois', v_depois, 'motivo', v_motivo,
                       'via', coalesce(current_setting('bora.agente', true), 'painel')));

  if coalesce(p_avisar, true) and p_acao in ('aprovar', 'recusar', 'pedir_de_novo') then
    if p_acao = 'aprovar' then
      v_titulo := 'Comprovativo de atividade aprovado';
      v_corpo  := 'Obrigado! O teu comprovativo de atividade nas Finanças está aprovado.';
    elsif p_acao = 'recusar' then
      select t.titulo, t.corpo into v_titulo, v_corpo from public._provider_atividade_texto_lembrete(v_row) t;
    else
      v_titulo := 'Envia de novo o comprovativo de atividade';
      v_corpo  := v_motivo || '. Toca aqui para enviar o comprovativo pela app.';
    end if;
    v_aviso := public._provider_atividade_avisar(p_user_id, v_titulo, v_corpo);
  end if;

  return jsonb_build_object('ok', true, 'antes', v_antes, 'depois', v_depois, 'aviso', v_aviso);
end $function$;

-- O papel só se aprova com a atividade aprovada E sem nada da regra em falta (candidaturas novas).
-- Exceção do admin igual à da atividade.
create or replace function public.fn_regra_antes_de_aprovar()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_faltas text;
begin
  if NEW.user_id is null then return NEW; end if;
  if coalesce(current_setting('bora.excecao_atividade', true), '') = NEW.user_id::text and public.is_admin() then
    return NEW;
  end if;
  if TG_TABLE_NAME = 'drivers' and coalesce(NEW.vehicle_type, '') = 'carro_passageiros' then return NEW; end if;
  if public.is_demo_user(NEW.user_id) then return NEW; end if;
  select string_agg(i ->> 'rotulo', ', ') into v_faltas
    from jsonb_array_elements(public._prestador_regra_itens(NEW.user_id)) i
   where i ->> 'estado' = 'falta';
  if v_faltas is not null then
    raise exception 'regra_documentos_em_falta: %', v_faltas
      using hint = 'Falta isto para aprovar (código de atividade certo, seguro de acidentes de trabalho, direito a trabalhar, carta, mochila). Ou use "Aprovar mesmo assim (exceção do admin)".';
  end if;
  return NEW;
end $function$;

create trigger trg_regra_antes_de_aprovar before update of approval_status on public.drivers
  for each row when (NEW.approval_status = 'approved' and OLD.approval_status is distinct from 'approved')
  execute function public.fn_regra_antes_de_aprovar();
create trigger trg_regra_antes_de_aprovar before update of approval_status on public.cleaners
  for each row when (NEW.approval_status = 'approved' and OLD.approval_status is distinct from 'approved')
  execute function public.fn_regra_antes_de_aprovar();
create trigger trg_regra_antes_de_aprovar before update of approval_status on public.washers
  for each row when (NEW.approval_status = 'approved' and OLD.approval_status is distinct from 'approved')
  execute function public.fn_regra_antes_de_aprovar();
create trigger trg_regra_antes_de_aprovar before update of approval_status on public.service_providers
  for each row when (NEW.approval_status = 'approved' and OLD.approval_status is distinct from 'approved')
  execute function public.fn_regra_antes_de_aprovar();
create trigger trg_regra_antes_de_aprovar before update of approval_status on public.casa_profissionais
  for each row when (NEW.approval_status = 'approved' and OLD.approval_status is distinct from 'approved')
  execute function public.fn_regra_antes_de_aprovar();

-- ── G. O que a app pede (sessão do próprio) ───────────────────────────────────────────────────────
create or replace function public.minhas_regras_atividade()
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  papeis jsonb;
  p public.prestador_regra_prazos;
begin
  if v_uid is null then raise exception 'sem_sessao' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'papel', x.papel, 'oficio', x.oficio, 'rotulo', public._atividade_papel_rotulo(x.papel, x.oficio),
           'codigos', (select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'label', a.label_pt, 'curto', a.curto_pt, 'nivel', a.nivel)
                                                 order by (a.nivel = 'certo') desc, a.ordem), '[]'::jsonb)
                         from public.activity_codes_allowed a
                        where a.papel = x.papel and a.accepted and a.nivel in ('certo', 'aceite') and a.match = 'exato'
                          and (a.oficio is null or a.oficio = x.oficio)))), '[]'::jsonb)
    into papeis
    from public._atividade_papeis_regra(v_uid) x;
  select * into p from public.prestador_regra_prazos where user_id = v_uid and resolvido_em is null;
  return jsonb_build_object('papeis', papeis, 'itens', public._prestador_regra_itens(v_uid),
    'prazo_ate', p.prazo_ate, 'bloqueado', public._prestador_regra_bloqueado(v_uid),
    'caminho_financas', 'No Portal das Finanças: Atividade > Alteração de atividade (ou Início de atividade). É grátis e fica feito na hora.');
end $function$;

-- ── H. Painel: aprovados fora da regra e a ficha de cada um ───────────────────────────────────────
create or replace function public.admin_prestadores_regra(p_filtro text default 'fora')
returns table(user_id uuid, nome text, email text, papeis text[], aprovado boolean, faltas jsonb, itens jsonb,
              prazo_ate date, dias_restantes integer, bloqueado boolean, primeiro_aviso_em timestamptz,
              codigos text[], codigo_veredito text, codigo_motivo_admin text)
language plpgsql
stable security definer
set search_path to 'public'
as $function$
begin
  perform public._admin_op_guard();
  return query
  with gente as (
    select distinct x.u from (
      select d.user_id as u from public.drivers d where d.deleted_at is null and coalesce(d.vehicle_type, '') <> 'carro_passageiros' and d.approval_status in ('approved','pending')
      union select c.user_id from public.cleaners c where c.approval_status in ('approved','pending')
      union select w.user_id from public.washers w where w.approval_status in ('approved','pending')
      union select s.user_id from public.service_providers s where s.approval_status in ('approved','pending')
      union select h.user_id from public.casa_profissionais h where h.approval_status in ('approved','pending')
    ) x where x.u is not null and not public.is_demo_user(x.u)
  ), b as (
    select g.u, public._prestador_regra_itens(g.u) as it, public._prestador_regra_aprovado(g.u) as aprov
      from gente g
  )
  select b.u, public._robo_documentos_nome_conta(b.u), au.email::text,
         (select array_agg(distinct y.papel) from public._atividade_papeis_regra(b.u) y),
         b.aprov,
         (select coalesce(jsonb_agg(i), '[]'::jsonb) from jsonb_array_elements(b.it) i where i ->> 'estado' = 'falta'),
         b.it, p.prazo_ate,
         case when p.prazo_ate is null then null else (p.prazo_ate - current_date) end,
         public._prestador_regra_bloqueado(b.u), p.primeiro_aviso_em,
         dv.codigos_atividade, dv.codigo_veredito, dv.codigo_motivo_admin
    from b
    left join auth.users au on au.id = b.u
    left join public.prestador_regra_prazos p on p.user_id = b.u and p.resolvido_em is null
    left join lateral (
      select d.codigos_atividade, d.codigo_veredito, d.codigo_motivo_admin from public.documentos_verificacoes d
       where d.user_id = b.u and d.campo = 'provider_atividade.documento_path' and d.revertido_em is null and d.codigo_veredito is not null
       order by d.id desc limit 1) dv on true
   where case coalesce(p_filtro, 'fora')
           when 'fora' then b.aprov and exists (select 1 from jsonb_array_elements(b.it) i where i ->> 'estado' = 'falta')
           when 'candidatos' then not b.aprov
           else true end
   order by p.prazo_ate nulls last, 2;
end $function$;

create or replace function public.admin_prestador_regra_ficha(p_user_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  dv jsonb;
  docs jsonb;
  p public.prestador_regra_prazos;
begin
  perform public._admin_op_guard();
  select to_jsonb(x) into dv from (
    select d.id, d.created_at, d.modo, d.decisao, d.motivo_pt, d.codigos_atividade, d.extra -> 'codigos' as codigos_detalhe,
           d.atividade_data_documento, d.atividade_data_inicio, d.atividade_cessada, d.atividade_morada_pt,
           d.codigo_veredito, d.codigo_motivo, d.codigo_motivo_admin, d.codigo_que_falta, d.confianca, d.modelo
      from public.documentos_verificacoes d
     where d.user_id = p_user_id and d.tipo_documento_esperado = 'comprovativo_atividade_AT' and d.revertido_em is null
     order by d.id desc limit 1) x;
  select coalesce(jsonb_agg(to_jsonb(y) order by y.enviado_em desc), '[]'::jsonb) into docs from (
    select pd.id, pd.tipo, pd.estado, pd.validade, pd.motivo, pd.enviado_em, pd.storage_path,
           (select jsonb_build_object('decisao', d.decisao, 'motivo', d.motivo_pt, 'categorias', d.carta_categorias, 'extra', d.extra)
              from public.documentos_verificacoes d
             where d.user_id = pd.user_id and d.path = pd.storage_path and d.revertido_em is null order by d.id desc limit 1) as robo
      from public.prestador_documentos pd where pd.user_id = p_user_id and pd.estado <> 'substituido') y;
  select * into p from public.prestador_regra_prazos where user_id = p_user_id;
  return jsonb_build_object('comprovativo', dv, 'documentos', docs, 'itens', public._prestador_regra_itens(p_user_id),
    'prazo_ate', p.prazo_ate, 'primeiro_aviso_em', p.primeiro_aviso_em, 'lembretes_dias', to_jsonb(p.lembretes_dias),
    'bloqueado', public._prestador_regra_bloqueado(p_user_id), 'resolvido_em', p.resolvido_em);
end $function$;
