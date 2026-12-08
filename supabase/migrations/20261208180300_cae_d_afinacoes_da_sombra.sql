-- Missão cae-cadastro-2026-12-08 · afinações depois da releitura em sombra (bloco E).
-- 1. _atividade_veredito_conta: "sem regra" (só TVDE) antes da morada.
-- 2. _prestador_regra_itens: documento errado no lugar do comprovativo = falta; a carta vale onde quer
--    que o robô a tenha lido (ex.: enviada no lugar do documento do veículo).
-- 3. parceiro_documentos_estado devolve os sócios já declarados.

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
