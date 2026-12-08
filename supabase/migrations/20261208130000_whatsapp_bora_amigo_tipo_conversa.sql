-- Missão whatsapp-bora-sabe-tudo-2026-12-08: o amigo/contacto pessoal também é quem o painel marcou com
-- tipo_conversa = 'pessoal-danilo' (ecrã WhatsApp da loja, menu da conversa).
create or replace function public.wa_quem_fala(p_tel text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v9 text := public.voz_tel9(p_tel);
  v_base jsonb;
  v_lojas jsonb;
  c record;
begin
  if length(v9) < 9 then return jsonb_build_object('papel', 'desconhecido'); end if;
  -- O dono (telemóvel pessoal, regra de 02/09). Responde como assistente dele; nunca diz o nome a terceiros.
  if v9 = '931992662' then
    return jsonb_build_object('papel', 'dono',
      'nota', 'É o dono da Bora a falar contigo, do telemóvel dele. Respondes como assistente dele: podes dar dados internos e fazer o que ele pedir, dentro do que as ferramentas deixam. Nunca escrevas o nome dele.');
  end if;
  v_base := public.voz_identificar(p_tel);
  select coalesce(jsonb_agg(jsonb_build_object(
           'loja_id', r.id, 'loja', r.name, 'tipo', r.category, 'parceira', coalesce(r.is_partner, false),
           'nome_contacto', lc.nome, 'pode_operar', lc.pode_operar) order by r.name), '[]'::jsonb)
    into v_lojas
    from public.loja_contactos lc join public.restaurants r on r.id = lc.restaurant_id
   where lc.ativo and public.voz_tel9(lc.telefone) = v9;
  if jsonb_array_length(v_lojas) > 0 then
    if v_base->>'papel' in ('desconhecido', 'cliente') then
      v_base := v_base || jsonb_build_object('papel', 'parceiro');
    end if;
    if (v_base->>'nome') is null and (v_lojas->0->>'nome_contacto') is not null then
      v_base := v_base || jsonb_build_object('nome', v_lojas->0->>'nome_contacto');
    end if;
    return v_base || jsonb_build_object('lojas_que_representa', v_lojas);
  end if;
  -- Amigo / contacto pessoal do dono: marcado "pessoal" no painel, ou guardado no WhatsApp com nome e sem conta Bora.
  select papel, nome, nome_fonte, tipo_conversa into c from public.whatsapp_contacts where public.voz_tel9(numero) = v9 limit 1;
  if found and (c.papel = 'pessoal' or c.tipo_conversa = 'pessoal-danilo'
       or (c.nome_fonte = 'contacto_guardado' and coalesce(c.nome, '') <> '' and v_base->>'papel' = 'desconhecido')) then
    return jsonb_build_object('papel', 'amigo', 'nome', split_part(c.nome, ' ', 1),
      'nota', 'Contacto pessoal de quem gere o número (não é cliente). Conversa humana e curta, não vendes, não mexes em contas, e a equipa é avisada.');
  end if;
  return v_base;
end $$;
revoke all on function public.wa_quem_fala(text) from public, anon, authenticated;
grant execute on function public.wa_quem_fala(text) to service_role;
