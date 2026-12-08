-- Missão cae-cadastro-2026-12-08 · Bloco A
-- Tabela única dos códigos de atividade (CAE-Rev.4 / Rev.3 e CIRS) por papel e ofício.
-- Fontes (verificadas pela Claude.ai a 08/12/2026): anexo do DL 9/2025 (CAE-Rev.4, em vigor desde
-- 01/01/2025); doutrina da AT sobre o CIRS 1519 (residual); DL 307/2007 + Portaria 1427/2007 (farmácias);
-- Lei 41/2015 (IMPIC); DL 96/2017 + Lei 14/2015 (eletricidade); Lei 15/2015 (gás).
--
-- nivel: certo = o código que se pede; aceite = também serve; antigo = Rev.3, só em comprovativo
-- emitido antes de 2025; nao_serve = não serve sozinho (ex.: CIRS 1519).
-- match: exato, ou prefixo (parceiros: código compatível com a categoria da loja).
-- cleaner_activity_codes fica como estava (não se apaga nada) e deixa de ser lida: as funções
-- admin_cleaners_activity_status e admin_set_cleaner_activity_code passam a usar esta tabela (gémeos).

create table if not exists public.activity_codes_allowed (
  id          bigserial primary key,
  papel       text not null check (papel in ('estafeta','limpeza','lavagem','casa','servicos','parceiro')),
  oficio      text,
  code        text not null check (code ~ '^[0-9]{2,5}$'),
  match       text not null default 'exato' check (match in ('exato','prefixo')),
  kind        text not null default 'cae' check (kind in ('cae','cirs')),
  revisao     text check (revisao in ('rev4','rev3')),
  label_pt    text not null,
  curto_pt    text,
  nivel       text not null check (nivel in ('certo','aceite','antigo','nao_serve')),
  accepted    boolean not null default true,
  ordem       integer not null default 100,
  note_pt     text,
  updated_at  timestamptz not null default now(),
  updated_by  uuid
);

create unique index if not exists activity_codes_allowed_uk
  on public.activity_codes_allowed (papel, coalesce(oficio, ''), code, match);
create index if not exists activity_codes_allowed_papel_ix on public.activity_codes_allowed (papel, oficio);

alter table public.activity_codes_allowed enable row level security;

create policy activity_codes_allowed_ler_todos on public.activity_codes_allowed
  for select using (true);

grant select on public.activity_codes_allowed to anon, authenticated;

comment on table public.activity_codes_allowed is
  'Códigos de atividade (CAE/CIRS) por papel e ofício (missão cae-cadastro-2026-12-08). Leitura pública; escrita só pela RPC admin_activity_code_set (auditada). Substitui cleaner_activity_codes.';
comment on table public.cleaner_activity_codes is
  'SUBSTITUÍDA a 08/12/2026 por activity_codes_allowed (papel=limpeza). Mantida sem apagar; já não é lida.';

