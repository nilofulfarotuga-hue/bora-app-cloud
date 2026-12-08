-- Missão robos-sabem-tudo-2026-12-08, ADENDO 1 do Danilo (14:58), escada c): "o que ele não souber, pergunta ao
-- Claude Code, o Claude Code pode tomar a frente dele e responder".
--
-- Fila wa_consultas_agente: o robô do WhatsApp (voz-cerebro, ferramenta consultar_agente) põe aqui a pergunta que
-- nem as ferramentas nem o livro respondem, com a conversa recente, e diz à pessoa que vai confirmar. Um
-- trabalhador no PC (ferramentas/whatsapp-loja/agente_consultas.py, Claude Code em modo sem janela, plano do
-- Danilo) pega nela, investiga só a ler (repo, Supabase, Córtex, livro) e responde. A resposta sai sozinha na
-- mesma conversa pela fila de saída de sempre (whatsapp_saida, que o servidor do PC já esvazia pelo emitir).
-- Enquanto assumir_ate estiver no futuro, o agente tem a conversa: as mensagens novas da pessoa entram como
-- novas consultas e o robô fica calado. Prazo: 3 minutos; passado o prazo, a equipa é avisada (porteiro) e a
-- pessoa recebe uma frase honesta. Provas (teste=true) nunca mandam mensagens nem avisam como urgente.
-- Só o servidor (service_role) mexe nesta fila; RLS ligada sem políticas.

create table if not exists public.wa_consultas_agente (
  id            uuid primary key default gen_random_uuid(),
  criado_em     timestamptz not null default now(),
  canal         text not null default 'whatsapp',
  conversa      text,
  numero        text,
  pergunta      text not null,
  contexto      jsonb not null default '[]'::jsonb,
  estado        text not null default 'pendente'
                check (estado in ('pendente', 'a_tratar', 'respondida', 'enviada', 'expirada', 'erro')),
  prazo_ate     timestamptz not null default now() + interval '3 minutes',
  pego_em       timestamptz,
  pego_por      text,
  resposta      text,
  respondido_em timestamptz,
  passar_equipa boolean not null default false,
  assumir_ate   timestamptz,
  saida_id      uuid,
  teste         boolean not null default false,
  nota          text
);
create index if not exists wa_consultas_agente_fila_idx on public.wa_consultas_agente (estado, criado_em);
create index if not exists wa_consultas_agente_conversa_idx on public.wa_consultas_agente (conversa, criado_em desc);
alter table public.wa_consultas_agente enable row level security;
comment on table public.wa_consultas_agente is
  'Escada c) do robô do WhatsApp (08/12/2026): perguntas que o robô passa ao Claude Code (trabalhador no PC). Prazo 3 min.';

-- Porta por onde sai a resposta: a última por onde a pessoa escreveu (hoje pc-extensao).
create or replace function public._wa_consulta_porta(p_numero text)
returns text
language sql
stable
security definer
set search_path to 'public'
as $function$
  select coalesce((select m.porta from public.whatsapp_messages m
                    where m.numero = p_numero and m.direcao = 'entrada' and m.porta is not null
                    order by m.created_at desc limit 1), 'pc-extensao');
$function$;

-- O trabalhador pega na consulta mais antiga ainda dentro do prazo (uma de cada vez, sem duas mãos na mesma).
create or replace function public.wa_consulta_agente_pegar(p_quem text default 'pc')
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v public.wa_consultas_agente;
  v_antes jsonb;
begin
  if coalesce(auth.role(), '') <> 'service_role' and session_user not in ('postgres', 'supabase_admin') then
    raise exception 'wa_consulta_agente_pegar: só o servidor';
  end if;
  select * into v from public.wa_consultas_agente
   where estado = 'pendente' and prazo_ate > now()
   order by criado_em
   limit 1
   for update skip locked;
  if v.id is null then return null; end if;
  update public.wa_consultas_agente set estado = 'a_tratar', pego_em = now(), pego_por = left(coalesce(p_quem, 'pc'), 60)
   where id = v.id;
  -- consultas anteriores desta conversa (para o agente seguir o fio quando tem a conversa)
  select coalesce(jsonb_agg(jsonb_build_object('pergunta', c.pergunta, 'resposta', c.resposta,
                                               'quando', to_char(c.criado_em at time zone 'Europe/Lisbon', 'HH24:MI'))
                            order by c.criado_em), '[]'::jsonb)
    into v_antes
    from public.wa_consultas_agente c
   where c.conversa = v.conversa and c.id <> v.id and c.criado_em > now() - interval '2 hours';
  return jsonb_build_object('id', v.id, 'canal', v.canal, 'conversa', v.conversa, 'numero', v.numero,
    'pergunta', v.pergunta, 'contexto', v.contexto, 'consultas_antes', v_antes, 'teste', v.teste,
    'prazo_ate', v.prazo_ate, 'segundos_que_faltam', greatest(0, extract(epoch from (v.prazo_ate - now()))::int));
end;
$function$;

