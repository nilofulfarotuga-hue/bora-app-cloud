insert into public.platform_settings (key, value, description, category) values
  ('feature_admin_menu_tarefas', 'false'::jsonb,
   'Painel admin com o menu por tarefas (Hoje, Pedidos, Pessoas, Lojas, Dinheiro, Marketing, Robôs, Definições) e a tela "Hoje" com os 5 números do dia. Desligado: menu de sempre. Nenhuma tela some: todas continuam na busca. Não muda nenhum valor cobrado ou pago.',
   'admin')
on conflict (key) do nothing;