-- ── Linhas ───────────────────────────────────────────────────────────────────────────────────────
insert into public.activity_codes_allowed (papel, oficio, code, match, kind, revisao, label_pt, curto_pt, nivel, ordem, note_pt) values
-- ESTAFETA (e Favores)
('estafeta', null, '53202', 'exato', 'cae', 'rev4', 'Atividades de serviços de entrega ao domicílio sem tratamento ou triagem', 'entregas ao domicílio', 'certo', 10, 'O código certo para estafetas (CAE-Rev.4).'),
('estafeta', null, '53201', 'exato', 'cae', 'rev4', 'Outras atividades postais e de correios, exceto entregas ao domicílio sem tratamento ou triagem', 'atividades postais e de correios', 'aceite', 20, 'Aceite.'),
('estafeta', null, '53200', 'exato', 'cae', 'rev3', 'Outras atividades postais e de entrega (CAE-Rev.3)', 'atividades postais e de entrega', 'antigo', 30, 'Código da Rev.3: só vale em comprovativo emitido antes de 2025.'),
('estafeta', null, '1519', 'exato', 'cirs', null, 'Outros prestadores de serviços (CIRS)', 'outros prestadores de serviços', 'nao_serve', 90, 'A AT diz que o 1519 é residual (só quando nenhum CAE serve). Não serve sozinho: pede-se o 53202.'),
-- LIMPEZA
('limpeza', null, '81210', 'exato', 'cae', 'rev4', 'Limpeza geral de edifícios', 'limpeza geral de edifícios', 'certo', 10, 'O código certo para limpezas de casas, lojas e escritórios. Confirmado na CAE-Rev.4 (DL 9/2025).'),
('limpeza', null, '96910', 'exato', 'cae', 'rev4', 'Atividades de prestação de serviços pessoais domésticos', 'serviços pessoais domésticos', 'aceite', 20, 'Aceite.'),
('limpeza', null, '81220', 'exato', 'cae', 'rev4', 'Outras atividades de limpeza de edifícios e em equipamentos industriais', 'outras limpezas de edifícios', 'aceite', 30, 'Aceite: limpeza especializada (vidros altos, pós-obra, equipamentos).'),
('limpeza', null, '81232', 'exato', 'cae', 'rev4', 'Outras atividades de limpeza, n. e.', 'outras atividades de limpeza', 'aceite', 40, 'Aceite. Substitui o 81290 da Rev.3.'),
('limpeza', null, '81290', 'exato', 'cae', 'rev3', 'Outras atividades de limpeza (CAE-Rev.3)', 'outras atividades de limpeza', 'antigo', 50, 'Não existe na CAE-Rev.4 (o certo agora é o 81232). Só vale em comprovativo emitido antes de 2025.'),
('limpeza', null, '1519', 'exato', 'cirs', null, 'Outros prestadores de serviços (CIRS)', 'outros prestadores de serviços', 'nao_serve', 90, 'Residual: não serve sozinho. Pede-se o 81210.'),
-- LAVAGEM AUTO
('lavagem', null, '95310', 'exato', 'cae', 'rev4', 'Reparação e manutenção de veículos automóveis', 'lavagem e manutenção de automóveis', 'certo', 10, 'A classe inclui lavagem e polimento. Extra obrigatório: carta de condução B válida.'),
('lavagem', null, '45200', 'exato', 'cae', 'rev3', 'Manutenção e reparação de veículos automóveis (CAE-Rev.3)', 'manutenção de automóveis', 'antigo', 30, 'Código da Rev.3: só vale em comprovativo emitido antes de 2025.'),
('lavagem', null, '1519', 'exato', 'cirs', null, 'Outros prestadores de serviços (CIRS)', 'outros prestadores de serviços', 'nao_serve', 90, 'Residual: não serve sozinho. Pede-se o 95310.'),
-- SERVIÇOS (barbearia, cabeleireiro, beleza) — servem para todas as categorias de service_providers
('servicos', null, '96210', 'exato', 'cae', 'rev4', 'Atividades de salões de cabeleireiro e barbeiros', 'cabeleireiro e barbearia', 'certo', 10, null),
('servicos', null, '96220', 'exato', 'cae', 'rev4', 'Atividades de cuidados de beleza e outras atividades de tratamentos de beleza', 'cuidados de beleza', 'certo', 20, null),
('servicos', null, '96230', 'exato', 'cae', 'rev4', 'Atividades de centros de bem-estar, saunas e banhos de vapor', 'centros de bem-estar', 'certo', 30, null),
('servicos', null, '96021', 'exato', 'cae', 'rev3', 'Salões de cabeleireiro (CAE-Rev.3)', 'cabeleireiro', 'antigo', 40, 'Rev.3: só em comprovativo antes de 2025.'),
('servicos', null, '96022', 'exato', 'cae', 'rev3', 'Institutos de beleza (CAE-Rev.3)', 'institutos de beleza', 'antigo', 50, 'Rev.3: só em comprovativo antes de 2025.'),
('servicos', null, '96040', 'exato', 'cae', 'rev3', 'Atividades de bem-estar físico (CAE-Rev.3)', 'bem-estar físico', 'antigo', 60, 'Rev.3: só em comprovativo antes de 2025.'),
('servicos', null, '1519', 'exato', 'cirs', null, 'Outros prestadores de serviços (CIRS)', 'outros prestadores de serviços', 'nao_serve', 90, 'Residual: não serve sozinho. Pede-se o 96210 ou o 96220.'),
-- PARCEIROS (lojas): código compatível com a categoria; incompatível = dúvida para o Danilo, nunca recusa
('parceiro', 'restaurant', '5611', 'prefixo', 'cae', 'rev4', 'Restaurantes (56.11x)', 'restauração', 'certo', 10, null),
('parceiro', 'restaurant', '56120', 'exato', 'cae', 'rev4', 'Restauração em unidades móveis e em mercados', 'restauração', 'certo', 20, null),
('parceiro', 'restaurant', '562', 'prefixo', 'cae', 'rev4', 'Fornecimento de refeições para eventos e outras atividades de serviço de refeições (56.2x)', 'refeições para eventos', 'certo', 30, null),
('parceiro', 'restaurant', '5630', 'prefixo', 'cae', 'rev4', 'Estabelecimentos de bebidas (56.30x)', 'estabelecimentos de bebidas', 'certo', 40, null),
('parceiro', 'restaurant', '10711', 'exato', 'cae', 'rev4', 'Panificação', 'panificação', 'certo', 50, null),
('parceiro', 'restaurant', '10712', 'exato', 'cae', 'rev4', 'Pastelaria fresca', 'pastelaria', 'certo', 60, null),
('parceiro', 'restaurant', '5610', 'prefixo', 'cae', 'rev3', 'Restaurantes (CAE-Rev.3, 56.10x)', 'restauração', 'antigo', 70, 'Rev.3.'),
('parceiro', 'supermarket', '4711', 'prefixo', 'cae', 'rev4', 'Comércio a retalho em estabelecimentos não especializados, com predominância de produtos alimentares (47.11x)', 'supermercado / minimercado', 'certo', 10, null),
('parceiro', 'supermarket', '472', 'prefixo', 'cae', 'rev4', 'Comércio a retalho de produtos alimentares em estabelecimentos especializados (47.2x)', 'retalho alimentar especializado', 'certo', 20, null),
('parceiro', 'pharmacy', '47730', 'exato', 'cae', 'rev4', 'Comércio a retalho de produtos farmacêuticos', 'farmácia', 'certo', 10, 'Mais o alvará do INFARMED e o registo de dispensa ao domicílio ou pela Internet (DL 307/2007, Portaria 1427/2007).'),
('parceiro', 'store', '47750', 'exato', 'cae', 'rev4', 'Comércio a retalho de produtos cosméticos e de higiene', 'cosmética e higiene', 'certo', 10, null),
('parceiro', 'store', '47762', 'exato', 'cae', 'rev4', 'Comércio a retalho de animais de companhia e respetivos alimentos', 'animais de companhia', 'certo', 20, null),
('parceiro', 'store', '47761', 'exato', 'cae', 'rev4', 'Comércio a retalho de flores, plantas, sementes e fertilizantes', 'flores e plantas', 'certo', 30, null),
('parceiro', 'store', '47272', 'exato', 'cae', 'rev4', 'Comércio a retalho de produtos naturais e dietéticos', 'produtos naturais', 'certo', 40, null),
('parceiro', 'store', '47', 'prefixo', 'cae', 'rev4', 'Comércio a retalho (47.xxx) — tem de bater com o que a loja vende', 'comércio a retalho', 'aceite', 90, 'Compatível em geral; o Danilo confirma se bate com o que a loja vende.');

