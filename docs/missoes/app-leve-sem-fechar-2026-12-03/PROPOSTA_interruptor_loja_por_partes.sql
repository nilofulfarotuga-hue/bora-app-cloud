-- Missão app-leve-sem-fechar (03/12/2026), Bloco 3. PARA A CLAUDE.AI APLICAR.
-- A trava do modo automático recusa ao Claude Code escrever em platform_settings.
-- Interruptor NÃO financeiro do carregamento por secções das lojas grandes,
-- para aparecer (e se poder desligar num toque) no painel admin > Configurações > cliente.
-- As funções loja_secoes/loja_secao_pagina já estão no ar e, sem estas linhas,
-- assumem ligado e 1500.

insert into public.platform_settings (key, value, description, category, is_secret)
values
  ('loja_por_partes_ativa', 'true'::jsonb,
   'Lojas grandes abrem por secoes (12 produtos por secao, mais ao rolar) em vez de descarregar a loja inteira para o telemovel. false = modo antigo.',
   'cliente', false),
  ('loja_por_partes_minimo_produtos', '1500'::jsonb,
   'A partir de quantos produtos disponiveis uma loja nao parceira abre por secoes.',
   'cliente', false)
on conflict (key) do nothing;
