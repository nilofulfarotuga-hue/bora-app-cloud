-- PROPOSTA (não aplicada) — missão organograma-agentes-2026-12-15, blocos 8 e 9.
-- Aplicar pela Claude.ai fora das janelas 11:30-14:30 e 18:30-22:30 e guardar também em supabase/migrations.

-- 1) Bloco 8: a origem do despacho pode ser o próprio agente de fora (hoje o cortex-mcp grava origem='agente').
alter table public.despacho drop constraint despacho_origem_check;
alter table public.despacho add constraint despacho_origem_check
  check (origem = any (array['danilo-telegram','claude-ai','relogio','evento','agente','muse','dipsy','chatgpt','gemini']));

-- 2) Bloco 9 E: caixa única de licenças (coisas arriscadas ou apagar; dinheiro fica no botão próprio).
create table if not exists public.licencas (
  id bigint generated always as identity primary key,
  criada_em timestamptz not null default now(),
  pedida_por text not null check (pedida_por in ('muse','hermes','dipsy','claude-ai','claude-code')),
  o_que text not null,
  porque text,
  da_para_desfazer boolean,
  estado text not null default 'pendente' check (estado in ('pendente','permitida','negada','expirada')),
  respondida_em timestamptz,
  resposta_nota text,
  telegram_msg_id text
);
alter table public.licencas enable row level security;
create policy licencas_admin on public.licencas for all using (public.is_admin()) with check (public.is_admin());

-- 3) Bloco 9 C: motor escolhido por comando (/motor no Telegram, motor_mudar no Córtex).
create table if not exists public.ia_motor_escolhido (
  alvo text primary key check (alvo in ('hermes','dipsy','muse','robos')),
  motor text not null check (motor in ('auto','haiku','sonnet','opus','fable')),
  quem text not null,
  quando timestamptz not null default now()
);
alter table public.ia_motor_escolhido enable row level security;
create policy ia_motor_escolhido_admin on public.ia_motor_escolhido for all using (public.is_admin()) with check (public.is_admin());
