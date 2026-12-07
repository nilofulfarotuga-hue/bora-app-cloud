-- Aplicada em produção a 2026-12-03; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261203223000_espelho_fotos_licencas_2026_12_03.sql (igual ao de produção ignorando comentários e espaços).
-- Missão app-leve-sem-fechar (03/12/2026), Bloco 4 — espelho das fotos do Continente.
--
-- www.continente.pt recusa (403, desafio Cloudflare) a app e também os servidores
-- (Edge Functions da Supabase, Cloudflare Pages). Só um computador normal consegue
-- descarregar as fotos. Por isso o PC descarrega e entrega os bytes à Edge Function
-- espelho-fotos, que os guarda em product-images/espelho/continente/<sha256 da url>.
--
-- Esta tabela é a autorização desse envio: uma licença com validade curta, criada
-- por quem tem acesso à base (Claude Code/Claude.ai pelo conector). A função só aceita
-- envios com uma licença válida. RLS ligada e sem políticas: só o servidor lê.

create table if not exists public.espelho_fotos_licencas (
  licenca text primary key,
  criada_em timestamptz not null default now(),
  expira_em timestamptz not null,
  quem text not null,
  motivo text
);

alter table public.espelho_fotos_licencas enable row level security;

comment on table public.espelho_fotos_licencas is
  'Licenças curtas para o PC enviar fotos do Continente à Edge Function espelho-fotos (missão app-leve-sem-fechar 03/12/2026). Só o servidor lê.';
