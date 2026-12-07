-- Correção de 06/12 21:35: a resposta da pergunta 1 foi entregue ao cobrador (o Emerson delega tarefas "para emerson") e a pergunta ficou com pedida_por 'claude-ai'.
-- 1) quem pergunta: se não for um agente conhecido (ou disser claude-ai/danilo), fica 'emerson'.
create or replace function public._hp_quem_normalizar(p text)
returns text language sql stable set search_path to 'public', 'pg_temp' as $f$
  select case when lower(btrim(coalesce(p,''))) in ('emerson','hermes') then 'emerson'
              when exists (select 1 from agentes_estado a where a.agente = lower(btrim(coalesce(p,'')))) then lower(btrim(p))
              else 'emerson' end
$f$;
create or replace function public.hermes_pergunta_trigger_quem()
returns trigger language plpgsql set search_path to 'public', 'pg_temp' as $f$
begin
  if new.importada_de is null then new.pedida_por := public._hp_quem_normalizar(new.pedida_por); end if;
  return new;
end $f$;
create trigger hermes_perguntas_quem_trg before insert on public.hermes_perguntas
  for each row execute function public.hermes_pergunta_trigger_quem();
update public.hermes_perguntas set pedida_por = 'emerson' where id = 1 and pedida_por = 'claude-ai';
-- 2) o aviso da resposta diz claramente que não se delega e que só quem perguntou age.
create or replace function public.hermes_pergunta_aviso_titulo()
returns trigger language plpgsql set search_path to 'public', 'pg_temp' as $f$
begin
  if new.origem = 'claude-ai' and new.titulo like 'Resposta da Claude.ai a pergunta %' then
    new.tipo := 'pergunta';
    new.tarefa := 'NAO DELEGAR: esta resposta e para quem fez a pergunta (' || new.para || '). Trata tu mesmo.' || E'\n\n' || new.tarefa;
  end if;
  return new;
end $f$;
create trigger despacho_resposta_pergunta_trg before insert on public.despacho
  for each row execute function public.hermes_pergunta_aviso_titulo();
insert into public.hermes_porta_classes (tipo, objeto, classe, motivo, manual) values
  ('funcao','_hp_quem_normalizar','controlo','canal de perguntas',true),
  ('funcao','hermes_pergunta_trigger_quem','controlo','canal de perguntas',true),
  ('funcao','hermes_pergunta_aviso_titulo','controlo','canal de perguntas',true)
on conflict do nothing;
