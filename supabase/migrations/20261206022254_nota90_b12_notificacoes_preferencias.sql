-- APLICADA em produção a 06/12/2026 pela ronda-2h, por MCP, em partes (versões 20261206022254, 20261206022305).
-- É o SQL do PROPOSTA_20261205_nota90_b12_notificacoes_preferencias.sql (que fica, porque os testes o leem);
-- os 'drop policy if exists' foram omitidos por as tabelas serem novas. Interruptores como no ficheiro.

-- =====================================================================================
-- PROPOSTA (por aplicar) — nota-90-2026-12-05 · B12 Notificações à escolha
-- =====================================================================================
-- O QUE FAZ
--   1. Cria a tabela public.notificacoes_preferencias (escolhas do cliente por categoria),
--      com RLS: cada um lê e muda as suas; o admin lê todas.
--   2. Cria a função única public.pode_receber_push(user_id, categoria): a resposta à
--      pergunta "esta pessoa quer receber este tipo de aviso?". Todos os caminhos de
--      marketing passam por ela.
--   3. Cria public.filtrar_quem_pode_receber_push(user_ids[], categoria) para a Edge
--      push-clientes-alvo filtrar um lote numa só chamada.
--   4. Cria as funções do ecrã do cliente (minhas_preferencias_notificacoes e
--      definir_preferencia_notificacao) e as do painel admin
--      (admin_notif_preferencias_resumo / _utilizador / _configurar).
--   5. Cria o interruptor feature_preferencias_notificacoes em platform_settings.
--   6. Altera UMA linha em cada robô de marketing para usar pode_receber_push
--      (antes/depois em baixo). A troca é feita sobre a definição que estiver em
--      produção (pg_get_functiondef + replace), por isso não arrasta código antigo.
--
-- PORQUÊ
--   O cliente só tinha um botão "Novidades e promoções" (tudo ou nada). Passa a escolher
--   por categoria: pedidos (sempre ligado), promoções, novidades das lojas favoritas,
--   lembretes do check-in e restaurante do dia.
--
-- ONDE VIVE CADA ESCOLHA (uma só verdade por categoria, nada duplicado)
--   pedidos             nunca se filtra (não há linha em lado nenhum).
--   promocoes           public.users.marketing_opt_in  (o consentimento RGPD que já existe;
--                       grava-se pela função oficial set_marketing_opt_in).
--   checkin             public.checkin_lembrete_prefs.desligado  (já existe; grava-se pela
--                       função oficial client_checkin_lembrete_definir).
--   restaurante_do_dia  public.notificacoes_preferencias (NOVA). Sem linha = valor por
--   lojas_favoritas     defeito: segue o consentimento de promoções que já existe.
--
-- DUAS DECISÕES QUE QUEM APLICA TEM DE CONHECER (revisão de 05/12/2026)
--   a) Nestas duas categorias a escolha da pessoa manda, quando existe, para os dois lados:
--      quem NÃO aceitou promoções mas ligou "Restaurante do dia" no ecrã passa a recebê-lo
--      (é um sim dado de propósito a essa categoria, guardado com data em atualizado_em).
--      É a mesma regra que a Receita do Dia já usa em produção (_receita_aviso_quer: a linha
--      de receita_avisos manda sobre o marketing_opt_in). No check-in NÃO é assim: aí a chave
--      checkin_push_so_opt_in do painel continua a mandar primeiro, como hoje.
--      Para as promoções serem chave-mestra também aqui, basta trocar em pode_receber_push o
--      "return v_escolha" por "return v_escolha and (<regra por defeito da categoria>)".
--   b) Com o interruptor DESLIGADO as linhas desta tabela deixam de contar para os DOIS lados:
--      quem tinha desligado "Restaurante do dia" volta a recebê-lo se tiver promoções aceites.
--      É o botão de emergência (tudo como antes); as linhas ficam guardadas e voltam a valer
--      quando se ligar outra vez.
--
-- VALORES POR DEFEITO (respeitam o consentimento que já existe; lidos a 05/12/2026)
--   296 clientes, 69 com promoções aceites, 78 recusaram, 0 lembretes do check-in desligados.
--   restaurante_do_dia_so_opt_in = true, checkin_push_so_opt_in = false, reativacao_so_opt_in = true.
--   Com o interruptor DESLIGADO, ou enquanto ninguém mexer nas escolhas novas, todos os
--   robôs enviam exatamente às mesmas pessoas de hoje.
--
-- O QUE NUNCA É FILTRADO
--   Pedidos e avisos operacionais (notify-client, fases do pedido, chat, prémio ganho no
--   check-in, mensagens do admin): pode_receber_push devolve true para qualquer categoria
--   que não seja uma das quatro de marketing.
--
-- NÃO MEXE EM DINHEIRO. Não toca em orders, drivers, carteiras, ledger nem tokens.
--
-- -------------------------------------------------------------------------------------
-- ANTES / DEPOIS de cada função alterada (o resto de cada função fica igual)
-- -------------------------------------------------------------------------------------
--   public.restaurante_do_dia_processar(boolean)   [1 linha]
--   public.loja_da_manha_processar(boolean)        [1 linha]
--     ANTES : and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))
--     DEPOIS: and public.pode_receber_push(u.id, 'restaurante_do_dia')
--
--   public.checkin_lembretes_processar()           [2 linhas iguais: modo "hora habitual" e modo antigo]
--     ANTES : AND (NOT v_so_opt_in OR COALESCE(u.marketing_opt_in, false))
--     DEPOIS: AND public.pode_receber_push(u.id, 'checkin')
--
--   public._reativacao_candidatos()                [1 linha]
--     ANTES : AND (NOT v_opt_in OR us.marketing_opt_in)
--     DEPOIS: AND (NOT v_opt_in OR public.pode_receber_push(us.id, 'promocoes'))
--
--   public._admin_broadcast_alvos(text, text)      [1 linha; avisos do painel dos tipos promo, cashback, referral]
--     ANTES : WHERE EXISTS (SELECT 1 FROM public.users pu WHERE pu.id = x AND pu.marketing_opt_in);
--     DEPOIS: WHERE public.pode_receber_push(x, 'promocoes');
--
--   NÃO alteradas, de propósito:
--     receita_avisos_processar      já tem escolha por pessoa (tabela receita_avisos, no ecrã da receita).
--     carrinhos_abandonados_avisar  é sobre o carrinho da própria pessoa; hoje vai a todos, com ou
--                                   sem promoções aceites. Filtrar cortava o aviso a 227 dos 296
--                                   clientes: é decisão do Danilo, fica reportado.
--     _checkin_vale_avisar, _checkin_guardado_avisar_pedido   prémio que a pessoa ganhou (operacional).
--
-- -------------------------------------------------------------------------------------
-- COMO SE REVERTE (correr tal como está)
-- -------------------------------------------------------------------------------------
--   do $rev$
--   declare r record; v_def text;
--   begin
--     for r in select * from (values
--       ('public.restaurante_do_dia_processar(boolean)', $a$and public.pode_receber_push(u.id, 'restaurante_do_dia')$a$, $b$and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))$b$),
--       ('public.loja_da_manha_processar(boolean)',      $a$and public.pode_receber_push(u.id, 'restaurante_do_dia')$a$, $b$and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))$b$),
--       ('public.checkin_lembretes_processar()',         $a$AND public.pode_receber_push(u.id, 'checkin')$a$,            $b$AND (NOT v_so_opt_in OR COALESCE(u.marketing_opt_in, false))$b$),
--       ('public._reativacao_candidatos()',              $a$AND (NOT v_opt_in OR public.pode_receber_push(us.id, 'promocoes'))$a$, $b$AND (NOT v_opt_in OR us.marketing_opt_in)$b$),
--       ('public._admin_broadcast_alvos(text,text)',     $a$WHERE public.pode_receber_push(x, 'promocoes');$a$,          $b$WHERE EXISTS (SELECT 1 FROM public.users pu WHERE pu.id = x AND pu.marketing_opt_in);$b$)
--     ) as t(fn, de, para)
--     loop
--       v_def := pg_get_functiondef(to_regprocedure(r.fn));
--       if position(r.de in v_def) > 0 then execute replace(v_def, r.de, r.para); end if;
--     end loop;
--   end $rev$;
--   drop function if exists public.admin_notif_preferencias_configurar(boolean);
--   drop function if exists public.admin_notif_preferencias_utilizador(text);
--   drop function if exists public.admin_notif_preferencias_resumo();
--   drop function if exists public.definir_preferencia_notificacao(text, boolean);
--   drop function if exists public.minhas_preferencias_notificacoes();
--   drop function if exists public.filtrar_quem_pode_receber_push(uuid[], text);
--   drop function if exists public.pode_receber_push(uuid, text);
--   delete from public.platform_settings where key = 'feature_preferencias_notificacoes';
--   -- a tabela guarda escolhas de clientes: antes de a apagar, cópia
--   -- create table public.bkp_notificacoes_preferencias_AAAAMMDD as table public.notificacoes_preferencias;
--   -- drop table public.notificacoes_preferencias;
--   (Para só desligar sem reverter: feature_preferencias_notificacoes = false no painel.)
--
-- -------------------------------------------------------------------------------------
-- PROVA A CORRER DEPOIS DE APLICAR (tudo em rollback: o RAISE desfaz o bloco inteiro)
-- -------------------------------------------------------------------------------------
--   Mostra, no registo de envios do restaurante do dia (restaurante_do_dia_pessoas), que:
--     A  desligou as promoções pelo caminho real da app        -> NÃO entra no envio
--     B  tem promoções ligadas e não mexeu em mais nada         -> entra
--     C  tem promoções ligadas mas desligou "restaurante do dia" -> NÃO entra
--   O net.http_post só põe o pedido na fila do pg_net dentro da transação; com o rollback
--   a fila fica vazia e NENHUM push sai. O DELETE do registo de hoje também é desfeito.
--   Se o robô responder "sem_restaurante_aberto" (ou um erro seu, ex.: segredos_em_falta) o
--   veredicto sai INCONCLUSIVO: repetir com um restaurante aberto. Resultado esperado:
--   "veredicto":"PASSA".
--
--   do $prova$
--   declare
--     v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
--     v_ids  uuid[];
--     v_a uuid; v_b uuid; v_c uuid;
--     v_robo jsonb; v_ra jsonb; v_rc jsonb;
--     v_a_log boolean; v_b_log boolean; v_c_log boolean;
--   begin
--     select array_agg(x.id) into v_ids from (
--       select u.id from public.users u
--        where public._checkin_e_cliente(u.id)
--          and coalesce(u.marketing_opt_in, false)
--          and exists (select 1 from public.client_push_tokens t where t.user_id = u.id and t.active)
--          and not exists (select 1 from public.notificacoes_preferencias n where n.user_id = u.id)
--        order by u.id limit 3) x;
--     if coalesce(array_length(v_ids, 1), 0) < 3 then
--       raise exception 'RESULT %', jsonb_build_object('veredicto', 'INCONCLUSIVO', 'motivo', 'menos de 3 clientes com promoções aceites e aparelho ativo');
--     end if;
--     v_a := v_ids[1]; v_b := v_ids[2]; v_c := v_ids[3];
--     delete from public.restaurante_do_dia_pessoas where dia = v_hoje and user_id = any (v_ids);
--
--     perform set_config('request.jwt.claims', jsonb_build_object('sub', v_a, 'role', 'authenticated')::text, true);
--     v_ra := public.definir_preferencia_notificacao('promocoes', false);
--     perform set_config('request.jwt.claims', jsonb_build_object('sub', v_c, 'role', 'authenticated')::text, true);
--     v_rc := public.definir_preferencia_notificacao('restaurante_do_dia', false);
--     perform set_config('request.jwt.claims', '', true);
--
--     v_robo := public.restaurante_do_dia_processar(true);
--
--     v_a_log := exists (select 1 from public.restaurante_do_dia_pessoas where dia = v_hoje and user_id = v_a);
--     v_b_log := exists (select 1 from public.restaurante_do_dia_pessoas where dia = v_hoje and user_id = v_b);
--     v_c_log := exists (select 1 from public.restaurante_do_dia_pessoas where dia = v_hoje and user_id = v_c);
--
--     raise exception 'RESULT %', jsonb_build_object(
--       'veredicto', case when v_robo ->> 'motivo' is not null
--                           or coalesce((v_robo ->> 'ok')::boolean, false) is not true then 'INCONCLUSIVO'
--                         when not v_a_log and v_b_log and not v_c_log then 'PASSA' else 'FALHA' end,
--       'robo', v_robo,
--       'A_promocoes_desligadas_no_registo', v_a_log,
--       'B_tudo_ligado_no_registo', v_b_log,
--       'C_restaurante_do_dia_desligado_no_registo', v_c_log,
--       'A_resposta_da_app', v_ra, 'C_resposta_da_app', v_rc,
--       'pode_A', public.pode_receber_push(v_a, 'restaurante_do_dia'),
--       'pode_B', public.pode_receber_push(v_b, 'restaurante_do_dia'),
--       'pode_C', public.pode_receber_push(v_c, 'restaurante_do_dia'),
--       'pedidos_nunca_filtrados', public.pode_receber_push(v_a, 'pedidos') and public.pode_receber_push(v_a, 'order_status'));
--   end $prova$;
-- =====================================================================================


