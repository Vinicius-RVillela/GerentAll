# GerentAll: resumo para outra IA (Gemini, GPT, etc.)

Este arquivo explica o projeto e o que foi feito até agora, para quem for continuar o trabalho sem ter visto a conversa.
**Fale com o usuário sempre em português do Brasil.**

## 1. O que é o GerentAll

Sistema de gestão para pequenos comércios brasileiros (mercado, varejo, material de construção, farmácia, restaurante,
distribuidora, serviços). Tem cadastro de produtos, clientes e fornecedores, estoque, PDV (frente de caixa), fiado,
contas a pagar e a receber, relatórios, auditoria e, agora, a base da NFC-e.

| Camada | Tecnologia |
| --- | --- |
| API | .NET 10 (ASP.NET), Entity Framework Core (provedor Oracle MySql) + SQL puro quando precisa de trava |
| Banco | MariaDB (scripts em `database/mariadb/`) |
| Aplicativo | Flutter desktop (Windows/Linux), pasta `frontend/gerentall_app` |
| Testes | xUnit (`tests/GerentAll.Domain.Tests`, `tests/GerentAll.Api.Tests`) e `flutter test` |

Repositório: `My_Gerent_App`. O trabalho recente foi feito num worktree
`.claude/worktrees/novos-recursos`, na branch `feat/cobranca-inventario-multicaixa-nfce` (ainda sem push).

## 2. Arquitetura (backend)

```
src/GerentAll.Domain          entidades, regras e value objects (sem dependências)
src/GerentAll.Application     serviços (casos de uso), DTOs e interfaces de repositório
src/GerentAll.Infrastructure  EF Core, repositórios, configurações das tabelas, certificado
src/GerentAll.Api             controllers, autenticação, Program.cs
```

Convenções que valem em todo o código:

- **Autorização:** `[Authorize(Roles = Perfis.Gestao)]` (Gerente e Admin) ou só Admin. Operador é quem usa o caixa. Há uma política
  global que exige usuário autenticado.
- **Módulos:** `[ExigeModulo(Modulo.X)]` devolve 403 "Módulo desligado". Os módulos são ligados por empresa (Admin, em
  *Ramo e módulos*) e há padrões por ramo. `ModulosAtivos` guarda cache (chame `CacheDeModulos.Esquecer()` nos testes quando mudar).
- **Erros:** `TratadorDeErros` converte `ConflitoException`→409, `RecursoNaoEncontradoException`→404, `ArgumentException`→400,
  `ServicoIndisponivelException`→503. Chaves duplicadas viram mensagens em `AppDbContext.Repetidos`.
- **Auditoria:** `AuditoriaService.RegistrarAsync(AcaoDaAuditoria.X, ...)`, com cadeia de hash. A ação precisa estar em `AcaoDaAuditoria.Todas`.
  **Nunca** colocar CPF ou dado pessoal no que vai para a auditoria ou para o log.
- **Banco:** toda mudança vira um script idempotente em `database/mariadb/atualizacoes/AAAA-MM-DD_nome.sql`, a estrutura completa também vai
  para `database/mariadb/01_estrutura.sql` (e a lista de scripts aplicados fica ali). Testes (`ScriptsDeAtualizacaoTests`, `ColunasDoBancoTests`)
  conferem isso.
- **Testes de API:** `ApiFactory` com repositórios em memória (`*RepositorioEmMemoria`). Mexeu em rota? Há teste de API ao lado.
- **Flutter:** `ApiCliente` (`lib/api/api_cliente.dart`), modelos em `lib/modelos/`, telas em `lib/telas/`, cores por `CoresGerentAll.of(context)`;
  testes de tela usam `MockClient` e `theme: temaEscuro()`.
- **PDV (teclado):** Enter confirma/sim e Esc volta/não, em toda tela do caixa.

## 3. O que foi feito nesta rodada

O pedido do usuário foi: implementar as sugestões 1, 2, 4 e 5 e depois deixar **backend e frontend prontos para a NFC-e (8), sem
implementar a SEFAZ** (a transmissão é paga).

| # | Função | Commit | Resumo |
| --- | --- | --- | --- |
| 1 | Cobrança do fiado | `4eca99d` | Tela dos vencidos, total de hoje e mensagem pronta para copiar. |
| 2 | Extrato do cliente | `c7570ae` | Compras, fiado, recebimentos e estornos com o saldo devedor correndo; copiar e imprimir. |
| 4 | Inventário | `a57b664` | Abre, conta produto por produto, confere as diferenças e aplica como ajustes de estoque. |
| 5 | Vários caixas | `1446b07` | Criar, renomear e desativar caixas; cada computador nasce no caixa escolhido; fiado recebido em dinheiro entra no caixa aberto escolhido. |
| 8 | NFC-e (base, sem SEFAZ) | `5ed2f78` | Ver seção 4. |

Verificações feitas: testes (378 de domínio, 524 de API, 274 de Flutter), revisão de segurança, code review, e testes contra um MariaDB real
(inclusive 8 emissões simultâneas de número de nota sem repetir).

