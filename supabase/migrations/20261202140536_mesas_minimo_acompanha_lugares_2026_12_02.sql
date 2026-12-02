-- Missão jyosmi-parceiro-2026-12-02 (adendo 2): o parceiro muda os lugares da mesa no painel;
-- se baixar os lugares abaixo do mínimo, o mínimo desce com eles (em vez de dar erro).
create or replace function public._mesa_minimo_acompanha_lugares()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.capacity_min is null or new.capacity_min < 1 then
    new.capacity_min := 1;
  end if;
  if new.capacity is not null and new.capacity_min > new.capacity then
    new.capacity_min := new.capacity;
  end if;
  return new;
end $$;
create trigger trg_mesa_minimo_acompanha_lugares before insert or update on public.restaurant_tables
  for each row execute function public._mesa_minimo_acompanha_lugares();