-- CASA & MANUTENÇÃO: o código tem de bater com o ofício (casa_oficios.codigo)
insert into public.activity_codes_allowed (papel, oficio, code, kind, revisao, label_pt, curto_pt, nivel, ordem, note_pt)
select 'casa', o.oficio, c.code, 'cae', 'rev4', c.label_pt, c.curto_pt, 'certo', c.ordem, null
  from (values ('montagem'), ('fixacao'), ('reparacoes')) o(oficio)
  cross join (values
    ('43992', 'Outras atividades especializadas de construção diversas, n. e.', 'atividades especializadas de construção', 10),
    ('81100', 'Atividades combinadas de apoio aos edifícios', 'apoio aos edifícios', 20),
    ('95240', 'Reparação e manutenção de mobiliário e similares, de uso doméstico', 'reparação de mobiliário', 30),
    ('95290', 'Reparação e manutenção de bens de uso pessoal e doméstico, n. e.', 'reparação de bens domésticos', 40),
    ('43320', 'Montagem de trabalhos de carpintaria e de caixilharia', 'carpintaria e caixilharia', 50),
    ('43350', 'Outras atividades de acabamento em edifícios', 'acabamentos em edifícios', 60)
  ) c(code, label_pt, curto_pt, ordem);

insert into public.activity_codes_allowed (papel, oficio, code, kind, revisao, label_pt, curto_pt, nivel, accepted, ordem, note_pt) values
('casa', 'canalizacao', '43221', 'cae', 'rev4', 'Instalação de canalizações', 'instalação de canalizações', 'certo', true, 10, null),
('casa', 'pintura', '43340', 'cae', 'rev4', 'Pintura e colocação de vidros', 'pintura', 'certo', true, 10, null),
('casa', 'pladur', '43310', 'cae', 'rev4', 'Estucagem', 'estucagem', 'certo', true, 10, 'Mais o certificado de empreiteiro de obras particulares do IMPIC (Lei 41/2015) — casa_documentos tipo impic.'),
('casa', 'pladur', '43350', 'cae', 'rev4', 'Outras atividades de acabamento em edifícios', 'acabamentos em edifícios', 'certo', true, 20, 'Mais o certificado do IMPIC (Lei 41/2015).'),
('casa', 'eletricidade', '43210', 'cae', 'rev4', 'Instalação elétrica', 'instalação elétrica', 'certo', true, 10, 'Mais a habilitação da DGEG (técnico responsável ou entidade instaladora) — casa_documentos tipo dgeg_eletricidade.'),
('casa', 'gas', '43221', 'cae', 'rev4', 'Instalação de canalizações', 'instalação de canalizações e gás', 'certo', true, 10, 'Mais a habilitação da DGEG (Lei 15/2015) — casa_documentos tipo dgeg_gas.'),
('casa', 'gas', '43222', 'cae', 'rev4', 'Instalação de climatização', 'instalação de climatização e gás', 'certo', true, 20, 'Mais a habilitação da DGEG (Lei 15/2015).'),
('casa', 'climatizacao', '43222', 'cae', 'rev4', 'Instalação de climatização', 'instalação de climatização', 'certo', true, 10, 'Ofício ainda não existe em casa_oficios.'),
('casa', 'jardinagem', '81300', 'cae', 'rev4', 'Atividades dos serviços de plantação e manutenção de jardins', 'manutenção de jardins', 'certo', true, 10, null),
('casa', 'eletrodomesticos', '95220', 'cae', 'rev4', 'Reparação e manutenção de eletrodomésticos e de outros equipamentos de uso doméstico e para jardim', 'reparação de eletrodomésticos', 'certo', true, 10, 'Ofício ainda não existe em casa_oficios.'),
('casa', 'mudancas', '49420', 'cae', 'rev4', 'Serviços de mudanças', 'mudanças', 'certo', false, 10, 'NÃO LIGAR: falta confirmar se precisa de licença de transporte do IMT. Desligado até o Danilo decidir.');

