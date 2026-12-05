-- nota-90-2026-12-05, achado-5: o interruptor da loja por partes não valia para quem entra sem conta.
-- loja_secoes corre com as regras de quem chama e lê platform_settings, mas só quem tem conta podia
-- ler essa tabela. Para o visitante o interruptor lia-se vazio e a função seguia como ligada.
-- Abre ao visitante SÓ as duas chaves que essa função lê (ligado/desligado e o mínimo de produtos).
-- Reverter: drop policy platform_settings_anon_loja_por_partes on public.platform_settings;
create policy platform_settings_anon_loja_por_partes on public.platform_settings
  for select to anon
  using (key in ('loja_por_partes_ativa', 'loja_por_partes_minimo_produtos')
         and coalesce(is_secret, false) = false);
