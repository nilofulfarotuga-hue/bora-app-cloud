-- 07/12/2026: o pedido de dinheiro chegava duas vezes ao Danilo (aviso antigo pelo porteiro + bot "Resposta de dinheiro").
-- Agora o aviso ao telemóvel é só o bot com botões (gatilho resposta_dinheiro_aut_trg); aqui fica só o registo no sininho do painel.
create or replace function public._hp_avisar(p_texto text, p_id bigint)
returns void language plpgsql security definer set search_path to 'public','pg_temp' as $function$
begin
  if to_regprocedure('public.notify_admin_event(text,text,text,text,text,jsonb,text)') is not null then
    execute 'select public.notify_admin_event($1,$2,$3,$4,$5,$6,$7)'
      using 'hermes_autorizacao', 'high', p_texto, 'hermes_autorizacao', p_id::text, jsonb_build_object('autorizacao_id', p_id), '/admin/autorizacoes/' || p_id;
  end if;
exception when others then null;
end $function$;
