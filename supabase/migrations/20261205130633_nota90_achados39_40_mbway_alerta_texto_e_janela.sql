-- nota-90-2026-12-05, achados 39 e 40 (revisão da fase 1).
-- Só o alerta de falhas do MB WAY e textos que o admin lê. Não muda pedidos, valores nem pagamentos.
--  achado-40: o fecho do dia anterior só era tentado nas corridas das 00:00 e 00:30. A 05/12 a
--    corrida das 12:30 UTC falhou ao arrancar; se as duas da meia-noite falhassem assim, o aviso
--    de fim de dia perdia-se sem rasto. Passa a tentar em todas as corridas das horas 0 e 1
--    (a regra "já avisado" evita repetir o aviso).
--  achado-39: textos que o admin lê em português do Brasil (o painel é PT-BR).
-- Reverter: aplicar de novo as migrações 20261205112413 e 20261205112541.

do $m$
declare
  v_def text := pg_get_functiondef('public.mbway_alerta_falhas(date)'::regprocedure);
  v_janela_de text := 'extract(hour from v_agora) = 0 and extract(minute from v_agora) < 35';
  v_janela_para text := 'extract(hour from v_agora) < 2';
begin
  if position(v_janela_de in v_def) > 0 then
    v_def := replace(v_def, v_janela_de, v_janela_para);
  elsif position(v_janela_para in v_def) = 0 then
    raise exception 'mbway_alerta_falhas: janela esperada nao encontrada';
  end if;
  v_def := replace(v_def, '''MB WAY a piorar ''', '''MB WAY piorando ''');
  v_def := replace(v_def, 'Todos os clientes acabaram por conseguir pagar.',
                          'Todos os clientes acabaram conseguindo pagar.');
  execute v_def;
end
$m$;

update public.platform_settings
   set description = 'Mínimo de pagamentos MB WAY no dia para a porcentagem contar (padrão 3). Com 2 falhas ou mais o alerta sai sempre.'
 where key = 'mbway_alerta_falha_min_tentativas';
update public.platform_settings
   set description = 'Porcentagem de pagamentos MB WAY falhados num dia a partir da qual sai o alerta (padrão 15).'
 where key = 'mbway_alerta_falha_pct';
update public.platform_settings
   set description = replace(description, 'O parceiro corrige no ecrã dos produtos.', 'O parceiro corrige na tela dos produtos.')
 where key = 'feature_etiquetas_menu_ia';
