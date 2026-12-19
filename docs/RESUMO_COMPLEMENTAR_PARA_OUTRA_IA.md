# GerentAll: resumo complementar (o sistema inteiro)

Complementa o `docs/RESUMO_PARA_OUTRA_IA.md`, que explica a arquitetura, as convenções e o trabalho desta rodada
(cobrança do fiado, extrato, inventário, vários caixas e NFC-e). Este arquivo mostra **o que o sistema todo tem**:
rotas da API, tabelas, regras de negócio, telas do aplicativo e os dois programas Flutter.
Responda ao usuário sempre em português do Brasil.

Gerado a partir do código (controllers, `01_estrutura.sql`, `lib/`) na branch `feat/cobranca-inventario-multicaixa-nfce`.
Em caso de dúvida, o código e os testes mandam mais que este texto.

## 1. Perfis e acesso

| Perfil | Quem é | O que faz |
| --- | --- | --- |
| **Admin** | Dono | Tudo, mais usuários, auditoria, backup, módulos, terminais, unidades, atualização do sistema |
| **Gerente** | Gestão | Vê custo, margem, faturamento e dados fiscais; contas, relatórios, notas, pedidos, inventário, fiado |
| **Operador** | Caixa | Consulta produtos e clientes; vende no PDV |

`Perfis.Gestao` = "Admin,Gerente". Quem não é gestão **não vê custo** em nenhuma rota. Login por `POST /api/autenticacao/entrar`
(JWT); o caixa entra por `POST /api/autenticacao/pdv` com o código do operador. Há "esqueci a senha" e redefinição.

## 2. Módulos (liga e desliga por empresa)

Um módulo desligado devolve 403 "Módulo desligado" e some do menu. O ramo (Mercado, Varejo, Material de construção, Farmácia,
Restaurante, Serviços, Distribuidora, Outro) define quais já vêm ligados (Admin pode trocar o ramo e aplicar os padrões).

| Código | Módulo | Para que serve |
| --- | --- | --- |
| 1 `ValidadeLote` | Validade e lote | Validade nas entradas, alertas e relatório de vencimento |
| 2 `Balanca` | Balança | Etiqueta de produto pesado no caixa |
| 3 `NfeEntrada` | NF-e de entrada | Importar XML, receber nota, devolução ao fornecedor |
| 4 `Coletor` | Celular leitor | Celular como leitor de código de barras e coletor |
| 5 `Pdv` | Frente de caixa | Caixas, turnos, vendas, terminais |
| 6 `Fiado` | Venda a prazo | Contas a receber, cobrança, extrato do cliente |
| 7 `Servicos` | Serviços | Item do tipo serviço (desligado de fábrica) |
| 8 `Nfce` | NFC-e | Fila de notas do consumidor (desligado em todo ramo; sem SEFAZ) |

## 3. API: rotas por assunto (`src/GerentAll.Api/Controllers`)

