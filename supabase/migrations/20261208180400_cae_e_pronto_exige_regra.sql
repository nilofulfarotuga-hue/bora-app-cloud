-- Missão cae-cadastro-2026-12-08 · correção depois de ligar o robô (18:00).
-- O aviso "tem tudo certo, falta só aprovares" usava só a lista antiga (_robo_documentos_faltas) e saiu para
-- um candidato a quem faltam o seguro, a carta e a mochila. Agora:
--  1. _robo_documentos_faltas junta o que a lei pede (_prestador_regra_itens com estado 'falta');
--  2. _robo_documentos_pronto só diz "pronto" com o código de atividade certo e nada em falta;
--  3. o "ok" do robô a um documento novo conta como em dia (o robô valida o ficheiro, não aprova a pessoa).

create or replace function public._prestador_doc_robo(p_uid uuid, p_path text)
returns text
language sql
stable security definer
set search_path to 'public'
as $function$
  select d.decisao from public.documentos_verificacoes d
   where d.user_id = p_uid and d.path = p_path and d.revertido_em is null and d.modelo is not null
   order by d.id desc limit 1;
$function$;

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
    select case when pd.estado = 'em_analise' and public._prestador_doc_robo(pd.user_id, pd.storage_path) = 'ok' then 'ok' else pd.estado end,
           pd.validade, pd.motivo into d from public.prestador_documentos pd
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
    select case when pd.estado = 'em_analise' and public._prestador_doc_robo(pd.user_id, pd.storage_path) = 'ok' then 'ok' else pd.estado end,
           pd.validade, pd.motivo into d from public.prestador_documentos pd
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
    select case when pd.estado = 'em_analise' and public._prestador_doc_robo(pd.user_id, pd.storage_path) = 'ok' then 'ok' else pd.estado end,
           pd.validade, pd.motivo into d from public.prestador_documentos pd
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
    select case when pd.estado = 'em_analise' and public._prestador_doc_robo(pd.user_id, pd.storage_path) = 'ok' then 'ok' else pd.estado end,
           pd.motivo into d from public.prestador_documentos pd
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

create or replace function public._robo_documentos_faltas(p_user_id uuid)
returns text[]
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  f text[] := '{}';
  r record;
  a record;
  cfg record;
  quer_atividade boolean := false;
  obrig boolean;
  x jsonb;
