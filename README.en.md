# GerentAll

[![CI](https://github.com/Vinicius-RVillela/GerentAll/actions/workflows/ci.yml/badge.svg)](https://github.com/Vinicius-RVillela/GerentAll/actions/workflows/ci.yml)
[![Version 2.0.0](https://img.shields.io/badge/version-2.0.0-2E7D32)](https://github.com/Vinicius-RVillela/GerentAll/releases/latest)
![.NET 10](https://img.shields.io/badge/.NET-10-512BD4)
![Flutter 3.47](https://img.shields.io/badge/Flutter-3.47-02569B)
![MariaDB 11.4](https://img.shields.io/badge/MariaDB-11.4-003545)
[![License Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)

**Inventory, sales and point-of-sale software for small businesses, with a checkout that
keeps selling when the server goes down.** A .NET 10 API, a MariaDB database and Flutter
programs for Linux and Windows, plus an Android barcode collector.

*Leia em português: [README.md](README.md).*

<p align="center">
  <img src="docs/imagens/pdv.png" alt="GerentAll PDV: the checkout with a sale in progress" width="900">
</p>

> The images use demo data. The project's own tests generate them
> (`frontend/gerentall_app/test/capturas_test.dart`) from the real screens. The app is in
> Portuguese, so screen names stay as they appear in the app.

## For the store owner

If you run a small shop and track stock and cash in spreadsheets, a notebook or expensive software, GerentAll was built
for these everyday pains:

| The pain | What GerentAll does |
|---|---|
| "I don't know what I have in stock or what is about to expire" | Stock balance is the sum of movements, with batch, expiry and alerts. The **inventory** counts product by product, shows the differences and applies them as adjustments |
| "The checkout stops when the server goes down" | The checkout switches to a reserve API by itself, and sales are not duplicated |
| "A credit customer is late and I forget to collect" | The **collection** screen lists overdue accounts, shows today's total and prepares a message to copy. The customer **statement** (purchases, credit, payments, reversals) can be copied and printed. Fine and interest are computed |
| "I have more than one till and the cash doesn't add up" | **Several tills**, each with its own shift, withdrawals, top-ups and closing report. Credit paid in cash goes to the till you choose |
| "I don't know if I'm making a profit" | Monthly result, cash flow with projection, margins, ABC curve and low-margin alert |
| "Who changed this?" | Audit log with a hash chain, verified on screen |

### Status and limits (plainly)

| What | Status today |
|---|---|
| Stock, purchasing, accounts payable, POS, store credit, reports, audit | **Ready and tested** |
| Server and programs on **Linux** | **Ready** (the recommended server) |
| **Windows 10 and 11** (management, POS and installer) | **In testing** (2.5.0-rc.1): the Windows test script still has to pass |
| Credit collection, customer statement, inventory and several tills | **Ready in the code**, no published version yet (see the [CHANGELOG](CHANGELOG.md)) |
| **NFC-e (consumer invoice)** | **Prepared, but does not issue.** The per-sale queue, numbering, CPF on the invoice, preview of what is missing and the screen exist. Transmission to SEFAZ (XML, A1 certificate signing, sending) is missing. See [docs/NFCE_PREPARACAO.md](docs/NFCE_PREPARACAO.md) (Portuguese) |
| Reserve API and contingency | **Linux** only, and needs a second computer |
| Checkout with **no API at all** (offline mode) | **Planned**; today the checkout stops if neither the main nor the reserve API answers |
| Windows installer | Not code-signed: Windows shows the SmartScreen warning the first time |

> **Read the [Liability and support notice](#liability-and-support-notice)** before installing on your own.

**Who it fits today:** shops that want to control stock, purchasing, credit and cash and **already have another invoice
issuer**, or are not required to issue invoices (confirm with your accountant). If your shop must issue NFC-e from its own
checkout, **do not use GerentAll as your only checkout yet**.

### Want to try it in your shop?

I am looking for 1 to 3 pilot shops (small grocery, neighbourhood store, small distributor). I help with the install; you
use it for two weeks, preferably next to the system you already have, and tell me what got in the way. To take part, open
an [Issue](https://github.com/Vinicius-RVillela/GerentAll/issues) titled **"Pilot: <your line of business>"**, with the shop
size and the checkout computer's operating system. Do not put personal data or customer data in the Issue.

## Screens

| | |
|---|---|
| ![Monthly result (income statement)](docs/imagens/resultado.png) | ![Cash flow with projection](docs/imagens/fluxo-de-caixa.png) |
| **Monthly result:** from gross revenue to the bottom line, with card fees and expenses | **Cash flow:** actual and projected, warning about the first day in the red |
| ![Audit log](docs/imagens/auditoria.png) | ![POS terminals](docs/imagens/terminais.png) |
| **Audit log:** who did what and when, with the hash chain verified | **Terminals:** each checkout computer is registered and can be revoked |

## For those evaluating the work (engineering)

If you are a company, a mentor or a recruiter, these are the engineering points you can check in the code:

| Topic | What was done | Where to look |
|---|---|---|
| **Data consistency** | Stock balance is the sum of movements. MariaDB triggers lock the row and block negative stock, even with two simultaneous sales | [Technical decisions](#technical-decisions), `database/mariadb/01_estrutura.sql` |
| **Availability** | If the main API goes down, the checkout switches to the reserve by itself. One idempotency key per sale prevents duplicates when a response is lost (12 simultaneous sends of the same key produced 1 sale) | [Reserve API](docs/API_RESERVA.md) (Portuguese) |
| **Contingency with its own database** | The reserve sells with a separate numbering (from 900,000). When the main one is back, a reconciler imports sale by sale and opens a pending item for anything that does not match, overwriting nothing | [Reserve API](docs/API_RESERVA.md), acceptance test with two APIs and two real databases |
| **Audit log** | Each record stores the hash of the previous one. The screen checks the chain and points to the first tampered row | [2.0 plan, phase 5](docs/PLANO_VERSAO_2.md) |
| **Security** | JWT, roles (Admin, Manager, Operator), checkout terminals registered with a one-time code, token kept in the system keyring, updates with a signed manifest | [Case study](docs/ESTUDO_DE_CASO.md) |
| **Delivery** | Linux installer (Mint, Ubuntu, Debian, Fedora, openSUSE, Arch), one-click update with automatic rollback, Release signed by GitHub Actions | [Installing and updating](#installing-and-updating) |
| **Architecture** | Domain, Application, Infrastructure and Api separated; business rules depend on neither the database nor a framework | [Architecture](#architecture) |
| **Measured concurrency** | NFC-e numbering was tested with 8 simultaneous issues on a real MariaDB: numbers 1 to 8, no repeats. The test found a deadlock that the in-memory tests could not catch, and it was fixed | [NFC-e](docs/NFCE_PREPARACAO.md), `NfceRepositorio.cs` |
| **Tests** | More than 1,150 automated tests (about 900 in C# and 274 in Flutter), CI on GitHub Actions and acceptance tests against real databases | [Tests](#tests) |

By the numbers: about 23 thousand lines of C# (plus 14 thousand of tests), 38 thousand of Dart, 46 tables and 45
triggers in the database.

## Who it is for

Small businesses that track stock and cash in spreadsheets or expensive software: corner
shops, neighbourhood stores, small distributors, workshops, salons. The **business type**
and the **modules** turn on only what each one needs. The
[case study](docs/ESTUDO_DE_CASO.md) (in Portuguese) explains the pain points, business
rules, architecture and decisions.

**About the name:** the product is called **GerentAll**. Part of the code still uses
**Mercadinho** ("small grocery store") in internal names, because the grocery store was
the reference business. The domain (tax rules, NF-e, NFC-e, SEFAZ, LGPD) is specific to
Brazil.

## Try it

- **Download and install (Linux):** get `gerentall-<version>-linux-x64.zip` from
  [Releases](https://github.com/Vinicius-RVillela/GerentAll/releases), unzip and run
  `./instalar.sh`. See [Installing and updating](#installing-and-updating).
- **Run from source:** `docker compose up --build` starts the API and the database
  (`02_dados_exemplo.sql` has fictional data to load). See [Running it](#running-it).
- **Read first:** the [CHANGELOG](CHANGELOG.md), the [2.0 plan](docs/PLANO_VERSAO_2.md),
  the [POS manual](docs/MANUAL_DO_PDV.md) and the [reserve API guide](docs/API_RESERVA.md)
  (all in Portuguese).

**Status:** 2.0 is the published version; 1.0 stays available at the
[v1.0.0 release](https://github.com/Vinicius-RVillela/GerentAll/releases/tag/v1.0.0). 2.5 (Windows and
store credit) is in testing, and the next version already has credit collection, customer statement,
inventory, several tills and the NFC-e groundwork. **It does not issue NFC-e yet** (see
[Status and limits](#status-and-limits-plainly) and the [Roadmap](#roadmap)).

## Contents

- [For the store owner](#for-the-store-owner)
- [Status and limits](#status-and-limits-plainly)
- [Screens](#screens)
- [For those evaluating the work](#for-those-evaluating-the-work-engineering)
- [Who it is for](#who-it-is-for)
- [Try it](#try-it)
- [What's new in 2.0](#whats-new-in-20)
- [Modules](#modules)
- [Technical decisions](#technical-decisions)
- [Architecture](#architecture)
- [Running it](#running-it)
- [Login and users](#login-and-users)
- [Business rules in detail](#business-rules-in-detail)
- [Phone collector on the store network](#phone-collector-on-the-store-network)
- [Backup and restore](#backup-and-restore)
- [Installing and updating](#installing-and-updating)
- [Privacy (LGPD)](#privacy-lgpd)
- [Tests](#tests)
- [Roadmap](#roadmap)
- [Project structure](#project-structure)
- [Development with AI](#development-with-ai)
- [Author](#author)
- [Liability and support notice](#liability-and-support-notice)
- [License](#license)

## Next version (in development)

- **Credit collection:** overdue accounts, today's total and a ready-to-copy message.
- **Customer statement:** purchases, credit, payments and reversals with the running balance, to copy and print.
- **Inventory:** open a count, count product by product, review the differences and apply them as stock adjustments.
- **Several tills:** create, rename and deactivate tills; each computer is born in the chosen till.
- **NFC-e groundwork (no SEFAZ):** module off by default, per-sale invoice queue, optional CPF on the invoice, numbering
  per series, preview of what is missing and a management screen. **No invoice is issued** and the receipt stays non-fiscal.
- **Spreadsheet import (CSV):** products (with opening stock) and customers, checked before anything is saved, with a
  per-line error list and no duplicates of what already exists. Reads Brazilian Excel CSV (`;` and decimal comma).
  [How it works and what it does not do](docs/IMPORTAR_PLANILHA.md) (Portuguese). Coming from another system or database
  (Firebird, SQL Server, MySQL/MariaDB, PostgreSQL, SQLite, Access, DBF, Excel):
  [how to export your data, step by step](docs/EXPORTAR_DADOS_PARA_O_GERENTALL.md) (Portuguese).

## What's new in 2.0

- **GerentAll PDV:** a program just for the checkout, registered with a 6-digit
  code and keeping its registration in the system keyring. See the
  [POS manual](docs/MANUAL_DO_PDV.md) (Portuguese).
- **Reserve API:** if the main API goes down, the checkout switches by itself
  and no sale is duplicated (idempotency key). With its **own database**, the
  reserve covers the whole server going down, and the return is checked sale by
  sale. See the [reserve guide](docs/API_RESERVA.md) (Portuguese).
- **For any business:** business type, modules you can turn on and off,
  configurable units and a product-or-service catalog.
- **Income statement, cash flow, per-operator report and cash-drawer closings**
  with reprints, plus an **audit log** with a hash chain.

Anyone upgrading from 1.0 sees the system as before.

## Modules

| Module | What it does |
|---|---|
| Catalog | Suppliers (tax ID lookup via BrasilAPI), categories and products with EAN, units and change history |
| Customers | Records with a checkout code, discount, credit block and optional CPF (Brazilian ID) |
| POS | Checkout with barcode scanner, split payment and F1 to F12 shortcuts |
| Customer returns | By receipt number, with the refund method and history |
| Stock | Ledger: the balance is the sum of movements, with batch, expiry and alerts |
| NF-e from XML | Signature verified, items matched to products and receiving check |
| Dashboard and reports | Sales, ABC curve, margins, purchase forecast, losses and price by supplier |
| Purchasing and finance | Purchase orders checked against the invoice, accounts payable and returns to the supplier of what came wrong or was missing |
| Tax data | NCM, CEST, ICMS and PIS/Cofins per product, for the NFC-e |
| NFC-e (groundwork) | Module off by default: per-sale queue, CPF on the invoice, numbering, preview and panel. **Does not transmit** to SEFAZ |
| Database | Automatic backup, verification and restore with automatic rollback |
| Users and roles | JWT login, Admin, Manager and Operator roles, password reset by e-mail |
| Phone collector | Invoice check and stock count with the camera, over https on the store network |
| Install and update | Linux installer and one-click update, with a signed package and automatic rollback |
| Appearance | Theme, color, font and text size chosen per user |

Each module is explained in [Business rules in detail](#business-rules-in-detail)
and in the sections that follow.

## Technical decisions

- **Stock balance is not an editable field.** It is the sum of movements, and
  each one records who, when and why. The database repeats the rules in a
  trigger (`tg_mov_valida`) that locks the product row: two sales at the same
  time do not read the same old balance, and no outgoing movement takes the
  stock below zero.
- **Business rules live in `Domain`,** with no dependency on the database or a
  framework. The API only translates HTTP into the `Application` use cases.
- **The NF-e is verified offline:** the XML signature, the certificate's tax ID
  and its validity on the invoice date. A tampered XML is rejected.
- **The phone talks to the computer over https with a pinned certificate.** The
  QR code carries the certificate fingerprint, so nobody on the same Wi-Fi can
  impersonate the API, without relying on a certificate authority.
- **Updates are signed and roll back on failure.** The build runs in a job
  without the key; another job signs. The program checks the signature and the
  SHA-256 of each package, backs up the database first and restores everything
  if the new API does not answer within 60 seconds.
- **The API's database account has minimal privileges** (it cannot drop
  tables), and changing a password or role logs out open sessions immediately.
- **Personal data is mapped** in [Privacy (LGPD)](#privacy-lgpd), with the
  purpose and retention of each item.

## Architecture

```
Flutter desktop app  ──HTTP (localhost)──┐
                                         ├─▶  GerentAll.Api (ASP.NET Core)
Flutter phone app    ──HTTPS (Wi-Fi)─────┘              │
                                              Application (use cases)
                                                        │
                                            Domain (rules, no dependencies)
                                                        │
                                       Infrastructure (EF Core) ──▶ MariaDB
```

| Layer | Technology |
|---|---|
| API | ASP.NET Core (.NET 10), OpenAPI/Swagger |
| Database | MariaDB 11.4 LTS + Entity Framework Core (MySql.EntityFrameworkCore) |
| App | Flutter 3.47 (Dart), Material 3; `http`, `mobile_scanner` (camera), `qr_flutter`, `file_selector`, `shared_preferences` |
| Tests | xUnit, WebApplicationFactory; `flutter test` in the app |
| Infra | Docker Compose, GitHub Actions (CI and signed Release) |

### Ports

| How the API runs | Address |
|---|---|
| `dotnet run` (development) | `http://localhost:5272` |
| Installed (`scripts/instalar-linux.sh`) | `http://localhost:5280` |
| Store network, for the phone | `https://<computer IP>:5281` |
| Docker Compose | `http://localhost:8080` |

## Running it

### With Docker (API + database)

```bash
cp .env.example .env      # set the password
docker compose up --build
```

On the first run, MariaDB creates the `gerentall` database by itself, running
`database/mariadb/01_estrutura.sql`. It only accepts connections from this
computer, on `127.0.0.1:3307` (3307 avoids a clash with an existing MariaDB).

- API health: http://localhost:8080/health/live
- Database connection: http://localhost:8080/health/ready
- Swagger: http://localhost:8080/swagger (only with `ASPNETCORE_ENVIRONMENT=Development` in `.env`)

The API also only accepts connections from this computer (`127.0.0.1:8080`).
It serves plain HTTP, so the login password would travel in the clear over the
network. Put HTTPS in front of it (a proxy with a certificate) before opening
the port. The sample `JWT_CHAVE` is short on purpose: the API will not start
until you replace it with a real key.

### Without Docker (development)

Requires the .NET 10 SDK and MariaDB 10.11+ (or the Docker one: `docker compose up -d db`).

**1. Create the database** with the scripts in [`database/mariadb`](database/mariadb/README.md):

```bash
mysql -h 127.0.0.1 -u root -p < database/mariadb/01_estrutura.sql
mysql -h 127.0.0.1 -u root -p < database/mariadb/02_dados_exemplo.sql   # optional
```

`01_estrutura.sql` **drops and recreates** the database and already includes
every change. **Existing database?** Do not run `01_estrutura.sql`: run only the
updates it does not have yet, in this order (they are safe to run more than
once). Without them, the API cannot read suppliers and products. The installer
does this by itself when updating.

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

**2. Create a user just for the API**, which reads and writes data but cannot
drop tables or touch other databases. Run it in DBeaver (as root), replacing
`SUA_SENHA` with a password:

```sql
CREATE USER 'gerentall_app'@'localhost' IDENTIFIED BY 'SUA_SENHA';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE ON gerentall.* TO 'gerentall_app'@'localhost';
```

**3. Store the connection in user-secrets.** It **is not kept in the
repository**: .NET [user-secrets](https://learn.microsoft.com/aspnet/core/security/app-secrets)
stores it outside the project folder. Use the same password as in step 2
(with the Docker MariaDB, use `Port=3307` and the password from `.env`):

```bash
dotnet user-secrets set "ConnectionStrings:Default" "Server=localhost;Port=3306;Database=gerentall;Uid=gerentall_app;Pwd=SUA_SENHA" --project src/GerentAll.Api
```

**4. Set up login** (JWT key and first administrator), as in
[Login and users](#login-and-users). Then run the API:

```bash
dotnet run --project src/GerentAll.Api
```

### Desktop app (Flutter)

Requires the Flutter SDK with Linux or Windows desktop enabled. With the API
running, in another terminal:

```bash
cd frontend/gerentall_app
flutter run -d linux        # on Windows: -d windows
```

On an Android phone (with USB debugging on), use `flutter run` with the device
connected. It opens only the collector screens. To connect it, see
[Phone collector on the store network](#phone-collector-on-the-store-network).

The app looks for the API at `http://localhost:5272`. To use another address,
pass `--dart-define=API_URL=http://address:port`.

To build the release executable, turn off icon font tree shaking:

```bash
flutter build linux --no-tree-shake-icons     # on Windows: flutter build windows ...
```

On Flutter 3.47.9, that optimization swaps some icon glyphs (the dark mode moon
becomes a cross, the Glass/Plain button icons disappear). It does not happen
with `flutter run`, which does not optimize.

## Login and users

Every API route requires login, except `/api/autenticacao/*` and the health
checks. Login returns a JWT token, which the app sends in the `Authorization`
header.

The API needs a key to sign tokens (32 characters or more):

```bash
dotnet user-secrets set "Jwt:Chave" "$(openssl rand -base64 48)" --project src/GerentAll.Api
```

In development, the first administrator is created when the API starts, from
user-secrets. If it already exists, nothing changes (a password changed in the
app keeps working):

```bash
dotnet user-secrets set "AdminInicial:Nome" "YourName" --project src/GerentAll.Api
dotnet user-secrets set "AdminInicial:Email" "you@example.com" --project src/GerentAll.Api
dotnet user-secrets set "AdminInicial:Senha" "a-strong-password" --project src/GerentAll.Api
```

Login accepts the e-mail or the name (the name only works if it is unique).
Five wrong passwords lock the account for 15 minutes, and every attempt is
recorded in the `log_acesso` table for 180 days (`Seguranca:DiasDoRegistroDeAcesso`).
If the login typed belongs to nobody (for example, the password typed in the
wrong field), the record keeps only `(login não cadastrado)`, the IP and the time.

Every request checks the token's security stamp: changing the password or the
role, or deactivating the user, logs out open sessions immediately.

### Roles

The Operator only uses the POS: they sign in with the **PDV** button on the
login screen, with a code of up to 4 digits (0001, 0002...), no e-mail or
password. The Admin creates the Operator on the Users screen with just a name,
and the code is the next in sequence. The Operator cannot open the management
side, and the API refuses (403) any route outside the checkout for them.
Catalog, invoices, stock entry, sale, damage and adjustment belong to the
Manager (and the Admin). Store data and system updates, only the Admin.

### Forgot my password

The app asks for a 6-digit code, sent to the registered e-mail. It is valid
for 15 minutes and can be used only once. Per hour, each user gets at most 3
codes and 5 attempts in total: asking for a new code does not give more
chances to guess. Sending goes through a background queue, with up to 3 tries.

In development, without SMTP, the e-mail is saved to `~/.local/share/GerentAll/emails/`
(a `.txt` and an `.html` to see how it arrives). The folder is readable only by
the user running the API, and e-mails older than 7 days are deleted. Outside
development, the API does not start without e-mail configured, unless
`Email:Provedor = Arquivo`.

### E-mail in production (Brevo)

Create an account at brevo.com, verify the domain (SPF and DKIM) or at least
the sender address, generate an SMTP key under *SMTP & API* and configure it on
the server (environment variables, never in the repository):

```bash
Email__Host=smtp-relay.brevo.com
Email__Porta=587
Email__Usuario=<Brevo SMTP login>
Email__Senha=<Brevo SMTP key>
Email__Remetente=nao-responda@your-domain.com.br
```

Switching providers (Amazon SES, Gmail...) is just a matter of changing these values.

## Business rules in detail

Click each topic to expand it.

<details>
<summary><b>Catalog and customers</b></summary>

- **Suppliers:** CNPJ (company tax ID) lookup via BrasilAPI, tax data, company,
  MEI (individual micro-entrepreneur) or individual.
- **Categories and products:** sequential code, EAN, units UN/KG/L/CX/FD
  (unit, kilogram, liter, box, bundle), main supplier and change history.
- **Customers:** name, optional CPF, full address, block for financial reasons
  and discount (10, 15, 20% or custom). Each customer gets a 4-character
  alphanumeric code, drawn at registration, so the checkout can find them.
  The checkout finds the customer by code or CPF.

</details>

<details>
<summary><b>POS (checkout), first version</b></summary>

Lives on the login screen (PDV button, with the Operator's code). Opens the register with the starting change and asks whether the customer has
a code (Enter types the code, Esc searches by CPF); the customer's discount is
applied automatically. The list shows barcode, quantity, price and total of
each item, item count, subtotal, discount and amount due.

- Barcode scanner, `3*code` to multiply and weight for KG.
- Split payment (cash, Pix, debit, credit, voucher) with change.
- Stock leaves from the batch that expires first.
- F1 to F12 shortcuts (F1 lists them all). The arrow key shows the shift's
  sales report, saves it as a spreadsheet and returns to the program; F12
  closes the register with the cash drawer count.
- Throughout the checkout, Enter confirms and Esc goes back.
- F7: item discount (in R$ or %), with the login and password of a Manager or
  the Admin; the database records who authorized it.
- Ctrl+S cash withdrawal and Ctrl+U cash top-up (more change), with amount and
  reason; both count in the expected cash when closing the register.
- Ctrl+O parks the sale to serve another customer; with the register free,
  Ctrl+O resumes it.
- Ctrl+D: discount on the whole sale (in R$ or %), also with the manager's password.
- Ctrl+L: review screen for the customer, with name, quantity and price of
  everything scanned so far in large print; scanning keeps working.
- Ctrl+R reprints the receipt of any sale by number (the last one comes
  filled in; non-fiscal, on the computer's default printer).
- The NFC-e is not issued yet.

**Barcode scanner at the checkout**

- **USB scanner (or wireless with a USB receiver):** just plug it in. It works
  as a keyboard, with no driver or setting in the program. Leave the scanner
  sending **Enter** at the end of the read (the default on most); **Tab** also
  works. In the POS the code always lands in the checkout field, even if the
  focus moved away, and fast reads are queued in order. If the scanner reads
  while the payment, quantity or change window is open, the checkout rejects it
  ("Isso é um código de barras, não um valor", "this is a barcode, not an
  amount"): a code never becomes an amount received.
- **Phone as a scanner (to test without a scanner):** in the phone app, **Caixa**
  (Checkout) tab, tap **Ler pela câmera** (Read with camera) or type the code.
  The phone sends the code to the API, and the POS open on the computer
  receives it and adds the product, as if it were the scanner. The phone shows
  the product and price, or the error (unknown product, register closed). It
  needs the phone [connected to the store](#phone-collector-on-the-store-network)
  and the register open on the computer. Reads live only in the API's memory
  and are valid for 30 seconds: a forgotten code never ends up in a later sale.

</details>

<details>
<summary><b>Customer returns</b></summary>

By receipt number, returns all the products of the sale to stock at once (to
the batch they came from), with the amount paid, the refund method (cash, Pix,
exchange or store credit) and the history by period, in the Clientes
(Customers) tab.

</details>

<details>
<summary><b>Stock as a ledger</b></summary>

The balance is not editable: it is the sum of movements (entry, sale, damage
and adjustment). Each one records who did it, when and why. There is a balance
per batch and expiry date, and alerts for minimum stock and for expiry (the
warning days are part of the store data).

</details>

<details>
<summary><b>NF-e from XML and digital signature</b></summary>

The import shows a preview with the digital signature verified, the items
matched to products and an alert when the margin drops because of the new
cost. The invoice stays "a chegar" (incoming) until someone checks the
delivery, box by box; then it enters stock, with batch and expiry. The same
invoice never goes in twice.

**Digital signature:** when importing the XML, the API verifies the
supplier's signature, offline. The XML must not have been changed, and the
certificate must belong to the issuer's CNPJ and be valid on the invoice date.
A changed XML, one from another CNPJ or one with an expired certificate is
rejected.

To also check that the certificate really belongs to **ICP-Brasil** (the
Brazilian public key infrastructure), put the CA certificates (root and
intermediate) in `src/GerentAll.Api/certificados-icp-brasil/` (or point to
another folder in `Nfe:CertificadosIcpBrasil`). The official bundle is ITI's
`ACcompactado.zip`:
<https://acraiz.icpbrasil.gov.br/credenciadas/CertificadosAC-ICP-Brasil/ACcompactado.zip>.
Unzip it into the folder and restart the API. Without them, the preview warns
that the chain was not checked. The folder is kept out of Git.

Querying SEFAZ (the state tax authority) for the invoice status, automatic
download and acknowledgment requires the store's A1 digital certificate and is
not done yet.

</details>

<details>
<summary><b>Dashboard and reports</b></summary>

Sales today and over the last 30 days, best sellers, ABC curve, margins,
purchases for the month (forecast by weighted moving average), expiry and
losses (with promotion suggestions) and price by supplier. Each tab exports
CSV for Excel.

</details>

<details>
<summary><b>Accounts payable and returns to the supplier</b></summary>

**Accounts payable** (Gestão menu, Admin and Manager only):

- **From the invoice:** importing the XML creates one bill per installment
  (`<cobr><dup>`), with the invoice's due date and amount. An invoice with no
  installments becomes a single bill for the total, due on the issue date.
- **Payment method:** comes from the invoice's `<pag><detPag><tPag>` (bank
  slip, PIX, cash...) and can be changed.
- **Payment code:** the bill stores the bank slip's typeable line or the PIX
  copy-and-paste code, with a button to copy it.
- **Manual:** rent, electricity and the rest are entered on screen. A manual
  bill can be linked to an already imported invoice from the same supplier
  (freight, separate bank slip) or to a purchase order.
- **Payments:** can be partial. Each one records the date, the method used and
  any interest or fine, separate from what reduces the debt. A payment entered
  by mistake can be undone.
- **Dashboard:** the home screen shows what is due within 7 days and how many
  bills are overdue.

**Return to the supplier:** when receiving an invoice (Notas de entrada →
"Dar entrada"), check what arrived.

- **Only what arrived goes in:** only what was counted enters stock.
- **What was missing:** missing quantities of items linked to products become
  a **return to the supplier**, at the item's cost on the invoice (with taxes
  and freight).
- **Deduction:** the return is deducted from the invoice bill that is due
  first. If the bills were already paid, the amount becomes credit with the
  supplier.
- **Issuing the return NF-e:** the system does not issue it at SEFAZ (that
  requires the A1 certificate). The Devoluções (Returns) screen generates the
  document to print or send to the accountant, with the purchase invoice key
  to reference. Once the invoice is issued, record its number.
- **Cancel:** cancelling a return that was not issued yet removes the
  deduction from the bills.

Through the API, `POST /api/notas/{id}/receber` accepts
`{"itens":[{"numeroItem":1,"quantidadeNaLoja":10}],"motivoDaDevolucao":"..."}`.
The quantity is in the store's unit, and an item missing from the list arrived
in full. With no body, it receives everything, as before.

</details>

<details>
<summary><b>Purchase orders</b></summary>

Gestão menu, Admin and Manager only.

- **Supplier's list:** the order only has products from the supplier's list.
  That means those that already came on their invoices, in the unit (CX,
  FD...) and at the last purchase price, and those that have them as main
  supplier. The "Pedir o que está abaixo do mínimo" (order what is below
  minimum) button fills in what is missing to reach minimum stock.
- **Price warning:** the price is only a reference. The screen warns to check
  with the supplier, because the purchase price may have changed.
- **Sending to the supplier:** "Salvar documento" (save document) writes an
  HTML file to print or attach. "Copiar texto" (copy text) copies the order to
  paste into WhatsApp or e-mail. Then mark the order as sent.
- **Order bills:** an order's bill can be entered before the invoice arrives,
  like an advance bank slip. When importing the XML, pick the order in the
  import: the order becomes received and its bills move to the invoice. The
  XML installments do not become bills again. If the amount differs from the
  invoice total, the import warns.
- **No pending bill:** an order with a bill that has no invoice yet cannot be
  cancelled. A draft can be deleted. One already sent is cancelled, not deleted.

</details>

<details>
<summary><b>Tax data for the NFC-e</b></summary>

NCM, CEST, origin and ICMS and PIS/Cofins taxation on each product, filled in
automatically from the purchase invoice when the product has no NCM yet. The
program shows the CFOP and the CSOSN (or CST) according to the store's tax
regime and warns about what is missing. The store keeps the state registration,
address, environment, series and CSC of the NFC-e (the API never returns the
CSC).

</details>

<details>
<summary><b>Appearance per user</b></summary>

Light theme (the default), dark or all white, main color, font, text size and
glass mode. Each user picks their own, and it is saved on the computer. Glass
mode starts off so it does not slow down modest machines.

</details>

## Phone collector on the store network

The phone (invoice check and stock count with the camera) talks to the
computer's API over the store Wi-Fi, **always over https**. The installer
turns this on (`RedeDaLoja__Ativa='true'` in `api.env`; `--sem-celular` turns
it off):

- The API stays at `http://localhost:5280` for the desktop program and also
  answers at `https://<computer IP>:5281` (`--porta-celular` changes it).
- On first run, it creates its own certificate at
  `~/.local/share/gerentall/rede-da-loja/rede-da-loja.pfx` (permission 600; never goes into Git).
- On the computer, a Manager or Admin opens **Configurações → Conectar celular**
  (Settings → Connect phone): a QR code appears with the addresses and the
  certificate's fingerprint (SHA-256).
- On the phone, on the login screen, **Conectar à loja (ler QR code)** (Connect
  to the store). The app tries the API at each address and only accepts that
  certificate. Someone on the same Wi-Fi cannot impersonate the API or read the
  password. The QR code holds no secret.
- If the computer's IP changes, or the certificate is renewed (it is valid for
  5 years and renewed 30 days before expiry), scan the QR code again.

If the firewall is on, open the port (`sudo ufw allow 5281/tcp`). To test
without installing, run the API with `RedeDaLoja__Ativa=true` (the certificate
goes to `~/.local/share/GerentAll/rede-da-loja/`; `RedeDaLoja__Pasta` changes
the location).

## Backup and restore

In **Configurações → Backup e restauração** (Settings → Backup and restore,
Admin only), with no free-form SQL:

- **Automatic backup:** one a day at 11 p.m. (`Backup:Hora`). If the computer
  was off at that time, it runs as soon as the API is back. The last 14 are
  kept (`Backup:GuardarAutomaticos`); of the manual ones, the last 10
  (`Backup:GuardarManuais`).
- **Fazer backup agora** (back up now) and **Salvar cópia** (save a copy,
  downloads the file to a USB drive or the cloud: a backup on the same disk
  does not save the store from a dead hard drive).
- **Verificar** (verify): `CHECK TABLE` on every table, age of the last
  backup, SHA-256 and full content of each file, and free disk space.
- **Restaurar** (restore, only on an installed GerentAll, on the API's
  computer): the program closes and `restaurador.sh` (shipped with the API)
  stops the API, backs up the database as it is now (`antes-de-restaurar`, the
  last 3 are kept), restores and starts the API. If the restore fails or the
  API does not answer within 60 s, the database goes back to that fresh
  backup. What happened is logged to
  `~/.local/share/gerentall/restauracao/restaurador.log`. A backup made before
  the last system update cannot be restored (the database structure changed).

Backups live in `~/.local/share/gerentall/backups/` (`Backup:Pasta`), in a
folder only the API user can read, as `.sql.gz` + a `.json` with the date,
SHA-256 and database version. They contain all store data, including personal
data and password hashes.

The backup uses this machine's `mariadb-dump` (or `mysqldump`) with the same
user as the updates, in `~/.config/gerentall/migracao.cnf`
(`Backup:Credenciais`): the API account cannot copy triggers and functions.
Without that file, or on Docker (the API container has no MariaDB client), the
screen explains and backup is disabled; on Docker, do it through the database
container:

```bash
docker compose exec -T db sh -c 'mariadb-dump -uroot -p"$MARIADB_ROOT_PASSWORD" --single-transaction --routines --triggers gerentall' | gzip > gerentall.sql.gz
```

## Installing and updating

### Installing on this machine

```bash
scripts/instalar-linux.sh
```

Packages the current version, installs it in `~/.local/share/gerentall`,
creates the `gerentall-api` service (port 5280, starts with the computer), the
program's menu shortcut and the configuration in `~/.config/gerentall/api.env`
(copied from user-secrets, with permission 600).

### One-click update

In **Configurações → Procurar atualizações** (Settings → Check for updates,
Admin only), the program looks for a new version on GitHub and, if you confirm:

1. the API downloads the packages and checks the manifest signature and the
   SHA-256 of each package;
2. the program closes and `atualizador.sh` stops the API, backs up the
   database, runs the new database scripts, swaps the API and the program
   (only what changed) and starts everything again;
3. if the new API does not answer within 60 s, the previous one comes back by
   itself, and the database goes back to the backup (the last 3 are kept in
   `atualizacao/banco-antes-*.sql`).

What happened is logged to `~/.local/share/gerentall/atualizacao/atualizador.log`.
For the database scripts, the updater uses its own user, stored in
`~/.config/gerentall/migracao.cnf` (the installer shows how to create it).

### Publishing a version

Bump the API's `<Version>` and/or the `version` in `pubspec.yaml`, commit and
create the tag:

```bash
git tag -a v1.1.0 -m "What changed in this version" && git push origin v1.1.0
```

The `Versão` workflow packages, signs and creates the Release. The build runs
in a job without the key; another job, which only uses `openssl` and `gh`,
signs and publishes. It needs the `CHAVE_ATUALIZACAO` secret on GitHub
(Settings → Secrets → Actions) with the contents of
`~/.config/gerentall/chave-atualizacao.pem`. That key never goes into Git:
without it, nobody can publish an update the program will accept.

### Starting the API from the desktop

The "GerentAll - Subir API" desktop shortcut calls `scripts/subir-api.sh`,
which opens a "GerentAll API" terminal (Konsole on KDE, gnome-terminal on
GNOME/Mint) with a menu (in Portuguese):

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

Options: 1 start, 2 stop, 3 check if it is running, 4 view the log, 0 exit.
Type the number and press Enter. The menu works with either setup:

- **Installed version** (the `gerentall-api` service exists): start and stop
  turn the service on and off, at the address in `~/.config/gerentall/api.env`
  (default `http://localhost:5280`). When stopped, it starts again by itself at
  the next login.
- **Without the installed version:** start runs `dotnet run` from source
  (`http://localhost:5272`) in a temporary user service (`gerentall-api-dev`).
  The first time compiles and takes a while.

In both modes the API stays up after closing the menu (0 or closing the
window); to stop it, open the shortcut again and choose 2. In option 4, Ctrl+C
returns to the menu. "Ver se está rodando" also says whether the API can reach
the database.

Without the menu, for use in a terminal or another script:

```bash
scripts/subir-api.sh iniciar
```

(also `desativar` and `status`). To create or recreate the desktop shortcut:

```bash
scripts/subir-api.sh --instalar-atalho
```

With `GERENTALL_RAIZ=/another/folder` in front, source mode runs the API from
that folder (the shortcut remembers this choice).

## Privacy (LGPD)

LGPD is Brazil's data protection law. Personal data GerentAll keeps and why:

| Data | Where | Purpose | Retention |
|---|---|---|---|
| Users' name, e-mail and password hash (the Operator has only a name and POS code) | `usuario` | login | while the user exists |
| Login typed (or `PDV 0001`) and IP of each attempt | `log_acesso` | spot password guessing | 180 days |
| CPF, name and contact of individual or MEI suppliers | `fornecedor` | records and purchase invoices | while there are invoices from them (tax obligation: 5 years) |
| Customers' name, CPF (optional), address and credit status | `cliente` | find the customer at checkout, discount and block | while the record exists; deleted on request |
| NF-e issuer data | `nota_entrada`, `fornecedor` | import the invoice | same as the supplier |
| E-mail with the reset code | `~/.local/share/GerentAll/emails/` (only with `Email:Provedor = Arquivo`) | deliver the code | 7 days |
| Copy of the whole database (including the above) | `~/.local/share/gerentall/backups/` | backup and restore | 14 automatic, 10 manual and 3 pre-restore |

- The NF-e XML is not stored: only the fields the invoice needs.
- Data deleted on request remains in backups until they are replaced (at most
  14 days for the automatic ones). If an old backup is restored, delete it again.
- In logs, e-mails are masked (`a***@dominio.com`).
- The NFC-e CSC is stored in the database (and backups) as plain text, because
  the invoice needs it to build the QR code. The API never returns it, but
  anyone who opens the database or a backup can see it.
- The CNPJ lookup sends only the CNPJ to BrasilAPI.
- A supplier with invoices is not deleted, only deactivated, because the tax
  invoice must be kept (CTN, art. 173). Without invoices, their data can be
  deleted at the data subject's request (LGPD, art. 18).

This describes what the code does. The privacy policy, the data protection
officer (or the contact channel for small businesses) and contracts with third
parties are the store's responsibility.

## Tests

```bash
dotnet test
cd frontend/gerentall_app && flutter test
```

The tests need no password and no database: the test API uses a fake
connection (`tests/GerentAll.Api.Tests/ApiFactory.cs`), and the app tests use
a fake API (`MockClient` from the `http` package). CI runs both on every push. Parts that depend on the real
database (locks and numbering) are checked separately against a real MariaDB.

### Test server (ZimaOS, over Tailscale)

A fallback option to test away from this machine. On the server, with Docker,
copy `.env.example` to `.env`, fill in the database password, `JWT_CHAVE` and
`ADMIN_*`, and:

```bash
API_ENDERECO=<server Tailscale IP> API_PORTA=8090 docker compose up -d --build
```

The API only answers on the Tailscale IP, which already encrypts the traffic.
In the app, on the login screen, turn on **Usar servidor de teste** (use test
server), enter `http://<Tailscale IP>:8090` and use **Testar conexão** (test
connection). The address is saved only on your computer.

## Roadmap

### In progress

- **NFC-e at the POS:** the groundwork is ready (invoice queue, numbering, CPF on the invoice, preview and screen);
  **transmission to SEFAZ** is missing (XML, A1 certificate signing, sending, QR code and DANFE). The receipt
  stays non-fiscal for now. [Details](docs/NFCE_PREPARACAO.md) (Portuguese).

### Next steps

- **Issuing invoices for real:** integrate an issuing service or a SEFAZ transmitter of our own.
- **Offline POS mode** (a local queue on the checkout computer that syncs later), for single-computer shops.
- **Pilot shops** to validate at the counter (see [Want to try it in your shop?](#want-to-try-it-in-your-shop)).
- PDF reports (CSV already exists) and forecasting with ML.NET.
- SEFAZ queries (invoice status, automatic download and acknowledgment), which need the A1 certificate.
- iPhone app: the collector code works, but the iOS project has not been created yet.
- Phase 6: screenshots and GIF in the README, demo data and the first published Release.

## Project structure

```
src/
  GerentAll.Domain/          entities and business rules
  GerentAll.Application/     use cases
  GerentAll.Infrastructure/  database (EF Core + MariaDB)
  GerentAll.Api/             REST API (+ Rede/: https for the phone)
tests/
  GerentAll.Domain.Tests/
  GerentAll.Api.Tests/
frontend/
  gerentall_app/              Flutter app: desktop (Linux, Windows) and Android
database/
  mariadb/                    schema, sample data and atualizacoes/ (updates)
scripts/                      install, package, update and start the API
.github/workflows/            CI (build and tests) and Versão (signed Release)
docs/
  PLANO_MVP.md
  PLANO_VERSAO_2.md          2.0 plan and decisions (Portuguese)
  MANUAL_DO_PDV.md           checkout manual (Portuguese)
  API_RESERVA.md             reserve API and contingency (Portuguese)
CHANGELOG.md
```

## Development with AI

The project was developed with the help of [Claude Code](https://claude.com/claude-code),
by Anthropic, used to:

- review the code and point out problems before each commit;
- review security (authentication, certificates, signed updates);
- write and review the privacy policy and the personal data mapping (LGPD);
- build the Flutter app's user interface, based on references the author
  gathered from other programs in this field. The author reviewed the code of
  those screens;
- organize how the program is delivered (installer, updates, scripts and
  documentation), so the same foundation can serve future projects and the
  author's personal studies.

Product and architecture decisions, business rules and the validation of each
delivery are the author's. GerentAll aims to be open source, easier to use and
more dynamic than the programs used as reference, so anyone can use it in the
day-to-day of a store.

The project is also a way for the author to practice and improve in the
languages used, with the main focus on C# (the API and business rules) and, to
a lesser extent, Dart and Flutter.

## Author

**Vinícius Ribeiro Villela**, Computer Science student at Centro Universitário Fundação de
Ensino Octávio Bastos, in São João da Boa Vista, Brazil. Looking for an internship or a first
developer role.

- LinkedIn: [vinicius-ribeiro-villela](https://www.linkedin.com/in/vinicius-ribeiro-villela-b2364341a/)
- GitHub: [@Vinicius-RVillela](https://github.com/Vinicius-RVillela)

Questions, suggestions and code critiques are welcome in the
[issues](https://github.com/Vinicius-RVillela/GerentAll/issues).

## Liability and support notice

GerentAll is free software, distributed under the [Apache License 2.0](LICENSE). As sections 7 and 8 of the license
state, it is provided **"AS IS"**, without warranties of any kind, and the author is not liable for damages arising from
its use. This notice explains what that means in practice: it **does not change or replace the license**, and if the two
differ, the text of the [LICENSE](LICENSE) file prevails. Everything below applies to the extent permitted by applicable law.

**Installing and using it without the author's assistance.** Anyone who decides to install, configure and use GerentAll
on their own, without the author's assistance, does so at their own risk. In that case the author is not responsible for:

- **program failures:** bugs, downtime, data loss or corruption, and calculation results (stock, prices, credit interest,
  reports);
- **tax and fiscal matters:** issuing, not issuing, rejection of or errors in fiscal documents, bookkeeping, tax
  calculation, ancillary obligations, fines and assessments. This version **does not issue NFC-e**, and the checkout
  receipt has no fiscal value;
- **the installer's own environment:** hardware, network, power, printers, digital certificate, operating system and
  third-party integrations;
- **personal data of customers and employees** stored in the system: whoever runs GerentAll in their business is the
  party responsible for processing that data under the LGPD (see [Privacy](#privacy-lgpd)).

**What remains the user's responsibility:**

- confirm the tax rules of your company with your accountant before relying on the system for any obligation;
- back up and **test restoring** (see [Backup and restore](#backup-and-restore));
- test before everyday use, preferably next to the system you already have;
- keep GerentAll and the operating system updated, and protect passwords, keys and certificates.

**Assistance for pilot shops.** Help offered to pilot shops is given in good faith, as a collaboration, with no
guarantee of results, deadlines or availability, and it does not extend the author's liability beyond what the license
provides. Any additional warranty or support exists only if agreed **in writing**, separately.

**Security issues:** report them through the channel described in [SECURITY.md](SECURITY.md).

## License

Distributed under the [Apache License 2.0](LICENSE). Anyone redistributing this
software, modified or not, must keep the notice in the [NOTICE](NOTICE) file,
with the author's name.