| Controller | Rota base | Acesso | Principais operações |
| --- | --- | --- | --- |
| Autenticação | `api/autenticacao` | público | entrar, pdv, esqueci-senha, redefinir-senha |
| Usuários | `api/usuarios` | Admin | listar, criar, editar, ativar/desativar, trocar senha |
| Loja | `api/loja` | logado (gravar: gestão) | dados da empresa (CNPJ, IE, endereço, regime, NFC-e/CSC); formas de pagamento e condições |
| Módulos | `api/modulos` | logado (gravar: Admin) | listar, ligar/desligar, prévia e troca de ramo |
| Unidades | `api/unidades` | logado | unidades de medida (UN, KG...), criar/editar/ativar/apagar |
| Categorias | `api/categorias` | logado | CRUD com ativar/desativar |
| Fornecedores | `api/fornecedores` | logado | CRUD, resumo fiscal, consulta de CNPJ |
| Produtos | `api/produtos` | logado | CRUD, por código, histórico de mudanças, preço de venda, fornecedor, dados fiscais (NCM, CEST...) |
| Clientes | `api/clientes` | logado | CRUD, por código, **extrato** (compras, fiado, recebimentos, estornos) |
| Estoque | `api/estoque` | logado | saldos, movimentações, lotes, entrada, avaria, venda, ajuste, devoluções de cliente |
| Inventário | `api/estoque/inventarios` | gestão | abrir, contar item, aplicar como ajustes, cancelar |
| Notas de entrada | `api/notas` | gestão + NfeEntrada | prévia e importação do XML, receber no estoque |
| Importação de planilha | `api/importacao/{produtos,clientes}[/previa]` | gestão | CSV: prévia sem gravar, mapeamento de colunas, erro por linha, não altera o que existe; auditoria só com contagens (como exportar de outros bancos: `docs/EXPORTAR_DADOS_PARA_O_GERENTALL.md`) |
| Devoluções (fornecedor) | `api/devolucoes` | gestão + NfeEntrada | listar, emitir, cancelar |
| Pedidos de compra | `api/pedidos-de-compra` | gestão | catálogo do fornecedor, criar, editar, enviar, cancelar |
| Contas a pagar | `api/contas-a-pagar` | gestão | CRUD, resumo, pagamentos e estorno de pagamento |
| Contas a receber | `api/contas-a-receber` | gestão + Fiado | listar, resumo, **cobrança**, caixas abertos, crédito do cliente, simulação de juros, recebimento e estorno |
| PDV | `api/pdv` | logado + Pdv | caixa abrir/fechar, sangria, suprimento, relatório do turno, autorização de desconto e de fiado, leitor do celular, produtos, cliente, **vendas**, cupom, troca de API |
| Caixas | `api/caixas` | Pdv | vários caixas: criar, renomear, ativar/desativar |
| Terminais | `api/terminais` | Pdv | gerar código, parear computador, revogar |
| Painel | `api/painel` | logado | números do Início (vendas, alertas, mais vendidos) |
| Relatórios | `api/relatorios` | gestão | resultado, fluxo de caixa, operadores, fechamentos, vendas, margens, projeção, validade, perdas, alertas de margem, fornecedores |
| Contingência | `api/contingencia` | logado | conferência da volta da API reserva, exportação, pendências |
| Auditoria | `api/auditoria` | Admin | listar e **conferir a cadeia de hash** |
| Banco | `api/banco` | Admin | backups, verificação, restauração |
| Sistema | `api/sistema` | logado | versão, atualização, conexão do celular |
| NFC-e | `api/nfce` | gestão + Nfce | situação, fila, prévia, emitir (409 hoje) |

## 4. Banco de dados (MariaDB, `database/mariadb/01_estrutura.sql`)

Cadastros: `loja_config`, `perfil`, `unidade`, `usuario`, `modulo`, `log_acesso`, `categoria`, `fornecedor`, `cliente`, `produto`
(com dados fiscais), `lote`, `historico_produto`.
Entrada de mercadoria: `nota_entrada`, `nota_entrada_item`, `nota_entrada_item_lote`, `pedido_compra`, `pedido_compra_item`,
`devolucao`, `devolucao_item`.
Caixa e vendas: `caixa`, `sessao_caixa`, `venda`, `venda_item`, `pagamento`, `sangria_caixa`, `suprimento_caixa`,
`relatorio_fechamento`, `condicao_forma_pagamento`, `terminal_pdv`.
Fiado e contas: `conta_receber`, `recebimento`, `conta_pagar`, `pagamento_conta`.
Estoque: `movimentacao_estoque`, `devolucao_cliente`, `inventario`, `item_inventario`, `projecao_venda`.
Contingência: `contingencia`, `conferencia_contingencia`, `pendencia_contingencia`.
NFC-e: `documento_fiscal`, `numeracao_nfce`.
Auditoria: `auditoria`, `auditoria_cadeia`. Controle de versão do banco: `atualizacao_banco` (lista dos scripts aplicados).