-- 1519 não serve sozinho em nenhum ofício da Casa
insert into public.activity_codes_allowed (papel, oficio, code, kind, label_pt, curto_pt, nivel, ordem, note_pt)
select 'casa', o.codigo, '1519', 'cirs', 'Outros prestadores de serviços (CIRS)', 'outros prestadores de serviços', 'nao_serve', 90,
       'Residual: não serve sozinho.'
  from public.casa_oficios o;

-- Linhas que estavam só em cleaner_activity_codes e não foram cobertas acima (nenhuma se perde).
insert into public.activity_codes_allowed (papel, oficio, code, kind, revisao, label_pt, nivel, accepted, ordem, note_pt)
select 'limpeza', null, c.code, c.kind, case when c.kind = 'cae' then 'rev3' end, c.label_pt,
       case when c.accepted then 'aceite' else 'nao_serve' end, c.accepted, 80,
       coalesce(c.note_pt, '') || ' (migrado de cleaner_activity_codes a 08/12/2026)'
  from public.cleaner_activity_codes c
 where not exists (select 1 from public.activity_codes_allowed a where a.papel = 'limpeza' and a.code = c.code);

-- ── Admin: criar / editar / desligar, auditado ────────────────────────────────────────────────────
create or replace function public.admin_activity_code_set(
  p_papel text, p_oficio text, p_code text, p_kind text, p_label text, p_nivel text,
  p_accepted boolean, p_match text default 'exato', p_revisao text default null,
  p_curto text default null, p_note text default null, p_ordem integer default 100)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_antes jsonb;
  v_depois jsonb;
  v_oficio text := nullif(btrim(coalesce(p_oficio, '')), '');
  v_code text := btrim(coalesce(p_code, ''));