-- 1. Interruptor (nasce ligado no servidor; a app trata-o como desligado se não o conseguir ler)
insert into public.platform_settings (key, value, description, category)
values ('feature_preferencias_notificacoes', 'true'::jsonb,
        'Notificações à escolha: o cliente escolhe no Perfil quais avisos quer receber (promoções, lojas favoritas, lembretes do check-in, restaurante do dia). Desligado: o app volta ao botão único "Novidades e promoções" e os robôs de avisos ignoram as escolhas novas. Os avisos de pedidos nunca são desligados.',
        'cliente')
on conflict (key) do nothing;


-- 2. Tabela das escolhas novas
create table if not exists public.notificacoes_preferencias (
  user_id       uuid        not null references auth.users (id) on delete cascade,
  categoria     text        not null,
  ligado        boolean     not null,
  atualizado_em timestamptz not null default now(),
  constraint notificacoes_preferencias_pkey primary key (user_id, categoria),
  -- promoções e check-in NÃO entram aqui: a verdade deles já vive em users.marketing_opt_in
  -- e em checkin_lembrete_prefs. Guardar outra vez criava duas verdades.
  constraint notificacoes_preferencias_categoria_check
    check (categoria in ('lojas_favoritas', 'restaurante_do_dia'))
);

comment on table public.notificacoes_preferencias is
  'Notificações à escolha (nota-90 B12): escolha do cliente para as categorias sem casa própria. Sem linha = valor por defeito (ver public.pode_receber_push).';

