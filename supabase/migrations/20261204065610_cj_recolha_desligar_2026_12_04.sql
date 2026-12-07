-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
create or replace function public.cj_recolha_guardar(p_senha text, p_slug text, p_tipo text, p_termo text, p_dados jsonb)
returns bigint language plpgsql security definer set search_path to 'public' as $$
begin
  raise exception 'recolha_desligada' using errcode = '42501';
end $$;
