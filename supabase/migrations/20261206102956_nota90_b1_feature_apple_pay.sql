-- nota-90 b1 (06/12/2026): interruptor do Apple Pay na folha do cartão do iPhone.
-- Nasce DESLIGADO. Não muda nenhum valor cobrado ou pago: o Apple Pay paga o mesmo
-- PaymentIntent do cartão. Liga-se no painel admin → "Apple Pay" (admin_update_setting).
insert into public.platform_settings (key, value, description, category) values
  ('feature_apple_pay', 'false'::jsonb,
   'Botão Apple Pay na folha do cartão do iPhone (Merchant ID merchant.pt.boraapp.bora). Ligado: quem paga com cartão no iPhone vê o Apple Pay. Precisa do certificado Apple Pay no Stripe. Não muda nenhum preço.',
   'cliente')
on conflict (key) do nothing;
