-- nota-90-2026-12-05, achado-6: is_partner_open volta a ficar fechada a quem entra sem conta.
-- A migração 20261205105851 abriu-a ao visitante por engano: devolve também override_reason (o texto
-- livre que o admin escreve ao fechar uma loja à força) e nenhum ecrã do visitante a chama.
-- Repõe o que a missão de segurança de 01/11 tinha fechado. As funções da loja por partes ficam abertas.
revoke execute on function public.is_partner_open(text, timestamptz) from anon;
