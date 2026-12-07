-- Canal "Resposta de dinheiro" no Telegram (pedido do Danilo na entrevista de 06/12/2026).
-- Chave interna para a base chamar a função resposta-dinheiro (não sai daqui).
select vault.create_secret(encode(gen_random_bytes(32),'hex'), 'resposta_dinheiro_chave', 'chave interna da Edge resposta-dinheiro')
where not exists (select 1 from vault.secrets where name = 'resposta_dinheiro_chave');

create or replace function public.resposta_dinheiro_chave_ok(p text)
returns boolean language sql security definer set search_path to 'public','pg_temp' as $f$
  select coalesce(p,'') <> '' and p = (select decrypted_secret from vault.decrypted_secrets where name = 'resposta_dinheiro_chave')
$f$;
revoke all on function public.resposta_dinheiro_chave_ok(text) from public, anon, authenticated;
grant execute on function public.resposta_dinheiro_chave_ok(text) to service_role;

create or replace function public._resposta_dinheiro_enviar(p_tipo text, p_id bigint)
returns void language plpgsql security definer set search_path to 'public','pg_temp' as $f$
begin
  perform net.http_post(
    url := 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/resposta-dinheiro',
    headers := jsonb_build_object('Content-Type','application/json',
                 'x-chave', (select decrypted_secret from vault.decrypted_secrets where name = 'resposta_dinheiro_chave')),
    body := jsonb_build_object('acao','enviar','tipo',p_tipo,'id',p_id));
exception when others then null;
end $f$;
revoke all on function public._resposta_dinheiro_enviar(text,bigint) from public, anon, authenticated;

insert into public.hermes_porta_classes (tipo, objeto, classe, motivo, manual) values
  ('funcao','resposta_dinheiro_chave_ok','segredo','le o cofre',true),
  ('funcao','_resposta_dinheiro_enviar','segredo','le o cofre',true)
on conflict do nothing;
