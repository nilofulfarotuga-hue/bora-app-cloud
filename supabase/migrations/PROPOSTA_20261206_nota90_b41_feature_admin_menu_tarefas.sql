-- nota-90 B41 (06/12/2026): interruptor do painel admin "menu por tarefas".
-- Nasce DESLIGADO: o painel fica com o menu de sempre. Ligado, as mesmas
-- entradas do menu arrumam-se em Hoje, Pedidos, Pessoas, Lojas, Dinheiro,
-- Marketing, Robôs e Definições, com a tela "Hoje" (5 números do dia, só
-- leitura, lidos de admin_dashboard_metrics_v2). Não muda nenhum valor cobrado
-- ou pago. Liga-se no painel admin → Configurações (admin_update_setting).
insert into public.platform_settings (key, value, description, category) values
  ('feature_admin_menu_tarefas', 'false'::jsonb,
   'Painel admin com o menu por tarefas (Hoje, Pedidos, Pessoas, Lojas, Dinheiro, Marketing, Robôs, Definições) e a tela "Hoje" com os 5 números do dia. Desligado: menu de sempre. Nenhuma tela some: todas continuam na busca. Não muda nenhum valor cobrado ou pago.',
   'admin')
on conflict (key) do nothing;
