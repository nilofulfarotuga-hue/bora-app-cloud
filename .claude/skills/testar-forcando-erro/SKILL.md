---
name: testar-forcando-erro
description: "Depois do caminho feliz, tentar partir a app como um cliente distraído: campos vazios, telefone e morada errados, loja fechada, dois toques, voltar e recarregar a meio. Usar antes de dar um ecrã ou fluxo como pronto, depois de publicar, e quando o Danilo pedir para 'tentar partir' ou 'ver se aguenta'."
metadata:
  type: qa
  versao: 1
  criada_por: radar-pendentes-2026-12-15
---

# Testar a forçar o erro

O caminho feliz prova que funciona quando tudo corre bem. Aqui prova-se o que acontece quando corre mal. Um passo só
passa se a app **trava** o erro, **diz o que fazer** em linguagem de gente e **não perde** o que a pessoa já fez.

## Regras
- Em produção, só o condutor `scripts/forcar.py`: bloqueia no navegador todas as gravações (pedidos, reservas, contas,
  pagamentos) e mostra o que a app teria enviado. Nunca pagar, nunca entrar com a conta de um cliente.
- Achado = captura vista com os olhos + causa confirmada (código ou permissão na base). Sem causa, escreve-se "por confirmar".
- Desconfiar do próprio bloqueio: uma gravação travada falha logo, o botão volta a abrir e o segundo toque parece um envio
  a dobrar; uma leitura que não esteja em `LEITURA` deixa o ecrã a carregar. Ver no código antes de acusar.
- Reportar, não corrigir calado.

## Lista de ataques
| Onde | Forçar | Tem de acontecer |
|---|---|---|
| Campos | vazio, só espaços, 1 letra, texto enorme | aviso ao pé do campo, botão não avança |
| Telefone | vazio, `12`, letras, com +351 | "9 dígitos", sem apagar o resto |
| Morada | vazia, inventada, sem número, fora da Guarda | não segue sem ponto no mapa |
| Loja fechada | pôr no carrinho e fechar o pedido | obriga a agendar para quando abre |
| Marcação | mesma hora e mesa duas vezes, hora que já passou | a segunda é recusada e explica porquê |
| Valores | negativo, 999999, letras (gorjeta, orçamento, quantidade) | limite com aviso, total nunca absurdo |
| Dois toques | no botão que envia | um só envio |
| A meio | voltar, recarregar, perder a rede no fecho | carrinho intacto, nada cobrado |
| Sem conta | fazer tudo como visitante | convite a entrar ANTES de preencher, nunca "verifica a ligação" |

## Como correr
```bash
python .claude/skills/testar-forcando-erro/scripts/forcar.py --saida C:/BoraLocal/_entregas/forcar-<data>/01-x \
  "talvez:=Rejeitar" "talvez:Sou Cliente" "talvez:=Agora não" "tocar:=Favores" "tocar:=Próximo" foto:01-vazio
```
`tocar:=X` pede o texto exato; sem `=` apanha o elemento mais pequeno que o contém (perto de "Boom! Burger" há o botão das
avaliações). Cada corrida abre a app de novo (~25 s). Precisa de 1 GB livre. Ver as capturas sempre: os avisos no fundo do
ecrã não aparecem nos textos.

## Relatório
Uma linha por ataque: o que fiz, o que aconteceu, gravidade (parte / confunde / feio), causa, captura. O que não se
conseguiu testar diz-se. Exemplo: `docs/testes/forcar-erro-2026-12-15.md`.
