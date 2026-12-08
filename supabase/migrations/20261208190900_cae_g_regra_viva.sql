-- 08/12/2026 cae-cadastro, migração G (feita pela Claude.ai por MCP): regra viva.
-- O veredito do código de atividade passa a ser recalculado a partir de activity_codes_allowed
-- (com os códigos que o robô leu), em vez de usar o valor gravado no dia da leitura.
-- Assim, mudar a tabela (ex.: 1519 aceite) vale logo para todos. Seguro continua opcional
-- (exigir_seguro_at=false). Títulos da Casa por ofício (DGEG eletricidade/gás, IMPIC) entram na lista do que falta.

create or replace function public._atividade_veredito_vivo(p_uid uuid, p_path text default null)
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  dv record;
  v jsonb;
  v_path text := p_path;
begin
  if v_path is null then
    select pa.documento_path into v_path from public.provider_atividade pa where pa.user_id = p_uid;
  end if;
  if v_path is null then return null; end if;
  select d.id, d.codigos_atividade, d.atividade_data_documento, d.atividade_cessada, d.atividade_morada_pt,
         d.codigo_veredito, d.codigo_motivo, d.codigo_motivo_admin, d.codigo_que_falta, d.decisao, d.motivo_pt, d.tipo_detectado
    into dv
    from public.documentos_verificacoes d
   where d.user_id = p_uid and d.campo = 'provider_atividade.documento_path' and d.path = v_path
     and d.revertido_em is null and (d.modelo is not null or d.codigo_veredito is not null)
   order by d.id desc limit 1;
  if not found then return null; end if;
  if coalesce(array_length(dv.codigos_atividade, 1), 0) > 0 or coalesce(dv.atividade_cessada, false) then
    v := public._atividade_veredito_conta(p_uid, dv.codigos_atividade, dv.atividade_data_documento, dv.atividade_cessada, dv.atividade_morada_pt);
    return jsonb_build_object('fonte', 'tabela', 'verificacao_id', dv.id,
      'estado', case v ->> 'estado' when 'certo' then 'certo' when 'errado' then 'errado' else 'duvida' end,
      'motivo_pt', v ->> 'motivo_pt', 'motivo_admin', v ->> 'motivo_admin', 'codigo_que_falta', v ->> 'codigo_que_falta',
      'aceite', exists (select 1 from jsonb_array_elements(coalesce(v -> 'detalhes', '[]'::jsonb)) x where x ->> 'nivel' = 'aceite'),
      'codigos', to_jsonb(coalesce(dv.codigos_atividade, '{}'::text[])),
      'decisao', dv.decisao, 'motivo_doc', dv.motivo_pt, 'tipo_detectado', dv.tipo_detectado);
  end if;
  return jsonb_build_object('fonte', 'gravado', 'verificacao_id', dv.id, 'estado', dv.codigo_veredito,
    'motivo_pt', dv.codigo_motivo, 'motivo_admin', dv.codigo_motivo_admin, 'codigo_que_falta', dv.codigo_que_falta,
    'aceite', false, 'codigos', to_jsonb(coalesce(dv.codigos_atividade, '{}'::text[])),
    'decisao', dv.decisao, 'motivo_doc', dv.motivo_pt, 'tipo_detectado', dv.tipo_detectado);
end $$;

