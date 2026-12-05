-- nota-90 B10 — afirmações da prova LOCAL (Postgres 16 descartável). Corre depois de a
-- PROPOSTA ter sido aplicada DUAS vezes pelo correr_prova.sh. Cada verificação escreve
-- "OK <nome>" ou PARA com "FALHA <nome>".
--
-- Para imitar a produção (PostgREST): session_user = papel de ligação (aqui b10_ligacao, que
-- NÃO é postgres) e current_user = anon/authenticated/service_role; quem é a pessoa vem em
-- request.jwt.claims. Assim a guarda "session_user = 'postgres'" é testada a sério.
\set ON_ERROR_STOP on
\set QUIET on
-- as linhas "OK ..." saem como NOTICE; o resultado vazio de cada select não interessa
\o /dev/null
set client_min_messages = notice;

-- papel de ligação de brincar (em produção é o "authenticator" do PostgREST)
do $papel$
begin
  if not exists (select 1 from pg_roles where rolname = 'b10_ligacao') then
    create role b10_ligacao nologin;
  end if;
end $papel$;
grant anon, authenticated, service_role to b10_ligacao;

create schema prova;
grant usage on schema prova to public;

create or replace function prova.confere(p_ok boolean, p_nome text) returns void
language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FALHA %', p_nome; end if;
  raise notice 'OK %', p_nome;
end $$;

create or replace function prova.deve_recusar(p_sql text, p_pedaco text, p_nome text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_pedaco in sqlerrm) > 0 then
      raise notice 'OK % (recusou: %)', p_nome, sqlerrm;
      return;
    end if;
    raise exception 'FALHA %: recusou por outro motivo: %', p_nome, sqlerrm;
  end;
  raise exception 'FALHA %: devia ter recusado e deixou passar', p_nome;
end $$;

-- ========================================================================================
\echo == 1. A proposta correu duas vezes sem duplicar nada (idempotente)
select prova.confere((select count(*) = 6 from public.platform_settings where key in
  ('feature_inicio_vivo','inicio_vivo_tempo','inicio_vivo_eventos','inicio_vivo_para_ti',
   'inicio_vivo_frio_ate_graus','inicio_vivo_calor_desde_graus')), '6 definições, uma de cada');
select prova.confere((select value = 'false'::jsonb from public.platform_settings where key = 'feature_inicio_vivo'),
  'feature_inicio_vivo nasce DESLIGADO no servidor');
-- O resto da prova corre com a chave-mestra ligada, como o admin a ligará no painel.
update public.platform_settings set value = 'true'::jsonb where key = 'feature_inicio_vivo';
select prova.confere((select count(*) = 28 from public.inicio_vivo_eventos), '28 eventos semeados (14 por ano), sem repetidos');
select prova.confere((select count(*) = 1 from cron.job where jobname = 'inicio-vivo-tempo-guarda'), 'um só cron do tempo');
select prova.confere((select command = 'select public.inicio_vivo_tempo_pedir();' and schedule = '7,37 * * * *'
                        from cron.job where jobname = 'inicio-vivo-tempo-guarda'), 'o cron chama inicio_vivo_tempo_pedir de 30 em 30 min');
select prova.confere((select bool_and(relrowsecurity) from pg_class
                       where oid in ('public.inicio_vivo_tempo'::regclass, 'public.inicio_vivo_eventos'::regclass)),
  'as duas tabelas novas nascem com RLS ligada');
