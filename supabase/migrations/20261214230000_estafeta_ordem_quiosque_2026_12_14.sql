-- Missão estafeta-nao-se-engana (14/12/2026), bloco B2: a ordem do quiosque.
-- O Danilo: "no KFC a sequência vem errada que está na máquina... vem ao contrário, vem bagunçado
-- para o estafeta". Auditoria por SELECT a 14/12 ~19:30 (prova no e2e_log, passo b2.3):
--   McDonald's: a bebida vinha antes do acompanhamento (e a mostarda antes da bebida).
--     Ordem certa: Tamanho -> acompanhamento -> bebida -> molhos/complementos.
--   Burger King: "Remover ingredientes"/"Adiciona extras" vinham no fim, depois da bebida.
--     Ordem certa: prato -> ingredientes -> acompanhamento -> bebida -> complemento -> molho -> sobremesa.
--   KFC: a sobremesa vinha antes do molho e do "Ainda tem espaço?"; os talheres às vezes no meio.
--     Ordem certa: sanduíche -> ingredientes -> acompanhamento -> bebida -> complemento -> molho ->
--     "Ainda tem espaço?" -> sobremesa -> talheres.
-- Só muda product_option_groups.sort_order, e só troca entre si os LUGARES (valores de sort_order)
-- que os grupos reconhecidos já ocupavam; os outros grupos ficam onde estão. Preços, opções, nomes e
-- regras de escolha não se tocam. Simulação a 14/12: 28 produtos McDonald's, 42 Burger King, 77 KFC.
-- Cópias antes: bkp_option_groups_<loja>_ordem_20261214 (a do KFC chama-se ..._kfc_ordem_b2_20261214
-- porque a ..._kfc_ordem_20261214 já guarda o estado antes da troca bebida/complemento da Claude.ai).
-- APLICAR FORA das horas dos pedidos (AGENTS.md regra 15: não entre 11:30-14:30 nem 18:30-22:30).

create table if not exists public.bkp_option_groups_mcdonalds_ordem_20261214 as
  select g.* from public.product_option_groups g join public.products p on p.id = g.product_id
  where p.restaurant_id = 'mcdonalds-guarda';
create table if not exists public.bkp_option_groups_burgerking_ordem_20261214 as
  select g.* from public.product_option_groups g join public.products p on p.id = g.product_id
  where p.restaurant_id = 'burgerking-guarda';
create table if not exists public.bkp_option_groups_kfc_ordem_b2_20261214 as
  select g.* from public.product_option_groups g join public.products p on p.id = g.product_id
  where p.restaurant_id = 'kfc-guarda';
alter table public.bkp_option_groups_mcdonalds_ordem_20261214 enable row level security;
alter table public.bkp_option_groups_burgerking_ordem_20261214 enable row level security;
alter table public.bkp_option_groups_kfc_ordem_b2_20261214 enable row level security;

with g as (
  select g.id, g.product_id, g.name, g.sort_order, p.restaurant_id loja, p.name produto,
    row_number() over (partition by g.product_id order by g.sort_order, g.name, g.id) pos
  from product_option_groups g join products p on p.id = g.product_id
  where p.restaurant_id in ('mcdonalds-guarda','burgerking-guarda','kfc-guarda')
),
c as (
  select g.*, case
    when loja = 'mcdonalds-guarda' then case
      when name ilike '%acompanhamento%' then 2
      when name ilike '%bebida%' then 3
      when name ilike any (array['%molho%','%complemento%','%ketchup%','%mostarda%']) then 4
    end
    when loja = 'burgerking-guarda' then case
      when name in ('Carne','Frango','Pollo','Hambúrguer','King Jr principal') then 1
      when (name ilike 'Remover ingredientes%' or name ilike 'Adiciona extras%') and name not ilike '%King Fusion%' then 2
      when name in ('Acompanhamentos','Complementos') then 3
      when name = 'Bebidas' then 4
      when name = 'Aros' then 5
      when name ilike any (array['Molhos%','Salsas%','Dip']) then 6
      when name = 'Sobremesas' then 8
      when name ilike 'Remover ingredientes King Fusion%' then 9
    end
    when loja = 'kfc-guarda' then case
      when name ilike any (array['Escolha a Sanduíche','Escolhe o Wrap','Escolha o Wrap','Escolha a Salada',
                                 'Escolha os pedaços','Escolha o Pedaço','Escolha os Tenders','Escolhe a opção do teu Menu Infantil']) then 1
      when name ilike 'Escolha os Ingredientes Extra%' then 2
      when name ilike 'Escolha o Molho' and produto ilike '%salada%' then 2
      when name ilike any (array['%acompanhamento%','Escolha _ Acompanhamentos%']) then 3
      when name ilike any (array['%bebida%','Escolha _ Bebidas']) then 4
      when name ilike any (array['Escolhe o Complemento','Escolha _ Bites%','Escolha 4 Bites%']) then 5
      when name ilike any (array['Escolha o Molho','Pretende um molho?','Escolhe o molho','Escolha 2 molhos dip']) then 6
      when name ilike 'Ainda tem espaço?' then 7
      when name ilike any (array['Pretende uma sobremesa?','Escolha 2 Sundae']) then 8
      when name ilike '%talheres%' then 9
    end
  end classe
  from g
),
-- Combos com 2 menus (mais de um prato principal, ou mais de um grupo de ingredientes no KFC) ficam
-- de fora: ordenar por classe partia os pares "sanduíche → ingredientes". Vão para a tabela do B6.
fora as (
  select product_id from c where classe in (1) group by product_id having count(*) > 1
  union
  select product_id from c where classe = 2 and loja = 'kfc-guarda' group by product_id having count(*) > 1
),
k as (
  select c.*, row_number() over (partition by product_id order by classe, pos) nova_pos_cls,
         row_number() over (partition by product_id order by pos) pos_cls
  from c where classe is not null and product_id not in (select product_id from fora)
),
slots as (
  select product_id, pos_cls, sort_order slot from k
),
novo as (
  select k.id, k.product_id, k.loja, k.produto, k.name, k.sort_order antigo, s.slot novo
  from k join slots s on s.product_id = k.product_id and s.pos_cls = k.nova_pos_cls
)
update public.product_option_groups t
   set sort_order = n.novo, updated_at = now()
  from novo n
 where t.id = n.id and n.antigo <> n.novo;