begin
  perform public._admin_op_guard();
  if p_papel not in ('estafeta','limpeza','lavagem','casa','servicos','parceiro') then raise exception 'papel_invalido'; end if;
  if p_kind not in ('cae','cirs') then raise exception 'kind_invalido'; end if;
  if p_nivel not in ('certo','aceite','antigo','nao_serve') then raise exception 'nivel_invalido'; end if;
  if coalesce(p_match, 'exato') not in ('exato','prefixo') then raise exception 'match_invalido'; end if;
  if v_code !~ '^[0-9]{2,5}$' then raise exception 'codigo_invalido'; end if;
  if nullif(btrim(coalesce(p_label, '')), '') is null then raise exception 'descricao_obrigatoria'; end if;

  select to_jsonb(a) into v_antes from public.activity_codes_allowed a
   where a.papel = p_papel and coalesce(a.oficio, '') = coalesce(v_oficio, '') and a.code = v_code
     and a.match = coalesce(p_match, 'exato');

  if v_antes is null then
    insert into public.activity_codes_allowed (papel, oficio, code, match, kind, revisao, label_pt, curto_pt, nivel,
                                               accepted, ordem, note_pt, updated_at, updated_by)
    values (p_papel, v_oficio, v_code, coalesce(p_match, 'exato'), p_kind, p_revisao, btrim(p_label), p_curto, p_nivel,
            coalesce(p_accepted, true), coalesce(p_ordem, 100), p_note, now(), auth.uid())
    returning to_jsonb(activity_codes_allowed.*) into v_depois;
  else
    update public.activity_codes_allowed
       set kind = p_kind, revisao = p_revisao, label_pt = btrim(p_label), curto_pt = p_curto, nivel = p_nivel,
           accepted = coalesce(p_accepted, true), ordem = coalesce(p_ordem, 100), note_pt = p_note,
           updated_at = now(), updated_by = auth.uid()
     where id = (v_antes ->> 'id')::bigint
    returning to_jsonb(activity_codes_allowed.*) into v_depois;
  end if;

  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'activity_code_set', 'activity_codes_allowed', p_papel || ':' || coalesce(v_oficio, '*') || ':' || v_code,
          jsonb_build_object('antes', v_antes, 'depois', v_depois));
  return v_depois;
