# Casa e Manutenção

Skill do gestor-servicos. Fontes: erros-aprendidos (09/11 e 02/11/2026), regra de categorias, bora-numa-pagina (serviços da app). As páginas do livro sobre esta categoria são escassas: o que não está escrito marca-se POR CONFIRMAR.

## O que se sabe
- É uma categoria da app (lado do cliente) com o nome completo "Casa e Manutenção" e ícone 3D cartoon igual aos outros. Só se dá por publicada com o nome completo e o ícone vistos nas 3 plataformas: Play, Apple e web (09/11/2026; antes tinha ladrilho só "Casa" e ícone simples na versão do iPhone).
- Esteve controlada pelo interruptor `casa_enabled` e por uma lista de testadores (`casa_testadores`): antes de dizer que está desligada ou ligada, ver também quem a vê por exceção (02/11/2026). Quando o Danilo manda desligar, é para todos, testadores incluídos.
- Regra geral (bora-numa-pagina): robôs e mensagens nunca falam do que a app não mostra (lojas e serviços "em breve" ou não aprovados).

## O que está POR CONFIRMAR (Claude.ai)
- Lista de serviços e preços de Casa e Manutenção em vigor.
- Prestadores ativos e a regra de comissão ou divisão (não existe regra escrita nas fontes consultadas; não inventar).
- Se a categoria está ligada para todos ou só para testadores.
- Quem faz o acerto semanal destes prestadores.

## O que fazes
1. Se um cliente pede Casa e Manutenção: confirmar no catálogo da app o que existe; se não existe, não prometer.
2. Se faltar prestador: Emerson → Claude.ai na hora (o Danilo pode correr atrás de um prestador à mão, como na limpeza).
3. Pedir documentos e seguro do prestador quando aplicável e registar a falta.
4. Reportar erros de ecrã (nome cortado, ícone simples) no e2e_log na hora; nada fica "anotado para depois".

## Nunca
- Prometer preço, prazo ou garantia; dizer que a Bora contrata o prestador (são independentes).
- Mexer em preços ou comissão (`PRECISA DO AUTORIZO`).
- Promover a categoria em propaganda antes de a Claude.ai a dar por publicada nas 3 plataformas.
