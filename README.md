# GerentAll

[![CI](https://github.com/Vinicius-RVillela/GerentAll/actions/workflows/ci.yml/badge.svg)](https://github.com/Vinicius-RVillela/GerentAll/actions/workflows/ci.yml)
[![Versão 2.0.0](https://img.shields.io/badge/vers%C3%A3o-2.0.0-2E7D32)](https://github.com/Vinicius-RVillela/GerentAll/releases/latest)
![.NET 10](https://img.shields.io/badge/.NET-10-512BD4)
![Flutter 3.47](https://img.shields.io/badge/Flutter-3.47-02569B)
![MariaDB 11.4](https://img.shields.io/badge/MariaDB-11.4-003545)
[![Licença Apache 2.0](https://img.shields.io/badge/licen%C3%A7a-Apache%202.0-blue)](LICENSE)

**Gestão de estoque, vendas e caixa para pequenos negócios, com um caixa que continua
vendendo quando o servidor cai.** API em .NET 10, banco MariaDB e programas em Flutter
para Linux e Windows, mais um coletor para Android.

*Read in English: [README.en.md](README.en.md).*

<p align="center">
  <img src="docs/imagens/pdv.png" alt="GerentAll PDV: a frente de caixa com uma venda em andamento" width="900">
</p>

> As imagens usam dados de demonstração. Elas são geradas pelos testes do próprio
> projeto (`frontend/gerentall_app/test/capturas_test.dart`), com as telas reais.

## Para o dono do comércio

Se você toca uma loja pequena e hoje controla estoque e caixa em planilha, caderno ou num sistema caro, o GerentAll
foi feito para estas dores:

| A dor do dia a dia | O que o GerentAll faz |
|---|---|
| "Não sei o que tenho no estoque nem o que vai vencer" | O saldo é a soma das movimentações, com lote, validade e alertas. O **inventário** conta produto por produto, mostra as diferenças e aplica como ajuste |
| "O caixa trava quando o servidor cai" | O caixa troca sozinho para uma API reserva, e a venda não duplica |
| "Cliente do fiado atrasa e eu esqueço de cobrar" | A tela de **cobrança** lista os vencidos, mostra o total de hoje e deixa a mensagem pronta para copiar. O **extrato** do cliente (compras, fiado, recebimentos, estornos) sai para copiar e imprimir. Multa e juros calculados |
| "Tenho mais de um caixa e o dinheiro não bate" | **Vários caixas**, cada um com turno, sangria, suprimento e fechamento com 2ª via. O fiado recebido em dinheiro entra no caixa aberto escolhido |
| "Não sei se estou lucrando" | Resultado do mês (DRE), fluxo de caixa com projeção, margens, curva ABC e alerta de margem baixa |
| "Quem mexeu nisso?" | Auditoria com cadeia de hash, conferida na tela |

### Estado e limites (sem rodeio)

| O quê | Estado hoje |
|---|---|
| Estoque, compras, contas a pagar, PDV, fiado, relatórios, auditoria | **Pronto e testado** |
| Servidor e programas no **Linux** | **Pronto** (é o servidor recomendado) |
| **Windows 10 e 11** (gestão, PDV e instalador) | **Em teste** (2.5.0-rc.1): falta passar o [roteiro de teste no Windows](docs/ROTEIRO_DE_TESTE_WINDOWS.md) |
| Cobrança do fiado, extrato do cliente, inventário e vários caixas | **Prontos no código**, ainda sem versão publicada (veja o [CHANGELOG](CHANGELOG.md)) |
| **NFC-e (nota do consumidor)** | **Preparada, mas não emite.** Já existem a fila de notas por venda, a numeração, o CPF na nota, a prévia do que falta no cadastro e a tela. Falta a transmissão para a SEFAZ (XML, assinatura com certificado A1, envio). Detalhes em [docs/NFCE_PREPARACAO.md](docs/NFCE_PREPARACAO.md) |
| API reserva e contingência | Só no **Linux**, e precisa de um segundo computador |
| Caixa **sem nenhuma API** no ar (modo offline) | **Planejado**; hoje o caixa para se nem a principal nem a reserva responderem |
| Instalador do Windows | Sem assinatura de código: o Windows mostra o aviso do SmartScreen na primeira vez |

> **Leia o [Aviso de responsabilidade e suporte](#aviso-de-responsabilidade-e-suporte)** antes de instalar por conta própria.

**Para quem serve hoje:** quem quer controlar estoque, compras, fiado e caixa e **já tem outro emissor de nota fiscal**
ou não é obrigado a emitir (confirme com o seu contador). Se a sua loja precisa emitir NFC-e pelo próprio caixa,
**ainda não use o GerentAll como único sistema de caixa**.

### Quer testar na sua loja?

Procuro de 1 a 3 comércios-piloto (mercadinho, loja de bairro, distribuidora pequena). Eu acompanho a instalação; você
usa por duas semanas, de preferência ao lado do sistema que já tem, e me conta o que atrapalhou. Para participar, abra
uma [Issue](https://github.com/Vinicius-RVillela/GerentAll/issues) com o título **"Piloto: <seu ramo>"**, dizendo o
tamanho da loja e o sistema operacional do computador do caixa. Não coloque dados pessoais nem da sua clientela na Issue.

## Telas

| | |
|---|---|
| ![Resultado do mês (DRE)](docs/imagens/resultado.png) | ![Fluxo de caixa com projeção](docs/imagens/fluxo-de-caixa.png) |
| **Resultado do mês:** da receita bruta ao resultado, com taxas de cartão e despesas | **Fluxo de caixa:** realizado e projeção, com aviso do primeiro dia no vermelho |
| ![Auditoria](docs/imagens/auditoria.png) | ![Terminais do PDV](docs/imagens/terminais.png) |
| **Auditoria:** quem fez o quê e quando, com a cadeia de hash conferida | **Terminais:** cada computador de caixa é registrado e pode ser revogado |

## Para quem avalia o trabalho (engenharia)

Se você é empresa, mentor ou recrutador, estes são os pontos de engenharia que dá para
conferir no código:

| Tema | O que foi feito | Onde ver |
|---|---|---|
| **Consistência de dados** | O saldo do estoque é a soma das movimentações. Gatilhos do MariaDB travam a linha e impedem saldo negativo, mesmo com duas vendas ao mesmo tempo | [Decisões técnicas](#decisões-técnicas), `database/mariadb/01_estrutura.sql` |
| **Disponibilidade** | Se a API principal cai, o caixa troca sozinho para a reserva. Uma chave de idempotência por venda impede duplicar quando a resposta se perde (12 envios simultâneos da mesma chave deram 1 venda) | [API reserva](docs/API_RESERVA.md) |
| **Contingência com banco próprio** | A reserva vende com numeração separada (a partir de 900.000). Na volta, um conferidor importa venda por venda e abre pendência para o que não bate, sem sobrescrever nada | [API reserva](docs/API_RESERVA.md), teste de aceite com duas APIs e dois bancos |
| **Auditoria** | Cada registro guarda o hash do anterior. A tela confere a cadeia e aponta a primeira linha adulterada | [Plano da 2.0, fase 5](docs/PLANO_VERSAO_2.md) |
| **Segurança** | JWT, perfis (Admin, Gerente, Operador), terminal de caixa registrado por código de uso único, token no chaveiro do sistema, atualização com manifesto assinado | [Defesa em camadas](docs/ESTUDO_DE_CASO.md) |
| **Entrega** | Instalador para Linux (Mint, Ubuntu, Debian, Fedora, openSUSE, Arch), atualização pelo botão com volta automática, Release assinada pelo GitHub Actions | [Instalação e atualização](#instalação-e-atualização) |
| **Arquitetura** | Domain, Application, Infrastructure e Api separados; regras de negócio sem dependência de banco nem de framework | [Arquitetura](#arquitetura) |
| **Concorrência medida** | A numeração da NFC-e foi testada com 8 emissões simultâneas no MariaDB de verdade: números de 1 a 8, sem repetir. O teste achou um deadlock que os testes em memória não pegavam, e ele foi corrigido | [NFC-e](docs/NFCE_PREPARACAO.md), `NfceRepositorio.cs` |
| **Testes** | Mais de 1.150 testes automatizados (cerca de 900 em C# e 274 em Flutter), CI no GitHub Actions e testes de aceite com bancos de verdade | [Testes](#testes) |

Em números: cerca de 23 mil linhas de C# (mais 14 mil de testes), 38 mil de Dart, 46 tabelas e 45 gatilhos no banco.

## Para quem é

Comércios e pequenos negócios que hoje controlam estoque e caixa em planilha ou em
sistemas caros: mercadinho, loja de bairro, distribuidora pequena, oficina, salão. O
**ramo do negócio** e os **módulos** ligam e desligam o que cada um precisa. O
[estudo de caso](docs/ESTUDO_DE_CASO.md) explica as dores, as regras de negócio, a
arquitetura e as decisões do projeto.

**Sobre o nome:** o produto se chama **GerentAll**. Parte do código ainda usa
**Mercadinho** nos nomes internos, porque o mercadinho foi o negócio de referência.

## Experimente

- **Baixar e instalar (Linux):** pegue o `gerentall-<versão>-linux-x64.zip` na página de
  [Releases](https://github.com/Vinicius-RVillela/GerentAll/releases), descompacte e
  rode `./instalar.sh`. Veja [Instalação e atualização](#instalação-e-atualização).
- **Rodar pelo código:** `docker compose up --build` sobe a API e o banco (o
  `02_dados_exemplo.sql` traz dados fictícios para carregar). Veja [Como rodar](#como-rodar).
- **Ler primeiro:** [CHANGELOG](CHANGELOG.md), [plano da 2.0](docs/PLANO_VERSAO_2.md),
  [manual do PDV](docs/MANUAL_DO_PDV.md) e [guia da API reserva](docs/API_RESERVA.md).

**Situação:** a 2.0 é a versão publicada; a 1.0 continua na
[Release v1.0.0](https://github.com/Vinicius-RVillela/GerentAll/releases/tag/v1.0.0).
A 2.5 (Windows e fiado) está em teste, e a próxima versão já tem cobrança do fiado, extrato,
inventário, vários caixas e a base da NFC-e. **Ainda não emite NFC-e** (veja
[Estado e limites](#estado-e-limites-sem-rodeio) e o [Roadmap](#roadmap)).

## Sumário

- [Para o dono do comércio](#para-o-dono-do-comércio)
- [Estado e limites](#estado-e-limites-sem-rodeio)
- [Telas](#telas)
- [Para quem avalia o trabalho](#para-quem-avalia-o-trabalho-engenharia)
- [Para quem é](#para-quem-é)
- [Experimente](#experimente)
- [Novidades da próxima versão](#novidades-da-próxima-versão-em-desenvolvimento)
- [Novidades da 2.0](#novidades-da-20)
- [Módulos](#módulos)
- [Decisões técnicas](#decisões-técnicas)
- [Arquitetura](#arquitetura)
- [Como rodar](#como-rodar)
- [Login e usuários](#login-e-usuários)
- [Regras de negócio em detalhe](#regras-de-negócio-em-detalhe)
- [Celular coletor na rede da loja](#celular-coletor-na-rede-da-loja)
- [Backup e restauração](#backup-e-restauração)
- [Instalação e atualização](#instalação-e-atualização)
- [Privacidade (LGPD)](#privacidade-lgpd)
- [Testes](#testes)
- [Roadmap](#roadmap)
- [Estrutura](#estrutura)
- [Desenvolvimento com IA](#desenvolvimento-com-ia)
- [Autor](#autor)
- [Aviso de responsabilidade e suporte](#aviso-de-responsabilidade-e-suporte)
- [Licença](#licença)

## Novidades da próxima versão (em desenvolvimento)

- **Cobrança do fiado:** tela dos vencidos, com o total de hoje e a mensagem pronta para copiar.
- **Extrato do cliente:** compras, fiado, recebimentos e estornos com o saldo devedor correndo, para copiar e imprimir.
- **Inventário:** abre a contagem, conta produto por produto, confere as diferenças e aplica como ajustes de estoque.
- **Vários caixas:** criar, renomear e desativar caixas; cada computador nasce no caixa escolhido, e o fiado recebido
  em dinheiro entra no caixa aberto escolhido.
- **Base da NFC-e (sem SEFAZ):** módulo desligado de fábrica, fila de notas por venda, CPF na nota opcional, numeração
  por série, prévia do que falta e tela de gestão. **Nenhuma nota é emitida** e o cupom continua sem valor fiscal.
  [Como está e o que falta](docs/NFCE_PREPARACAO.md).
- **Importar planilha (CSV):** produtos (com o estoque de abertura) e clientes, com conferência antes de gravar, erro
  por linha e sem duplicar o que já existe. Lê o CSV do Excel em português (`;` e vírgula nos centavos).
  [Como funciona e o que não faz](docs/IMPORTAR_PLANILHA.md). Vindo de outro sistema ou banco (Firebird, SQL Server,
  MySQL/MariaDB, PostgreSQL, SQLite, Access, DBF, Excel): [como exportar os dados, passo a passo](docs/EXPORTAR_DADOS_PARA_O_GERENTALL.md).

## Novidades da 2.5

- **Windows 10 e 11:** gestão, PDV e um instalador (`INSTALAR.bat`) que monta o
  MariaDB, o banco e a API como serviço do Windows. Atualiza no lugar, com
  backup do banco e volta para a versão anterior se a nova não subir.
- **Fiado e contas a receber:** limite e prazo por cliente, "Fiado" no
  pagamento do caixa, recebimento parcial com multa (até 2%) e juros (até 1% ao
  mês), estorno pelo gerente e suspensão de quem atrasa.

> **Servidor Linux:** o servidor e a API do GerentAll foram pensados para um
> servidor Linux. No Windows eles funcionam, mas a API reserva, a contingência e
> a réplica do banco são só para Linux.

## Novidades da 2.0

- **GerentAll PDV:** programa só do caixa, registrado por um código de 6 números
  e com o registro guardado no chaveiro do sistema. [Manual do PDV](docs/MANUAL_DO_PDV.md).
- **API reserva:** se a principal cai, o caixa troca sozinho e a venda não
  duplica (chave de idempotência). Com **banco próprio**, a reserva cobre a
  queda do servidor inteiro e a volta é conferida venda por venda.
  [Guia da reserva](docs/API_RESERVA.md).
- **Para qualquer negócio:** ramo, módulos que ligam e desligam, unidades
  configuráveis e cadastro de produto ou serviço.
- **Resultado (DRE), fluxo de caixa, relatório por operador e fechamentos** com
  2ª via, mais **auditoria** com cadeia de hash.

Quem atualiza da 1.0 vê o sistema como antes. Veja o [CHANGELOG](CHANGELOG.md).

## Módulos

| Módulo | O que faz |
|---|---|
| Cadastros | Fornecedores (CNPJ pela BrasilAPI), categorias e produtos com EAN, unidades e histórico de alterações |
| Clientes | Cadastro com código para o caixa, desconto, bloqueio financeiro e CPF opcional |
| PDV | Programa GerentAll PDV: leitor de código de barras, pagamento misto, teclas F1 a F12, API reserva e contingência |
| Empresa e módulos | Ramo do negócio, módulos que ligam e desligam, unidades e produto ou serviço |
| Resultado e caixa | DRE gerencial, fluxo de caixa com projeção, relatório por operador e fechamentos com 2ª via |
| Auditoria | Registro de quem fez o quê, com cadeia de hash conferida na tela |
| Devolução de cliente | Pelo número do cupom, com a forma de ressarcimento e o histórico |
| Estoque | Livro-razão: o saldo é a soma das movimentações, com lote, validade e alertas |
| NF-e por XML | Assinatura conferida, itens ligados aos produtos e conferência do recebimento |
| Painel e relatórios | Vendas, curva ABC, margens, projeção de compras, perdas e preço por fornecedor |
| Compras e financeiro | Pedidos de compra conferidos contra a nota, contas a pagar e devolução ao fornecedor do que veio errado ou faltou |
| Dados fiscais | NCM, CEST, ICMS e PIS/Cofins por produto, para a NFC-e |
| NFC-e (preparação) | Módulo desligado de fábrica: fila de notas por venda, CPF na nota, numeração, prévia e painel. **Não transmite** para a SEFAZ |
| Cobrança e extrato do fiado | Vencidos do dia com mensagem pronta e extrato do cliente para imprimir |
| Inventário e vários caixas | Contagem do estoque que vira ajuste, e mais de um caixa com turno próprio |
| Banco de dados | Backup automático, verificação e restauração com volta automática |
| Usuários e perfis | Login com JWT, perfis Admin, Gerente e Operador, troca de senha por e-mail |
| Celular coletor | Conferência de nota e inventário pela câmera, por https na rede da loja |
| Instalação e atualização | Instalador Linux e atualização pelo botão, com pacote assinado e volta automática |
| Aparência | Tema, cor, fonte e tamanho da letra escolhidos por usuário |

Cada módulo está explicado em [Regras de negócio em detalhe](#regras-de-negócio-em-detalhe)
e nas seções seguintes.

## Decisões técnicas

- **O saldo do estoque não é um campo editável.** Ele é a soma das
  movimentações, e cada uma registra quem fez, quando e por quê. O banco
  repete as regras num trigger (`tg_mov_valida`) que trava a linha do produto:
  duas vendas ao mesmo tempo não leem o mesmo saldo antigo, e nenhuma saída
  deixa o estoque negativo.
- **As regras de negócio ficam no `Domain`,** sem depender de banco nem de
  framework. A API só traduz HTTP para os casos de uso da `Application`.
- **A NF-e é conferida sem internet:** a assinatura XML, o CNPJ do certificado
  e a validade na data da nota. XML alterado não entra.
- **O celular fala com o computador por https com o certificado fixado.** O QR
  code leva a impressão digital do certificado, então ninguém no mesmo Wi-Fi
  consegue se passar pela API, sem depender de uma autoridade certificadora.
- **A atualização é assinada e volta sozinha se falhar.** O build roda num job
  sem a chave; outro job assina. O programa confere a assinatura e o SHA-256
  de cada pacote, faz backup do banco antes e restaura tudo se a API nova não
  responder em 60 segundos.
- **A conta da API no banco tem o mínimo de permissão** (sem apagar tabelas),
  e trocar a senha ou o perfil derruba na hora os logins abertos.
- **Os dados pessoais estão mapeados** na seção [Privacidade (LGPD)](#privacidade-lgpd),
  com o motivo e o prazo de cada um.

## Arquitetura

```
App Flutter desktop  ──HTTP (localhost)──┐
                                         ├─▶  GerentAll.Api (ASP.NET Core)
App Flutter celular  ──HTTPS (Wi-Fi)─────┘              │
                                              Application (casos de uso)
                                                        │
                                            Domain (regras, sem dependências)
                                                        │
                                       Infrastructure (EF Core) ──▶ MariaDB
```

| Camada | Tecnologia |
|---|---|
| API | ASP.NET Core (.NET 10), OpenAPI/Swagger |
| Banco | MariaDB 11.4 LTS + Entity Framework Core (MySql.EntityFrameworkCore) |
| App | Flutter 3.47 (Dart), Material 3; `http`, `mobile_scanner` (câmera), `qr_flutter`, `file_selector`, `shared_preferences` |
| Testes | xUnit, WebApplicationFactory; `flutter test` no app |
| Infra | Docker Compose, GitHub Actions (CI e Release assinada) |

### Portas

| Como a API roda | Endereço |
|---|---|
| `dotnet run` (desenvolvimento) | `http://localhost:5272` |
| Instalada (`scripts/instalar-linux.sh`) | `http://localhost:5280` |
| Rede da loja, para o celular | `https://<IP do computador>:5281` |
| Docker Compose | `http://localhost:8080` |

## Como rodar

### Com Docker (API + banco)

```bash
cp .env.example .env      # ajuste a senha
docker compose up --build
```

Na primeira vez, o MariaDB cria o banco `gerentall` sozinho, rodando
`database/mariadb/01_estrutura.sql`. Ele só aceita conexões deste computador,
na porta `127.0.0.1:3307` (a 3307 evita conflito com um MariaDB já instalado).

- Saúde da API: http://localhost:8080/health/live
- Conexão com o banco: http://localhost:8080/health/ready
- Swagger: http://localhost:8080/swagger (só com `ASPNETCORE_ENVIRONMENT=Development` no `.env`)

A API também só aceita conexões deste computador (`127.0.0.1:8080`). Ela serve
só HTTP, então a senha do login viajaria aberta pela rede. Coloque HTTPS na frente
(um proxy com certificado) antes de abrir a porta. O `JWT_CHAVE` de exemplo é curto
de propósito: a API não sobe até você trocar por uma chave de verdade.

### Sem Docker (desenvolvimento)

Requer .NET SDK 10 e um MariaDB 10.11+ (ou o do Docker: `docker compose up -d db`).

**1. Crie o banco** com os scripts de [`database/mariadb`](database/mariadb/README.md):

```bash
mysql -h 127.0.0.1 -u root -p < database/mariadb/01_estrutura.sql
mysql -h 127.0.0.1 -u root -p < database/mariadb/02_dados_exemplo.sql   # opcional
```

O `01_estrutura.sql` **apaga e recria** o banco, e já traz todas as mudanças.
**Banco que já existia?** Não rode o `01_estrutura.sql`: rode só as atualizações
que ele ainda não tem, nesta ordem (elas podem rodar mais de uma vez). Sem elas, a API
não lê fornecedores e produtos. A instalação faz isso sozinha ao atualizar.

```bash
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28_fornecedor_fiscal.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28b_codigos_e_fornecedor_do_produto.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28c_unidades_perda_e_despesas.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28d_notas_de_entrada.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28e_lotes_do_item_da_nota.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-01_venda_lancada_no_estoque.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-04_log_acesso_sem_login_inexistente.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-05_contas_a_pagar_e_devolucoes.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-05b_pedidos_de_compra.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-09_clientes_e_devolucoes.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-11_dados_fiscais.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-12_pdv.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-13_sangria_caixa.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-16_suprimento_e_desconto_no_item.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-16b_desconto_na_venda.sql
mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-12-17_codigo_do_operador.sql
```

**2. Crie um usuário só para a API**, que lê e grava dados mas não pode apagar
tabelas nem mexer em outros bancos. Rode no DBeaver (como root), trocando `SUA_SENHA`:

```sql
CREATE USER 'gerentall_app'@'localhost' IDENTIFIED BY 'SUA_SENHA';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE ON gerentall.* TO 'gerentall_app'@'localhost';
```

**3. Guarde a conexão no user-secrets.** Ela **não fica no repositório**: o
[user-secrets](https://learn.microsoft.com/aspnet/core/security/app-secrets)
do .NET guarda fora da pasta do projeto. Use a mesma senha do passo 2
(com o MariaDB do Docker, use `Port=3307` e a senha do `.env`):

```bash
dotnet user-secrets set "ConnectionStrings:Default" "Server=localhost;Port=3306;Database=gerentall;Uid=gerentall_app;Pwd=SUA_SENHA" --project src/GerentAll.Api
```

**4. Configure o login** (chave do JWT e primeiro administrador), como em
[Login e usuários](#login-e-usuários). Depois, rode a API:

```bash
dotnet run --project src/GerentAll.Api
```

### App desktop (Flutter)

Requer o Flutter SDK com o desktop Linux ou Windows habilitado. Com a API
rodando, em outro terminal:

```bash
cd frontend/gerentall_app
flutter run -d linux        # no Windows: -d windows
```

No celular Android (com depuração USB ligada), use `flutter run` com o aparelho
conectado. Ele abre só as telas do coletor. Para conectar, veja
[Celular coletor na rede da loja](#celular-coletor-na-rede-da-loja).

O app procura a API em `http://localhost:5272`. Para usar outro endereço,
passe `--dart-define=API_URL=http://endereco:porta`.

Para gerar o executável (release), desligue a otimização da fonte de ícones:

```bash
flutter build linux --no-tree-shake-icons     # no Windows: flutter build windows ...
```

No Flutter 3.47.9, essa otimização troca os desenhos de alguns ícones (a lua
do modo escuro vira uma cruz, os ícones do botão Vidro/Comum somem). No
`flutter run` não acontece, porque ele não otimiza.

## Login e usuários

Todas as rotas da API exigem login, menos `/api/autenticacao/*` e os health checks.
O login devolve um token JWT, que o app manda no cabeçalho `Authorization`.

A API precisa de uma chave para assinar os tokens (32 caracteres ou mais):

```bash
dotnet user-secrets set "Jwt:Chave" "$(openssl rand -base64 48)" --project src/GerentAll.Api
```

Em desenvolvimento, o primeiro administrador é criado quando a API sobe, a partir
do user-secrets. Se ele já existir, nada muda (a senha trocada pelo app continua valendo):

```bash
dotnet user-secrets set "AdminInicial:Nome" "SeuNome" --project src/GerentAll.Api
dotnet user-secrets set "AdminInicial:Email" "voce@exemplo.com" --project src/GerentAll.Api
dotnet user-secrets set "AdminInicial:Senha" "uma-senha-forte" --project src/GerentAll.Api
```

O login aceita o e-mail ou o nome (o nome só funciona se for único).
Cinco senhas erradas bloqueiam a conta por 15 minutos, e cada tentativa
fica registrada na tabela `log_acesso` por 180 dias (`Seguranca:DiasDoRegistroDeAcesso`).
Se o login digitado não é de ninguém (por exemplo, a senha digitada no campo
errado), o registro guarda só `(login não cadastrado)`, o IP e a hora.

Cada requisição confere o carimbo de segurança do token: trocar a senha ou o
perfil, ou desativar o usuário, derruba na hora os logins abertos.

### Perfis

O Operador só usa o PDV: entra pelo botão **PDV** da tela de login, com um
código de até 4 números (0001, 0002...), sem e-mail nem senha. O Admin cria o
Operador na tela de Usuários só com o nome, e o código sai na sequência. O
Operador não entra no gerenciamento, e a API recusa (403) qualquer rota fora do
caixa para ele. Cadastros, notas, entrada, venda, avaria e ajuste de estoque
são do Gerente (e do Admin). Os dados da loja e a atualização do sistema, só do Admin.

### Esqueci minha senha

O app pede um código de 6 dígitos, que vai para o e-mail cadastrado. Ele vale
15 minutos e só pode ser usado uma vez. Por hora, cada usuário recebe no máximo
3 códigos e tem 5 tentativas no total: pedir um código novo não dá mais chances
de chutar. O envio vai para uma fila em segundo plano, com até 3 tentativas.

Em desenvolvimento, sem SMTP, o e-mail é salvo em `~/.local/share/GerentAll/emails/`
(um `.txt` e um `.html` para ver como ele chega). A pasta só abre para o usuário
que roda a API, e os e-mails com mais de 7 dias são apagados. Fora do desenvolvimento,
a API não sobe sem e-mail configurado, a não ser com `Email:Provedor = Arquivo`.

### E-mail em produção (Brevo)

Crie a conta em brevo.com, verifique o domínio (SPF e DKIM) ou ao menos o
endereço remetente, gere uma chave SMTP em *SMTP & API* e configure no servidor
(variáveis de ambiente, nunca no repositório):

```bash
Email__Host=smtp-relay.brevo.com
Email__Porta=587
Email__Usuario=<login SMTP da Brevo>
Email__Senha=<chave SMTP da Brevo>
Email__Remetente=nao-responda@seu-dominio.com.br
```

Trocar de provedor (Amazon SES, Gmail...) é só trocar esses valores.

## Regras de negócio em detalhe

Clique em cada assunto para abrir.

<details>
<summary><b>Cadastros e clientes</b></summary>

- **Fornecedores:** consulta de CNPJ na BrasilAPI, dados fiscais, empresa, MEI
  ou pessoa física.
- **Categorias e produtos:** código sequencial, EAN, unidades UN/KG/L/CX/FD,
  fornecedor principal e histórico de alterações.
- **Clientes:** nome, CPF opcional, endereço completo, bloqueio por motivo
  financeiro e desconto (10, 15, 20% ou personalizado). Cada cliente ganha um
  código de 4 letras e números, sorteado no cadastro, para o caixa achá-lo.
  O caixa acha o cliente pelo código ou pelo CPF.

</details>

<details>
<summary><b>PDV (frente de caixa), 1ª versão</b></summary>

Fica na tela de login (botão PDV, com o código do Operador). Abre o caixa com o troco inicial e pergunta se o cliente tem código (Enter
digita o código, Esc busca pelo CPF); o desconto do cliente entra sozinho.
Lista com código de barras, quantidade, preço e total de cada item, volumes,
subtotal, desconto e total a pagar.

- Leitor de código de barras, `3*código` para multiplicar e peso para KG.
- Pagamento misto (dinheiro, Pix, débito, crédito, vale) com troco.
- O estoque sai do lote que vence primeiro.
- Teclas F1 a F12 (F1 mostra todas). A seta mostra o relatório de vendas do
  turno, salva em planilha e volta ao programa; F12 fecha o caixa com a
  contagem da gaveta.
- Em todo o caixa, Enter confirma e Esc volta.
- F7: desconto no item (em R$ ou %), com o login e a senha de um Gerente ou
  do Admin; o banco guarda quem autorizou.
- Ctrl+S sangria (tirar dinheiro da gaveta) e Ctrl+U suprimento (reforço de
  troco), com valor e motivo; entram no dinheiro esperado ao fechar o caixa.
- Ctrl+O põe a venda em espera para atender outro cliente; com o caixa livre,
  Ctrl+O retoma.
- Ctrl+D: desconto na venda toda (em R$ ou %), também com a senha do gerente.
- Ctrl+L: conferência para o cliente, com nome, quantidade e valor de tudo
  que já passou, em letra grande; o leitor continua passando produtos.
- Ctrl+R reimprime o cupom de qualquer venda pelo número (já vem o da última;
  comprovante não fiscal, na impressora padrão do computador).
- A NFC-e ainda não é emitida.

**Leitor de código de barras no caixa**

- **Pistola USB (ou sem fio com receptor USB):** é só conectar. Ela funciona
  como um teclado, sem driver nem configuração no programa. Deixe a pistola
  mandando **Enter** no fim da leitura (o padrão da maioria); **Tab** também
  serve. No PDV o código cai sempre no campo do caixa, mesmo que o foco tenha
  saído dele, e as leituras rápidas entram em fila, na ordem. Se a pistola ler
  com a janela de pagamento, quantidade ou troco aberta, o caixa recusa ("Isso é
  um código de barras, não um valor"): um código nunca vira valor recebido.
- **Celular como pistola (para testar sem pistola):** no app do celular, aba
  **Caixa**, toque em **Ler pela câmera** (ou digite o código). O celular manda
  o código para a API, e o PDV aberto no computador recebe e lança o produto,
  como se fosse a pistola. O celular mostra o produto e o preço, ou o erro
  (produto que não existe, caixa fechado). Precisa do celular
  [conectado à loja](#celular-coletor-na-rede-da-loja) e do caixa aberto no
  computador. As leituras ficam só na memória da API e valem 30 segundos: um
  código esquecido não entra numa venda depois.

</details>

<details>
<summary><b>Devolução de cliente</b></summary>

Pelo número do cupom, devolve de uma vez os produtos da venda ao estoque (no
lote de onde saíram), com o valor pago, a forma de ressarcimento (dinheiro,
Pix, troca ou crédito) e o histórico por período, na aba Clientes. O que volta
em dinheiro sai da gaveta de um caixa aberto e já entra no fechamento dele.

</details>

<details>
<summary><b>Estoque como livro-razão</b></summary>

O saldo não é editável: ele é a soma das movimentações (entrada, venda, avaria
e ajuste). Cada uma registra quem fez, quando e por quê. Há saldo por lote e
validade e alertas de estoque mínimo e de vencimento (os dias de aviso ficam
nos dados da loja).

</details>

<details>
<summary><b>NF-e por XML e assinatura digital</b></summary>

A importação mostra uma prévia com a assinatura digital conferida, os itens
ligados aos produtos e um alerta quando a margem cai pelo novo custo. A nota
fica "a chegar" até alguém conferir o recebimento, caixa por caixa; aí entra no
estoque, com lote e validade. A mesma nota não entra duas vezes.

**Assinatura digital:** ao importar o XML, a API confere a assinatura do
fornecedor, sem internet. O XML não pode ter sido alterado, o certificado tem
que ser do CNPJ do emitente e valer na data da nota. XML alterado, de outro
CNPJ ou com certificado vencido não entra.

Para conferir também se o certificado é mesmo da **ICP-Brasil**, coloque os
certificados das ACs (raízes e intermediárias) na pasta
`src/GerentAll.Api/certificados-icp-brasil/` (ou aponte outra em
`Nfe:CertificadosIcpBrasil`). O pacote oficial é o `ACcompactado.zip` do ITI:
<https://acraiz.icpbrasil.gov.br/credenciadas/CertificadosAC-ICP-Brasil/ACcompactado.zip>.
Descompacte na pasta e reinicie a API. Sem eles, a prévia avisa que a cadeia
não foi conferida. A pasta fica fora do Git.

A consulta na SEFAZ (situação da nota, download automático e manifestação)
precisa do certificado digital A1 da loja e não está feita.

</details>

<details>
<summary><b>Painel e relatórios</b></summary>

Vendas de hoje e dos últimos 30 dias, mais vendidos, curva ABC, margens,
compras do mês (projeção por média móvel ponderada), validade e perdas (com
sugestão de promoção) e preço por fornecedor. Cada aba exporta CSV para o Excel.

</details>

<details>
<summary><b>Contas a pagar e devolução ao fornecedor</b></summary>

**Contas a pagar** (menu Gestão, só Admin e Gerente):

- **Da nota:** a importação do XML cria uma conta para cada duplicata
  (`<cobr><dup>`), com o vencimento e o valor da nota. Nota sem duplicata vira
  uma conta só, do valor total, vencendo na data da emissão.
- **Forma de pagamento:** vem do `<pag><detPag><tPag>` da nota (boleto, PIX,
  dinheiro...) e pode ser trocada.
- **Código para pagar:** a conta guarda a linha digitável do boleto ou o PIX
  copia e cola, com botão para copiar.
- **À mão:** aluguel, luz e o resto você lança na tela. A conta lançada à mão
  pode ser ligada a uma nota já importada do mesmo fornecedor (frete, boleto
  separado) ou a um pedido de compra.
- **Pagamentos:** podem ser parciais. Cada um registra a data, a forma usada e
  os juros ou multa, à parte do que abate a dívida. Um pagamento lançado
  errado pode ser desfeito.
- **Painel:** o Início mostra quanto vence em 7 dias e quantas contas estão
  vencidas.

**Devolução ao fornecedor:** ao dar entrada numa nota (Notas de entrada →
"Dar entrada"), confira o que chegou.

- **Só entra o que chegou:** só o que foi contado entra no estoque.
- **O que faltou:** o que faltou dos itens ligados a produtos vira uma
  **devolução ao fornecedor**, pelo custo do item na nota (com impostos e
  frete).
- **Abatimento:** a devolução já abate a conta da nota que vence primeiro. Se
  as contas já estavam pagas, o valor fica como crédito com o fornecedor.
- **Emissão da NF-e de devolução:** o sistema não a emite na SEFAZ (precisa do
  certificado A1). A tela de Devoluções gera o documento para imprimir ou
  mandar ao contador, com a chave da nota de compra para referenciar. Depois
  que a nota for emitida, registre o número dela.
- **Cancelar:** cancelar uma devolução ainda não emitida tira o abatimento das
  contas.

Pela API, `POST /api/notas/{id}/receber` aceita
`{"itens":[{"numeroItem":1,"quantidadeNaLoja":10}],"motivoDaDevolucao":"..."}`.
A quantidade vai na unidade da loja, e item fora da lista chegou inteiro. Sem
corpo, recebe tudo, como antes.

</details>

<details>
<summary><b>Pedidos de compra</b></summary>

Menu Gestão, só Admin e Gerente.

- **Tabela do fornecedor:** o pedido só tem produtos da tabela do fornecedor.
  Entram os que já vieram nas notas dele, na unidade (CX, FD...) e com o preço
  da última compra, e os que têm ele como fornecedor principal. O botão "Pedir
  o que está abaixo do mínimo" preenche o que falta para o estoque mínimo.
- **Aviso de preço:** o preço é só referência. A tela avisa para consultar o
  fornecedor, porque o preço de compra pode ter mudado.
- **Mandar ao fornecedor:** "Salvar documento" grava um HTML para imprimir ou
  anexar. "Copiar texto" copia o pedido para colar no WhatsApp ou no e-mail.
  Depois, marque o pedido como enviado.
- **Contas do pedido:** dá para lançar a conta do pedido antes de a nota
  chegar, como um boleto antecipado. Ao importar o XML, escolha o pedido na
  importação: o pedido fica recebido e as contas dele passam para a nota. As
  duplicatas do XML não viram conta de novo. Se o valor for diferente do total
  da nota, a importação avisa.
- **Sem conta pendente:** o pedido com conta ainda sem nota não é cancelado.
  O rascunho pode ser excluído. O que já foi enviado é cancelado, não apagado.

</details>

<details>
<summary><b>Dados fiscais para a NFC-e</b></summary>

NCM, CEST, origem e tributação de ICMS e PIS/Cofins em cada produto,
preenchidos sozinhos pela nota de compra quando o produto ainda não tem NCM.
O programa mostra o CFOP e o CSOSN (ou CST) pelo regime da loja e avisa o que
falta. A loja guarda a inscrição estadual, o endereço, o ambiente, a série e o
CSC da NFC-e (a API nunca devolve o CSC).

</details>

<details>
<summary><b>Aparência por usuário</b></summary>

Tema claro (o padrão), escuro ou todo branco, cor principal, fonte, tamanho da
letra e modo vidro. Cada usuário escolhe o seu, e fica salvo no computador. O
vidro vem desligado para não pesar em máquina simples.

</details>

## Celular coletor na rede da loja

O celular (conferir nota e inventário pela câmera) fala com a API do computador
pelo Wi-Fi da loja, **sempre por https**. O instalador já liga isso
(`RedeDaLoja__Ativa='true'` no `api.env`; `--sem-celular` desliga):

- A API continua em `http://localhost:5280` para o programa do computador e passa
  a atender também em `https://<IP do computador>:5281` (`--porta-celular` troca).
- Na primeira vez, ela cria um certificado próprio em
  `~/.local/share/gerentall/rede-da-loja/rede-da-loja.pfx` (permissão 600; nunca vai para o Git).
- No computador, um Gerente ou Admin abre **Configurações → Conectar celular**:
  aparece um QR code com os endereços e a impressão digital (SHA-256) do certificado.
- No celular, na tela de login, **Conectar à loja (ler QR code)**. O app procura a
  API em cada endereço e só aceita aquele certificado. Alguém no mesmo Wi-Fi não
  consegue se passar pela API nem ler a senha. O QR code não tem segredo nenhum.
- Se o IP do computador mudar, ou o certificado for refeito (ele vale 5 anos, e é
  refeito 30 dias antes de vencer), leia o QR code de novo.

Se o firewall estiver ligado, libere a porta (`sudo ufw allow 5281/tcp`). Para
testar sem instalar, rode a API com `RedeDaLoja__Ativa=true` (o certificado fica em
`~/.local/share/GerentAll/rede-da-loja/`; `RedeDaLoja__Pasta` troca o lugar).

## Backup e restauração

Em **Configurações → Backup e restauração** (só o Admin), sem SQL livre:

- **Backup automático:** um por dia às 23h (`Backup:Hora`). Se o computador estava
  desligado nessa hora, sai assim que a API voltar. Ficam os 14 últimos
  (`Backup:GuardarAutomaticos`); dos feitos pelo botão, os 10 últimos (`Backup:GuardarManuais`).
- **Fazer backup agora** e **Salvar cópia** (baixa o arquivo para um pendrive ou nuvem:
  um backup no mesmo disco não salva a loja de um HD queimado).
- **Verificar:** `CHECK TABLE` em todas as tabelas, idade do último backup, SHA-256 e
  conteúdo completo de cada arquivo, e espaço livre no disco.
- **Restaurar** (só no GerentAll instalado, no computador da API): o programa fecha e o
  `restaurador.sh` (vai junto com a API) para a API, faz um backup do banco como está
  agora (`antes-de-restaurar`, ficam os 3 últimos), restaura e sobe a API. Se a
  restauração falhar ou a API não responder em 60 s, o banco volta para esse backup de
  agora. O que aconteceu fica em `~/.local/share/gerentall/restauracao/restaurador.log`.
  Backup feito antes da última atualização do sistema não pode ser restaurado (a
  estrutura do banco mudou).

Os backups ficam em `~/.local/share/gerentall/backups/` (`Backup:Pasta`), numa pasta
que só o usuário da API lê, como `.sql.gz` + um `.json` com data, SHA-256 e a versão do
banco. Eles têm todos os dados da loja, inclusive dados pessoais e hash de senhas.

O backup usa o `mariadb-dump` (ou `mysqldump`) desta máquina com o mesmo usuário das
atualizações, em `~/.config/gerentall/migracao.cnf` (`Backup:Credenciais`): a conta da
API não consegue copiar triggers e funções. Sem esse arquivo, ou no Docker (o container
da API não tem o cliente do MariaDB), a tela explica e o backup fica desligado; no
Docker, faça pelo container do banco:

```bash
docker compose exec -T db sh -c 'mariadb-dump -uroot -p"$MARIADB_ROOT_PASSWORD" --single-transaction --routines --triggers gerentall' | gzip > gerentall.sql.gz
```

## Instalação e atualização

### Instalar pelo zip (computador da empresa)

Na página [Releases](https://github.com/Vinicius-RVillela/GerentAll/releases),
baixe o `gerentall-<versão>-linux-x64.zip`, descompacte e, dentro da pasta:

```bash
./instalar.sh
```

O instalador:
- instala o que falta (MariaDB, GTK, ICU, o chaveiro do sistema; o .NET já vem no zip);
- cria o banco com senhas geradas na hora;
- liga o serviço `gerentall-api`, que sobe com o computador;
- põe o atalho no menu;
- no fim, mostra a senha do primeiro administrador.

O mesmo zip instala o **GerentAll PDV** (já vem com o `instalar.sh`; para um computador só de
caixa, `./instalar-pdv.sh`) e a **API reserva** com banco próprio
(`./instalar-reserva.sh usuario@principal`, num segundo computador). Veja o
[manual do PDV](docs/MANUAL_DO_PDV.md) e o [guia da reserva](docs/API_RESERVA.md).

Rodar o `instalar.sh` de um zip mais novo atualiza no lugar: os dados ficam e
o banco ganha um backup antes. Para desinstalar, use
`~/.local/share/gerentall/desinstalar.sh`; o banco só é apagado com
`--apagar-banco`.

Funciona do Linux Mint 21 / Ubuntu 22.04 em diante (e derivados), no Debian 12+,
no Fedora 40+, no openSUSE e no Arch, só em 64 bits (x86-64). No Mint 21 e no
Ubuntu 22.04, o MariaDB vem do repositório oficial do MariaDB (11.4 LTS),
porque o da distribuição é velho demais. Detalhes e regras: seção 11.1 do
[plano da 2.0](docs/PLANO_VERSAO_2.md#111-distribuição-para-linux-feita).

### Conferir o download

O hash do zip vai no `manifesto.json`, que é assinado com a chave do projeto.
Baixe da mesma Release o zip, o `manifesto.json` e o `manifesto.json.sig`, e
pegue a chave pública do repositório:

```bash
curl -fsSLO https://raw.githubusercontent.com/Vinicius-RVillela/GerentAll/main/src/GerentAll.Api/Atualizacao/chave-publica.pem
openssl dgst -sha256 -verify chave-publica.pem -signature manifesto.json.sig manifesto.json
python3 -c 'import json; z=json.load(open("manifesto.json"))["zip"]; print(z["sha256"]+"  "+z["arquivo"])' | sha256sum -c -
```

Os dois comandos de conferência precisam responder `Verified OK` e
`SUCESSO`/`OK`. Se algum falhar, não instale.

### Instalar a partir do código (desenvolvimento)

```bash
scripts/instalar-linux.sh
```

Empacota a versão atual, instala em `~/.local/share/gerentall`, cria o
serviço `gerentall-api` (porta 5280, sobe sozinho com o computador), o atalho
do programa no menu e a configuração em `~/.config/gerentall/api.env`
(copiada do user-secrets, com permissão 600). Supõe o MariaDB e o banco já
prontos.

Para montar os zips aqui: `scripts/empacotar.sh --zip`. O programa liga na
glibc de quem monta, então, para o zip servir do Mint 21 em diante, monte o
programa num Ubuntu 22.04 com `scripts/montar-programa.sh` e passe a pasta em
`--app-pronto`. Na publicação, o GitHub faz isso sozinho.

### Atualizar pelo botão

Em **Configurações → Procurar atualizações** (só o Admin), o programa procura a
versão nova no GitHub e, se você confirmar:

1. a API baixa os pacotes e confere a assinatura do manifesto e o SHA-256 de cada pacote;
2. o programa fecha e o `atualizador.sh` para a API, faz um backup do banco,
   roda os scripts novos do banco, troca a API e o programa (só o que mudou) e
   sobe tudo de novo;
3. se a API nova não responder em 60 s, a anterior volta sozinha, e o banco
   volta para o backup (ficam os 3 últimos em `atualizacao/banco-antes-*.sql`).

O que aconteceu fica em `~/.local/share/gerentall/atualizacao/atualizador.log`.
Para os scripts do banco, o atualizador usa um usuário próprio, gravado em
`~/.config/gerentall/migracao.cnf` (o instalador mostra como criar).

No **Windows** o mesmo botão baixa o zip, e o `atualizador.ps1` pede a permissão de administrador, confere a
assinatura de novo e roda o instalador da versão nova, que faz backup do banco e volta tudo se ela não subir. Exige os
caixas fechados.

No **PDV**, o botão fica no menu de configuração (Ctrl+G). O caixa baixa pelo servidor da loja, confere a assinatura com
a chave que está na própria pasta e troca de versão. O pacote precisa estar no manifesto assinado.

A primeira instalação da 2.5 é pelo zip: versões anteriores não têm esses atualizadores.

### Publicar uma versão

Aumente a `<Version>` da API e/ou a `version` do `pubspec.yaml`, faça o commit e
crie a tag:

```bash
git tag -a v1.1.0 -m "O que mudou nesta versão" && git push origin v1.1.0
```

O workflow `Versão` (no Ubuntu 22.04) empacota, monta o zip completo, assina e cria a Release. O build roda num job
sem a chave; outro job, que só usa `openssl` e `gh`, assina e publica. Ele precisa do segredo
`CHAVE_ATUALIZACAO` no GitHub (Settings → Secrets → Actions) com o conteúdo de
`~/.config/gerentall/chave-atualizacao.pem`. Essa chave nunca vai para o Git:
sem ela ninguém consegue publicar uma atualização que o programa aceite.

Como o .NET vai dentro do pacote, as correções de segurança dele só chegam
numa versão nova do GerentAll: a cada patch do .NET 10, publique uma versão
de correção (ex.: `v2.0.1`).


### Subir a API pela Área de Trabalho

O atalho "GerentAll - Subir API" da Área de Trabalho chama `scripts/subir-api.sh`,
que abre um terminal "GerentAll API" (Konsole no KDE, gnome-terminal no GNOME/Mint)
com um menu:

```
GerentAll API
-------------
Modo: código-fonte (/home/.../My_Gerent_App)
Endereço: http://localhost:5272
A API está desligada.

  1) Iniciar a API
  2) Desativar a API
  3) Ver se está rodando
  4) Ver o registro (log)
  0) Sair
```

Digite o número e aperte Enter. O menu funciona com qualquer versão:

- **Versão instalada** (existe o serviço `gerentall-api`): iniciar e desativar ligam
  e desligam o serviço, no endereço do `~/.config/gerentall/api.env` (padrão
  `http://localhost:5280`). Desativado, ele volta a ligar sozinho no próximo
  login.
- **Sem a versão instalada**: iniciar roda `dotnet run` pelo código-fonte
  (`http://localhost:5272`) num serviço temporário do usuário
  (`gerentall-api-dev`). A primeira vez compila e demora um pouco.

Nos dois modos a API continua no ar depois de fechar o menu (0 ou fechar a
janela); para desligar, abra o atalho de novo e escolha 2. Na opção 4, Ctrl+C
volta ao menu. "Ver se está rodando" diz também se a API está falando com o banco.

Sem menu, para usar num terminal ou em outro script:

```bash
scripts/subir-api.sh iniciar
```

(também `desativar` e `status`). Para criar ou refazer o atalho na Área de Trabalho:

```bash
scripts/subir-api.sh --instalar-atalho
```

Com `GERENTALL_RAIZ=/outra/pasta` na frente, o modo código-fonte roda a API daquela
pasta (o atalho guarda essa escolha).

## Privacidade (LGPD)

Dados pessoais que o GerentAll guarda e por quê:

| Dado | Onde | Para quê | Por quanto tempo |
|---|---|---|---|
| Nome, e-mail e hash da senha dos usuários (o Operador tem só nome e código do PDV) | `usuario` | login | enquanto o usuário existir |
| Login digitado (ou `PDV 0001`) e IP de cada tentativa | `log_acesso` | notar quem chuta senhas | 180 dias |
| CPF, nome e contato de fornecedor pessoa física ou MEI | `fornecedor` | cadastro e notas de compra | enquanto houver notas dele (obrigação fiscal: 5 anos) |
| Nome, CPF (opcional), endereço e situação financeira dos clientes | `cliente` | achar o cliente no caixa, desconto e bloqueio | enquanto houver o cadastro; apagado a pedido |
| Dados do emitente da NF-e | `nota_entrada`, `fornecedor` | importar a nota | igual ao fornecedor |
| E-mail com código de redefinição | `~/.local/share/GerentAll/emails/` (só com `Email:Provedor = Arquivo`) | entregar o código | 7 dias |
| Cópia de todo o banco (inclusive o que está acima) | `~/.local/share/gerentall/backups/` | backup e restauração | 14 automáticos, 10 manuais e 3 de antes de restaurar |

- O XML da NF-e não é guardado: só os campos que a nota precisa.
- Um dado apagado a pedido continua nos backups até eles serem substituídos (no máximo
  14 dias para os automáticos). Se um backup antigo for restaurado, apague de novo.
- Nos logs, os e-mails aparecem mascarados (`a***@dominio.com`).
- O CSC da NFC-e fica no banco (e nos backups) como texto, porque a nota precisa dele
  para montar o QR code. A API não o devolve, mas quem abre o banco ou um backup o vê.
- A consulta de CNPJ manda só o CNPJ para a BrasilAPI.
- Fornecedor com notas não é apagado, só desativado, porque a nota fiscal
  precisa ser guardada (CTN, art. 173). Sem notas, dá para apagar os dados dele
  a pedido do titular (LGPD, art. 18).

Isto descreve o que o código faz. Política de privacidade, encarregado (ou o
canal de contato para pequeno porte) e contratos com terceiros ficam com a loja.

## Testes

```bash
dotnet test
cd frontend/gerentall_app && flutter test
```

Os testes não precisam de senha nem de banco: a API de teste usa uma conexão
falsa (`tests/GerentAll.Api.Tests/ApiFactory.cs`), e os do app usam uma API
falsa (`MockClient` do pacote `http`). O CI roda os dois a cada push. Partes que dependem do banco de verdade
(travas e numeração) são conferidas à parte, contra um MariaDB real.

### Servidor de teste (ZimaOS, pelo Tailscale)

Opção reserva para testar fora desta máquina. No servidor, com Docker, copie o
`.env.example` para `.env`, preencha senha do banco, `JWT_CHAVE` e `ADMIN_*`, e:

```bash
API_ENDERECO=<IP do Tailscale do servidor> API_PORTA=8090 docker compose up -d --build
```

A API só atende pelo IP do Tailscale, que já criptografa o tráfego. No app, na tela
de login, ligue **Usar servidor de teste**, informe `http://<IP do Tailscale>:8090`
e use **Testar conexão**. O endereço fica salvo só no seu computador.

### Instalar no Windows

Baixe o `gerentall-<versão>-windows-x64.zip` na página Releases, descompacte e
dê duplo clique em `INSTALAR.bat` (ele pede permissão de administrador). Para
atualizar, rode o `INSTALAR.bat` do zip novo; para testar uma versão antes de
usar na loja, siga o [roteiro de teste no Windows](docs/ROTEIRO_DE_TESTE_WINDOWS.md).
O servidor e a API foram pensados para Linux: no Windows não há API reserva nem
contingência.

## Roadmap

### Em andamento

- **NFC-e no PDV:** a base está pronta (fila de notas, numeração, CPF na nota, prévia e tela); falta a
  **transmissão para a SEFAZ** (XML, assinatura com certificado A1, envio, QR-Code e DANFE). Hoje o
  cupom continua sem valor fiscal. [Detalhes](docs/NFCE_PREPARACAO.md).

### Próximos passos

- **Emitir nota de verdade:** integrar um serviço de emissão ou o transmissor próprio da SEFAZ.
- **Modo offline do PDV** (fila local no computador do caixa, sincroniza depois), para a loja de um computador só.
- **Comércios-piloto** para validar no balcão (veja [Quer testar na sua loja?](#quer-testar-na-sua-loja)).
- Relatórios em PDF (CSV já existe) e projeção com ML.NET.
- Consulta à SEFAZ (situação da nota, download automático e manifestação), que precisa do certificado A1.
- App para iPhone: o código do coletor serve, mas o projeto iOS ainda não foi criado.
- GIF do caixa em uso e dados de demonstração prontos para carregar.

## Estrutura

```
src/
  GerentAll.Domain/          entidades e regras de negócio
  GerentAll.Application/     casos de uso
  GerentAll.Infrastructure/  banco de dados (EF Core + MariaDB)
  GerentAll.Api/             API REST (+ Rede/: https para o celular)
tests/
  GerentAll.Domain.Tests/
  GerentAll.Api.Tests/
frontend/
  gerentall_app/              aplicativo Flutter: desktop (Linux, Windows) e Android
database/
  mariadb/                    estrutura, dados de exemplo e atualizacoes/
scripts/                      instalar, empacotar, atualizar e subir a API
.github/workflows/            CI (build e testes) e Versão (Release assinada)
docs/
  PLANO_MVP.md
  PLANO_VERSAO_2.md          plano e decisões da 2.0
  MANUAL_DO_PDV.md           manual do caixa
  API_RESERVA.md             API reserva e contingência
  NFCE_PREPARACAO.md         NFC-e: o que está pronto e o que falta
  ESTUDO_DE_CASO.md
CHANGELOG.md
```

## Desenvolvimento com IA

O projeto foi desenvolvido com o auxílio do [Claude Code](https://claude.com/claude-code),
da Anthropic, usado para:

- revisar o código e apontar problemas antes do commit;
- revisar a segurança (autenticação, certificados, atualização assinada);
- montar e revisar a política de privacidade e o mapeamento de dados pessoais (LGPD);
- criar a parte visual do app em Flutter, a partir de referências que o autor
  reuniu de outros programas do ramo. O código dessas telas foi revisado pelo autor;
- organizar a entrega do programa (instalador, atualização, scripts e documentação),
  para que a mesma base sirva em projetos futuros e nos estudos pessoais do autor.

As decisões de produto e de arquitetura, as regras de negócio e a validação de
cada entrega são do autor. A ideia do GerentAll é ser um sistema de código
aberto, mais fácil de usar e mais dinâmico que os programas que serviram de
referência, para que qualquer pessoa consiga usar no dia a dia da loja.

O projeto também serve para o autor praticar e melhorar nas linguagens usadas,
com foco principal em C# (a API e as regras de negócio) e, em menor parte, em
Dart e Flutter.

## Autor

**Vinícius Ribeiro Villela**, estudante de Ciências da Computação no Centro Universitário
Fundação de Ensino Octávio Bastos, em São João da Boa Vista (SP). Procuro estágio ou a
primeira vaga como desenvolvedor.

- LinkedIn: [vinicius-ribeiro-villela](https://www.linkedin.com/in/vinicius-ribeiro-villela-b2364341a/)
- GitHub: [@Vinicius-RVillela](https://github.com/Vinicius-RVillela)

Dúvidas, sugestões e críticas ao código são bem-vindas nas
[issues](https://github.com/Vinicius-RVillela/GerentAll/issues).

## Aviso de responsabilidade e suporte

O GerentAll é software livre, distribuído sob a [Licença Apache 2.0](LICENSE). Conforme as seções 7 e 8 da licença, ele é
fornecido **"no estado em que se encontra"** (*as is*), sem garantias de qualquer tipo, e o autor não responde por danos
decorrentes do uso. Este aviso explica o que isso significa na prática: ele **não altera nem substitui a licença**, e, se
houver divergência, vale o texto do arquivo [LICENSE](LICENSE). Tudo o que está abaixo vale nos limites da lei aplicável.

**Instalação e uso sem acompanhamento do autor.** Quem decide instalar, configurar e usar o GerentAll por conta própria,
sem o acompanhamento do autor, o faz por sua conta e risco. Nesse caso, o autor não se responsabiliza por:

- **falhas do programa:** bugs, indisponibilidade, perda ou corrupção de dados e resultados de cálculos (estoque, preços,
  juros do fiado, relatórios);
- **questões fiscais e tributárias:** emissão, falta de emissão, rejeição ou erro em documentos fiscais, escrituração,
  cálculo de impostos, obrigações acessórias, multas e autuações. A NFC-e **não é emitida** por esta versão, e o cupom do
  caixa não tem valor fiscal;
- **o ambiente de quem instala:** equipamentos, rede, energia, impressoras, certificado digital, sistema operacional e
  integrações com serviços de terceiros;
- **os dados pessoais de clientes e de funcionários** guardados no sistema: quem usa o GerentAll no seu comércio é o
  responsável pelo tratamento desses dados, conforme a LGPD (veja [Privacidade](#privacidade-lgpd)).

**O que fica a cargo de quem usa:**

- confirmar com o seu contador as regras fiscais da sua empresa antes de depender do sistema para qualquer obrigação;
- fazer backup e **testar a restauração** (veja [Backup e restauração](#backup-e-restauração));
- testar antes de usar no dia a dia, de preferência ao lado do sistema que já tem;
- manter o GerentAll e o sistema operacional atualizados e proteger senhas, chaves e certificados.

**Acompanhamento nos pilotos.** O acompanhamento oferecido a comércios-piloto é feito de boa-fé, como colaboração, sem
garantia de resultado, de prazo ou de disponibilidade, e não amplia a responsabilidade do autor além do que a licença
prevê. Garantia ou suporte adicional só existe se for combinado **por escrito**, separadamente.

**Falhas de segurança:** avise pelo canal descrito em [SECURITY.md](SECURITY.md).

## Licença

Distribuído sob a [Licença Apache 2.0](LICENSE). Quem redistribuir este
software, modificado ou não, deve manter o aviso do arquivo [NOTICE](NOTICE),
com o nome do autor.