end $function$;

create or replace function public.admin_activity_codes_auditoria(p_limite integer default 100)
returns table(criado_em timestamptz, admin_id uuid, admin_email text, entidade text, antes jsonb, depois jsonb)
language plpgsql
stable security definer
set search_path to 'public'
as $function$
begin
  perform public._admin_op_guard();
  return query
  select l.created_at, l.admin_id, u.email::text, l.entity_id_text, l.details -> 'antes', l.details -> 'depois'
    from public.admin_audit_log l
    left join auth.users u on u.id = l.admin_id
   where l.action in ('activity_code_set', 'cleaner_activity_code_set')
   order by l.created_at desc
   limit greatest(1, least(coalesce(p_limite, 100), 500));
end $function$;

-- ── Gémeos: o que lia cleaner_activity_codes passa a ler a tabela nova ────────────────────────────
create or replace function public.admin_set_cleaner_activity_code(p_code text, p_kind text, p_label text, p_accepted boolean, p_preferred boolean, p_note text default null::text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  -- 08/12/2026: escreve em activity_codes_allowed (papel limpeza). preferred = nivel 'certo'.
  return public.admin_activity_code_set('limpeza', null, p_code, p_kind, p_label,
    case when p_preferred then 'certo' when p_accepted then 'aceite' else 'nao_serve' end,
    p_accepted, 'exato', null, null, p_note, case when p_preferred then 10 else 50 end);
end $function$;

create or replace function public.admin_cleaners_activity_status()
returns table(cleaner_id uuid, name text, approval_status text, tem_comprovativo boolean, atividade_status text, codigos text[], codigo_certo boolean, sem_atividade_aberta boolean, verificado_em timestamp with time zone, estado text)
language plpgsql
stable security definer
set search_path to 'public'
as $function$
begin
perform public._admin_op_guard();
return query
with base as (
  select c.id, c.name, c.approval_status, c.docs,
         pa.documento_path, pa.atividade_status as a_status,
         dv.codigos_atividade, dv.created_at as dv_em, dv.documento_data
    from cleaners c
    left join provider_atividade pa on pa.user_id = c.user_id
    left join lateral (
      select d.codigos_atividade, d.created_at, d.atividade_data_documento as documento_data
        from documentos_verificacoes d
       where d.user_id = c.user_id
         and d.tipo_documento_esperado = 'comprovativo_atividade_AT'
         and d.codigos_atividade is not null
         and d.revertido_em is null
       order by d.created_at desc
       limit 1) dv on true
), v as (
  select b.*, case when b.codigos_atividade is null then null
                   else public._atividade_codigos_veredito('limpeza', null, b.codigos_atividade, b.documento_data) end as ver
    from base b
)
select v.id, v.name, v.approval_status,
       v.documento_path is not null,
       v.a_status,
       coalesce(v.codigos_atividade, '{}'),
       coalesce(v.ver ->> 'estado' = 'certo', false),
       coalesce((v.docs ->> 'sem_atividade_aberta')::boolean, false),
       v.dv_em,
       case
         when v.documento_path is null then 'falta o comprovativo'
         when v.codigos_atividade is null then 'comprovativo por ler'
         when v.ver ->> 'estado' = 'certo' and v.ver ->> 'nivel' = 'certo' then 'código certo'
         when v.ver ->> 'estado' = 'certo' then 'aceite, falta o 81210'
         when v.ver ->> 'estado' = 'duvida' then 'por confirmar'
         else 'código errado'
       end
  from v
 order by (v.approval_status = 'approved') desc, v.name;
end $function$;
