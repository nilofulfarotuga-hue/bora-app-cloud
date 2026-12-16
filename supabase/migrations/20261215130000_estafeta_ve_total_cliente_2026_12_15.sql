-- Missão estafeta-sem-total (15/12/2026), bloco B: interruptor do painel admin.
-- Decisão do Danilo: o estafeta NÃO vê quanto o cliente pagou (total, subtotal, taxa
-- de serviço, markup) — padrão Uber Eats / Glovo / iFood. A app do estafeta lê esta
-- chave (InterruptoresApp.estafetaVeTotalCliente) e, sem resposta, fica ESCONDIDO.
-- Só uma linha nova em platform_settings, a false. Não mexe em preços, ganhos nem RLS.
-- Idempotente (on conflict do nothing). APLICAR FORA das horas dos pedidos (AGENTS.md regra 15).

insert into public.platform_settings (key, value, description, category)
values ('estafeta_ve_total_cliente', 'false'::jsonb,
        'Entregador vê o total do cliente (mostra ou esconde do entregador quanto o cliente pagou). Desligado = o entregador só vê o que ganha e, quando precisa, quanto receber em dinheiro ou pagar na loja.',
        'estafeta')
on conflict (key) do nothing;