O código do domínio fica em `src/GerentAll.Domain`: `Entities` (Produto, Fornecedor, Categoria, Loja, Usuario), `Clientes`, `Vendas`
(Venda, Fechamento, Terminal), `Estoque` (Estoque, Inventário, DevolucaoDeCliente), `Financeiro` (ContaAPagar, ContaAReceber),
`Notas`, `Compras`, `Fiscal`, `Precos` (cálculo e arredondamento de preço), `Relatorios` (curva ABC, projeção, promoção de validade),
`ValueObjects` (Cnpj, Cpf, CodigoBarras, ChaveDeAcesso).

## 5. Regras de negócio (o código cita "RN-x.y")

- **Fiado (RN-3.x):** venda a prazo só com cliente identificado e dentro do limite; acima do limite exige **token do gerente**
  (`/pdv/autorizacao-de-fiado`, com chave própria, nunca vale como token de desconto). Multa única de até 2% e juros proporcionais
  (até 1% ao mês) sobre o que se paga. Recebimento parcial é permitido. **Estorno** de recebimento: só o Gerente, com motivo e no mesmo
  dia. Cancelar a venda cancela a conta se não houve recebimento. Lançamento manual na conta: só o Gerente.
  Fiado recebido em **dinheiro** entra no caixa aberto escolhido e no fechamento.
- **Relatórios (RN-4.x):** a semana vai de segunda a domingo e o mês é o do calendário; contas vencidas e não pagas entram como
  saída atrasada; itens sem custo de lote usam o custo do cadastro naquela data (e isso é sinalizado).
- **Auditoria (RN-5.x):** cadeia de hash (SHA-256 do hash anterior com a linha); só o Admin vê e confere; guarda só ids de dados
  pessoais; limpeza do que passou de 5 anos registra a própria limpeza.
- **PDV e reserva (RN-6.x):** só computador registrado (terminal) abre caixa e vende; cada caixa tem o seu turno; versão mínima do
  PDV para abrir caixa; **chave de idempotência** em venda, sangria e suprimento (reenvio da mesma venda não duplica); toda troca de
  API fica na auditoria com o motivo; a reserva com banco próprio aceita só operações de caixa e numera vendas a partir de **900.000**.
- **Preço:** cálculo de preço de venda a partir do custo e da margem, com arredondamento; alerta de margem baixa.
- **Estoque:** saldo por movimentação (entrada, avaria, venda, ajuste, devolução); lotes com validade (módulo ValidadeLote);
  inventário compara contagem e saldo e **aplica as diferenças como ajustes**.

## 6. Reserva e contingência

Duas APIs podem existir. O caixa troca sozinho de uma para a outra (modo A: mesmo banco; modo B: banco próprio com cópia horária).
Ambas usam a **mesma `Jwt__Chave`**. Durante a queda, a reserva só aceita login, abrir/fechar caixa, vender, sangria, suprimento,
autorização de desconto e troca de API; o resto devolve 409. Na volta, a tela **Contingência** (gestão) confere o que foi vendido
na reserva e resolve as pendências; só o Admin leva o pacote para a principal. Detalhes: `docs/API_RESERVA.md`.

## 7. Aplicativo Flutter (`frontend/gerentall_app`)

Dois programas no mesmo código:

| Programa | Entrada | Para quem |
| --- | --- | --- |
| **GerentAll** (gestão) | `lib/main.dart`, `lib/app.dart` (`ShellPrincipal`, ou `ShellCelular` no celular) | Admin, Gerente e consulta do Operador |
| **GerentAll PDV** (só o caixa) | `lib/main_pdv.dart`, `lib/pdv/pdv_app.dart` | Operador, no computador registrado como terminal |

Compilar o PDV: `flutter build linux -t lib/main_pdv.dart` (também há Windows).

### Menu da gestão (`lib/app.dart`, `_destinos`)

