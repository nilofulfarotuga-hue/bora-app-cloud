# B10 · Adendo 3 — a equipa desportiva da cidade fica fora da app

- **A ordem (Danilo, 05/12/2026, 10:27):** a equipa desportiva da cidade fica FORA da app. Não tem nada a ver com o Bora e não aparece em nenhum ecrã, texto, sugestão, semente, teste, comentário ou documento. A página inicial viva reage só à HORA, ao TEMPO e aos FERIADOS.
- **O que foi tirado (achado 48):** o tipo de evento dos jogos (modelo, painel admin, ícone da faixa, palavras de busca do menu, CHECK da tabela `inicio_vivo_eventos`, validação e ordenação nas funções da PROPOSTA) e todos os exemplos da equipa nos textos de ajuda, comentários, prova de SQL, testes e foto das 17:00. Os tipos que ficam são `feriado_nacional`, `feriado_municipal` e `outro` (dia especial genérico).
- **A ausência é de propósito:** `test/nota90_sem_clube_test.dart` lê os ficheiros do bloco e falha se o assunto voltar. Não repor.
