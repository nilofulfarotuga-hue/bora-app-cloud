create or replace function public.voz_saida_estado(
  p_id uuid, p_estado text, p_erro text default null, p_chamada_id uuid default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.voz_chamadas_saida%rowtype;
begin
  if not public._voz_saida_quem_pode() then raise exception 'so servidor' using errcode = '42501'; end if;
  if p_estado not in ('a_ligar','em_curso','concluida','sem_resposta','falhou','cancelada') then
    return jsonb_build_object('ok', false, 'erro', 'estado_invalido');
  end if;
  update public.voz_chamadas_saida
     set estado = p_estado, erro = coalesce(left(p_erro, 500), erro),
         chamada_id = coalesce(p_chamada_id, chamada_id), atualizado_em = now()
   where id = p_id
  returning * into r;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if p_chamada_id is not null then
    update public.chamadas_voz
       set direcao = 'saida', motivo = r.motivo, saida_id = r.id, teste = teste or r.teste,
           nome_identificado = coalesce(nome_identificado, r.nome)
     where id = p_chamada_id;
  end if;
  return jsonb_build_object('ok', true, 'id', r.id, 'estado', r.estado, 'motivo', r.motivo,
    'motivo_tipo', r.motivo_tipo, 'papel', r.papel, 'nome', r.nome, 'pedido_id', r.pedido_id, 'teste', r.teste);
end $$;
revoke all on function public.voz_saida_estado(uuid, text, text, uuid) from public, anon, authenticated;
grant execute on function public.voz_saida_estado(uuid, text, text, uuid) to service_role;
