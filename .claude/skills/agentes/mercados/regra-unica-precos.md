# Regra única dos preços das lojas não-parceiras

Danilo, 21/12/2026. Substitui todas as anteriores. Onde outra skill, página ou comentário disser diferente, vale esta.

1. `products.price` é a base sem a margem. O cliente vê base x 1,15 (`non_partner_markup_pct`). Taxa de serviço 0,99 €
   (`non_partner_service_fee_cents`). Já não valem: 21%, 18%, taxa de 2,50 €, "20 cêntimos abaixo da Glovo".
2. O preço que o cliente vê é igual ao da Glovo ou da Uber na Guarda. Continente, Auchan, McDonald's e Burger King: Glovo.
   Intermarché: Uber Eats. Base = maior valor cujo x 1,15 não passa o preço da plataforma.
3. Nunca baixar: nenhum robô baixa um preço. Plataforma ou talão mais barato, fica como está.
4. Só subir: para o preço da plataforma, ou para o do talão quando no balcão se paga mais do que a base (o talão manda).
5. Prateleira do estafeta (Danilo, 21/12/2026 09:56), em todas as não-parceiras: o estafeta vê o preço da prateleira
   (`preco_balcao_real`; vazio = igual ao `price`), nunca o da plataforma. O robô do talão corrige-o para cima e para
   baixo (`_balcao_real_aceita`). O cliente não baixa. Quem sobe `price` por preço de plataforma deixa a prateleira
   guardada (trigger `trg_products_zzzz_robo_nao_baixa`, que também impede robôs de baixar `price`).
6. Tamanho diferente (24 ovos por 18) nunca muda preço.
7. Subida acima de 50% fica por confirmar.
8. Robô que lê zero produtos ou falha todas as páginas é erro e avisa; nunca "ok".
9. Não se contorna o bloqueio de um site (o continente.pt bloqueia robôs desde 23/11/2026).
10. Farmácias parceiras: regra própria, seguem a Glovo nos dois sentidos.

Mudar a regra, a margem ou as taxas precisa do "autorizo" do Danilo. Mudança em massa: ensaio com números e cópia antes.
