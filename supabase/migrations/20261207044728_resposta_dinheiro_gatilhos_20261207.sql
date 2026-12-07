-- Manda ao Telegram "Resposta de dinheiro" cada pedido de dinheiro novo (autorização pendente) e cada pergunta que vai ao Danilo.
create or replace function public._resposta_dinheiro_trg() returns trigger
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
begin
  if tg_table_name = 'hermes_autorizacoes' then
    if new.estado = 'pendente' and (tg_op = 'INSERT' or old.estado is distinct from 'pendente') then
      perform public._resposta_dinheiro_enviar('autorizacao', new.id);
    end if;
  elsif tg_table_name = 'hermes_perguntas' then
    if new.estado = 'no-danilo' and (tg_op = 'INSERT' or old.estado is distinct from 'no-danilo') then
      perform public._resposta_dinheiro_enviar('pergunta', new.id);
    end if;
  end if;
  return new;
end $f$;
revoke all on function public._resposta_dinheiro_trg() from public, anon, authenticated;

drop trigger if exists resposta_dinheiro_aut_trg on public.hermes_autorizacoes;
create trigger resposta_dinheiro_aut_trg after insert or update of estado on public.hermes_autorizacoes
  for each row execute function public._resposta_dinheiro_trg();
drop trigger if exists resposta_dinheiro_perg_trg on public.hermes_perguntas;
create trigger resposta_dinheiro_perg_trg after insert or update of estado on public.hermes_perguntas
  for each row execute function public._resposta_dinheiro_trg();

insert into public.hermes_porta_classes (tipo, objeto, classe, motivo, manual) values
  ('funcao','_resposta_dinheiro_trg','segredo','gatilho interno',true)
on conflict do nothing;