begin
  for r in select vehicle_type, photo_url, registration_selfie_url, document_photo_url, document_number, vehicle_photo_url, license_plate
             from public.drivers
            where user_id = p_user_id and deleted_at is null and approval_status = 'pending'
              and coalesce(vehicle_type, '') <> 'carro_passageiros'
  loop
    quer_atividade := true;
    if nullif(btrim(coalesce(r.photo_url, '')), '') is null and nullif(btrim(coalesce(r.registration_selfie_url, '')), '') is null then
      f := array_append(f, 'foto pessoal (selfie)'::text); end if;
    if nullif(btrim(coalesce(r.document_photo_url, '')), '') is null then f := array_append(f, 'foto do documento'::text); end if;
    if nullif(btrim(coalesce(r.document_number, '')), '') is null then f := array_append(f, 'número do documento'::text); end if;
    if coalesce(r.vehicle_type, '') <> 'bicycle' then
      if nullif(btrim(coalesce(r.vehicle_photo_url, '')), '') is null then f := array_append(f, 'foto do veículo'::text); end if;
      if nullif(btrim(coalesce(r.license_plate, '')), '') is null then f := array_append(f, 'matrícula'::text); end if;
    end if;
  end loop;

  for r in select photo_url, docs from public.cleaners where user_id = p_user_id and approval_status = 'pending' loop
    quer_atividade := true;
    if nullif(btrim(coalesce(r.photo_url, '')), '') is null then f := array_append(f, 'foto de perfil'::text); end if;
    if nullif(btrim(case when jsonb_typeof(r.docs -> 'id_doc') = 'string' then r.docs ->> 'id_doc' else '' end), '') is null then
      f := array_append(f, 'documento de identificação'::text); end if;
  end loop;

  for r in select photo_url, docs from public.washers where user_id = p_user_id and approval_status = 'pending' loop
    quer_atividade := true;
    if nullif(btrim(coalesce(r.photo_url, '')), '') is null then f := array_append(f, 'foto de perfil'::text); end if;
    if nullif(btrim(case when jsonb_typeof(r.docs -> 'id_doc') = 'string' then r.docs ->> 'id_doc' else '' end), '') is null then
      f := array_append(f, 'documento de identificação'::text); end if;
    if nullif(btrim(case when jsonb_typeof(r.docs -> 'driving_license') = 'string' then r.docs ->> 'driving_license' else '' end), '') is null then
      f := array_append(f, 'carta de condução'::text); end if;
  end loop;

  if exists (select 1 from public.service_providers where user_id = p_user_id and approval_status = 'pending') then
    quer_atividade := true;
  end if;
  if exists (select 1 from public.casa_profissionais where user_id = p_user_id and approval_status = 'pending') then
    quer_atividade := true;
  end if;

  if quer_atividade then
    select * into cfg from public._provider_atividade_config();
    select * into a from public.provider_atividade where user_id = p_user_id;
    obrig := coalesce(a.obrigatoria,
      coalesce(cfg.ligado, false) and cfg.corte is not null
        and coalesce(public._provider_atividade_ultima_candidatura(p_user_id) >= cfg.corte, false));
    if obrig and (a.documento_path is null or a.atividade_status = 'recusada') then
      f := array_append(f, 'comprovativo de atividade'::text);
    end if;
    -- 08/12/2026 (cae-cadastro): o que a lei pede (código certo, seguro, direito a trabalhar, carta, mochila).
    for x in select * from jsonb_array_elements(public._prestador_regra_itens(p_user_id)) loop
      if x ->> 'estado' <> 'falta' then continue; end if;
      if x ->> 'chave' = 'codigo_atividade' then
        if 'comprovativo de atividade' = any(f) then continue; end if;
        f := array_append(f, 'código de atividade (CAE) certo no comprovativo'::text);
      elsif x ->> 'chave' = 'carta_conducao' and 'carta de condução' = any(f) then
        continue;
      else
        f := array_append(f, lower(left(x ->> 'rotulo', 1)) || substr(x ->> 'rotulo', 2));
      end if;
    end loop;
  end if;
  return f;
end
$function$;

create or replace function public._robo_documentos_pronto(p_uid uuid)
returns boolean
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  al jsonb := public._robo_documentos_alvos(p_uid);
  x jsonb;
  v text;
  st text;
  n integer := 0;
begin
  if not coalesce((al ->> 'pendente')::boolean, false) then return false; end if;
  if coalesce(array_length(public._robo_documentos_faltas(p_uid), 1), 0) > 0 then return false; end if;
  -- 08/12/2026 (cae-cadastro): só "pronto" com o código de atividade certo e nada da regra em falta.
  if exists (select 1 from jsonb_array_elements(public._prestador_regra_itens(p_uid)) i
              where i ->> 'estado' = 'falta' or (i ->> 'chave' = 'codigo_atividade' and i ->> 'estado' <> 'ok')) then
    return false;
  end if;
  for x in select * from jsonb_array_elements(al -> 'alvos') loop
    if x ->> 'campo' like 'restaurants.%' then continue; end if;
    if x ->> 'campo' = 'provider_atividade.documento_path' then
      select atividade_status into st from public.provider_atividade where user_id = p_uid;
      if st = 'aprovada' then n := n + 1; continue; end if;
    end if;
    select dv.decisao into v from public.documentos_verificacoes dv
     where dv.user_id = p_uid and dv.campo = x ->> 'campo' and dv.path = x ->> 'path' and dv.revertido_em is null
     order by dv.id desc limit 1;
    if v is distinct from 'ok' then return false; end if;
    n := n + 1;
  end loop;
  return n > 0;
end
$function$;

