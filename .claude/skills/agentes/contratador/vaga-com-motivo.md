# Vaga só com motivo medido

Uma vaga abre-se com um número, nunca com uma ideia. Três motivos valem, e só estes:

| Motivo | Como se mede (SELECT pela porta de leitura) | Limiar |
|---|---|---|
| Tarefas sem dono | `despacho` dos últimos 7 dias com `para` que não existe em `agentes_estado`, ou em `aberta` há mais de 24 h | 5 ou mais, ou 1 de dinheiro/cliente |
| Chumbos repetidos | `despacho` com `auditada = false` do mesmo `para` nos últimos 7 dias | 3 ou mais no mesmo agente, pela mesma causa |
| Fila parada | tarefas em `aberta`/`executando` do mesmo agente há mais de 24 h, com o agente ligado | 3 ou mais |

## Antes de abrir
1. **Já há quem faça?** Ler `ORGANOGRAMA.md` e a pasta de substituto. Se um agente existente pode ficar com o trabalho
   com uma skill nova, a resposta é uma skill, não um agente. (Caso 23/12: o robô dos documentos já faz o trabalho do
   recrutador; a vaga certa era juntar, não contratar.)
2. **Vai gastar?** Se precisa de API, serviço ou motor pago, a vaga vai à Claude.ai e ao botão do Danilo antes de existir.
3. **Cabe no prédio?** Andar, chefe e fonte do sinal escritos antes da entrevista. Sem andar não há vaga.

## Como se regista
`rh_candidatos` com `fase = 'vaga'`, `motivo` (o número e a consulta que o deu), `vaga` (cargo em uma linha, andar,
chefe) e linha no `e2e_log` (fluxo `rh-contratador`, passo `vaga-<agente>`). A Claude.ai responde na mesma linha.
