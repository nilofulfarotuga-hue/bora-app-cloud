-- B36 · Moeda da Guarda · REVERTER (NÃO se aplica com as partes; só para desfazer o esquema).
-- Gerado por gera_parte2.py a partir do corpo de produção de 06/12 (01_compute_producao.sql).
-- Para parar a Moeda da Guarda NÃO é preciso isto: basta desligar feature_moeda_guarda.
--
-- O que faz:
--   1. RECUSA correr se houver compras ao balcão registadas em semanas cujo acerto ainda não foi
--      pago (esse dinheiro ainda tem de entrar no acerto: pagar primeiro, reverter depois).
--   2. Põe o acerto semanal do parceiro como estava a 06/12 (byte a byte, md5 c75aae3e…).
--   3. Tira as funções e as 4 tabelas *moeda* e as 8 definições moeda_* / feature_moeda_guarda.
--   As 2 colunas moeda_* de partner_weekly_settlements FICAM (guardam o histórico dos acertos
--   já fechados; com o corpo antigo passam a ficar a 0). Os tokens já dados/devolvidos ficam
--   (anulam-se um a um com admin_revoke_token_grant, se for o caso).

do $recusa$
declare v_n integer;
begin
  if to_regclass('public.moeda_movimentos') is not null then
    execute $q$
      select count(*) from public.moeda_movimentos m
       where m.estado = 'registado'
         and not exists (select 1 from public.partner_weekly_settlements s
                          where s.id = m.settlement_id and s.status in ('paid','received'))$q$
      into v_n;
    if v_n > 0 then
      raise exception 'REVERTER B36 RECUSADO: % compras ao balcão ainda por acertar. Pagar o acerto primeiro.', v_n;
    end if;
  end if;
end $recusa$;