## 4. NFC-e: o que existe e o que NÃO existe

**Regra central: nenhuma nota é autorizada.** O cupom do caixa continua sendo comprovante sem valor fiscal.

Existe:
- Módulo `Nfce` (valor 8), **desligado em todos os ramos**. Desligado: sem fila, CPF ignorado, rotas `/api/nfce/*` dão 403, menu sem a tela.
- `DocumentoFiscal` (`src/GerentAll.Domain/Fiscal/`): uma nota por venda, situações Pendente, Autorizada, Rejeitada, Cancelada, Contingência.
  Só `Autorizar(protocolo de 15 dígitos)` autoriza, e as CHECKs do banco repetem a regra.
- Fila: toda venda finalizada entra como Pendente (idempotente; vendas da contingência, número ≥ 900000, não entram). Se registrar na fila falhar,
  **a venda nunca falha** (erro vai para o log).
- CPF na nota (`NovaVendaRequest.CpfNaNota`, opcional): validado antes de a venda fechar, guardado só em `documento_fiscal.cpf_consumidor`,
  mascarado nas telas (`***.982.247-**`). O caixa ainda **não** pergunta o CPF (minimização, LGPD).
- Numeração por (ambiente, série), um contador só para todos os caixas, alocado dentro da trava da nota (`ComDocumentoTravadoAsync` +
  `ProximoNumeroAsync`, isolamento READ COMMITTED). Só numera quando há transmissor configurado, então hoje nenhum número é gasto.
- `ChaveDeAcesso.Montar` (44 dígitos, modelo 65, módulo 11), prévia da nota (NCM, CFOP, CSOSN/CST, PIS/COFINS e pendências do cadastro),
  painel de situação, certificado A1 lido da configuração do servidor (`Nfce:Certificado:Caminho` e `Nfce:Certificado:Senha`; a API só diz
  se está configurado, validade e problema, nunca caminho ou senha), auditoria `NFCE_TRANSMISSAO`.
- Rotas (`NfceController`, só gestão): `GET /api/nfce/situacao`, `GET /api/nfce/documentos`, `GET /api/nfce/vendas/{n}/previa`,
  `POST /api/nfce/documentos/{id}/emitir`.
- Flutter: `lib/modelos/nfce.dart`, `lib/telas/nfce_tela.dart`, item "NFC-e" no menu (só gestão e só com o módulo ligado; o menu lê
  `/api/modulos` depois do primeiro quadro), linha "NFC-e pendente" no cupom.

Não existe (e é o que falta fazer):
1. Transmissor real (`ITransmissorFiscal`): XML 4.00, assinatura XMLDSig com o certificado A1, envio ao web service da UF, leitura do retorno.
   Hoje o único é `TransmissorNaoConfigurado`, e `Emitir` responde **409** com a explicação, sem numerar.
2. QR-Code e DANFE NFC-e (o CSC e o ID do CSC já ficam em `loja_config`; a API nunca devolve o CSC).
3. Contingência offline da NFC-e e retransmissão.
4. Cancelamento e inutilização na SEFAZ.
5. Fuso/data corretos no XML e tabelas fiscais além do Simples Nacional básico.
6. Testes em homologação com a empresa real.

Ao ligar um transmissor real, tratar antes: marcar a nota como "transmitindo" sob a trava, consultar a chave na SEFAZ antes de retransmitir,
e lidar com número gasto se o transmissor responder "não configurado" depois de numerar. Detalhes em `docs/NFCE_PREPARACAO.md`.

## 5. Como rodar e testar

```bash
# .NET (neste ambiente o SDK está em ~/.dotnet)
export DOTNET_ROOT=$HOME/.dotnet PATH=$HOME/.dotnet:$PATH
dotnet build
dotnet test

# Flutter
cd frontend/gerentall_app
flutter analyze
flutter test
```

Para testar contra banco real: MariaDB local, aplicar `database/mariadb/01_estrutura.sql`, subir a API com
`Pdv__ExigirTerminal=false` (só em desenvolvimento) e chamar as rotas.

## 6. Regras de trabalho com o usuário

- Responder **sempre em português do Brasil**.
- Commits **sem** `Co-Authored-By` de IA. Não fazer push nem criar tag sem o usuário pedir.
- Antes de propor commit: rodar revisão de segurança e code review (e checar LGPD quando mexer em dado pessoal, como CPF).
- Não guardar nem logar dado pessoal sem necessidade; CPF aparece sempre mascarado.
- Trabalhar dentro do worktree; não usar `git stash`/`reset`, nem trocar de branch.

## 7. Documentos úteis no repositório

`docs/PLANO_VERSAO_2_5.md` (plano da versão 2.5), `docs/PLANO_VERSAO_2.md`, `docs/PLANO_MVP.md`, `docs/MANUAL_DO_PDV.md`,
`docs/NFCE_PREPARACAO.md` (a NFC-e em detalhe), `docs/API_RESERVA.md` (API reserva da contingência), `docs/ESTUDO_DE_CASO.md`.
