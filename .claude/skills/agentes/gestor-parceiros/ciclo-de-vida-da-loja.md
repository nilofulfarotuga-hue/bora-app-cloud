# Ciclo de vida da loja parceira

Skill do gestor-parceiros. Fontes: bora-numa-pagina, regra-menu-opcoes, erros-aprendidos (27/10, 09/11, 06/12/2026), memória de 03/12/2026 (loja escondida), missao-cacar-parceiros ("Quando dizem SIM").

## As etapas
1. **Interesse**: o vendedor trata (primeira mensagem). Tu só entras quando o lojista diz sim.
2. **Dados do dono**: nome do responsável, telemóvel, horário, menu com preços (ou ir buscar ao Instagram/Facebook deles) e fotos. Registo em `prospects_presenca` com estado "cliente" é do vendedor.
3. **Loja escondida "em breve"**: criada com `coming_soon=true`. O pedido de criação vai ao Claude Code pela Claude.ai (e2e_log, estado precisa-claude-ai, fluxo cacar-parceiros).
4. **Catálogo**: nomes inteiros, categoria certa, fotos reais, preços de balcão, opções (ver `menu-com-opcoes.md`). Produto sem foto fica escondido: podes fazê-lo sozinho, sem mexer em preços.
5. **Ficha fiscal e contactos reais**: sem eles não há recibo nem acerto semanal. O checkout recusa com `coming_soon` e o servidor exige dados fiscais para o tirar (memória de 03/12/2026). Pedir ao dono antes do primeiro acerto.
6. **Conta de parceiro**: ver `contas-dos-parceiros.md`.
7. **Cartaz e divulgação**: arte do ChatGPT/Gemini, logótipo do parceiro e da Bora, um QR só. Impressão é decisão do Danilo.
8. **Abrir**: só com `coming_soon=false`, catálogo provado e conta a funcionar. Antes de promover um parceiro, confirmar isto.
9. **Loja parada**: se não tem pedidos há muito tempo, preparas uma mensagem humanizada (curta, natural, pela Bora) e deixas pronta. Não envias sem "manda".

## Prova de loja pronta
- O "+" de um produto com opções abre a ficha (carrinho vazio); o de um produto sem opções adiciona direto.
- Horário e telefone certos; telefone só aparece na app se a loja for parceira.
- Vista nas 3 plataformas quando a mudança é de app (Play, Apple, web).

## Nunca
- Dizer que a fatura na Bora é igual à da Glovo/Uber; dizer que o catálogo vem da Glovo.
- Entrega grátis ou outra condição: só quando o Danilo a combinar com o dono.
- Mudar comissão, markup ou preço: `PRECISA DO AUTORIZO`.

## POR CONFIRMAR (Claude.ai)
- Lista atual de parceiros ativos (a de 24/10/2026 está velha: tira-se por SELECT, nunca de cabeça).
- Condições de cada farmácia e serviço: são à medida, só a Claude.ai as tem.
