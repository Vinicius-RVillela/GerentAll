# GerentAll — Controle de Estoque para Mercadinhos

Sistema de retaguarda para mercadinhos: cadastro de produtos, controle de
estoque por lote e validade, importação de NF-e por XML e relatórios de venda
com projeção. Roda em **Linux e Windows 10/11**.

> 🚧 Em desenvolvimento — fase atual: **1 (cadastros)**. Veja o
> [plano completo](docs/PLANO_MVP.md).

> **Sobre o nome:** o produto se chama **GerentAll**. No código, os projetos e
> namespaces usam **Mercadinho** (`Mercadinho.Api`, `Mercadinho.Domain`...),
> porque descrevem o domínio do sistema, que é o mercadinho.

## Arquitetura

```
App Flutter (frontend/)  ──HTTP──▶  Mercadinho.Api (ASP.NET Core)
                                               │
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
| Desktop | Flutter (Dart), Material 3, pacote `http` |
| Testes | xUnit, WebApplicationFactory; `flutter test` no app |
| Infra | Docker Compose, GitHub Actions |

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
fica registrada na tabela `log_acesso`.

**Esqueci minha senha:** o app pede um código de 6 dígitos, que vai para o e-mail
cadastrado. Ele vale 15 minutos e só pode ser usado uma vez. Sem SMTP configurado,
o e-mail é salvo como arquivo em `~/.local/share/GerentAll/emails/`. Para mandar
de verdade pelo Gmail, crie uma senha de app na conta Google (precisa da
verificação em duas etapas ligada) e configure:

```bash
dotnet user-secrets set "Email:Host" "smtp.gmail.com" --project src/Mercadinho.Api
dotnet user-secrets set "Email:Usuario" "voce@gmail.com" --project src/Mercadinho.Api
dotnet user-secrets set "Email:Senha" "senha-de-app-do-google" --project src/Mercadinho.Api
```

### Testes

```bash
dotnet test
cd frontend/gerentall_app && flutter test
```

Os testes não precisam de senha nem de banco: a API de teste usa uma conexão
falsa (`tests/Mercadinho.Api.Tests/ApiFactory.cs`), e os do app usam uma API
falsa (`MockClient` do pacote `http`).

## Estrutura

```
src/
  Mercadinho.Domain/          entidades e regras de negócio
  Mercadinho.Application/     casos de uso
  Mercadinho.Infrastructure/  banco de dados (EF Core + MariaDB)
  Mercadinho.Api/             API REST
tests/
  Mercadinho.Domain.Tests/
  Mercadinho.Api.Tests/
frontend/
  gerentall_app/              aplicativo desktop (Flutter)
database/
  mariadb/                    scripts SQL: estrutura e dados de exemplo
docs/
  PLANO_MVP.md
```
