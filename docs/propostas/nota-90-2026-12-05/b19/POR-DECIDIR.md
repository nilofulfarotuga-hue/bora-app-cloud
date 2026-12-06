# B19 · Por decidir — impressora térmica por Bluetooth direto

O pedido pedia o talão "por impressora térmica Bluetooth (ESC/POS) no Android do parceiro", com
pacote novo só se fosse mantido e sem risco para o build. Verifiquei o candidato e **não entrou**.

## O que verifiquei (06/12/2026)

| Pacote | Última versão | O que achei |
|---|---|---|
| `print_bluetooth_thermal` | 1.2.5 (28/09/2026) | Mantido. **Sem `.so`** (não há biblioteca nativa, por isso o alinhamento a 16 KB não é problema). Mas: traz **dois** ficheiros de build (`build.gradle` e `build.gradle.kts`), um deles com `buildscript` próprio a puxar o plugin Kotlin **2.3.20** e o AGP 8.1, Java/Kotlin alvo **1.8** (a app usa 17), `compileSdk 34` fixo. E junta ao manifesto `BLUETOOTH_SCAN` sem `neverForLocation`, `BLUETOOTH`, `BLUETOOTH_ADMIN`, `BLUETOOTH_CONNECT` — muda o que a Play Store pede (declaração de "dispositivos próximos") e obriga a pedir a permissão em tempo de execução. |
| `blue_thermal_printer` | 1.2.3 (19/07/2022) | Parado há 4 anos. Fora. |

Risco real para o build do CI (mistura de alvos JVM 1.8/17 e plugin Kotlin forçado pelo pacote) e
para a ficha da Play Store. Pela regra do bloco, ficou de fora.

## O que ficou feito em vez disso (já funciona sem pacote novo)

1. **Geração ESC/POS em Dart puro** (`lib/services/talao_cozinha.dart`), página de código PC858
   para os acentos, 58 mm e 80 mm, letra dupla, negrito, corte. Testada byte a byte.
2. **Imprimir** pelo pacote `printing` que a app já tinha: na web abre a janela do navegador; no
   Android abre a impressão do sistema (as térmicas Bluetooth aparecem lá quando têm serviço de
   impressão instalado).
3. **Ficheiro ESC/POS**: no Android partilha-se com uma app de impressão térmica (ex.: RawBT, que
   fala Bluetooth com a impressora); na web descarrega-se.

## O que falta decidir (Danilo)

- **Opção A (recomendada):** ficar assim. O parceiro com impressora Bluetooth instala a RawBT uma
  vez e escolhe-a ao partilhar o talão. Zero risco no build e na Play Store.
- **Opção B:** Bluetooth direto dentro da app (imprimir sozinho sem janela nenhuma no Android).
  Precisa de: escolher o pacote (ou escrever um canal nativo pequeno em Kotlin no nosso
  `android/`, ~150 linhas, sem dependências), pedir a permissão "dispositivos próximos", atualizar
  a declaração na Play Console, e testar com uma impressora real. É uma missão à parte.

Nada disto mexe em dinheiro.