Visão geral: Início. Cadastros: Fornecedores, Categorias, Produtos, Clientes. Estoque: Estoque, Notas de entrada.
Gestão: Relatórios, Contas a pagar, Contas a receber, Pedidos de compra, Usuários (Admin).
Sistema: Ramo e módulos, Unidades, Terminais, Auditoria (Admin), Contingência (gestão), NFC-e (gestão, só com o módulo ligado).
Configurações (loja, aparência, banco de dados, atualização, conexão do celular) ficam fora do menu, no rodapé.

### Telas (`lib/telas`)

| Assunto | Arquivos |
| --- | --- |
| Entrada e moldura | `login_tela`, `redefinir_senha_dialogo`, `painel_tela` (Início), `cabecalho_de_tela`, `configuracoes_tela`, `aparencia_opcoes`, `shell_celular`, `em_construcao_tela` |
| Cadastros | `produtos_tela`, `produto_formulario`, `categorias_tela`, `fornecedores_tela`, `fornecedor_formulario`, `tabela_fornecedor`, `clientes_tela`, `cliente_formulario`, `unidades_tela`, `usuarios_tela`, `loja_dialogo` |
| Estoque | `estoque_tela`, `estoque_produto`, `contagem_de_estoque`, `inventario_tela`, `devolucao_cliente`, `devolucoes`, `notas_tela`, `importar_nota`, `importar_planilha`, `pedidos_tela` |
| Dinheiro | `contas_a_pagar_tela`, `contas_a_receber_tela`, `cobranca_do_fiado`, `extrato_do_cliente`, `conferir_recebimento_tela`, `relatorios_tela`, `relatorios_gestao`, `relatorios_desperdicio_tela`, `alerta_de_margem` |
| Caixa | `pdv_tela`, `pdv_dialogos`, `pdv_teclas`, `leitor_do_caixa_tela`, `caixas_dialogo`, `terminais_tela` |
| Sistema | `modulos_tela`, `auditoria_tela`, `contingencia_tela`, `banco_de_dados_dialogo`, `atualizacao_dialogo`, `conectar_celular_dialogo` |
| NFC-e | `nfce_tela` |

Outras pastas: `lib/modelos` (um arquivo por assunto, com `fromJson`), `lib/api/api_cliente.dart` (todas as chamadas à API, com
`ApiException` e sessão expirada), `lib/pdv` (terminal, configuração do caixa, escolha de API principal ou reserva), `lib/widgets`
(fundo, gráfico de barras, leitor de código, relógio), `lib/tema.dart` e `lib/aparencia.dart` (tema claro/escuro, `CoresGerentAll`).

### Padrões das telas

- Tela de lista usa o mixin `Carregavel` (`carregar`, `estado`, tratamento de erro e de sessão expirada) e `TabelaDeRelatorio`.
- Mensagens da API chegam em português e são mostradas como estão (`avisarErro`).
- Teclas do PDV: **Enter** confirma/sim e **Esc** volta/não em toda tela do caixa (`docs/MANUAL_DO_PDV.md`).
- Testes: `MockClient` com rotas falsas, `theme: temaEscuro()`; fonte de teste (Ahem) é larga, então use `Expanded`/`Flexible`.

## 8. Pastas e arquivos úteis na raiz

`src`, `tests`, `database/mariadb` (estrutura e `atualizacoes/`), `frontend/gerentall_app`, `docs` (planos, manual do PDV, API reserva,
NFC-e), `scripts` (instalação e reserva), `Dockerfile`, `docker-compose.yml`, `CHANGELOG.md`, `README.md`, `SECURITY.md`.

## 9. Estado e próximos passos

- **Pronto e testado:** tudo o que está acima, mais as funções desta rodada (cobrança, extrato, inventário, vários caixas, base da NFC-e).
- **Fora do escopo por enquanto:** transmissão real da NFC-e para a SEFAZ (XML, assinatura, envio, QR-Code, DANFE, contingência
  offline, cancelamento e inutilização). Ver `docs/NFCE_PREPARACAO.md`.
- A branch ainda não foi enviada (sem push); o usuário decide quando subir e quando criar tag de versão.
