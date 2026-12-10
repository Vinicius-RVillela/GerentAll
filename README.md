# GerentAll — Controle de Estoque para Mercadinhos

[![CI](https://github.com/Vinicius-RVillela/GerentAll/actions/workflows/ci.yml/badge.svg)](https://github.com/Vinicius-RVillela/GerentAll/actions/workflows/ci.yml)

Sistema de retaguarda para mercadinhos: cadastro de produtos, controle de
estoque por lote e validade, importação de NF-e por XML, relatórios de venda
com projeção e um app de celular que funciona como coletor. O programa roda em
**Linux e Windows 10/11**, e o coletor no **Android**.

> 🚧 Em desenvolvimento. As fases 1 a 5 do [plano](docs/PLANO_MVP.md)
> (cadastros, estoque, NF-e, relatórios e usuários) estão prontas, e o
> celular coletor também. Agora: **fase 6, polimento** (prints, dados de demonstração e
> a primeira Release). Veja o que ainda falta em [Ainda não feito](#ainda-não-feito).

> **Sobre o nome:** o produto se chama **GerentAll**. No código, os projetos e
> namespaces usam **Mercadinho** (`Mercadinho.Api`, `Mercadinho.Domain`...),
> porque descrevem o domínio do sistema, que é o mercadinho.

## O que já faz

- **Cadastros:** fornecedores (consulta de CNPJ na BrasilAPI, dados fiscais,
  empresa, MEI ou pessoa física), categorias e produtos (código sequencial,
  EAN, unidades UN/KG/L/CX/FD, fornecedor principal, histórico de alterações).
- **Clientes:** nome, CPF opcional, endereço completo, bloqueio por motivo
  financeiro e desconto (10, 15, 20% ou personalizado). Cada cliente ganha um
  código de 4 letras e números, sorteado no cadastro, para o caixa achá-lo.
  O Operador só consulta, com o CPF parcialmente escondido.
- **Devolução de cliente:** pelo número do cupom, devolve de uma vez os
  produtos da venda ao estoque (no lote de onde saíram), com o valor pago,
  a forma de ressarcimento (dinheiro, Pix, troca ou crédito) e o histórico
  por período, na aba Clientes.
- **Estoque como livro-razão:** o saldo não é editável, ele é a soma das
  movimentações (entrada, venda, avaria e ajuste). Cada uma registra quem fez,
  quando e por quê. Há saldo por lote e validade e alertas de estoque mínimo e
  de vencimento (os dias de aviso ficam nos dados da loja).
- **NF-e por XML:** prévia com a assinatura digital conferida, os itens ligados
  aos produtos e um alerta quando a margem cai pelo novo custo. A nota fica
  "a chegar" até alguém conferir o recebimento, caixa por caixa; aí entra no
  estoque, com lote e validade. A mesma nota não entra duas vezes.
- **Painel e relatórios:** vendas de hoje e dos últimos 30 dias, mais vendidos,
  curva ABC, margens, compras do mês (projeção por média móvel ponderada),
  validade e perdas (com sugestão de promoção) e preço por fornecedor. Cada
  aba exporta CSV para o Excel.
- **Usuários e perfis:** login com JWT; perfis Admin, Gerente e Operador;
  bloqueio após 5 senhas erradas; troca de senha por código enviado por e-mail.
- **Celular coletor (Android):** conferência de nota e inventário pela câmera,
  conectado ao computador da loja por https, com o certificado conferido pelo QR code.
- **Instalação e atualização:** instalador para Linux e atualização pelo botão,
  com pacote assinado, backup do banco e volta automática para a versão anterior se algo falhar.

## Arquitetura

```
App Flutter desktop  ──HTTP (localhost)──┐
                                         ├─▶  Mercadinho.Api (ASP.NET Core)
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
dotnet user-secrets set "ConnectionStrings:Default" "Server=localhost;Port=3306;Database=gerentall;Uid=gerentall_app;Pwd=SUA_SENHA" --project src/Mercadinho.Api
```

Depois, rode a API:

```bash
dotnet run --project src/Mercadinho.Api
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

### Login

Todas as rotas da API exigem login, menos `/api/autenticacao/*` e os health checks.
O login devolve um token JWT, que o app manda no cabeçalho `Authorization`.

A API precisa de uma chave para assinar os tokens (32 caracteres ou mais):

```bash
dotnet user-secrets set "Jwt:Chave" "$(openssl rand -base64 48)" --project src/Mercadinho.Api
```

Em desenvolvimento, o primeiro administrador é criado quando a API sobe, a partir
do user-secrets. Se ele já existir, nada muda (a senha trocada pelo app continua valendo):

```bash
dotnet user-secrets set "AdminInicial:Nome" "SeuNome" --project src/Mercadinho.Api
dotnet user-secrets set "AdminInicial:Email" "voce@exemplo.com" --project src/Mercadinho.Api
dotnet user-secrets set "AdminInicial:Senha" "uma-senha-forte" --project src/Mercadinho.Api
```

O login aceita o e-mail ou o nome (o nome só funciona se for único).
Cinco senhas erradas bloqueiam a conta por 15 minutos, e cada tentativa
fica registrada na tabela `log_acesso` por 180 dias (`Seguranca:DiasDoRegistroDeAcesso`).
Se o login digitado não é de ninguém (por exemplo, a senha digitada no campo
errado), o registro guarda só `(login não cadastrado)`, o IP e a hora.

Cada requisição confere o carimbo de segurança do token: trocar a senha ou o
perfil, ou desativar o usuário, derruba na hora os logins abertos.

**Perfis:** o Operador só consulta (sem custo, margem e dados fiscais). Cadastros, notas,
entrada, venda, avaria e ajuste de estoque são do Gerente (e do Admin). Os dados da loja e a
atualização do sistema, só do Admin.

**Esqueci minha senha:** o app pede um código de 6 dígitos, que vai para o e-mail
cadastrado. Ele vale 15 minutos e só pode ser usado uma vez. Por hora, cada
usuário recebe no máximo 3 códigos e tem 5 tentativas no total: pedir um código
novo não dá mais chances de chutar. O envio vai para uma
fila em segundo plano, com até 3 tentativas.

Em desenvolvimento, sem SMTP, o e-mail é salvo em `~/.local/share/GerentAll/emails/`
(um `.txt` e um `.html` para ver como ele chega). A pasta só abre para o usuário
que roda a API, e os e-mails com mais de 7 dias são apagados. Fora do desenvolvimento, a API não
sobe sem e-mail configurado, a não ser com `Email:Provedor = Arquivo`.

**E-mail em produção (Brevo):** crie a conta em brevo.com, verifique o domínio
(SPF e DKIM) ou ao menos o endereço remetente, gere uma chave SMTP em
*SMTP & API* e configure no servidor (variáveis de ambiente, nunca no repositório):

```bash
Email__Host=smtp-relay.brevo.com
Email__Porta=587
Email__Usuario=<login SMTP da Brevo>
Email__Senha=<chave SMTP da Brevo>
Email__Remetente=nao-responda@seu-dominio.com.br
```

Trocar de provedor (Amazon SES, Gmail...) é só trocar esses valores.

### Instalar nesta máquina e atualizar pelo botão

```bash
scripts/instalar-linux.sh
```

Empacota a versão atual, instala em `~/.local/share/gerentall`, cria o
serviço `gerentall-api` (porta 5280, sobe sozinho com o computador), o atalho
do programa no menu e a configuração em `~/.config/gerentall/api.env`
(copiada do user-secrets, com permissão 600).

Depois disso, em **Configurações → Procurar atualizações** (só o Admin), o
programa procura a versão nova no GitHub e, se você confirmar:

1. a API baixa os pacotes e confere a assinatura do manifesto e o SHA-256 de cada pacote;
2. o programa fecha e o `atualizador.sh` para a API, faz um backup do banco,
   roda os scripts novos do banco, troca a API e o programa (só o que mudou) e
   sobe tudo de novo;
3. se a API nova não responder em 60 s, a anterior volta sozinha, e o banco
   volta para o backup (ficam os 3 últimos em `atualizacao/banco-antes-*.sql`).

O que aconteceu fica em `~/.local/share/gerentall/atualizacao/atualizador.log`.
Para os scripts do banco, o atualizador usa um usuário próprio, gravado em
`~/.config/gerentall/migracao.cnf` (o instalador mostra como criar).

**Publicar uma versão:** aumente a `<Version>` da API e/ou a `version` do
`pubspec.yaml`, faça o commit e crie a tag:

```bash
git tag -a v1.1.0 -m "O que mudou nesta versão" && git push origin v1.1.0
```

O workflow `Versão` empacota, assina e cria a Release. O build roda num job
sem a chave; outro job, que só usa `openssl` e `gh`, assina e publica. Ele precisa do segredo
`CHAVE_ATUALIZACAO` no GitHub (Settings → Secrets → Actions) com o conteúdo de
`~/.config/gerentall/chave-atualizacao.pem`. Essa chave nunca vai para o Git:
sem ela ninguém consegue publicar uma atualização que o programa aceite.

### Celular coletor na rede da loja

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

### Subir a API pela Área de Trabalho

`scripts/subir-api.sh` liga o serviço da versão instalada ou, sem ela, abre um
terminal "GerentAll API" rodando pelo código-fonte (fechar a janela desliga).
O atalho "GerentAll - Subir API" da Área de Trabalho chama esse script.

### Assinatura digital da NF-e

Ao importar o XML, a API confere a assinatura digital do fornecedor, sem
internet: o XML não pode ter sido alterado, o certificado tem que ser do CNPJ
do emitente e valer na data da nota. XML alterado, de outro CNPJ ou com
certificado vencido não entra.

Para conferir também se o certificado é mesmo da **ICP-Brasil**, coloque os
certificados das ACs (raízes e intermediárias) na pasta
`src/Mercadinho.Api/certificados-icp-brasil/` (ou aponte outra em
`Nfe:CertificadosIcpBrasil`). O pacote oficial é o `ACcompactado.zip` do ITI:
<https://acraiz.icpbrasil.gov.br/credenciadas/CertificadosAC-ICP-Brasil/ACcompactado.zip>.
Descompacte na pasta e reinicie a API. Sem eles, a prévia avisa que a cadeia
não foi conferida. A pasta fica fora do Git.

A consulta na SEFAZ (situação da nota, download automático e manifestação)
precisa do certificado digital A1 da loja e não está feita.

### Privacidade (LGPD)

Dados pessoais que o GerentAll guarda e por quê:

| Dado | Onde | Para quê | Por quanto tempo |
|---|---|---|---|
| Nome, e-mail e hash da senha dos usuários | `usuario` | login | enquanto o usuário existir |
| Login digitado e IP de cada tentativa | `log_acesso` | notar quem chuta senhas | 180 dias |
| CPF, nome e contato de fornecedor pessoa física ou MEI | `fornecedor` | cadastro e notas de compra | enquanto houver notas dele (obrigação fiscal: 5 anos) |
| Dados do emitente da NF-e | `nota_entrada`, `fornecedor` | importar a nota | igual ao fornecedor |
| E-mail com código de redefinição | `~/.local/share/GerentAll/emails/` (só com `Email:Provedor = Arquivo`) | entregar o código | 7 dias |

- O XML da NF-e não é guardado: só os campos que a nota precisa.
- Nos logs, os e-mails aparecem mascarados (`a***@dominio.com`).
- A consulta de CNPJ manda só o CNPJ para a BrasilAPI.
- Fornecedor com notas não é apagado, só desativado, porque a nota fiscal
  precisa ser guardada (CTN, art. 173). Sem notas, dá para apagar os dados dele
  a pedido do titular (LGPD, art. 18).

Isto descreve o que o código faz. Política de privacidade, encarregado (ou o
canal de contato para pequeno porte) e contratos com terceiros ficam com a loja.

### Servidor de teste (ZimaOS, pelo Tailscale)

Opção reserva para testar fora desta máquina. No servidor, com Docker, copie o
`.env.example` para `.env`, preencha senha do banco, `JWT_CHAVE` e `ADMIN_*`, e:

```bash
API_ENDERECO=<IP do Tailscale do servidor> API_PORTA=8090 docker compose up -d --build
```

A API só atende pelo IP do Tailscale, que já criptografa o tráfego. No app, na tela
de login, ligue **Usar servidor de teste**, informe `http://<IP do Tailscale>:8090`
e use **Testar conexão**. O endereço fica salvo só no seu computador.

### Testes

```bash
dotnet test
cd frontend/gerentall_app && flutter test
```

Os testes não precisam de senha nem de banco: a API de teste usa uma conexão
falsa (`tests/Mercadinho.Api.Tests/ApiFactory.cs`), e os do app usam uma API
falsa (`MockClient` do pacote `http`).

## Ainda não feito

- Devolução ao fornecedor: o banco já tem o tipo, mas a API e a tela não.
- Tela de banco de dados (backup, restauração e verificação). Hoje só a atualização faz backup.
- Relatórios em PDF (CSV já existe) e projeção com ML.NET.
- Consulta à SEFAZ (situação da nota, download automático e manifestação), que precisa do certificado A1.
- App para iPhone: o código do coletor serve, mas o projeto iOS ainda não foi criado.
- Fase 6: prints e GIF no README, dados de demonstração e a primeira Release publicada.

## Estrutura

```
src/
  Mercadinho.Domain/          entidades e regras de negócio
  Mercadinho.Application/     casos de uso
  Mercadinho.Infrastructure/  banco de dados (EF Core + MariaDB)
  Mercadinho.Api/             API REST (+ Rede/: https para o celular)
tests/
  Mercadinho.Domain.Tests/
  Mercadinho.Api.Tests/
frontend/
  gerentall_app/              aplicativo Flutter: desktop (Linux, Windows) e Android
database/
  mariadb/                    estrutura, dados de exemplo e atualizacoes/
scripts/                      instalar, empacotar, atualizar e subir a API
.github/workflows/            CI (build e testes) e Versão (Release assinada)
docs/
  PLANO_MVP.md
```