alter table public.notificacoes_preferencias enable row level security;

revoke all on table public.notificacoes_preferencias from public, anon;
grant select, insert, update, delete on table public.notificacoes_preferencias to authenticated;
grant all on table public.notificacoes_preferencias to service_role;

drop policy if exists notificacoes_preferencias_ler on public.notificacoes_preferencias;
create policy notificacoes_preferencias_ler on public.notificacoes_preferencias
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists notificacoes_preferencias_criar on public.notificacoes_preferencias;
create policy notificacoes_preferencias_criar on public.notificacoes_preferencias
  for insert to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists notificacoes_preferencias_mudar on public.notificacoes_preferencias;
create policy notificacoes_preferencias_mudar on public.notificacoes_preferencias
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists notificacoes_preferencias_apagar on public.notificacoes_preferencias;
create policy notificacoes_preferencias_apagar on public.notificacoes_preferencias
  for delete to authenticated
  using (user_id = (select auth.uid()));


-- 3. A função única
create or replace function public.pode_receber_push(p_user_id uuid, p_categoria text)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_cat     text := lower(btrim(coalesce(p_categoria, '')));
  v_opt_in  boolean;
  v_escolha boolean;
begin
  -- Pedidos e avisos operacionais nunca se filtram: tudo o que não for uma das quatro
  -- categorias de marketing passa sempre.
  if v_cat not in ('promocoes', 'lojas_favoritas', 'checkin', 'restaurante_do_dia') then
    return true;
  end if;
  if p_user_id is null then
    return false;
  end if;

  v_opt_in := coalesce((select u.marketing_opt_in from public.users u where u.id = p_user_id), false);

  -- Promoções = o consentimento RGPD que já existe.
  if v_cat = 'promocoes' then
    return v_opt_in;
  end if;

  -- Check-in = as duas regras que o robô já aplicava (chave do painel + botão do cartão do check-in).
  if v_cat = 'checkin' then
    return (not coalesce((select (s.value #>> '{}')::boolean from public.platform_settings s
                           where s.key = 'checkin_push_so_opt_in'), false)
            or v_opt_in)
       and not exists (select 1 from public.checkin_lembrete_prefs p
                        where p.user_id = p_user_id and p.desligado);
  end if;

  -- Restaurante do dia e lojas favoritas: a escolha da pessoa manda, quando existe
  -- (e só com o interruptor ligado).
  if coalesce((select (s.value #>> '{}')::boolean from public.platform_settings s
                where s.key = 'feature_preferencias_notificacoes'), false) then
    select n.ligado into v_escolha
      from public.notificacoes_preferencias n
     where n.user_id = p_user_id and n.categoria = v_cat;
    if found then
      return v_escolha;
    end if;
  end if;

  -- Sem escolha: vale o que já valia.
  if v_cat = 'restaurante_do_dia' then
    return not coalesce((select (s.value #>> '{}')::boolean from public.platform_settings s
                          where s.key = 'restaurante_do_dia_so_opt_in'), false)
           or v_opt_in;
  end if;
  return v_opt_in;  -- lojas_favoritas
end;
$fn$;

comment on function public.pode_receber_push(uuid, text) is
  'Notificações à escolha (nota-90 B12): esta pessoa quer receber avisos desta categoria? Categorias de marketing: promocoes, lojas_favoritas, checkin, restaurante_do_dia. Qualquer outra (pedidos, operacional) devolve sempre true.';

-- Fechada: só o servidor (a resposta revela o consentimento de outra pessoa).
revoke all on function public.pode_receber_push(uuid, text) from public, anon, authenticated;
grant execute on function public.pode_receber_push(uuid, text) to service_role;


-- 4. Filtro de um lote (para a Edge push-clientes-alvo)
create or replace function public.filtrar_quem_pode_receber_push(p_user_ids uuid[], p_categoria text)
returns uuid[]
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select coalesce(array_agg(x), array[]::uuid[])
    from unnest(coalesce(p_user_ids, array[]::uuid[])) as x
   where public.pode_receber_push(x, p_categoria);
$fn$;

revoke all on function public.filtrar_quem_pode_receber_push(uuid[], text) from public, anon, authenticated;
grant execute on function public.filtrar_quem_pode_receber_push(uuid[], text) to service_role;


-- 5. Ecrã do cliente: ler
create or replace function public.minhas_preferencias_notificacoes()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'sem_sessao');
  end if;
  return jsonb_build_object(
    'ok', true,
    'ligado', coalesce((select (s.value #>> '{}')::boolean from public.platform_settings s
                         where s.key = 'feature_preferencias_notificacoes'), false),
    'pedidos', true,
    'promocoes', public.pode_receber_push(v_uid, 'promocoes'),
    'lojas_favoritas', public.pode_receber_push(v_uid, 'lojas_favoritas'),
    'checkin', public.pode_receber_push(v_uid, 'checkin'),
    'restaurante_do_dia', public.pode_receber_push(v_uid, 'restaurante_do_dia'));
end;
$fn$;

revoke all on function public.minhas_preferencias_notificacoes() from public, anon;
grant execute on function public.minhas_preferencias_notificacoes() to authenticated, service_role;


-- 6. Ecrã do cliente: mudar (grava na hora e devolve o estado inteiro)
create or replace function public.definir_preferencia_notificacao(p_categoria text, p_ligado boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  v_cat text := lower(btrim(coalesce(p_categoria, '')));
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'sem_sessao');
  end if;
  if p_ligado is null then
    return jsonb_build_object('ok', false, 'reason', 'valor_em_falta');
  end if;
  if not coalesce((select (s.value #>> '{}')::boolean from public.platform_settings s
                    where s.key = 'feature_preferencias_notificacoes'), false) then
    return jsonb_build_object('ok', false, 'reason', 'desligado');
  end if;

  if v_cat = 'pedidos' then
    -- os avisos dos pedidos não se desligam
    return jsonb_build_object('ok', false, 'reason', 'sempre_ligado');
  elsif v_cat = 'promocoes' then
    -- o consentimento RGPD continua a ter uma só casa e uma só função
    perform public.set_marketing_opt_in(p_ligado);
  elsif v_cat = 'checkin' then
    perform public.client_checkin_lembrete_definir(p_ligado);
  elsif v_cat in ('lojas_favoritas', 'restaurante_do_dia') then
    insert into public.notificacoes_preferencias (user_id, categoria, ligado, atualizado_em)
    values (v_uid, v_cat, p_ligado, now())
    on conflict (user_id, categoria)
    do update set ligado = excluded.ligado, atualizado_em = now();
  else
    return jsonb_build_object('ok', false, 'reason', 'categoria_invalida');
  end if;

  return public.minhas_preferencias_notificacoes();
end;
$fn$;

revoke all on function public.definir_preferencia_notificacao(text, boolean) from public, anon;
grant execute on function public.definir_preferencia_notificacao(text, boolean) to authenticated, service_role;


-- 7. Painel admin: números por categoria
create or replace function public.admin_notif_preferencias_resumo()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v jsonb;
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'ligado', coalesce((select (s.value #>> '{}')::boolean from public.platform_settings s
                         where s.key = 'feature_preferencias_notificacoes'), false),
    'clientes', count(*),
    'com_aparelho', count(*) filter (where exists (select 1 from public.client_push_tokens t
                                                    where t.user_id = u.id and t.active)),
    'categorias', jsonb_build_array(
      jsonb_build_object('categoria', 'promocoes',
        'desligadas', count(*) filter (where not public.pode_receber_push(u.id, 'promocoes')),
        'por_escolha', count(*) filter (where not coalesce(u.marketing_opt_in, false)
                                          and u.marketing_respondido_em is not null)),
      jsonb_build_object('categoria', 'lojas_favoritas',
        'desligadas', count(*) filter (where not public.pode_receber_push(u.id, 'lojas_favoritas')),
        'por_escolha', count(*) filter (where exists (select 1 from public.notificacoes_preferencias n
                                                       where n.user_id = u.id and n.categoria = 'lojas_favoritas'
                                                         and not n.ligado))),
      jsonb_build_object('categoria', 'checkin',
        'desligadas', count(*) filter (where not public.pode_receber_push(u.id, 'checkin')),
        'por_escolha', count(*) filter (where exists (select 1 from public.checkin_lembrete_prefs p
                                                       where p.user_id = u.id and p.desligado))),
      jsonb_build_object('categoria', 'restaurante_do_dia',
        'desligadas', count(*) filter (where not public.pode_receber_push(u.id, 'restaurante_do_dia')),
        'por_escolha', count(*) filter (where exists (select 1 from public.notificacoes_preferencias n
                                                       where n.user_id = u.id and n.categoria = 'restaurante_do_dia'
                                                         and not n.ligado)))))
    into v
    from public.users u
   where coalesce(u.role, 'client') = 'client';
  return v;
end;
$fn$;

revoke all on function public.admin_notif_preferencias_resumo() from public, anon;
grant execute on function public.admin_notif_preferencias_resumo() to authenticated, service_role;


-- 8. Painel admin: ficha de um utilizador (procura por nome, e-mail ou telefone)
create or replace function public.admin_notif_preferencias_utilizador(p_busca text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_q text := lower(btrim(coalesce(p_busca, '')));
  v   jsonb;
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if length(v_q) < 2 then
    return '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(to_jsonb(f) order by f.nome), '[]'::jsonb) into v
    from (
      select u.id as user_id,
             coalesce(nullif(btrim(u.name), ''), 'Cliente') as nome,
             u.email,
             u.phone as telefone,
             exists (select 1 from public.client_push_tokens t where t.user_id = u.id and t.active) as tem_aparelho,
             true as pedidos,
             public.pode_receber_push(u.id, 'promocoes') as promocoes,
             public.pode_receber_push(u.id, 'lojas_favoritas') as lojas_favoritas,
             public.pode_receber_push(u.id, 'checkin') as checkin,
             public.pode_receber_push(u.id, 'restaurante_do_dia') as restaurante_do_dia,
             u.marketing_respondido_em as promocoes_respondeu_em,
             (select max(n.atualizado_em) from public.notificacoes_preferencias n where n.user_id = u.id) as escolheu_em
        from public.users u
       where position(v_q in lower(coalesce(u.name, ''))) > 0
          or position(v_q in lower(coalesce(u.email, ''))) > 0
          or position(v_q in replace(coalesce(u.phone, ''), ' ', '')) > 0
       order by u.name nulls last
       limit 20
    ) f;
  return v;
end;
$fn$;

revoke all on function public.admin_notif_preferencias_utilizador(text) from public, anon;
grant execute on function public.admin_notif_preferencias_utilizador(text) to authenticated, service_role;


-- 9. Painel admin: ligar / desligar
create or replace function public.admin_notif_preferencias_configurar(p_ligado boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_admin record;
begin
  select g.admin_id, g.admin_email into v_admin from public._admin_op_guard() g;
  if p_ligado is null then
    raise exception 'valor_em_falta';
  end if;
  update public.platform_settings
     set value = to_jsonb(p_ligado), updated_at = now(), updated_by = auth.uid()
   where key = 'feature_preferencias_notificacoes';
  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (v_admin.admin_id, v_admin.admin_email, 'notif_preferencias_configurar', 'platform_setting',
          'feature_preferencias_notificacoes', jsonb_build_object('ligado', p_ligado));
  return public.admin_notif_preferencias_resumo();
end;
$fn$;

revoke all on function public.admin_notif_preferencias_configurar(boolean) from public, anon;
grant execute on function public.admin_notif_preferencias_configurar(boolean) to authenticated, service_role;


-- 10. Os robôs passam a perguntar à função única (uma linha por função; ver ANTES/DEPOIS no topo).
--     Idempotente: se a linha nova já lá está, não faz nada. Se a função mudou entretanto e a
--     linha antiga não aparece o número de vezes esperado, PARA com erro e nada é alterado.
do $altera$
declare
  r     record;
  v_def text;
  v_n   integer;
begin
  for r in
    select * from (values
      ('public.restaurante_do_dia_processar(boolean)',
       $a$and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))$a$,
       $b$and public.pode_receber_push(u.id, 'restaurante_do_dia')$b$, 1),
      ('public.loja_da_manha_processar(boolean)',
       $a$and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))$a$,
       $b$and public.pode_receber_push(u.id, 'restaurante_do_dia')$b$, 1),
      ('public.checkin_lembretes_processar()',
       $a$AND (NOT v_so_opt_in OR COALESCE(u.marketing_opt_in, false))$a$,
       $b$AND public.pode_receber_push(u.id, 'checkin')$b$, 2),
      ('public._reativacao_candidatos()',
       $a$AND (NOT v_opt_in OR us.marketing_opt_in)$a$,
       $b$AND (NOT v_opt_in OR public.pode_receber_push(us.id, 'promocoes'))$b$, 1),
      ('public._admin_broadcast_alvos(text,text)',
       $a$WHERE EXISTS (SELECT 1 FROM public.users pu WHERE pu.id = x AND pu.marketing_opt_in);$a$,
       $b$WHERE public.pode_receber_push(x, 'promocoes');$b$, 1)
    ) as t(fn, antes, depois, vezes)
  loop
    if to_regprocedure(r.fn) is null then
      raise exception 'nota90 b12: a função % não existe. Nada foi alterado.', r.fn;
    end if;
    v_def := pg_get_functiondef(to_regprocedure(r.fn));
    v_n := (length(v_def) - length(replace(v_def, r.antes, ''))) / length(r.antes);
    if v_n = 0 and position(r.depois in v_def) > 0 then
      raise notice 'nota90 b12: % já usa pode_receber_push, nada a fazer', r.fn;
      continue;
    end if;
    if v_n <> r.vezes then
      raise exception 'nota90 b12: % mudou desde 05/12/2026 (esperava a linha antiga % vez(es), encontrei %). Nada foi alterado: rever a proposta.',
        r.fn, r.vezes, v_n;
    end if;
    execute replace(v_def, r.antes, r.depois);
  end loop;
end
$altera$;
