-- B0.1 · afirmações da prova local. Qualquer uma que falhe pára o psql com erro.
\set ON_ERROR_STOP on

do $$
declare n int;
begin
  -- 1. As duas chaves existem, uma vez cada (a PROPOSTA correu duas vezes).
  select count(*) into n from public.platform_settings
   where key in ('feature_visual_v2', 'feature_modo_escuro');
  if n <> 2 then raise exception 'esperava 2 interruptores, ha %', n; end if;

  -- 2. Nascem as duas DESLIGADAS, com valor jsonb booleano.
  select count(*) into n from public.platform_settings
   where key in ('feature_visual_v2', 'feature_modo_escuro')
     and value = 'false'::jsonb and jsonb_typeof(value) = 'boolean';
  if n <> 2 then raise exception 'os interruptores tem de nascer false (ha % certos)', n; end if;

  -- 3. Com explicação e na categoria CLIENTE do painel.
  select count(*) into n from public.platform_settings
   where key in ('feature_visual_v2', 'feature_modo_escuro')
     and category = 'cliente' and length(description) > 40;
  if n <> 2 then raise exception 'falta categoria ou explicacao (% certos)', n; end if;

  -- 4. Não tocou na linha que já existia.
  select count(*) into n from public.platform_settings
   where key = 'home_convite_categorias' and value = 'true'::jsonb;
  if n <> 1 then raise exception 'a linha antiga mudou'; end if;

  -- 5. Só entraram duas linhas (3 no total com a antiga).
  select count(*) into n from public.platform_settings;
  if n <> 3 then raise exception 'esperava 3 linhas no total, ha %', n; end if;
end $$;

-- 6. O admin liga no painel; voltar a correr a PROPOSTA não o desfaz.
update public.platform_settings set value = 'true'::jsonb where key = 'feature_visual_v2';
\i :proposta
do $$
begin
  if (select value from public.platform_settings where key = 'feature_visual_v2') <> 'true'::jsonb then
    raise exception 'a PROPOSTA desfez o que o admin ligou';
  end if;
end $$;

-- 7. O "como se reverte" do cabeçalho funciona.
delete from public.platform_settings where key in ('feature_visual_v2', 'feature_modo_escuro');
do $$
begin
  if (select count(*) from public.platform_settings) <> 1 then
    raise exception 'o reverter nao deixou a tabela como estava';
  end if;
end $$;

select 'PROVA B0.1: 7 afirmacoes certas' as resultado;
