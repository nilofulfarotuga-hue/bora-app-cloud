-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
create table if not exists public.cj_api_estado (
  id smallint primary key default 1 check (id = 1),
  access_token text,
  token_expira timestamptz,
  dia date,
  pedidos int not null default 0,
  ultimo_erro text,
  atualizado timestamptz not null default now()
);
alter table public.cj_api_estado enable row level security;
insert into public.cj_api_estado (id) values (1) on conflict (id) do nothing;
