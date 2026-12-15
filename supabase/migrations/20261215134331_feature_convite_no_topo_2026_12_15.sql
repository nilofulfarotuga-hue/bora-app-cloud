-- 15/12/2026 (missão partilha-no-inicio-2026-12-15) — JÁ APLICADA no servidor
-- pela Claude.ai (versão 20261215134331). Copiada do histórico de migrações
-- para o repo ficar igual ao servidor. Não voltar a aplicar.
insert into public.platform_settings (key, value, description, category, is_secret)
values ('feature_convite_no_topo', 'true'::jsonb, 'Página inicial do cliente: mostra "Partilha o teu link e ganha" no topo, no lugar da faixa "Chega a horas ou ganhas 1 €". Desligado, volta a faixa da garantia de pontualidade e o convite só aparece na linha pequena mais abaixo.', 'cliente', false)
on conflict (key) do nothing;
