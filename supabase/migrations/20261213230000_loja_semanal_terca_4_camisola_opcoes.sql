-- Missão loja-semanal-terca-2026-12-13 · parte 4 (dados): opções da camisola do Guarda FC.
-- B5 do texto principal + A5 do adendo 1: Tamanho obrigatório S–XXL; Nome +5 € (até 12 letras,
-- maiúsculas); Número +5 € (1 a 99). O "+" abre sempre a ficha (o produto passa a ter grupos).
-- Preços: os valores vêm do texto da missão (autorização do Danilo, 13/12/2026).
-- Só mexe no produto gfc-camisola-principal-2026-27. Idempotente (ids fixos + on conflict).
-- Reverter: delete from product_option_items where group_id like 'gfc-camisola-2627-%';
--           delete from product_option_groups where id like 'gfc-camisola-2627-%';

insert into public.product_option_groups
  (id, product_id, name, description, is_required, min_choices, max_choices, sort_order,
   input_tipo, input_max_len, input_min, input_max)
values
  ('gfc-camisola-2627-tamanho', 'gfc-camisola-principal-2026-27', 'Tamanho', 'Escolhe o tamanho',
   true, 1, 1, 1, null, null, null, null),
  ('gfc-camisola-2627-nome', 'gfc-camisola-principal-2026-27', 'Nome', 'Nome nas costas (até 12 letras)',
   false, 0, 1, 2, 'texto', 12, null, null),
  ('gfc-camisola-2627-numero', 'gfc-camisola-principal-2026-27', 'Número', 'Número nas costas (1 a 99)',
   false, 0, 1, 3, 'numero', null, 1, 99)
on conflict (id) do update set
  name = excluded.name, description = excluded.description, is_required = excluded.is_required,
  min_choices = excluded.min_choices, max_choices = excluded.max_choices, sort_order = excluded.sort_order,
  input_tipo = excluded.input_tipo, input_max_len = excluded.input_max_len,
  input_min = excluded.input_min, input_max = excluded.input_max, updated_at = now();

insert into public.product_option_items (id, group_id, name, price_add, is_available, sort_order)
values
  ('gfc-camisola-2627-tamanho-s',   'gfc-camisola-2627-tamanho', 'S',   0, true, 1),
  ('gfc-camisola-2627-tamanho-m',   'gfc-camisola-2627-tamanho', 'M',   0, true, 2),
  ('gfc-camisola-2627-tamanho-l',   'gfc-camisola-2627-tamanho', 'L',   0, true, 3),
  ('gfc-camisola-2627-tamanho-xl',  'gfc-camisola-2627-tamanho', 'XL',  0, true, 4),
  ('gfc-camisola-2627-tamanho-xxl', 'gfc-camisola-2627-tamanho', 'XXL', 0, true, 5),
  ('gfc-camisola-2627-nome-sim',    'gfc-camisola-2627-nome',    'Com nome',   5.00, true, 1),
  ('gfc-camisola-2627-numero-sim',  'gfc-camisola-2627-numero',  'Com número', 5.00, true, 1)
on conflict (id) do update set
  name = excluded.name, price_add = excluded.price_add, is_available = excluded.is_available,
  sort_order = excluded.sort_order;