select prova.confere((select array_agg(m[1] order by m[1]) = array['feriado_municipal', 'feriado_nacional', 'outro']
                        from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''', 'g') m
                       where c.conname = 'inicio_vivo_eventos_tipo_check'),
  'a tabela de eventos só aceita 3 tipos: feriado nacional, feriado municipal e outro');

\echo == 2. Sementes: feriados de 2026 e 2027 com as datas certas
select prova.confere((select count(*) = 13 from public.inicio_vivo_eventos where tipo = 'feriado_nacional' and extract(year from dia) = 2026), '13 feriados nacionais em 2026');
select prova.confere((select count(*) = 13 from public.inicio_vivo_eventos where tipo = 'feriado_nacional' and extract(year from dia) = 2027), '13 feriados nacionais em 2027');
select prova.confere((select count(*) = 2 and bool_and(to_char(dia, 'DD/MM') = '27/11')
                        from public.inicio_vivo_eventos where tipo = 'feriado_municipal'), 'feriado municipal da Guarda a 27/11 nos dois anos');
select prova.confere((select bool_and(extract(isodow from dia) = 7) and count(*) = 2 from public.inicio_vivo_eventos where titulo = 'Páscoa'), 'a Páscoa cai ao domingo');
select prova.confere((select bool_and(extract(isodow from dia) = 5) and count(*) = 2 from public.inicio_vivo_eventos where titulo = 'Sexta-feira Santa'), 'a Sexta-feira Santa cai à sexta');
select prova.confere((select count(*) = 2 from public.inicio_vivo_eventos p
                        join public.inicio_vivo_eventos s on s.titulo = 'Sexta-feira Santa' and s.dia = p.dia - 2
                        join public.inicio_vivo_eventos c on c.titulo = 'Corpo de Deus' and c.dia = p.dia + 60
                       where p.titulo = 'Páscoa'), 'Sexta-feira Santa = Páscoa - 2 dias e Corpo de Deus = Páscoa + 60 dias');
-- Páscoa pelo cálculo de Meeus/Jones/Butcher, sem depender das datas escritas à mão
select prova.confere((
  select bool_and(e.dia = make_date(a.ano, a.mes, a.dia_mes))
    from (select ano,
                 ((h + l - 7 * m + 114) / 31) as mes,
                 ((h + l - 7 * m + 114) % 31) + 1 as dia_mes
            from (select ano, h, l, (a + 11 * h + 22 * l) / 451 as m
                    from (select ano, a, h, (32 + 2 * e + 2 * i - h - k) % 7 as l
                            from (select ano, a, e, i, k, (19 * a + b - d - g + 15) % 30 as h
                                    from (select ano, a, b, d, e, (b - f + 1) / 3 as g, c / 4 as i, c % 4 as k
                                            from (select ano, a, b, c, b / 4 as d, b % 4 as e, (b + 8) / 25 as f
                                                    from (select ano, ano % 19 as a, ano / 100 as b, ano % 100 as c
                                                            from (values (2026), (2027)) v(ano)) x1) x2) x3) x4) x5) x6) a
    join public.inicio_vivo_eventos e on e.titulo = 'Páscoa' and extract(year from e.dia) = a.ano),
  'as duas Páscoas batem com o cálculo (05/04/2026 e 28/03/2027)');
select prova.confere((select bool_and(tipo_destino = 'categoria' and destino = 'restaurantes' and titulo_en is not null and subtitulo is not null)
                        from public.inicio_vivo_eventos), 'todas as sementes têm destino de venda, segunda linha e inglês');

-- ========================================================================================
\echo == 3. Quem pode o quê (permissões e RLS)
select prova.confere(not has_function_privilege('anon', 'public.inicio_vivo_para_ti(integer)', 'execute'), 'anon NÃO executa inicio_vivo_para_ti');
select prova.confere(has_function_privilege('anon', 'public.inicio_vivo_estado()', 'execute'), 'anon executa inicio_vivo_estado (página antes do login)');
select prova.confere(not has_function_privilege('anon', 'public.inicio_vivo_tempo_pedir()', 'execute'), 'anon NÃO executa inicio_vivo_tempo_pedir');
select prova.confere(not has_function_privilege('anon', 'public.admin_inicio_vivo_resumo()', 'execute')
                 and not has_function_privilege('anon', 'public.admin_inicio_vivo_configurar(text, jsonb)', 'execute')
                 and not has_function_privilege('anon', 'public.admin_inicio_vivo_evento_guardar(uuid, date, text, text, text, text, text, boolean, text, text)', 'execute'),
  'anon NÃO executa nenhuma função do painel');
select prova.confere(not has_function_privilege('authenticated', 'public._inicio_vivo_ligado(text)', 'execute')
                 and not has_function_privilege('anon', 'public._inicio_vivo_numero(text, numeric)', 'execute'),
  'as funções internas não se chamam de fora');
select prova.confere(not has_table_privilege('anon', 'public.inicio_vivo_tempo', 'select')
                 and not has_table_privilege('anon', 'public.inicio_vivo_eventos', 'select'), 'anon não lê as tabelas diretamente');
select prova.confere(not has_table_privilege('authenticated', 'public.inicio_vivo_eventos', 'insert')
                 and not has_table_privilege('authenticated', 'public.inicio_vivo_eventos', 'update')
                 and not has_table_privilege('authenticated', 'public.inicio_vivo_eventos', 'delete')
                 and not has_table_privilege('authenticated', 'public.inicio_vivo_tempo', 'insert'),
  'authenticated não escreve nas tabelas (só pelas funções do painel)');
select prova.confere((select bool_and(p.prosecdef and p.proconfig @> array['search_path=public'])
                        from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                       where n.nspname = 'public' and (p.proname like 'inicio_vivo%' or p.proname like '\_inicio_vivo%' or p.proname like 'admin_inicio_vivo%')),
  'todas as funções do bloco são SECURITY DEFINER com search_path fixo em public');

-- a Edge (service_role) escreve o tempo; mais ninguém
set session authorization b10_ligacao;
set role service_role;
insert into public.inicio_vivo_tempo (id, temperatura, chuva, codigo, fonte, lido_em)
values (1, 4.3, true, 61, 'open-meteo', now())
on conflict (id) do update set temperatura = excluded.temperatura, chuva = excluded.chuva,
  codigo = excluded.codigo, fonte = excluded.fonte, lido_em = excluded.lido_em;
select prova.confere((select temperatura = 4.3 and chuva from public.inicio_vivo_tempo where id = 1), 'service_role (a Edge) grava o tempo');
select prova.deve_recusar($q$insert into public.inicio_vivo_tempo (id, temperatura, chuva) values (2, 10, false)$q$, 'inicio_vivo_tempo_uma_linha', 'a tabela do tempo só aceita UMA linha');
select prova.deve_recusar($q$update public.inicio_vivo_tempo set temperatura = 99 where id = 1$q$, 'inicio_vivo_tempo_temperatura_check', 'temperatura impossível é recusada');
reset role;
reset session authorization;

-- cliente normal (a Ana): não vê as tabelas, não escreve
set session authorization b10_ligacao;
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select prova.confere((select count(*) = 0 from public.inicio_vivo_eventos), 'cliente normal não lê a tabela de eventos (RLS: só admin)');
select prova.confere((select count(*) = 0 from public.inicio_vivo_tempo), 'cliente normal não lê a tabela do tempo (RLS: só admin)');
select prova.deve_recusar($q$insert into public.inicio_vivo_eventos (dia, titulo) values (current_date, 'Intruso')$q$, 'permission denied', 'cliente normal não cria eventos na tabela');
select prova.deve_recusar($q$select public.admin_inicio_vivo_resumo()$q$, 'admin_required', 'cliente normal não abre o resumo do painel');
select prova.deve_recusar($q$select public.admin_inicio_vivo_configurar('feature_inicio_vivo', 'false'::jsonb)$q$, 'admin_required', 'cliente normal não desliga a página viva');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date, 'outro', 'Intruso', null, 'categoria', 'restaurantes', true)$q$, 'admin_required', 'cliente normal não cria eventos pela função');
select prova.deve_recusar($q$select public.inicio_vivo_tempo_pedir()$q$, 'so_servidor_ou_admin', 'cliente normal não pede leitura do tempo');
reset role;
reset session authorization;
select set_config('request.jwt.claims', '', false);

-- ========================================================================================
\echo == 4. inicio_vivo_estado: o que a app lê (como visitante, anon)
-- Se a prova correr num dia que já é feriado semeado, esse feriado sai de cena só nesta
-- base de brincar, para as contas de "eventos de hoje" baterem em qualquer dia do ano.
update public.inicio_vivo_eventos set ativo = false where dia = (now() at time zone 'Europe/Lisbon')::date;
-- um feriado municipal e um evento "outro" para hoje (dia de Lisboa), escritos pelo admin
set session authorization b10_ligacao;
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated","email":"admin@local"}', false);
select prova.confere((public.admin_inicio_vivo_evento_guardar(null, (now() at time zone 'Europe/Lisbon')::date, 'outro',
  'Feira de teste', 'Hoje há feira.', 'pesquisa', 'castanhas', true, 'Test fair', 'Fair today.') ->> 'ok')::boolean, 'admin cria um evento para hoje');
select prova.confere((public.admin_inicio_vivo_evento_guardar(null, (now() at time zone 'Europe/Lisbon')::date, 'feriado_municipal',
  'Dia da Cidade da Guarda', 'Hoje é feriado na Guarda.', 'cozinha', 'pizza', true) ->> 'ok')::boolean, 'admin cria um feriado municipal para hoje');
reset role;
reset session authorization;
select set_config('request.jwt.claims', '', false);

set session authorization b10_ligacao;
set role anon;
select prova.confere((public.inicio_vivo_estado() ->> 'ok')::boolean and (public.inicio_vivo_estado() ->> 'ligado')::boolean, 'visitante lê o estado');
select prova.confere((public.inicio_vivo_estado() -> 'tempo' ->> 'temperatura')::numeric = 4.3
                 and (public.inicio_vivo_estado() -> 'tempo' ->> 'chuva')::boolean, 'o estado traz o tempo que a Edge gravou');
select prova.confere((public.inicio_vivo_estado() ->> 'frio_ate')::numeric = 10 and (public.inicio_vivo_estado() ->> 'calor_desde')::numeric = 25, 'o estado traz os limites de frio e calor');
select prova.confere(jsonb_array_length(public.inicio_vivo_estado() -> 'eventos') = 2, 'o estado traz os 2 eventos de hoje');
select prova.confere(public.inicio_vivo_estado() -> 'eventos' -> 0 ->> 'tipo' = 'feriado_municipal'
                 and public.inicio_vivo_estado() -> 'eventos' -> 0 ->> 'tipo_destino' = 'cozinha'
                 and public.inicio_vivo_estado() -> 'eventos' -> 0 ->> 'destino' = 'pizza', 'o feriado municipal vem primeiro, com o destino de venda');
select prova.confere(public.inicio_vivo_estado() -> 'eventos' -> 1 ->> 'titulo_en' = 'Test fair', 'o evento traz o texto em inglês');
select prova.confere(not (public.inicio_vivo_estado()::text ~* '(user_id|email|order|pedido_id)'), 'o estado não traz nada de pessoas nem de pedidos');
reset role;
reset session authorization;

-- tempo velho (mais de 3 horas) deixa de valer
update public.inicio_vivo_tempo set lido_em = now() - interval '4 hours' where id = 1;
set session authorization b10_ligacao;
set role anon;
select prova.confere(public.inicio_vivo_estado() -> 'tempo' = 'null'::jsonb, 'tempo com mais de 3 horas não é devolvido (a página segue sem ele)');
select prova.confere(jsonb_array_length(public.inicio_vivo_estado() -> 'eventos') = 2, 'sem tempo, os eventos continuam');
reset role;
reset session authorization;
update public.inicio_vivo_tempo set lido_em = now() where id = 1;

-- ========================================================================================
\echo == 5. inicio_vivo_para_ti: só os dados da própria pessoa
set session authorization b10_ligacao;
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select prova.confere((public.inicio_vivo_para_ti() ->> 'ok')::boolean, 'a Ana lê o seu Para ti');
select prova.confere((select array_agg(p ->> 'product_id' order by o) = array['p-marg','p-diav','p-leite']
                        from jsonb_array_elements(public.inicio_vivo_para_ti() -> 'pratos') with ordinality t(p, o)),
  'Ana: pratos pela ordem certa (Margherita 3 vezes; depois os mais recentes)');
select prova.confere((public.inicio_vivo_para_ti() -> 'pratos' -> 0 ->> 'vezes')::int = 3
                 and public.inicio_vivo_para_ti() -> 'pratos' -> 0 ->> 'restaurant_id' = 'piz-1'
                 and public.inicio_vivo_para_ti() -> 'pratos' -> 0 ->> 'nome' = 'Pizza Margherita', 'Ana: a Margherita entrou em 3 pedidos entregues');
select prova.confere(not (public.inicio_vivo_para_ti() -> 'pratos')::text ~ '(p-esgot|p-fech|p-sushi)',
  'Ana: ficam de fora o prato esgotado, o da loja desligada, o do pedido cancelado e o de há 400 dias');
select prova.confere((select array_agg((l ->> 'id') || ':' || (l ->> 'motivo') || ':' || (l ->> 'vezes') order by o)
                             = array['piz-1:habitual:4', 'mer-1:habitual:1', 'piz-2:parecida:0']
                        from jsonb_array_elements(public.inicio_vivo_para_ti() -> 'lojas') with ordinality t(l, o)),
  'Ana: lojas habituais primeiro e depois a pizzaria parecida onde nunca pediu');
select prova.confere(not (public.inicio_vivo_para_ti() -> 'lojas')::text ~ '(piz-3|piz-4|piz-5|fec-1|sus-1)',
  'Ana: ficam de fora a loja "Em breve", a por aprovar, a escondida para ela, a desligada e a de outra cozinha');
select prova.confere(jsonb_array_length(public.inicio_vivo_para_ti(1) -> 'pratos') = 1, 'o limite pedido é respeitado');
select prova.confere(jsonb_array_length(public.inicio_vivo_para_ti(999) -> 'pratos') = 3, 'limite absurdo não rebenta (teto de 12)');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b2","role":"authenticated"}', false);
select prova.confere(public.inicio_vivo_para_ti() -> 'pratos' = '[{"nome": "Combinado 12 peças", "vezes": 1, "product_id": "p-sushi", "restaurant_id": "sus-1"}]'::jsonb,
  'Bruno: só o prato dele');
select prova.confere(public.inicio_vivo_para_ti() -> 'lojas' = '[{"id": "sus-1", "vezes": 1, "motivo": "habitual"}]'::jsonb, 'Bruno: só a loja dele');
select prova.confere(not public.inicio_vivo_para_ti()::text ~ '(p-marg|p-diav|p-leite|piz-1|mer-1)', 'Bruno NÃO vê nada dos pedidos da Ana');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c3","role":"authenticated"}', false);
select prova.confere(public.inicio_vivo_para_ti() = '{"ok": true, "lojas": [], "pratos": []}'::jsonb, 'Carla (nunca pediu): Para ti vazio');

select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
select prova.confere(public.inicio_vivo_para_ti() = '{"ok": false, "reason": "sem_sessao"}'::jsonb, 'sem pessoa na sessão: recusa com sem_sessao');
reset role;
set role anon;
select prova.deve_recusar($q$select public.inicio_vivo_para_ti()$q$, 'permission denied', 'visitante (anon) não chama o Para ti');
reset role;
reset session authorization;
select set_config('request.jwt.claims', '', false);

-- ========================================================================================
\echo == 6. Painel admin: resumo, interruptores, limites e eventos
set session authorization b10_ligacao;
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated","email":"admin@local"}', false);

select prova.confere((public.admin_inicio_vivo_resumo() -> 'interruptores') =
  '{"feature_inicio_vivo": true, "inicio_vivo_tempo": true, "inicio_vivo_eventos": true, "inicio_vivo_para_ti": true}'::jsonb,
  'admin vê os 4 interruptores ligados');
select prova.confere((public.admin_inicio_vivo_resumo() -> 'tempo' ->> 'fresco')::boolean
                 and public.admin_inicio_vivo_resumo() -> 'tempo' ->> 'fonte' = 'open-meteo', 'admin vê o tempo, a fonte e se está fresco');
select prova.confere(jsonb_array_length(public.admin_inicio_vivo_resumo() -> 'eventos') >= 2, 'admin vê a lista de eventos');

-- desligar cada parte em separado
select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_tempo', 'false'::jsonb) -> 'interruptores' ->> 'inicio_vivo_tempo')::boolean = false,
  'admin desliga só o tempo (a resposta já traz o valor novo)');
select prova.confere(public.inicio_vivo_estado() -> 'tempo' = 'null'::jsonb and jsonb_array_length(public.inicio_vivo_estado() -> 'eventos') = 2,
  'tempo desligado: o estado deixa de trazer o tempo, os eventos ficam');
select prova.confere((public.inicio_vivo_tempo_pedir() ->> 'pedido')::boolean = false, 'tempo desligado: não se pede leitura nova');
select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_tempo', 'true'::jsonb) ->> 'ok')::boolean, 'admin volta a ligar o tempo');

select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_eventos', 'false'::jsonb) ->> 'ok')::boolean, 'admin desliga só os eventos');
select prova.confere(public.inicio_vivo_estado() -> 'eventos' = '[]'::jsonb and public.inicio_vivo_estado() -> 'tempo' <> 'null'::jsonb,
  'eventos desligados: o estado deixa de trazer eventos, o tempo fica');
select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_eventos', 'true'::jsonb) ->> 'ok')::boolean, 'admin volta a ligar os eventos');

select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_para_ti', 'false'::jsonb) ->> 'ok')::boolean, 'admin desliga só o Para ti');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select prova.confere(public.inicio_vivo_para_ti() = '{"ok": true, "lojas": [], "pratos": []}'::jsonb, 'Para ti desligado: a Ana recebe vazio');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated","email":"admin@local"}', false);
select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_para_ti', 'true'::jsonb) ->> 'ok')::boolean, 'admin volta a ligar o Para ti');

-- a chave-mestra
select prova.confere((public.admin_inicio_vivo_configurar('feature_inicio_vivo', 'false'::jsonb) ->> 'ok')::boolean, 'admin desliga a página viva');
select prova.confere(public.inicio_vivo_estado() = '{"ok": true, "ligado": false, "tempo": null, "eventos": []}'::jsonb,
  'página viva desligada: o estado diz ligado=false e não traz nada');
select prova.confere((public.inicio_vivo_tempo_pedir() ->> 'motivo') = 'desligado', 'página viva desligada: o cron não chama a Edge');
select prova.confere((public.admin_inicio_vivo_configurar('feature_inicio_vivo', 'true'::jsonb) ->> 'ok')::boolean, 'admin volta a ligar a página viva');

-- limites e valores inválidos
select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_frio_ate_graus', '8'::jsonb) ->> 'frio_ate')::numeric = 8, 'admin muda o limite do frio para 8 °C');
select prova.deve_recusar($q$select public.admin_inicio_vivo_configurar('inicio_vivo_frio_ate_graus', '30'::jsonb)$q$, 'tem de ficar abaixo do calor', 'frio acima do calor é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_configurar('inicio_vivo_calor_desde_graus', '99'::jsonb)$q$, 'entre -20 e 45', 'graus fora do intervalo são recusados');
select prova.deve_recusar($q$select public.admin_inicio_vivo_configurar('inicio_vivo_calor_desde_graus', '"quente"'::jsonb)$q$, 'graus em número', 'graus em texto são recusados');
select prova.deve_recusar($q$select public.admin_inicio_vivo_configurar('feature_inicio_vivo', '"sim"'::jsonb)$q$, 'ligado ou desligado', 'interruptor com texto é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_configurar('delivery_fee_cents', '0'::jsonb)$q$, 'chave_desconhecida', 'a função NÃO muda definições de fora do bloco');
select prova.confere((public.admin_inicio_vivo_configurar('inicio_vivo_frio_ate_graus', '10'::jsonb) ->> 'frio_ate')::numeric = 10, 'limite do frio de volta a 10 °C');

-- eventos: validações e edição
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'outro', 'Dia X', null, 'categoria', 'motorista', true)$q$, 'categoria desconhecida', 'evento com categoria que não existe (ou TVDE) é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'outro', 'Dia X', null, 'loja', 'nao-existe', true)$q$, 'não existe loja', 'evento para loja que não existe é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'outro', 'Dia X', null, 'produto', 'nao-existe', true)$q$, 'não existe produto', 'evento para produto que não existe é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'outro', 'Dia X', null, 'pesquisa', 'ab', true)$q$, 'pelo menos 3 letras', 'evento com pesquisa curta de mais é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'outro', 'Dia X', null, 'nenhum', 'x', true)$q$, 'destino_invalido', 'evento sem destino de venda é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'festa', 'Dia X', null, 'categoria', 'restaurantes', true)$q$, 'tipo_invalido', 'tipo de evento desconhecido é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'outro', '   ', null, 'categoria', 'restaurantes', true)$q$, 'titulo_invalido', 'evento sem título é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, null, 'outro', 'Dia X', null, 'categoria', 'restaurantes', true)$q$, 'dia_em_falta', 'evento sem dia é recusado');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar(null, (now() at time zone 'Europe/Lisbon')::date, 'feriado_municipal', 'Dia da Cidade da Guarda', null, 'categoria', 'restaurantes', true)$q$, 'evento_repetido', 'o mesmo título no mesmo dia é recusado com frase clara');
select prova.deve_recusar($q$select public.admin_inicio_vivo_evento_guardar('11111111-1111-1111-1111-111111111111', current_date + 30, 'outro', 'Dia X', null, 'categoria', 'restaurantes', true)$q$, 'evento_inexistente', 'mudar um evento que não existe é recusado');
select prova.confere((public.admin_inicio_vivo_evento_guardar(null, current_date + 30, 'outro', 'Dia com loja', null, 'loja', 'piz-1', true) ->> 'ok')::boolean, 'evento que leva a uma loja que existe é aceite');
select prova.confere((public.admin_inicio_vivo_evento_guardar(null, current_date + 31, 'outro', 'Dia com produto', null, 'produto', 'p-marg', true) ->> 'ok')::boolean, 'evento que leva a um produto que existe é aceite');

-- mudar e desligar o feriado municipal de hoje
select prova.confere((public.admin_inicio_vivo_evento_guardar(
  (select id from public.inicio_vivo_eventos where titulo = 'Dia da Cidade da Guarda'),
  (now() at time zone 'Europe/Lisbon')::date, 'feriado_municipal', 'Dia da Cidade', 'Hoje é feriado na Guarda.', 'categoria', 'Restaurantes', true) ->> 'ok')::boolean,
  'admin muda o título e o destino do feriado');
select prova.confere(public.inicio_vivo_estado() -> 'eventos' -> 0 ->> 'titulo' = 'Dia da Cidade'
                 and public.inicio_vivo_estado() -> 'eventos' -> 0 ->> 'destino' = 'restaurantes', 'a app passa a ler o título novo (categoria guardada em minúsculas)');
select prova.confere((public.admin_inicio_vivo_evento_guardar(
  (select id from public.inicio_vivo_eventos where titulo = 'Dia da Cidade'),
  (now() at time zone 'Europe/Lisbon')::date, 'feriado_municipal', 'Dia da Cidade', 'Hoje é feriado na Guarda.', 'categoria', 'restaurantes', false) ->> 'ok')::boolean,
  'admin desliga o feriado');
select prova.confere(jsonb_array_length(public.inicio_vivo_estado() -> 'eventos') = 1
                 and public.inicio_vivo_estado() -> 'eventos' -> 0 ->> 'titulo' = 'Feira de teste', 'evento desligado sai da página; o outro fica');
select prova.confere((select count(*) = 1 and bool_and(not ativo) from public.inicio_vivo_eventos where titulo = 'Dia da Cidade'), 'o evento desligado fica guardado (nada se apaga)');

-- pedir leitura do tempo: admin (botão do painel)
select prova.confere((public.inicio_vivo_tempo_pedir() ->> 'pedido')::boolean, 'admin pede uma leitura nova do tempo');
reset role;
reset session authorization;
select set_config('request.jwt.claims', '', false);

select prova.confere((select url = 'http://local/functions/v1/tempo-guarda' and body = '{}'::jsonb from net.fila order by id desc limit 1),
  'o pedido vai para a Edge tempo-guarda, sem corpo');
-- o servidor (cron: session_user = postgres, sem JWT)
select prova.confere((public.inicio_vivo_tempo_pedir() ->> 'pedido')::boolean, 'o cron (ligação direta do servidor) pede a leitura');
select prova.confere((select count(*) = 2 from net.fila), 'ao todo saíram 2 pedidos à Edge (os desligados não chamaram)');

-- registo de auditoria
select prova.confere((select count(*) from public.admin_audit_log where action = 'inicio_vivo_configurar') = 10, 'cada mudança de definição ficou no registo de auditoria (10)');
select prova.confere((select count(*) from public.admin_audit_log where action = 'inicio_vivo_evento_criar') = 4
                 and (select count(*) from public.admin_audit_log where action = 'inicio_vivo_evento_mudar') = 2, 'cada evento criado (4) e mudado (2) ficou no registo de auditoria');
select prova.confere((select bool_and(admin_email = 'admin@local' and admin_id = '00000000-0000-0000-0000-00000000000a') from public.admin_audit_log), 'o registo diz quem foi');

-- ========================================================================================
\echo == 7. Reverter: o bloco "COMO SE REVERTE" do cabeçalho, tal como está escrito
-- (o correr_prova.sh põe aqui as linhas do cabeçalho da PROPOSTA, sem o "--" da frente)
-- @@REVERTER@@
select prova.confere((select count(*) = 0 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                       where n.nspname = 'public' and (p.proname like 'inicio_vivo%' or p.proname like '\_inicio_vivo%' or p.proname like 'admin_inicio_vivo%')),
  'reverter: as 8 funções do bloco saem');
select prova.confere((select count(*) = 0 from public.platform_settings where key like '%inicio_vivo%'), 'reverter: as 6 definições saem');
select prova.confere(to_regclass('public.inicio_vivo_tempo') is null, 'reverter: a tabela do tempo sai');
select prova.confere((select count(*) = 0 from cron.job where jobname = 'inicio-vivo-tempo-guarda'), 'reverter: o cron sai');
select prova.confere((select count(*) = 32 from public.inicio_vivo_eventos), 'reverter: os eventos ficam guardados (28 sementes + 4 do painel) até haver cópia');

\echo == 8. Depois de reverter, a proposta volta a aplicar-se sem erro
-- (o correr_prova.sh põe aqui a PROPOSTA inteira outra vez)
-- @@PROPOSTA@@
select prova.confere((select count(*) = 6 from public.platform_settings where key like '%inicio_vivo%')
                 and (select count(*) = 32 from public.inicio_vivo_eventos)
                 and to_regclass('public.inicio_vivo_tempo') is not null
                 and (select count(*) = 1 from cron.job where jobname = 'inicio-vivo-tempo-guarda'),
  'a proposta reaplica-se por cima do que ficou, sem duplicar eventos');

\echo == FIM: todas as verificações passaram ==