-- A resposta do agente: grava e, no WhatsApp real, põe-na na fila de saída da porta da conversa.
-- p_assumir_min (0 a 30): o agente fica com a conversa esses minutos. p_passar_equipa: a equipa é avisada também.
create or replace function public.wa_consulta_agente_responder(p_id uuid, p_resposta text, p_assumir_min int default 0,
                                                               p_passar_equipa boolean default false, p_quem text default 'pc')
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v public.wa_consultas_agente;
  v_txt text := left(btrim(coalesce(p_resposta, '')), 1500);
  v_saida uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' and session_user not in ('postgres', 'supabase_admin') then
    raise exception 'wa_consulta_agente_responder: só o servidor';
  end if;
  select * into v from public.wa_consultas_agente where id = p_id for update;
  if v.id is null then return jsonb_build_object('ok', false, 'erro', 'consulta não existe'); end if;
  if v.estado not in ('pendente', 'a_tratar') then
    return jsonb_build_object('ok', false, 'erro', 'consulta já fechada: ' || v.estado);
  end if;
  if length(v_txt) < 2 then return jsonb_build_object('ok', false, 'erro', 'resposta vazia'); end if;

  if v.canal = 'whatsapp' and not v.teste and coalesce(v.numero, '') <> '' then
    insert into public.whatsapp_saida (numero, texto, porta_destino, motivo, origem)
    values (v.numero, v_txt, public._wa_consulta_porta(v.numero), 'consultar_agente', v.id::text)
    returning id into v_saida;
  end if;
  if p_passar_equipa then
    insert into public.porteiro_entrada (origem, nivel, texto)
    values ('whatsapp-bora', case when v.teste then 'INFO' else 'URGENTE' end,
            left('💬 WHATSAPP DA BORA' || case when v.teste then ' [TESTE]' else '' end || ' — o agente pede a equipa' || chr(10) ||
                 'Quem: ' || coalesce(v.numero, '?') || chr(10) || 'Pergunta: ' || v.pergunta || chr(10) ||
                 'Resposta dada: ' || v_txt, 3900));
  end if;
  update public.wa_consultas_agente
     set estado = case when v_saida is not null then 'enviada' else 'respondida' end,
         resposta = v_txt, respondido_em = now(), saida_id = v_saida, passar_equipa = coalesce(p_passar_equipa, false),
         assumir_ate = case when coalesce(p_assumir_min, 0) > 0
                            then now() + make_interval(mins => least(30, p_assumir_min)) end,
         pego_por = coalesce(pego_por, left(coalesce(p_quem, 'pc'), 60))
   where id = v.id;
  return jsonb_build_object('ok', true, 'estado', case when v_saida is not null then 'enviada' else 'respondida' end,
                            'mensagem_na_fila', v_saida is not null, 'teste', v.teste);
end;
$function$;

-- Passou o prazo sem resposta: a equipa é avisada e a pessoa recebe uma frase honesta (uma vez por consulta).
create or replace function public.wa_consultas_agente_expirar()
returns int
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  r public.wa_consultas_agente;
  n int := 0;
begin
  if coalesce(auth.role(), '') <> 'service_role' and session_user not in ('postgres', 'supabase_admin') then
    raise exception 'wa_consultas_agente_expirar: só o servidor';
  end if;
  for r in select * from public.wa_consultas_agente
            where estado in ('pendente', 'a_tratar') and prazo_ate < now()
            order by criado_em limit 50 for update skip locked loop
    update public.wa_consultas_agente set estado = 'expirada', nota = 'sem resposta do agente no prazo' where id = r.id;
    insert into public.porteiro_entrada (origem, nivel, texto)
    values ('whatsapp-bora', case when r.teste then 'INFO' else 'URGENTE' end,
            left('💬 WHATSAPP DA BORA' || case when r.teste then ' [TESTE]' else '' end ||
                 ' — o agente não respondeu em 3 minutos' || chr(10) || 'Quem: ' || coalesce(r.numero, '?') || chr(10) ||
                 'Pergunta: ' || r.pergunta || chr(10) || 'Responde-lhe tu por este WhatsApp.', 3900));
    if r.canal = 'whatsapp' and not r.teste and coalesce(r.numero, '') <> '' then
      insert into public.whatsapp_saida (numero, texto, porta_destino, motivo, origem)
      values (r.numero, 'Peço desculpa pela demora: ainda não consegui confirmar isto com certeza. Já passei a sua pergunta à equipa, que lhe responde aqui assim que possível.',
              public._wa_consulta_porta(r.numero), 'consultar_agente:prazo', r.id::text);
    end if;
    n := n + 1;
  end loop;
  return n;
end;
$function$;

grant execute on function public.wa_consulta_agente_pegar(text) to service_role;
grant execute on function public.wa_consulta_agente_responder(uuid, text, int, boolean, text) to service_role;
grant execute on function public.wa_consultas_agente_expirar() to service_role;
grant execute on function public._wa_consulta_porta(text) to service_role;

-- Vigia do prazo: de minuto a minuto.
select cron.schedule('wa-consultas-agente-prazo', '* * * * *', $$select public.wa_consultas_agente_expirar()$$);
