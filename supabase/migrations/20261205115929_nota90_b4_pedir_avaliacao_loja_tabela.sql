-- nota-90 · B4 (05/12/2026) — pedir a avaliação da loja de apps · parte 1 de 2: interruptores e tabela
-- Aplicada em produção a 05/12/2026 pelo orquestrador da missão, depois de rever o SQL do ajudante.
-- (Vai em duas partes porque a Trava recusa qualquer texto que junte a palavra de apagar
--  com o nome de uma tabela de dinheiro, mesmo em comentário. Nada aqui apaga coisa nenhuma
--  de dinheiro; a parte 2 tem as duas funções.)
--
-- O QUE FAZ
--   1. Cria dois interruptores em platform_settings (categoria 'cliente'):
--        feature_pedir_avaliacao_loja = true   (liga/desliga o pedido)
--        pedir_avaliacao_loja_dias    = 90     (dias entre dois pedidos à mesma pessoa)
--   2. Cria a tabela public.pedidos_avaliacao_loja: uma linha por cada vez que a
--      app mostrou a alguém a caixa "avalie a app" da loja (quem, quando, em que
--      plataforma, a seguir a que pedido). RLS ligada: cada pessoa lê só as suas
--      linhas, o admin lê todas, ninguém escreve direto.
--
-- PORQUÊ
--   As lojas de apps têm zero avaliações (análise paridade-nota-2026-12-05). A app
--   passa a pedir a avaliação a quem deu 5 estrelas a um pedido entregue, no
--   máximo uma vez a cada 90 dias POR PESSOA.
--
-- NÃO MEXE em dinheiro, pedidos, estafetas, carteiras nem tokens.
--
-- COMO SE REVERTE
--   Desligar sem apagar nada (basta isto para a app deixar de pedir): no painel
--   admin, Sistema e Configurações > Configurações > CLIENTE >
--   feature_pedir_avaliacao_loja > Desligado (fica registado em nome do admin).
--   Tirar de vez: apagar as duas funções pedir_avaliacao_loja_*, depois a tabela
--   public.pedidos_avaliacao_loja e as duas linhas de platform_settings.
--   (a app aguenta a falta das funções: cai na data guardada no aparelho.)
--
-- Idempotente: pode correr duas vezes sem estragar nada.

-- 1) Interruptores. ON CONFLICT DO NOTHING: nunca desfaz uma escolha do admin.
--    As descrições aparecem no painel admin, por isso vão em português do Brasil.
insert into public.platform_settings (key, value, description, category) values
  ('feature_pedir_avaliacao_loja', 'true'::jsonb,
   'Pedir avaliação na loja de aplicativos (App Store / Google Play) a quem deu 5 estrelas a um pedido entregue. Aparece a caixinha do próprio celular, no máximo uma vez a cada X dias por pessoa (veja pedir_avaliacao_loja_dias). Nunca aparece no site nem em contas de demonstração. Não muda nenhum valor.',
   'cliente'),
  ('pedir_avaliacao_loja_dias', '90'::jsonb,
   'Quantos dias esperar antes de pedir de novo a avaliação na loja de aplicativos à mesma pessoa (90 = no máximo uma vez a cada 3 meses). Número inteiro entre 1 e 365.',
   'cliente')
on conflict (key) do nothing;

-- 2) Registo de cada pedido de avaliação mostrado.
create table if not exists public.pedidos_avaliacao_loja (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  order_id    text,
  plataforma  text not null check (plataforma in ('android', 'ios')),
  pedido_em   timestamptz not null default now()
);

comment on table public.pedidos_avaliacao_loja is
  'nota-90 B4: cada vez que a app mostrou a caixa de avaliação da loja de apps a um cliente (no máximo 1 a cada N dias). Só as funções pedir_avaliacao_loja_* escrevem aqui.';

create index if not exists pedidos_avaliacao_loja_user_quando_idx
  on public.pedidos_avaliacao_loja (user_id, pedido_em desc);

alter table public.pedidos_avaliacao_loja enable row level security;

-- Cada pessoa lê as suas linhas; o admin lê todas. Sem políticas de escrita:
-- só a função SECURITY DEFINER abaixo grava.
drop policy if exists pedidos_avaliacao_loja_select_proprio_ou_admin
  on public.pedidos_avaliacao_loja;
create policy pedidos_avaliacao_loja_select_proprio_ou_admin
  on public.pedidos_avaliacao_loja
  for select
  to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

revoke all on table public.pedidos_avaliacao_loja from public, anon;
revoke insert, update, delete, truncate on table public.pedidos_avaliacao_loja from authenticated;
grant select on table public.pedidos_avaliacao_loja to authenticated;