revoke all on function public._atividade_veredito_vivo(uuid, text) from public, anon, authenticated;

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
  v_vivo jsonb;
  v_lidos text;
  d record;
  r record;
  v_cods text;
  v_ue text[] := array['AT','BE','BG','CY','CZ','DE','DK','EE','ES','FI','FR','GR','HR','HU','IE','IT','LT','LU','LV','MT','NL','PL','RO','SE','SI','SK','IS','LI','NO','CH'];
  v_seg_papeis jsonb := coalesce(public._prestador_regra_def('papeis_seguro_at'), '["estafeta","limpeza","lavagem","casa"]'::jsonb);
  v_exigir_seguro boolean := coalesce((public._prestador_regra_def('exigir_seguro_at') #>> '{}')::boolean, false);
  v_precisa_carta text;  -- null = não precisa; 'mota' | 'carro' | 'B'
  v_idade int;
  v_cats text[];
  v_id_tipo text;
  v_id_pais text;
begin
  select array_agg(distinct x.papel) into papeis from public._atividade_papeis_regra(p_uid) x;
  if papeis is null then return itens; end if;

  -- 1. Código de atividade certo (regra viva: recalculado a partir de activity_codes_allowed).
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
    v_vivo := public._atividade_veredito_vivo(p_uid, pa.documento_path);
    select string_agg(x, ', ') into v_lidos from jsonb_array_elements_text(coalesce(v_vivo -> 'codigos', '[]'::jsonb)) x;
    itens := itens || jsonb_build_array(jsonb_build_object('chave', 'codigo_atividade',
      'rotulo', 'Código de atividade (CAE) certo nas Finanças',
      'estado', case when pa.atividade_status = 'recusada' then 'falta'
                     when v_vivo ->> 'estado' = 'errado' then 'falta'
                     when v_vivo ->> 'decisao' = 'errado' and (v_vivo ->> 'tipo_detectado') not in ('comprovativo_atividade_AT', 'certidao_permanente') then 'falta'
                     when v_vivo ->> 'estado' = 'certo' then 'ok'
                     else 'analise' end,
      'detalhe', case when v_vivo ->> 'estado' = 'errado' then v_vivo ->> 'motivo_pt'
                      when v_vivo ->> 'decisao' = 'errado' and (v_vivo ->> 'tipo_detectado') not in ('comprovativo_atividade_AT', 'certidao_permanente') then v_vivo ->> 'motivo_doc'
                      when pa.atividade_status = 'recusada' then coalesce(pa.motivo, 'O comprovativo foi recusado.') || ' Envia um comprovativo novo.'
                      when v_vivo ->> 'estado' = 'certo' and coalesce((v_vivo ->> 'aceite')::boolean, false)
                        then 'Lemos: ' || coalesce(v_lidos, '') || '. Serve. Recomendamos acrescentar o CAE ' || coalesce(v_cods, 'certo') || ' nas Finanças.'
                      when v_vivo ->> 'estado' = 'certo' then 'Lemos: ' || coalesce(v_lidos, '') || '.'
                      else 'Precisas do CAE ' || coalesce(v_cods, 'certo') || '. Estamos a ver o teu comprovativo.' end,
      'aceite', coalesce((v_vivo ->> 'aceite')::boolean, false),
      'codigos', coalesce(v_vivo -> 'codigos', '[]'::jsonb)));
  end if;

  -- 2. Seguro de acidentes de trabalho: só quando o Danilo ligar exigir_seguro_at.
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
    d := null;
  end if;

  -- 6. Títulos da Casa & Manutenção por ofício (continuam obrigatórios): DGEG eletricidade/gás, IMPIC.
  for r in select distinct po.oficio, o.nome, o.documento_exigido
             from public.casa_profissionais h
             join public.casa_profissional_oficios po on po.profissional_id = h.id
             join public.casa_oficios o on o.codigo = po.oficio
            where h.user_id = p_uid and h.approval_status <> 'rejected' and coalesce(po.estado, '') <> 'rejected'
              and o.documento_exigido is not null loop
    d := null;
    select cd.estado, cd.validade, cd.motivo into d
      from public.casa_documentos cd join public.casa_profissionais h2 on h2.id = cd.profissional_id
     where h2.user_id = p_uid and cd.tipo = r.documento_exigido
     order by (cd.estado = 'approved') desc, cd.created_at desc limit 1;
    itens := itens || jsonb_build_array(jsonb_build_object('chave', 'titulo_' || r.oficio,
      'rotulo', case r.documento_exigido
                  when 'dgeg_eletricidade' then 'Credencial da DGEG de eletricista (' || r.nome || ')'
                  when 'dgeg_gas' then 'Credencial da DGEG de técnico de gás (' || r.nome || ')'
                  when 'impic' then 'Alvará ou certificado do IMPIC (' || r.nome || ')'
                  else 'Título profissional (' || r.nome || ')' end,
      'estado', case when d.estado is null or d.estado = 'rejected' then 'falta'
                     when d.validade is not null and d.validade < current_date then 'falta'
                     when d.estado = 'approved' then 'ok' else 'analise' end,
      'detalhe', case when d.estado = 'rejected' then d.motivo
                      when d.validade is not null and d.validade < current_date then 'O teu título acabou a ' || to_char(d.validade, 'DD/MM/YYYY') || '. Envia o novo.'
                      when d.estado is null then 'Para fazer ' || lower(r.nome) || ' é obrigatório por lei. Envia o título na Casa & Manutenção.'
                      else null end,
      'validade', d.validade));
  end loop;

  return itens;
end $function$;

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
  v_vivo   jsonb;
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

  -- 08/12/2026 (cae-cadastro, blocos D e G): não se aprova um comprovativo com o código de atividade errado,
  -- conferido com a tabela de códigos de hoje (regra viva). Exceção do admin: admin_aprovar_prestador_excecao.
  if p_acao = 'aprovar' and coalesce(current_setting('bora.excecao_atividade', true), '') <> p_user_id::text then
    v_vivo := public._atividade_veredito_vivo(p_user_id, v_row.documento_path);
    if v_vivo ->> 'estado' = 'errado' then
      raise exception 'codigo_atividade_errado: %', coalesce(v_vivo ->> 'motivo_admin', 'O comprovativo não tem o código de atividade certo para este papel.')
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
  vv jsonb;
begin
  perform public._admin_op_guard();
  select to_jsonb(x) into dv from (
    select d.id, d.created_at, d.modo, d.decisao, d.motivo_pt, d.codigos_atividade, d.extra -> 'codigos' as codigos_detalhe,
           d.atividade_data_documento, d.atividade_data_inicio, d.atividade_cessada, d.atividade_morada_pt,
           d.codigo_veredito, d.codigo_motivo, d.codigo_motivo_admin, d.codigo_que_falta, d.confianca, d.modelo
      from public.documentos_verificacoes d
     where d.user_id = p_user_id and d.tipo_documento_esperado = 'comprovativo_atividade_AT' and d.revertido_em is null
     order by d.id desc limit 1) x;
  vv := public._atividade_veredito_vivo(p_user_id, null);
  if dv is not null and vv is not null and vv ->> 'fonte' = 'tabela' and (dv ->> 'id')::bigint = (vv ->> 'verificacao_id')::bigint then
    dv := dv || jsonb_build_object('codigo_veredito', vv ->> 'estado', 'codigo_motivo', vv ->> 'motivo_pt',
                                   'codigo_motivo_admin', vv ->> 'motivo_admin', 'codigo_que_falta', vv ->> 'codigo_que_falta',
                                   'codigo_aceite', vv -> 'aceite', 'veredito_fonte', 'tabela de hoje');
  end if;
  select coalesce(jsonb_agg(to_jsonb(y) order by y.enviado_em desc), '[]'::jsonb) into docs from (
    select pd.id, pd.tipo, pd.estado, pd.validade, pd.motivo, pd.enviado_em, pd.storage_path,
           (select jsonb_build_object('decisao', d.decisao, 'motivo', d.motivo_pt, 'categorias', d.carta_categorias, 'extra', d.extra)
              from public.documentos_verificacoes d
             where d.user_id = pd.user_id and d.path = pd.storage_path and d.revertido_em is null order by d.id desc limit 1) as robo
      from public.prestador_documentos pd where pd.user_id = p_user_id and pd.estado <> 'substituido') y;
  select * into p from public.prestador_regra_prazos where user_id = p_user_id;
  return jsonb_build_object('comprovativo', dv, 'veredito_vivo', vv, 'documentos', docs, 'itens', public._prestador_regra_itens(p_user_id),
    'prazo_ate', p.prazo_ate, 'primeiro_aviso_em', p.primeiro_aviso_em, 'lembretes_dias', to_jsonb(p.lembretes_dias),
    'bloqueado', public._prestador_regra_bloqueado(p_user_id), 'resolvido_em', p.resolvido_em);
end $function$;

create or replace function public.admin_prestadores_regra(p_filtro text default 'fora'::text)
 returns table(user_id uuid, nome text, email text, papeis text[], aprovado boolean, faltas jsonb, itens jsonb, prazo_ate date, dias_restantes integer, bloqueado boolean, primeiro_aviso_em timestamp with time zone, codigos text[], codigo_veredito text, codigo_motivo_admin text)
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
    select g.u, public._prestador_regra_itens(g.u) as it, public._prestador_regra_aprovado(g.u) as aprov,
           public._atividade_veredito_vivo(g.u, null) as vv
      from gente g
  )
  select b.u, public._robo_documentos_nome_conta(b.u), au.email::text,
         (select array_agg(distinct y.papel) from public._atividade_papeis_regra(b.u) y),
         b.aprov,
         (select coalesce(jsonb_agg(i), '[]'::jsonb) from jsonb_array_elements(b.it) i where i ->> 'estado' = 'falta'),
         b.it, p.prazo_ate,
         case when p.prazo_ate is null then null else (p.prazo_ate - current_date) end,
         public._prestador_regra_bloqueado(b.u), p.primeiro_aviso_em,
         case when b.vv is null then null else array(select jsonb_array_elements_text(coalesce(b.vv -> 'codigos', '[]'::jsonb))) end,
         b.vv ->> 'estado', b.vv ->> 'motivo_admin'
    from b
    left join auth.users au on au.id = b.u
    left join public.prestador_regra_prazos p on p.user_id = b.u and p.resolvido_em is null
   where case coalesce(p_filtro, 'fora')
           when 'fora' then b.aprov and exists (select 1 from jsonb_array_elements(b.it) i where i ->> 'estado' = 'falta')
           when 'candidatos' then not b.aprov
           else true end
   order by p.prazo_ate nulls last, 2;
end $function$;

-- Alinha o valor gravado com a regra de hoje (quem lê a coluna diretamente vê o mesmo).
update public.documentos_verificacoes v
   set codigo_veredito = x.estado,
       codigo_motivo = case when x.estado = 'errado' then x.motivo_pt else null end,
       codigo_motivo_admin = x.motivo_admin
  from (
    select d.id, (public._atividade_veredito_conta(d.user_id, d.codigos_atividade, d.atividade_data_documento, d.atividade_cessada, d.atividade_morada_pt)) as j
      from public.documentos_verificacoes d
     where d.campo = 'provider_atividade.documento_path' and d.revertido_em is null
       and coalesce(array_length(d.codigos_atividade, 1), 0) > 0
  ) y
  cross join lateral (select case y.j ->> 'estado' when 'certo' then 'certo' when 'errado' then 'errado' else 'duvida' end as estado,
                             y.j ->> 'motivo_pt' as motivo_pt, y.j ->> 'motivo_admin' as motivo_admin) x
 where v.id = y.id and v.codigo_veredito is distinct from x.estado and v.codigo_veredito in ('certo', 'errado');
