-- 22/12/2026: robô do Facebook/Instagram (Edge redes-bora) de minuto a minuto. Já aplicado em produção pela Claude.ai.
-- Desligar: painel (voz_redes_robo_ligado=false) ou select cron.unschedule('redes-bora');
select cron.schedule('redes-bora','* * * * *',$c$select net.http_post(url:='https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/redes-bora', headers:=jsonb_build_object('Content-Type','application/json','apikey',(select decrypted_secret from vault.decrypted_secrets where name='sb_secret_backend')), body:='{"acao":"ronda"}'::jsonb, timeout_milliseconds:=140000)$c$);
