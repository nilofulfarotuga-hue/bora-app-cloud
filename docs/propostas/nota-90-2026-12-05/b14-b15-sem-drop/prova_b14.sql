-- (Cópia adaptada a 06/12/2026 para a versão SEM APAGAR NADA do B14: o crédito do cartão
--  passa pela função NOVA wallet_credit_gift_card, linha do tipo 'adjustment' com a chave
--  'gift_card:<id>'. A wallet_credit_generic e a restrição dos tipos ficam como em produção.)
-- B14 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre DEPOIS de 00_base_local.sql e da PROPOSTA aplicada DUAS vezes
-- (ver correr_prova.sh). Cada linha "OK ..." é uma afirmação verificada; a
-- primeira que falhar pára tudo com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create schema prova;
grant usage on schema prova to anon, authenticated, service_role;

create function prova.entra(p_papel text, p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false);
  perform set_config('role', p_papel, false);
end $$;
create function prova.ok(p_cond boolean, p_msg text) returns text language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHOU: %', p_msg; end if;
  return 'OK  ' || p_msg;
end $$;
-- corre o SQL com o papel atual e devolve o SQLSTATE (ou SEM_ERRO)
create function prova.estado(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'SEM_ERRO';
exception when others then
  return sqlstate;
end $$;
grant execute on all functions in schema prova to anon, authenticated, service_role;

-- ── Dados ────────────────────────────────────────────────────────────────────
\set ana    '''a0000000-0000-0000-0000-00000000000a'''
\set rui    '''b0000000-0000-0000-0000-00000000000b'''
\set eva    '''e0000000-0000-0000-0000-00000000000e'''
\set bia    '''c0000000-0000-0000-0000-00000000000c'''
\set dino   '''d0000000-0000-0000-0000-00000000000d'''
\set outro  '''f0000000-0000-0000-0000-00000000000f'''
\set admin  '''40000000-0000-0000-0000-000000000004'''
\set guest  '''50000000-0000-0000-0000-000000000005'''

insert into auth.users (id, email, raw_app_meta_data) values
  (:ana, 'ana@x.pt', '{}'), (:rui, 'rui@x.pt', '{}'), (:eva, 'eva@x.pt', '{}'),
  (:bia, 'bia@x.pt', '{}'), (:dino, 'dino@x.pt', '{}'), (:outro, 'outro@x.pt', '{}'),
  (:admin, 'admin@x.pt', '{"role":"admin"}'), (:guest, 'guest@bora.com', '{}');
insert into public.users (id, name, email, phone) values
  (:ana, 'Ana Margarida Silva', 'ana@x.pt', '+351911111111'),
  (:rui, 'Rui Costa', 'rui@x.pt', '+351922222222'),
  (:eva, 'Eva Lopes', 'eva@x.pt', null),
  (:bia, 'Bia Reis', 'bia@x.pt', null),
  (:admin, 'Admin', 'admin@x.pt', null);
insert into public.drivers (id, user_id) values
  ('d1111111-1111-1111-1111-111111111111', :dino),
  ('d2222222-2222-2222-2222-222222222222', :outro);

-- 0x1a2b = 6699 → PIN (6699 % 9000) + 1000 = 7699
insert into public.orders (id, user_id, status, service_type, vendor_name, customer_name, client_phone, dropoff_address, price, distance_km, prep_time_minutes) values
  ('1a2b3c4d-0000-0000-0000-000000000001', :ana, 'preparing', 'restaurant', 'Tasca da Prova', 'Ana Margarida Silva', '+351911111111', 'Rua do Segredo 7, Guarda', 23.40, 2.8, 10),
  ('2b2b3c4d-0000-0000-0000-000000000002', :ana, 'preparing', 'takeaway',   'Tasca da Prova', 'Ana Margarida Silva', '+351911111111', null, 9.90, null, 10),
  ('3c2b3c4d-0000-0000-0000-000000000003', :ana, 'delivered', 'restaurant', 'Tasca da Prova', 'Ana Margarida Silva', '+351911111111', 'Rua do Segredo 7, Guarda', 12.00, 2.8, 10),
  ('4d2b3c4d-0000-0000-0000-000000000004', :ana, 'preparing', 'storeShopping', 'Mercado da Prova', 'Ana Margarida Silva', '+351911111111', 'Rua do Segredo 7, Guarda', 31.00, 3.1, 10);

select prova.ok((select count(*) = 13 from public.platform_settings
                  where key like 'feature\_enviar\_presente' or key like 'presente\_%'
                     or key like 'feature\_cartao\_presente' or key like 'cartao\_presente\_%'),
                '13 definições criadas (aplicar duas vezes não as duplica)');
select prova.ok((select value = 'false'::jsonb from public.platform_settings where key = 'feature_enviar_presente')
            and (select value = 'false'::jsonb from public.platform_settings where key = 'feature_cartao_presente'),
                'os dois interruptores nascem DESLIGADOS');

-- ════════════════ A. ENVIAR COMO PRESENTE ════════════════
select '== A. presente';
select prova.entra('authenticated', :ana);
select prova.ok(public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', 'Rui Costa', '912 345 678', 'Parabéns!') ->> 'erro' = 'desligado',
                'interruptor desligado: gravar presente recusado (desligado)');
reset role;
update public.platform_settings set value = 'true'::jsonb where key = 'feature_enviar_presente';

select prova.entra('authenticated', :ana);
select public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', '  Rui   Costa ', '912 345 678', 'Parabéns, mano!') as g \gset
select prova.ok((:'g'::jsonb ->> 'ok')::boolean and (:'g'::jsonb ->> 'url') like 'https://app.boraguarda.com/presente.html?c=%',
                'comprador grava o presente e recebe o link público');
select substr(:'g'::jsonb ->> 'url', length('https://app.boraguarda.com/presente.html?c=') + 1) as cod \gset
select prova.ok(length(:'cod') = 64, 'código do link tem 64 caracteres ao acaso');
select prova.ok(public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', 'Rui', '12345', null) ->> 'erro' = 'telefone_invalido',
                'telemóvel inválido recusado');
select prova.ok(public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', 'R', '912345678', null) ->> 'erro' = 'nome_invalido',
                'nome curto recusado');
select prova.ok(public.presente_gravar('2b2b3c4d-0000-0000-0000-000000000002', 'Rui Costa', '912345678', null) ->> 'erro' = 'nao_aplica',
                'pedido para levantar (sem entrega) não leva presente');
select prova.ok(public.presente_gravar('3c2b3c4d-0000-0000-0000-000000000003', 'Rui Costa', '912345678', null) ->> 'erro' = 'pedido_terminado',
                'pedido já entregue não leva presente');
select prova.ok((public.presente_gravar('4d2b3c4d-0000-0000-0000-000000000004', 'Marta Pires', '+34 612 345 678', null) ->> 'ok')::boolean,
                'compras em loja também levam presente; telemóvel estrangeiro com + aceite');
select prova.ok((select count(*) = 2 from public.pedido_presentes), 'comprador lê as suas 2 linhas (RLS)');
select prova.ok((select telefone_destinatario = '+351912345678' and nome_destinatario = 'Rui Costa'
                   from public.pedido_presentes where order_id = '1a2b3c4d-0000-0000-0000-000000000001'),
                'telemóvel guardado em +351…, nome sem espaços a mais');
-- corrigir os dados: o link (código) não muda
select prova.ok((public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', 'Rui Costa', '912345678', 'Parabéns, mano!') ->> 'url')
                  = (:'g'::jsonb ->> 'url'), 'gravar outra vez corrige os dados e mantém o mesmo link');
select prova.ok((public.presente_meu('1a2b3c4d-0000-0000-0000-000000000001') ->> 'url') = (:'g'::jsonb ->> 'url'),
                'presente_meu devolve o link ao comprador');
select prova.ok(prova.estado($$insert into public.pedido_presentes (order_id, comprador_id, codigo) values ('3c2b3c4d-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-00000000000a', repeat('x', 64))$$) = '42501',
                'ninguém escreve direto na tabela dos presentes (42501)');
select prova.ok(prova.estado($$update public.pedido_presentes set telefone_destinatario = '+351900000000'$$) = '42501',
                'nem altera direto (42501)');

select prova.entra('authenticated', :rui);
select prova.ok(public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', 'Zé Povinho', '912345678', null) ->> 'erro' = 'pedido_de_outra_conta',
                'outra conta não grava presente no pedido da Ana');
select prova.ok((select count(*) = 0 from public.pedido_presentes), 'outra conta não lê os presentes da Ana (RLS)');
select prova.ok((public.presente_meu('1a2b3c4d-0000-0000-0000-000000000001') ->> 'existe')::boolean is false,
                'presente_meu não mostra o presente de outra conta');

-- a página pública (anónimo)
select prova.entra('anon', null);
select prova.ok(prova.estado($$select * from public.pedido_presentes$$) = '42501', 'anónimo não lê a tabela (42501)');
select public.presente_ver(:'cod') as v \gset
select prova.ok((:'v'::jsonb ->> 'ok')::boolean
            and :'v'::jsonb ->> 'loja' = 'Tasca da Prova'
            and :'v'::jsonb ->> 'de' = 'Ana'
            and :'v'::jsonb ->> 'para' = 'Rui'
            and :'v'::jsonb ->> 'mensagem' = 'Parabéns, mano!'
            and :'v'::jsonb ->> 'fase' = 'a_preparar'
            and :'v'::jsonb ->> 'hora_prevista' ~ '^[0-9]{2}:[0-9]{2}$',
                'link público: estado, hora prevista, loja, mensagem e só os primeiros nomes');
select prova.ok(:'v'::jsonb ->> 'pin' = '7699', 'link público: PIN de entrega = o que o estafeta pede (7699)');
select prova.ok(:'v' not like '%912345678%' and :'v' not like '%911111111%' and :'v' not like '%Segredo%'
            and :'v' not like '%23.4%' and :'v' not like '%Silva%' and :'v' not like '%Costa%'
            and :'v' not like '%Margarida%' and :'v' not like '%1a2b3c4d%',
                'link público NÃO traz telemóveis, morada, preço, apelidos nem o id do pedido');
select prova.ok(public.presente_ver(repeat('0', 64)) ->> 'motivo' = 'invalido', 'código que não existe: inválido');
select prova.ok(public.presente_ver('curto') ->> 'motivo' = 'invalido', 'código curto: inválido');
select prova.ok(prova.estado($$select public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', 'A B', '912345678', null)$$) = '42501',
                'anónimo não pode gravar presentes (42501)');
select prova.ok(prova.estado($$select public.presente_para_estafeta('1a2b3c4d-0000-0000-0000-000000000001')$$) = '42501',
                'anónimo não chama a leitura do estafeta (42501)');

-- o estafeta
select prova.entra('authenticated', :dino);
select prova.ok((public.presente_para_estafeta('1a2b3c4d-0000-0000-0000-000000000001') ->> 'e_presente')::boolean is false,
                'estafeta sem o pedido atribuído não vê nada');
reset role;
update public.orders set status = 'onTheWay', assigned_driver_id = 'd1111111-1111-1111-1111-111111111111',
       driver_lat = 40.54, driver_lng = -7.27, dropoff_lat = 40.55, dropoff_lng = -7.26
 where id = '1a2b3c4d-0000-0000-0000-000000000001';
select prova.entra('authenticated', :dino);
select prova.ok(public.presente_para_estafeta('1a2b3c4d-0000-0000-0000-000000000001')
                  = jsonb_build_object('ok', true, 'e_presente', true, 'nome', 'Rui Costa', 'telefone', '+351912345678'),
                'estafeta DESSE pedido, em curso, vê o nome e o telemóvel de quem recebe (e mais nada)');
select prova.ok((select count(*) = 0 from public.pedido_presentes), 'estafeta não lê a tabela (RLS)');
select prova.entra('authenticated', :outro);
select prova.ok((public.presente_para_estafeta('1a2b3c4d-0000-0000-0000-000000000001') ->> 'e_presente')::boolean is false,
                'outro estafeta não vê o presente');
select prova.entra('anon', null);
select prova.ok(public.presente_ver(:'cod') ->> 'fase' = 'a_caminho' and public.presente_ver(:'cod') ->> 'pin' = '7699',
                'a caminho: o link mostra "a caminho" e o PIN');

-- entregue
reset role;
update public.orders set status = 'delivered', delivered_at = now() - interval '2 days'
 where id = '1a2b3c4d-0000-0000-0000-000000000001';
select prova.entra('authenticated', :dino);
select prova.ok((public.presente_para_estafeta('1a2b3c4d-0000-0000-0000-000000000001') ->> 'e_presente')::boolean is false,
                'depois de entregue o estafeta deixa de ver o telemóvel');
select prova.entra('anon', null);
select prova.ok(public.presente_ver(:'cod') ->> 'fase' = 'entregue' and public.presente_ver(:'cod') -> 'pin' = 'null'::jsonb,
                'depois de entregue o link diz "entregue" e já não mostra o PIN');

-- painel
select prova.entra('authenticated', :admin);
select prova.ok(jsonb_array_length(public.admin_presentes_listar(50)) = 2, 'admin lista os 2 presentes');
select prova.ok((select bool_and(case when l ->> 'estado_pedido' = 'delivered' then l ->> 'telefone' = '•••• 678'
                                      else l ->> 'telefone' = '+34612345678' end)
                   from jsonb_array_elements(public.admin_presentes_listar(50)) l),
                'admin: telemóvel inteiro só com o pedido em curso; depois vai mascarado');
select prova.entra('authenticated', :rui);
select prova.ok(prova.estado($$select public.admin_presentes_listar(50)$$) = '42501', 'quem não é admin não lista presentes (42501)');
select prova.ok(prova.estado($$select public.admin_presente_apagar_dados('1a2b3c4d-0000-0000-0000-000000000001')$$) = '42501',
                'quem não é admin não apaga dados (42501)');
select prova.ok(prova.estado($$select public.presente_limpar_dados_antigos()$$) = '42501',
                'a limpeza do cron não se chama de uma conta (42501)');

-- RGPD: limpeza automática N dias depois da entrega
reset role;
select prova.ok(public.presente_limpar_dados_antigos() = 0, 'entregue há 2 dias (N = 7): nada se apaga ainda');
update public.orders set delivered_at = now() - interval '8 days' where id = '1a2b3c4d-0000-0000-0000-000000000001';
select prova.ok(public.presente_limpar_dados_antigos() = 1, 'entregue há 8 dias: a limpeza apaga 1 presente');
select prova.ok((select nome_destinatario is null and telefone_destinatario is null and mensagem is null
                    and dados_apagados_em is not null and apagado_por = 'cron'
                   from public.pedido_presentes where order_id = '1a2b3c4d-0000-0000-0000-000000000001'),
                'nome, telemóvel e mensagem ficaram a null; fica só o registo de que existiu');
select prova.ok(public.presente_limpar_dados_antigos() = 0, 'correr a limpeza outra vez não mexe em nada');
select prova.entra('anon', null);
select prova.ok(public.presente_ver(:'cod') ->> 'motivo' = 'expirado', 'depois da limpeza o link deixa de funcionar (expirado)');
select prova.entra('authenticated', :ana);
select prova.ok(public.presente_gravar('1a2b3c4d-0000-0000-0000-000000000001', 'Rui Costa', '912345678', null) ->> 'erro' = 'pedido_terminado',
                'não se volta a gravar dados num pedido terminado');
select prova.entra('authenticated', :admin);
select prova.ok((public.admin_presente_apagar_dados('4d2b3c4d-0000-0000-0000-000000000004') ->> 'apagados')::int = 1,
                'admin apaga na hora os dados de quem recebeu');
select prova.ok((select telefone_destinatario is null and apagado_por = 'admin' from public.pedido_presentes
                  where order_id = '4d2b3c4d-0000-0000-0000-000000000004'), 'ficou apagado, com a marca "admin"');
reset role; -- o registo de ações só o servidor lê (na base local a conta admin não tem grant na tabela)
select prova.ok((select count(*) = 1 from public.admin_audit_log where action = 'presente_dados_apagados'),
                'e ficou no registo de ações do admin');

-- ════════════════ B. CARTÃO-PRESENTE ════════════════
select '== B. cartao-presente';
reset role;
select prova.ok((select count(*) = 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                  where n.nspname = 'public' and p.proname = 'wallet_credit_generic' and p.pronargs = 5)
            and (select md5(p.prosrc) = (select corpo from prova_antes.generic) and coalesce(p.proacl::text, '') = (select acl from prova_antes.generic)
                   from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'wallet_credit_generic'),
                'wallet_credit_generic: continua UMA só, a de 5 parâmetros, com o MESMO corpo e as MESMAS permissões de antes');
select prova.ok((select pg_get_constraintdef(oid) from pg_constraint where conname = 'wallet_transactions_kind_check')
                  = (select def from prova_antes.kind_check),
                'wallet_transactions_kind_check: IGUAL ao de antes (os 13 tipos, sem gift_card)');
select prova.ok((select count(*) = 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
                    and p.oid::regprocedure::text = 'wallet_credit_gift_card(uuid,integer,text,text)' and p.prosecdef
                    and not has_function_privilege('anon', p.oid, 'execute')
                    and not has_function_privilege('authenticated', p.oid, 'execute')
                    and has_function_privilege('service_role', p.oid, 'execute')),
                'wallet_credit_gift_card: função NOVA, fechada a anon e authenticated, só service_role');
-- (uma afirmação não vê o que a função que ela própria chama escreveu: o
--  SELECT ao saldo vai sempre na instrução seguinte)
select prova.ok((public.wallet_credit_generic(:eva, 100, 'admin_grant', 'prova: chamada antiga de 4 parâmetros') ->> 'credited_cents')::int = 100,
                'chamada antiga (4 parâmetros, sem chave) continua a creditar como antes');
select prova.ok((select free_balance_cents = 100 from public.client_wallets where user_id = :eva),
                'e o saldo ficou certo (100)');
select prova.ok(prova.estado($$select public.wallet_credit_gift_card('e0000000-0000-0000-0000-00000000000e', 100, 'sem chave', null)$$) = 'P0001',
                'crédito do cartão sem chave de idempotência é recusado');
select prova.ok(prova.estado($$select public.wallet_credit_gift_card('e0000000-0000-0000-0000-00000000000e', 100, 'chave errada', 'outra:1')$$) = 'P0001',
                'crédito do cartão com chave que não começa por gift_card: é recusado');
select prova.ok(prova.estado($$select public.wallet_credit_gift_card('e0000000-0000-0000-0000-00000000000e', 0, 'zero', 'gift_card:zero')$$) = 'P0001',
                'crédito do cartão de 0 cêntimos é recusado');
select prova.ok(prova.estado($$select public.wallet_credit_generic('e0000000-0000-0000-0000-00000000000e', 100, 'gift_card', 'x')$$) = 'P0001',
                'a wallet_credit_generic de produção continua a NÃO aceitar o tipo gift_card (não foi mexida)');
select prova.entra('authenticated', :rui);
select prova.ok(prova.estado($$select public.wallet_credit_gift_card('b0000000-0000-0000-0000-00000000000b', 5000, 'x', 'k')$$) = '42501',
                'uma conta NÃO chama o crédito da carteira (42501)');
select prova.ok(prova.estado($$select public.cartao_presente_criar('b0000000-0000-0000-0000-00000000000b', 5000, 'card')$$) = '42501',
                'uma conta NÃO cria cartões direto (42501): só a Edge, depois de criar o pagamento');
select prova.ok(prova.estado($$select public.cartao_presente_marcar_pago(gen_random_uuid(), 'pi_x', 5000)$$) = '42501',
                'uma conta NÃO marca cartões como pagos (42501)');

select prova.entra('service_role', null);
select prova.ok(public.cartao_presente_criar(:ana, 2000, 'card') ->> 'erro' = 'desligado', 'interruptor desligado: não se vendem cartões');
reset role;
update public.platform_settings set value = 'true'::jsonb where key = 'feature_cartao_presente';

select prova.entra('service_role', null);
select prova.ok(public.cartao_presente_criar(:ana, 499, 'card') ->> 'erro' = 'valor_invalido', 'abaixo de 5 €: recusado');
select prova.ok(public.cartao_presente_criar(:ana, 15001, 'card') ->> 'erro' = 'valor_invalido', 'acima de 150 €: recusado');
select prova.ok(public.cartao_presente_criar(:ana, 2000, 'dinheiro') ->> 'erro' = 'metodo_invalido', 'só cartão ou MB Way');
select prova.ok(public.cartao_presente_criar(:guest, 2000, 'card') ->> 'erro' = 'conta_convidado', 'a conta de visitante não compra cartões');
select public.cartao_presente_criar(:ana, 2000, 'card', 'Rui', 'Bom apetite!') as c1 \gset
select (:'c1'::jsonb ->> 'id') as id1, (:'c1'::jsonb ->> 'codigo') as cod1 \gset
select prova.ok((:'c1'::jsonb ->> 'ok')::boolean and :'cod1' ~ '^[2-9A-HJ-NP-Z]{20}$'
            and (:'c1'::jsonb ->> 'url') = 'https://app.boraguarda.com/#/cartao/' || :'cod1',
                'cartão de 20 € criado: código de 20 caracteres e link de resgate');
reset role;
select prova.ok((select codigo_hash = encode(sha256(convert_to(:'cod1', 'UTF8')), 'hex') and codigo_fim = right(:'cod1', 4)
                    and estado = 'por_pagar' and valor_cents = 2000
                   from public.cartoes_presente where id = :'id1'::uuid)
            and (select row_to_json(c)::text not like '%' || :'cod1' || '%' from public.cartoes_presente c where id = :'id1'::uuid),
                'na base fica só o hash SHA-256 (o código em claro não está em coluna nenhuma)');

-- antes de pagar não se resgata
select prova.entra('authenticated', :rui);
select prova.ok(public.cartao_presente_resgatar(:'cod1') ->> 'erro' = 'nao_pago', 'cartão por pagar: resgate recusado (nao_pago)');
select prova.ok((select count(*) = 0 from public.wallet_transactions where user_id = :rui), 'e a carteira do Rui não mexeu');

-- confirmar o pagamento (o que a Edge faz depois de ler a Stripe)
select prova.entra('service_role', null);
select prova.ok((public.cartao_presente_ligar_pagamento(:'id1'::uuid, 'pi_prova_1', 'empresa') ->> 'ok')::boolean, 'pagamento ligado ao cartão');
select prova.ok((public.cartao_presente_ligar_pagamento(:'id1'::uuid, 'pi_outro', 'empresa') ->> 'ok')::boolean is false,
                'um cartão não troca de pagamento');
select prova.ok(public.cartao_presente_marcar_pago(:'id1'::uuid, 'pi_prova_1', 1000) ->> 'erro' = 'por_rever',
                'a Stripe recebeu um valor diferente: NÃO fica pago');
select prova.ok(public.cartao_presente_marcar_pago(:'id1'::uuid, 'pi_errado', 2000) ->> 'erro' = 'por_rever',
                'pagamento que não é o deste cartão: NÃO fica pago');
reset role;
select prova.ok((select estado = 'por_pagar' from public.cartoes_presente where id = :'id1'::uuid)
            and (select count(*) = 1 from public.admin_notifications where event_type = 'cartao_presente_por_rever'),
                'continua por pagar e o admin recebeu UM aviso crítico (um por cartão por dia, não um por tentativa)');
select prova.entra('service_role', null);
select prova.ok(public.cartao_presente_marcar_pago(:'id1'::uuid, 'pi_prova_1', 2000) = jsonb_build_object('ok', true, 'ja_estava', false, 'estado', 'pago'),
                'pagamento certo e valor certo: fica PAGO');
reset role;
select pago_em as pago1 from public.cartoes_presente where id = :'id1'::uuid \gset
select prova.ok((select estado = 'pago' and expira_em = pago_em + interval '24 months' from public.cartoes_presente where id = :'id1'::uuid),
                'validade = 24 meses a contar do pagamento');
select prova.entra('service_role', null);
select prova.ok((public.cartao_presente_marcar_pago(:'id1'::uuid, 'pi_prova_1', 2000) ->> 'ja_estava')::boolean,
                'confirmar outra vez (app + cron) não faz nada: já estava');
reset role;
select prova.ok((select pago_em = :'pago1'::timestamptz from public.cartoes_presente where id = :'id1'::uuid),
                'a data de pagamento (e a validade) não se renova com a 2.ª confirmação');

-- ver e resgatar
select prova.entra('authenticated', :rui);
select public.cartao_presente_ver(:'cod1') as ver1 \gset
select prova.ok((:'ver1'::jsonb ->> 'pode_resgatar')::boolean and (:'ver1'::jsonb ->> 'valor_cents')::int = 2000
            and :'ver1'::jsonb ->> 'de' = 'Ana' and :'ver1'::jsonb ->> 'mensagem' = 'Bom apetite!',
                'quem recebe vê o cartão: 20 €, de "Ana", com a mensagem');
select public.cartao_presente_resgatar(lower(substr(:'cod1', 1, 5)) || '-' || substr(:'cod1', 6, 5) || ' ' || substr(:'cod1', 11)) as r1 \gset
select prova.ok((:'r1'::jsonb ->> 'ok')::boolean and (:'r1'::jsonb ->> 'valor_cents')::int = 2000 and (:'r1'::jsonb ->> 'saldo_cents')::int = 2000,
                'RESGATE: +20,00 € (o código vale com hífens, espaços e minúsculas)');
select prova.ok((select free_balance_cents = 2000 from public.client_wallets where user_id = :rui),
                'SELECT na carteira do Rui: free_balance_cents = 2000');
select prova.ok((select count(*) = 1 and min(amount_cents) = 2000 and min(kind) = 'adjustment'
                    and min(idempotency_key) = 'gift_card:' || :'id1' and min(balance_after_cents) = 2000
                   from public.wallet_transactions where user_id = :rui),
                'UMA linha na carteira: tipo adjustment, 2000, chave gift_card:<id do cartão>');
select prova.ok((select estado = 'resgatado' and resgatado_por = :rui::uuid from public.cartoes_presente where id = :'id1'::uuid),
                'o Rui lê o cartão que resgatou (RLS): estado resgatado, por ele');
select public.cartao_presente_resgatar(:'cod1') as r2 \gset
select prova.ok(:'r2'::jsonb ->> 'erro' = 'ja_resgatado' and (:'r2'::jsonb ->> 'resgatado_por_mim')::boolean,
                'SEGUNDO RESGATE recusado: ja_resgatado (por mim)');
select prova.ok((select free_balance_cents = 2000 from public.client_wallets where user_id = :rui)
            and (select count(*) = 1 from public.wallet_transactions where user_id = :rui),
                'e a carteira continua com 2000 e UMA linha');
select prova.entra('authenticated', :bia);
select prova.ok(public.cartao_presente_resgatar(:'cod1') ->> 'erro' = 'ja_resgatado'
            and (public.cartao_presente_resgatar(:'cod1') ->> 'resgatado_por_mim')::boolean is false,
                'outra conta com o mesmo código: recusado (ja_resgatado)');
select prova.ok(not exists (select 1 from public.client_wallets where user_id = :bia and free_balance_cents <> 0),
                'e a carteira dela não recebeu nada');
-- segunda tranca: mesmo que alguém chamasse o crédito outra vez com a chave do cartão
reset role;
select prova.ok((public.wallet_credit_gift_card(:rui, 2000, 'repetido', 'gift_card:' || :'id1') ->> 'already_credited')::boolean
            and (select free_balance_cents = 2000 from public.client_wallets where user_id = :rui)
            and (select count(*) = 1 from public.wallet_transactions where idempotency_key = 'gift_card:' || :'id1'),
                'tranca n.º 2: o crédito com a mesma chave não credita outra vez (already_credited)');
select prova.ok(prova.estado($$insert into public.wallet_transactions (user_id, amount_cents, kind, reason, idempotency_key)
                               select user_id, amount_cents, kind, reason, idempotency_key from public.wallet_transactions where idempotency_key like 'gift_card:%' limit 1$$) = '23505',
                'tranca n.º 3: a base recusa uma 2.ª linha com a mesma chave (23505)');

-- expirado
select prova.entra('service_role', null);
select public.cartao_presente_criar(:ana, 1000, 'mbway') as c2 \gset
select (:'c2'::jsonb ->> 'id') as id2, (:'c2'::jsonb ->> 'codigo') as cod2 \gset
select public.cartao_presente_ligar_pagamento(:'id2'::uuid, 'pi_prova_2', 'empresa') \g /dev/null
select public.cartao_presente_marcar_pago(:'id2'::uuid, 'pi_prova_2', 1000) \g /dev/null
reset role;
update public.cartoes_presente set pago_em = now() - interval '25 months', expira_em = now() - interval '1 month' where id = :'id2'::uuid;
select prova.entra('authenticated', :rui);
select prova.ok(public.cartao_presente_resgatar(:'cod2') ->> 'erro' = 'expirado', 'cartão EXPIRADO: resgate recusado');
select prova.ok((select free_balance_cents = 2000 from public.client_wallets where user_id = :rui), 'a carteira não mexeu');
reset role;
select prova.ok((select estado = 'expirado' and expirado_em is not null from public.cartoes_presente where id = :'id2'::uuid),
                'e o cartão ficou marcado como expirado');
-- o cron de expirar
select prova.entra('service_role', null);
select public.cartao_presente_criar(:ana, 1000, 'card') as c3 \gset
select (:'c3'::jsonb ->> 'id') as id3, (:'c3'::jsonb ->> 'codigo') as cod3 \gset
select public.cartao_presente_ligar_pagamento(:'id3'::uuid, 'pi_prova_3', 'empresa') \g /dev/null
select public.cartao_presente_marcar_pago(:'id3'::uuid, 'pi_prova_3', 1000) \g /dev/null
reset role;
update public.cartoes_presente set pago_em = now() - interval '25 months', expira_em = now() - interval '1 day' where id = :'id3'::uuid;
select prova.ok(public.cartao_presente_expirar() = 1, 'o cron diário apanha 1 cartão que passou o prazo');
select prova.ok((select estado = 'expirado' from public.cartoes_presente where id = :'id3'::uuid), 'e marca-o como expirado');
select prova.entra('authenticated', :rui);
select prova.ok(prova.estado($$select public.cartao_presente_expirar()$$) = '42501', 'o cron de expirar não se chama de uma conta (42501)');
select prova.ok(prova.estado($$select public.cartao_presente_cron_confirmar()$$) = '42501', 'nem o cron de confirmar (42501)');

-- limite por conta: ana já criou 3 cartões nas últimas 24 h
select prova.entra('service_role', null);
select prova.ok(public.cartao_presente_criar(:ana, 1000, 'card') ->> 'erro' = 'limite_diario',
                '4.º cartão da mesma conta em 24 h: recusado (limite_diario = 3)');

-- reembolso pedido pára o cartão; fechar exige a referência da Stripe
select public.cartao_presente_criar(:bia, 5000, 'card') as c4 \gset
select (:'c4'::jsonb ->> 'id') as id4, (:'c4'::jsonb ->> 'codigo') as cod4 \gset
select public.cartao_presente_ligar_pagamento(:'id4'::uuid, 'pi_prova_4', 'empresa') \g /dev/null
select public.cartao_presente_marcar_pago(:'id4'::uuid, 'pi_prova_4', 5000) \g /dev/null
select prova.entra('authenticated', :rui);
select prova.ok(prova.estado($$select public.admin_cartao_presente_pedir_reembolso(gen_random_uuid(), 'porque sim')$$) = '42501',
                'quem não é admin não pede reembolsos (42501)');
select prova.entra('authenticated', :admin);
select prova.ok((public.admin_cartao_presente_pedir_reembolso(:'id4'::uuid, 'comprou por engano') ->> 'ok')::boolean,
                'admin regista o pedido de reembolso (não chama a Stripe)');
select prova.ok((select count(*) = 1 from public.admin_notifications where event_type = 'cartao_presente_reembolso_por_aprovar'),
                'fica um aviso "reembolso por aprovar" no painel');
select prova.ok(public.admin_cartao_presente_pedir_reembolso(:'id1'::uuid, 'já foi usado') ->> 'erro' = 'estado',
                'cartão já resgatado não entra em reembolso');
select prova.entra('authenticated', :rui);
select prova.ok(public.cartao_presente_resgatar(:'cod4') ->> 'erro' = 'em_revisao',
                'com reembolso por aprovar o cartão NÃO se resgata (senão pagava-se duas vezes)');
select prova.entra('authenticated', :admin);
select prova.ok(prova.estado($$select public.admin_cartao_presente_fechar_reembolso('$$ || :'id4' || $$'::uuid, 'devolvi')$$) = 'P0001',
                'fechar o reembolso exige a referência da Stripe (re_…)');
select prova.ok((public.admin_cartao_presente_fechar_reembolso(:'id4'::uuid, 're_3PROVA123456') ->> 'ok')::boolean,
                'com a referência, o cartão fica reembolsado');
select prova.entra('authenticated', :rui);
select prova.ok(public.cartao_presente_resgatar(:'cod4') ->> 'erro' = 'reembolsado', 'cartão REEMBOLSADO: resgate recusado');
select prova.ok((select free_balance_cents = 2000 from public.client_wallets where user_id = :rui), 'a carteira do Rui continua com 2000');

-- cancelar o pedido de reembolso devolve o cartão ao normal
select prova.entra('service_role', null);
select public.cartao_presente_criar(:bia, 1500, 'card') as c5 \gset
select (:'c5'::jsonb ->> 'id') as id5, (:'c5'::jsonb ->> 'codigo') as cod5 \gset
select public.cartao_presente_ligar_pagamento(:'id5'::uuid, 'pi_prova_5', 'empresa') \g /dev/null
select public.cartao_presente_marcar_pago(:'id5'::uuid, 'pi_prova_5', 1500) \g /dev/null
select prova.entra('authenticated', :admin);
select public.admin_cartao_presente_pedir_reembolso(:'id5'::uuid, 'pedido por telefone') \g /dev/null
select prova.ok((public.admin_cartao_presente_cancelar_reembolso(:'id5'::uuid) ->> 'ok')::boolean, 'admin cancela o pedido de reembolso');

-- código errado N vezes bloqueia
select prova.entra('authenticated', :eva);
select prova.ok((public.cartao_presente_resgatar('AAAAAAAAAAAAAAAAAAAA') ->> 'tentativas_restantes')::int = 4, 'código errado 1: restam 4');
select prova.ok((public.cartao_presente_ver('BBBBBBBBBBBBBBBBBBBB') ->> 'tentativas_restantes')::int = 3, 'código errado 2 (a espreitar): restam 3');
select prova.ok((public.cartao_presente_resgatar('CCCC') ->> 'tentativas_restantes')::int = 2, 'código errado 3: restam 2');
select prova.ok((public.cartao_presente_resgatar('DDDDDDDDDDDDDDDDDDDD') ->> 'tentativas_restantes')::int = 1, 'código errado 4: resta 1');
select prova.ok((public.cartao_presente_resgatar('EEEEEEEEEEEEEEEEEEEE') ->> 'tentativas_restantes')::int = 0, 'código errado 5: restam 0');
select prova.ok(public.cartao_presente_resgatar('FFFFFFFFFFFFFFFFFFFF') ->> 'erro' = 'bloqueado', '6.ª tentativa: conta BLOQUEADA');
select prova.ok(public.cartao_presente_resgatar(:'cod5') ->> 'erro' = 'bloqueado'
            and public.cartao_presente_ver(:'cod5') ->> 'erro' = 'bloqueado',
                'bloqueada, nem um código CERTO passa (nem a espreitar)');
select prova.ok((select free_balance_cents = 100 from public.client_wallets where user_id = :eva), 'a carteira da Eva não mexeu (100 de antes)');
select prova.ok((select count(*) = 0 from public.cartao_presente_tentativas), 'uma conta não lê as tentativas (RLS)');
reset role;
select prova.ok((select count(*) = 5 from public.cartao_presente_tentativas where user_id = :eva and not certo),
                'ficaram 5 tentativas falhadas registadas');
update public.cartao_presente_tentativas set criado_em = now() - interval '61 minutes' where user_id = :eva;
select prova.entra('authenticated', :eva);
select prova.ok((public.cartao_presente_resgatar(:'cod5') ->> 'ok')::boolean, 'passada uma hora o bloqueio sai e o código certo resgata');
select prova.ok((select free_balance_cents = 1600 from public.client_wallets where user_id = :eva),
                'SELECT na carteira da Eva: 1600 (100 de antes + 15,00 € do cartão)');

-- perdi o link: código novo, o antigo deixa de valer
select prova.entra('service_role', null);
select public.cartao_presente_criar(:bia, 1000, 'card') as c6 \gset
select (:'c6'::jsonb ->> 'id') as id6, (:'c6'::jsonb ->> 'codigo') as cod6 \gset
select public.cartao_presente_ligar_pagamento(:'id6'::uuid, 'pi_prova_6', 'empresa') \g /dev/null
select public.cartao_presente_marcar_pago(:'id6'::uuid, 'pi_prova_6', 1000) \g /dev/null
select prova.entra('authenticated', :rui);
select prova.ok(public.cartao_presente_regenerar_codigo(:'id6'::uuid) ->> 'erro' = 'nao_encontrado', 'só o comprador pede um código novo');
select prova.entra('authenticated', :bia);
select public.cartao_presente_regenerar_codigo(:'id6'::uuid) as n6 \gset
select (:'n6'::jsonb ->> 'codigo') as cod6b \gset
select prova.ok((:'n6'::jsonb ->> 'ok')::boolean and :'cod6b' <> :'cod6', 'comprador recebe um código novo');
select prova.ok(public.cartao_presente_ver(:'cod6') ->> 'erro' = 'codigo_invalido', 'o código antigo deixa de valer');
-- o comprador pode resgatar o próprio cartão (definição), e deixa de poder se se desligar
reset role;
update public.platform_settings set value = 'false'::jsonb where key = 'cartao_presente_resgate_proprio';
select prova.entra('authenticated', :bia);
select prova.ok(public.cartao_presente_resgatar(:'cod6b') ->> 'erro' = 'proprio_nao_permitido', 'resgate do próprio cartão desligado: recusado');
reset role;
update public.platform_settings set value = 'true'::jsonb where key = 'cartao_presente_resgate_proprio';
select prova.entra('authenticated', :bia);
select prova.ok((public.cartao_presente_resgatar(:'cod6b') ->> 'ok')::boolean, 'resgate do próprio cartão ligado (padrão): aceite');
select prova.ok((select free_balance_cents = 1000 from public.client_wallets where user_id = :bia), 'SELECT na carteira da Bia: 1000');
select prova.ok(public.cartao_presente_regenerar_codigo(:'id6'::uuid) ->> 'erro' = 'estado', 'cartão já resgatado não ganha código novo');
select prova.entra('authenticated', :guest);
select prova.ok(public.cartao_presente_resgatar('GGGGGGGGGGGGGGGGGGGG') ->> 'erro' = 'conta_convidado', 'a conta de visitante não resgata');

-- cancelado nunca vira pago
select prova.entra('service_role', null);
select prova.ok(public.cartao_presente_criar(:bia, 1000, 'card') ->> 'erro' = 'limite_diario', 'a Bia já vai em 3 cartões hoje: 4.º recusado');
select public.cartao_presente_criar(:eva, 1000, 'mbway') as c7 \gset
select (:'c7'::jsonb ->> 'id') as id7, (:'c7'::jsonb ->> 'codigo') as cod7 \gset
select public.cartao_presente_ligar_pagamento(:'id7'::uuid, 'pi_prova_7', 'empresa') \g /dev/null
select prova.ok((public.cartao_presente_marcar_cancelado(:'id7'::uuid, 'MB Way não aprovado') ->> 'ok')::boolean, 'pagamento cancelado na Stripe: cartão cancelado');
select prova.ok(public.cartao_presente_marcar_pago(:'id7'::uuid, 'pi_prova_7', 1000) ->> 'erro' = 'por_rever',
                'um cartão cancelado NÃO passa a pago sozinho: vai para o admin rever');
select prova.ok((public.cartao_presente_marcar_cancelado(:'id1'::uuid, 'x') ->> 'ok')::boolean is false, 'um cartão pago/resgatado não se cancela por aqui');
-- cancelados não contam para o limite
select prova.ok((public.cartao_presente_criar(:eva, 1000, 'card') ->> 'ok')::boolean, 'cartão cancelado não conta para o limite do dia');

-- teto de todas as contas juntas
reset role;
update public.platform_settings
   set value = to_jsonb((select sum(valor_cents)::int + 999 from public.cartoes_presente where estado <> 'cancelado'))
 where key = 'cartao_presente_teto_dia_cents';
select prova.entra('service_role', null);
select prova.ok(public.cartao_presente_criar(:dino, 1000, 'card') ->> 'erro' = 'limite_global', 'teto de vendas do dia atingido: a venda pára (limite_global)');
select prova.ok((public.cartao_presente_criar(:dino, 999, 'card') ->> 'ok')::boolean, 'até ao teto ainda se vende');

-- RLS e listas
select prova.entra('anon', null);
select prova.ok(prova.estado($$select * from public.cartoes_presente$$) = '42501', 'anónimo não lê os cartões (42501)');
select prova.ok(prova.estado($$select public.cartao_presente_resgatar('AAAAAAAAAAAAAAAAAAAA')$$) = '42501', 'anónimo não resgata (42501): é preciso sessão');
select prova.entra('authenticated', :ana);
select prova.ok((select count(*) = 3 from public.cartoes_presente), 'a Ana lê os 3 cartões que comprou (RLS)');
select prova.ok(prova.estado($$update public.cartoes_presente set estado = 'pago'$$) = '42501', 'uma conta não mexe no estado de um cartão (42501)');
select prova.ok(prova.estado($$insert into public.cartoes_presente (codigo_hash, codigo_fim, valor_cents, comprador_id, estado) values ('h', 'XXXX', 99999, 'a0000000-0000-0000-0000-00000000000a', 'por_pagar')$$) = '42501',
                'nem cria cartões direto na tabela (42501)');
select prova.ok(jsonb_array_length(public.cartoes_presente_meus()) = 3
            and public.cartoes_presente_meus()::text not like '%codigo_hash%',
                '"Os meus cartões": 3, sem o hash');
select prova.entra('authenticated', :rui);
select prova.ok((select count(*) = 1 from public.cartoes_presente), 'o Rui só lê o cartão que resgatou');

-- painel: vendidos, resgatados, por resgatar, expirados (em número e em cêntimos)
select prova.ok(prova.estado($$select public.admin_cartoes_presente_resumo(12)$$) = '42501', 'quem não é admin não vê o resumo (42501)');
select prova.entra('authenticated', :admin);
select public.admin_cartoes_presente_resumo(12) -> 'total' as tot \gset
-- pagos: c1 2000 (resgatado) c2 1000 (expirado) c3 1000 (expirado) c4 5000 (reembolsado) c5 1500 (resgatado) c6 1000 (resgatado) = 11500
select prova.ok((:'tot'::jsonb ->> 'vendidos_n')::int = 6 and (:'tot'::jsonb ->> 'vendidos_cents')::int = 11500, 'resumo: 6 vendidos, 115,00 €');
select prova.ok((:'tot'::jsonb ->> 'resgatados_n')::int = 3 and (:'tot'::jsonb ->> 'resgatados_cents')::int = 4500, 'resumo: 3 resgatados, 45,00 €');
select prova.ok((:'tot'::jsonb ->> 'expirados_n')::int = 2 and (:'tot'::jsonb ->> 'expirados_cents')::int = 2000, 'resumo: 2 expirados, 20,00 €');
select prova.ok((:'tot'::jsonb ->> 'reembolsados_n')::int = 1 and (:'tot'::jsonb ->> 'reembolsados_cents')::int = 5000, 'resumo: 1 reembolsado, 50,00 €');
select prova.ok((:'tot'::jsonb ->> 'por_resgatar_n')::int = 0 and (:'tot'::jsonb ->> 'por_resgatar_cents')::int = 0, 'resumo: por resgatar 0 (tudo o que foi pago teve destino)');
select prova.ok((select (m ->> 'resgatados_cents')::int = 4500 and (m ->> 'mes') = to_char(now() at time zone 'Europe/Lisbon', 'YYYY-MM')
                   from jsonb_array_elements(public.admin_cartoes_presente_resumo(12) -> 'meses') m limit 1),
                'resumo por mês (hora de Lisboa): este mês tem os 45,00 € resgatados');
select prova.ok(jsonb_array_length(public.admin_cartoes_presente_listar('resgatado', 50)) = 3, 'lista do admin filtrada por estado');
select prova.ok((public.admin_cartao_presente_ver(:'id1'::uuid) -> 'linha_carteira' ->> 'amount_cents')::int = 2000
            and public.admin_cartao_presente_ver(:'id1'::uuid) ->> 'payment_intent_id' = 'pi_prova_1',
                'ver um cartão: o pagamento Stripe e a linha da carteira que o resgate criou');

-- contas finais: o que entrou nas carteiras por cartões = o que o resumo diz que foi resgatado
reset role;
select prova.ok((select sum(amount_cents) = 4500 and count(*) = 3 from public.wallet_transactions where idempotency_key like 'gift_card:%'),
                'CONTAS: 3 linhas gift_card na carteira, 45,00 € = os 3 cartões resgatados (nem um cêntimo a mais)');
select prova.ok((select count(*) = count(distinct idempotency_key) from public.wallet_transactions where idempotency_key like 'gift_card:%'),
                'CONTAS: nenhuma chave repetida');
select 'B14: PROVA SQL COMPLETA';
