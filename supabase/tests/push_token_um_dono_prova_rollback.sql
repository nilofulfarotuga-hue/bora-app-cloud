-- Prova (com ROLLBACK) da migração 20261207212736_push_token_um_dono_por_aparelho.
-- Missão fecho-tudo-2026-12-07, bloco E2. Só contas de teste (@boraapp.test);
-- acaba SEMPRE com uma exceção, para nada ficar gravado. A mensagem da
-- exceção é o resultado: 'PROVA OK …' ou 'PROVA FALHOU …'.
--
-- Cenários:
--  C1 o aparelho entra como estafeta (conta A) → linha ativa.
--  C2 o MESMO aparelho entra como cliente noutra conta (B) → a linha de A
--     desliga-se sozinha (o caso do telemóvel do Danilo com a Boom! Burger).
--  C3 a mesma conta B acumula papéis (cliente + estafeta) → as duas ficam ativas.
--  C4 B termina sessão (push_token_sair) → as linhas de B deste aparelho
--     desligam-se; outro aparelho de B não é tocado.
--  C5 gravar o build (sem mexer em last_used_at) não desliga ninguém.
do $prova$
declare
  a uuid := (select id from auth.users where email = 'test_courier@boraapp.test');
  b uuid := (select id from auth.users where email = 'e2e_client_a@boraapp.test');
  tok text := 'prova-e2-' || gen_random_uuid();
  outro text := 'prova-e2-outro-' || gen_random_uuid();
  v_ativo boolean;
  v_n int;
  r text := '';
begin
  if a is null or b is null then raise exception 'PROVA FALHOU: contas de teste em falta'; end if;

  -- C1
  insert into driver_push_tokens (user_id, fcm_token, platform) values (a, tok, 'android');
  select active into v_ativo from driver_push_tokens where user_id = a and fcm_token = tok;
  if not v_ativo then raise exception 'PROVA FALHOU C1'; end if;
  r := r || 'C1 ok; ';

  -- C2
  insert into client_push_tokens (user_id, fcm_token, platform) values (b, tok, 'android');
  select active into v_ativo from driver_push_tokens where user_id = a and fcm_token = tok;
  if v_ativo then raise exception 'PROVA FALHOU C2: o aparelho continuou na conta antiga'; end if;
  r := r || 'C2 ok (conta antiga desligada); ';

  -- C3
  insert into driver_push_tokens (user_id, fcm_token, platform) values (b, tok, 'android');
  select count(*) into v_n from (
    select 1 from client_push_tokens where user_id = b and fcm_token = tok and active
    union all select 1 from driver_push_tokens where user_id = b and fcm_token = tok and active) x;
  if v_n <> 2 then raise exception 'PROVA FALHOU C3: papéis da mesma conta = %', v_n; end if;
  r := r || 'C3 ok (2 papéis da mesma conta ativos); ';

  -- C5
  update client_push_tokens set fail_count = 1 where user_id = b and fcm_token = tok;
  select active into v_ativo from driver_push_tokens where user_id = b and fcm_token = tok;
  if not v_ativo then raise exception 'PROVA FALHOU C5'; end if;
  r := r || 'C5 ok; ';

  -- C4
  insert into client_push_tokens (user_id, fcm_token, platform) values (b, outro, 'ios');
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  v_n := public.push_token_sair(tok);
  if v_n <> 2 then raise exception 'PROVA FALHOU C4: desligou % linhas (esperado 2)', v_n; end if;
  select active into v_ativo from client_push_tokens where user_id = b and fcm_token = outro;
  if not v_ativo then raise exception 'PROVA FALHOU C4: desligou o outro aparelho'; end if;
  r := r || 'C4 ok (sair desliga 2 linhas deste aparelho, o outro fica)';

  raise exception 'PROVA OK: %', r;
end
$prova$;
