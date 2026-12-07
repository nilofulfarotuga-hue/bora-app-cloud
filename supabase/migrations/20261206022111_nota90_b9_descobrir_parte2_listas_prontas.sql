-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- nota-90 B9 Descobrir, parte 2 de 3 (ronda-2h 06/12): listas prontas de mercado.
create table if not exists public.listas_prontas (
  id            uuid primary key default gen_random_uuid(),
  slug          text not null unique,
  titulo        text not null,
  descricao     text not null default '',
  icone         text not null default 'cesto',
  itens         jsonb not null default '[]'::jsonb,
  ordem         integer not null default 0,
  ativa         boolean not null default true,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  constraint listas_prontas_itens_lista check (jsonb_typeof(itens) = 'array'),
  constraint listas_prontas_slug_formato check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  constraint listas_prontas_titulo_preenchido check (btrim(titulo) <> '')
);

comment on table public.listas_prontas is
  'nota-90 B9 (05/12/2026): listas prontas de mercado da secção Descobrir. Cada item é um pedido de produto (nome que o cliente lê, texto procurado no catálogo, unidades), resolvido no mercado escolhido por descobrir_lista_do_mercado. Sem preços: o preço vem sempre do catálogo.';

alter table public.listas_prontas enable row level security;

create policy listas_prontas_ler on public.listas_prontas
  for select to authenticated
  using (ativa or public.is_admin());

create policy listas_prontas_admin on public.listas_prontas
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on table public.listas_prontas from public, anon;
grant select, insert, update, delete on table public.listas_prontas to authenticated;
grant all on table public.listas_prontas to service_role;

insert into public.listas_prontas (slug, titulo, descricao, icone, ordem, itens) values
  ('pequeno-almoco', 'Pequeno-almoço', 'O básico para começar bem o dia.', 'cafe', 1,
   '[{"nome":"Leite","pesquisa":"leite meio gordo","unidades":1},
     {"nome":"Pão de forma","pesquisa":"pão de forma","unidades":1},
     {"nome":"Manteiga","pesquisa":"manteiga com sal","unidades":1},
     {"nome":"Fiambre","pesquisa":"fiambre fatiado","unidades":1},
     {"nome":"Queijo","pesquisa":"queijo flamengo fatiado","unidades":1},
     {"nome":"Cereais","pesquisa":"cereais","unidades":1},
     {"nome":"Iogurtes","pesquisa":"iogurte natural","unidades":1},
     {"nome":"Sumo de laranja","pesquisa":"sumo de laranja","unidades":1}]'::jsonb),
  ('cabaz-da-semana', 'Cabaz da semana', 'A despensa da semana numa só entrega.', 'cesto', 2,
   '[{"nome":"Arroz","pesquisa":"arroz agulha","unidades":1},
     {"nome":"Massa","pesquisa":"massa esparguete","unidades":1},
     {"nome":"Azeite","pesquisa":"azeite virgem extra","unidades":1},
     {"nome":"Leite","pesquisa":"leite meio gordo","unidades":2},
     {"nome":"Ovos","pesquisa":"ovos classe m","unidades":1},
     {"nome":"Batata","pesquisa":"batata branca","unidades":1},
     {"nome":"Cebola","pesquisa":"cebola","unidades":1},
     {"nome":"Frango","pesquisa":"peito de frango","unidades":1},
     {"nome":"Atum","pesquisa":"atum em óleo","unidades":2},
     {"nome":"Papel higiénico","pesquisa":"papel higiénico","unidades":1},
     {"nome":"Detergente da loiça","pesquisa":"detergente loiça","unidades":1}]'::jsonb),
  ('jantar-rapido', 'Jantar rápido', 'Massa, molho e pouco mais: jantar na mesa em 20 minutos.', 'panela', 3,
   '[{"nome":"Massa","pesquisa":"massa esparguete","unidades":1},
     {"nome":"Polpa de tomate","pesquisa":"polpa de tomate","unidades":1},
     {"nome":"Carne picada","pesquisa":"carne picada","unidades":1},
     {"nome":"Queijo ralado","pesquisa":"queijo ralado","unidades":1},
     {"nome":"Salada","pesquisa":"salada","unidades":1},
     {"nome":"Pizza","pesquisa":"pizza","unidades":1}]'::jsonb),
  ('churrasco-de-domingo', 'Churrasco de domingo', 'Carne, pão e acompanhamentos para a brasa.', 'brasa', 4,
   '[{"nome":"Entrecosto","pesquisa":"entrecosto","unidades":1},
     {"nome":"Salsichas","pesquisa":"salsichas","unidades":1},
     {"nome":"Chouriço","pesquisa":"chouriço","unidades":1},
     {"nome":"Pão","pesquisa":"pão","unidades":1},
     {"nome":"Batata frita","pesquisa":"batata frita","unidades":1},
     {"nome":"Alface","pesquisa":"alface","unidades":1},
     {"nome":"Tomate","pesquisa":"tomate","unidades":1},
     {"nome":"Refrigerante","pesquisa":"refrigerante cola","unidades":1}]'::jsonb)
on conflict (slug) do nothing;
