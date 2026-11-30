-- 30/11/2026 — Claude.ai, com o "eu autorizo os três" (20:26) e o "pode" (21:07) do Danilo. Aplicada em produção
-- (versão 20261130210813).
-- Regra do Danilo de 28/11/2026: nas conversas dos robôs com clientes, ao Telegram dele tem de chegar a pergunta do
-- cliente (logo que escreve) E a resposta do robô, para ver se o robô responde certo.
-- O que acontecia: a Edge notify-admin-urgent escreve estas linhas na fila public.porteiro_entrada com nivel URGENTE;
-- o porteiro da VPS (regra "só urgente" de 08/11) desce-as a INFO e manda-as para o grupo Bora Bastidores.
-- O que muda: as linhas das conversas dos 3 robôs (Suporte da app, Amigo Bora e o robô do WhatsApp) entram na fila
-- com nivel RESULTADO. O porteiro respeita o nivel pedido quando não é URGENTE: vão para o chat dele, com voz, sem o
-- "Precisas de ti:" à frente. Contas demo e testes ficam de fora. Os outros avisos ficam exatamente como estavam.
-- Prova (transação desfeita): AMIGO BORA, ROBÔ DA LOJA (WhatsApp) e SUPORTE → RESULTADO; demo e PEDIDO NOVO → URGENTE.
-- (Função de gatilho: não se chama de fora.)
CREATE OR REPLACE FUNCTION public._porteiro_conversas_dos_robos()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $f$
BEGIN
  IF NEW.texto ~ '^(💬|🤖) (SUPORTE|AMIGO BORA|ROBÔ DA LOJA)( \(WhatsApp\))? · '
     AND split_part(NEW.texto, E'\n', 1) !~* '\mdemo\M|\mteste\M' THEN
    NEW.nivel := 'RESULTADO';
  END IF;
  RETURN NEW;
END $f$;

CREATE TRIGGER trg_porteiro_conversas_dos_robos
  BEFORE INSERT ON public.porteiro_entrada
  FOR EACH ROW EXECUTE FUNCTION public._porteiro_conversas_dos_robos();
