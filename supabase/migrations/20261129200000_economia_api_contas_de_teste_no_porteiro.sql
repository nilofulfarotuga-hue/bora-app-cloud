-- Missao economia-api-2026-11-29, B4 (contas de teste nunca chamam o Claude), lado da base de dados.
-- As Edge Functions publicadas so mandam ao porteiro (p_prioridade, p_robo). Publicar o client-assistant e o
-- support-chatbot pelo conector obrigava a transcrever ~250 mil caracteres de codigo que fala com clientes;
-- por isso, ate a proxima publicacao (que leva o utilizadorId pelo _shared/claude.ts), o porteiro olha para a
-- ULTIMA mensagem do utilizador nos ultimos 3 minutos dessa conversa (o Amigo/Assistente e o chat de ajuda
-- gravam a mensagem do utilizador ANTES de chamar o Claude). Se for de uma conta de teste: nao. A funcao
-- responde pela reserva gratis de sempre (Gemini). Uma conta real nunca fica sem resposta: no pior caso, com
-- duas conversas ao mesmo segundo, uma volta da conta real sai pelo Gemini.

create index if not exists idx_assistant_chat_messages_user_recente on public.assistant_chat_messages (created_at desc) where role = 'user';
create index if not exists idx_support_chatbot_messages_user_recente on public.support_chatbot_messages (created_at desc) where role = 'user';

create or replace function public.ia_ultima_conversa_de_teste(p_robo text)
returns boolean language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_user uuid;
begin
  if p_robo in ('edge-amigo', 'edge-assistente') then
    select m.user_id into v_user from assistant_chat_messages m
     where m.role = 'user' and m.created_at > now() - interval '3 minutes'
     order by m.created_at desc limit 1;
  elsif p_robo in ('edge-suporte', 'edge-suporte-humano') then
    select s.user_id into v_user from support_chatbot_messages m join support_chatbot_sessions s on s.id = m.session_id
     where m.role = 'user' and m.created_at > now() - interval '3 minutes'
     order by m.created_at desc limit 1;
  end if;
  return v_user is not null and public.ia_conta_de_teste(v_user);
end $$;
