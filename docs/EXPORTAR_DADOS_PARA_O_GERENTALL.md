# Como exportar os dados do seu sistema atual para o GerentAll

Guia para tirar **produtos e clientes** do sistema que você usa hoje (uma planilha, um programa com "Exportar para Excel"
ou o banco de dados dele) e deixá-los num arquivo que a tela **Importar planilha** do GerentAll aceita. Como a importação
funciona por dentro, e o que ela recusa, está em [IMPORTAR_PLANILHA.md](IMPORTAR_PLANILHA.md).

> **O que foi testado de verdade.** As consultas e os comandos de **MySQL/MariaDB** e **SQLite** abaixo foram executados,
> e os arquivos que eles geraram foram lidos pela conferência do GerentAll (aspas, polegada, `;` dentro do nome,
> acentos e decimais com vírgula, tudo certo). Os de **SQL Server, PostgreSQL, Firebird, Oracle, Access e DBF** seguem a
> documentação oficial de cada ferramenta e **não foram executados aqui**. Por isso, em qualquer banco: **faça o primeiro
> teste com 10 linhas**. A conferência do GerentAll mostra tudo antes de gravar qualquer coisa.

## Sumário

1. [Antes de começar](#1-antes-de-começar)
2. [O arquivo que o GerentAll espera](#2-o-arquivo-que-o-gerentall-espera)
3. [Descubra de onde vêm os seus dados](#3-descubra-de-onde-vêm-os-seus-dados)
4. [A consulta-modelo e como adaptá-la ao seu banco](#4-a-consulta-modelo-e-como-adaptá-la-ao-seu-banco)
5. [Passo a passo por banco e por ferramenta](#5-passo-a-passo-por-banco-e-por-ferramenta)
   - [DBeaver (qualquer banco, com janelas)](#51-dbeaver-qualquer-banco-com-janelas)
   - [MySQL e MariaDB](#52-mysql-e-mariadb)
   - [SQL Server](#53-sql-server)
   - [PostgreSQL](#54-postgresql)
   - [Firebird](#55-firebird)
   - [SQLite](#56-sqlite)
   - [Oracle](#57-oracle)
   - [Access (.mdb, .accdb)](#58-access-mdb-accdb)
   - [dBase, Clipper e FoxPro (.dbf)](#59-dbase-clipper-e-foxpro-dbf)
   - [Excel, LibreOffice e Google Planilhas](#510-excel-libreoffice-e-google-planilhas)
   - [Sistema com "Exportar para Excel" ou sem acesso ao banco](#511-sistema-com-exportar-para-excel-ou-sem-acesso-ao-banco)
6. [Conferir e limpar o arquivo antes de importar](#6-conferir-e-limpar-o-arquivo-antes-de-importar)
7. [Se a conferência reclamar](#7-se-a-conferência-reclamar)
8. [Segurança e privacidade (LGPD)](#8-segurança-e-privacidade-lgpd)
9. [O que não dá para trazer](#9-o-que-não-dá-para-trazer)
10. [Precisa de ajuda?](#10-precisa-de-ajuda)

---

## 1. Antes de começar

Dez minutos aqui evitam a maior parte dos problemas.

1. **Faça um backup do GerentAll**, se ele já tem dados da loja: *Configurações → Backup e restauração → Fazer backup
   agora*. A importação nunca altera o que já existe, mas backup é de graça.
2. **Trabalhe numa cópia quando os dados estão num arquivo.** Se o sistema antigo guarda tudo em um arquivo (Firebird
   `.fdb`, Access `.mdb`, SQLite, DBF), **feche o programa da loja, copie o arquivo para outra pasta e use a cópia**.
   Abrir o arquivo original com outra ferramenta enquanto o sistema da loja está aberto pode corromper o banco.
3. **Banco em servidor (MySQL, SQL Server, PostgreSQL) não precisa parar.** Uma consulta `SELECT` só lê. Prefira um horário
   calmo e, se puder, use um usuário **somente leitura** (peça ao fornecedor do sistema).
4. **Nunca descubra senha de banco por tentativa.** Se você não tem usuário e senha, peça ao fornecedor do sistema ou a
   quem instalou. Tentar senhas padrão em sistema de terceiros pode violar o contrato e a lei.
5. **Comece com 10 linhas.** Exporte só 10 produtos e 10 clientes, importe, confira, e só então exporte tudo.

## 2. O arquivo que o GerentAll espera

- Um arquivo de **texto** (CSV), com os **nomes das colunas na primeira linha** e um produto (ou cliente) por linha.
- **Separador:** `;`, `,`, tabulação ou `|`. O GerentAll descobre sozinho.
- **Codificação:** UTF-8 (a melhor), Windows-1252 ("ANSI", o padrão do Excel antigo) ou UTF-16 ("Texto Unicode" do Excel).
  Os três são lidos com os acentos certos. **Planilha `.xlsx` não**: salve como CSV.
- Até **5.000 linhas** e 5 MB por arquivo. Mais que isso, divida em partes.

### Nomes de coluna: dê o nome certo e o GerentAll liga sozinho

Se a primeira linha usar estes nomes (maiúscula, acento, espaço e `_` não importam), cada campo é ligado à coluna
certa automaticamente. Com outros nomes, você liga à mão na tela de conferência.

**Produtos**

| Nome sugerido da coluna | Conteúdo | Obrigatório | Formato |
|---|---|---|---|
| `produto` | Nome do produto | sim | até 120 letras |
| `preco_de_venda` | Preço de venda | sim | `24,90` |
| `codigo_de_barras` | EAN-13 | não | só números, 13 dígitos válidos |
| `unidade` | Unidade de medida | não (vira UN) | `UN`, `KG`, `CX`, `L`, `FD`, `M`, `M2`, `PC`, `PAR`, `SC`, `H` |
| `preco_de_custo` | Custo | não | `18,50` |
| `estoque` | Quantidade em estoque hoje | não | `40` ou `8,500` |
| `estoque_minimo` | Mínimo para alerta | não | `10` |
| `categoria` | Nome da categoria | não | texto (não o código) |
| `ncm` | NCM fiscal | não | 8 números |

**Clientes**

| Nome sugerido da coluna | Conteúdo | Obrigatório | Formato |
|---|---|---|---|
| `nome` | Nome do cliente | sim | até 150 letras |
| `cpf` | CPF | não | com ou sem pontos; 11 dígitos |
| `cep`, `rua`, `numero`, `complemento`, `bairro`, `cidade`, `uf` | Endereço | veja nota | `cep` com 8 números |
| `limite_de_credito` | Limite do fiado | não | `500,00` |
| `prazo_dias` | Prazo do fiado | não | 1 a 120 |
| `desconto` | Desconto fixo do cliente | não | `5` ou `5%` |

*Endereço:* o cadastro do GerentAll exige endereço. Cliente sem endereço na planilha só entra se você preencher o
**endereço padrão** na tela de importação (ele vale só para essas linhas).

### As cinco regras de ouro do formato

1. **Número com vírgula decimal e sem separador de milhar:** `24,90`, `8,500`, `1250`. Nunca `1.250` para dizer "mil duzentos e
   cinquenta" nem para dizer "um vírgula vinte e cinco": o ponto sozinho é ambíguo. O GerentAll lê `1.250` como **1250**
   (como no Brasil) e **avisa** na conferência, mas o certo é não deixar dúvida. Isto pega principalmente **estoque em kg**
   exportado com três casas (`8.500`): sem a vírgula, entraria 8.500 kg em vez de 8,5 kg.
2. **Código de barras, CPF, CEP e NCM são texto, não número.** Número perde o zero da frente (`01001000` vira `1001000`)
   e vira notação científica no Excel (`7,89E+12`, o código se perde para sempre). Exporte como texto ou formate a coluna
   como **Texto** antes de salvar.
3. **Só o que está ativo.** Produto descontinuado e cliente inativo só poluem o cadastro novo.
4. **Vazio é vazio.** Onde não há dado, deixe a célula vazia. Nada de `NULL`, `-` ou `0` no lugar de um preço que você não
   sabe.
5. **Categoria pelo nome.** Sistemas antigos guardam um código de grupo; junte com a tabela de grupos para exportar o nome
   (a consulta-modelo abaixo já faz isso).

## 3. Descubra de onde vêm os seus dados

Responda na ordem e pare na primeira que servir.

**a) O sistema tem "Exportar para Excel" ou "Gerar CSV/TXT" nos relatórios de produtos e de clientes?**
Use. Vá direto para a seção [5.11](#511-sistema-com-exportar-para-excel-ou-sem-acesso-ao-banco).

**b) Seus dados já estão numa planilha?** Vá para a seção [5.10](#510-excel-libreoffice-e-google-planilhas).

**c) O sistema usa um banco de dados e você (ou o fornecedor) tem acesso a ele?** Descubra qual:

| Sinal que você vê | Banco |
|---|---|
| Arquivo `.fdb` ou `.gdb` na pasta do sistema, ou serviço "Firebird" | Firebird |
| Serviço "SQL Server (SQLEXPRESS)" ou "SQL Server (MSSQLSERVER)", arquivos `.mdf` | SQL Server |
| Serviço "MySQL" ou "MariaDB", pasta `data` com subpastas, porta 3306 | MySQL ou MariaDB |
| Serviço "postgresql-x64-NN", porta 5432 | PostgreSQL |
| Arquivo `.mdb` ou `.accdb` | Access |
| Arquivo `.db`, `.sqlite`, `.sqlite3` ou `.s3db` | SQLite |
| Vários arquivos `.dbf` (`PRODUTOS.DBF`, `CLIENTES.DBF`...), às vezes com `.cdx` ou `.fpt` | dBase, Clipper ou FoxPro |
| Arquivos `.db` com `.px` (Paradox) | Paradox (veja a [seção 5.9](#59-dbase-clipper-e-foxpro-dbf): abra no LibreOffice se conseguir; senão peça ao fornecedor) |

Para ver os serviços do Windows: tecle **Windows + R**, digite `services.msc` e procure pelos nomes acima. Para ver
em que porta o banco escuta: no Prompt de Comando, `netstat -ano | findstr LISTENING`.

**d) Nada disso?** Peça ao fornecedor do sistema uma "lista de produtos e clientes em Excel ou CSV". É um pedido comum.
Veja a [seção 5.11](#511-sistema-com-exportar-para-excel-ou-sem-acesso-ao-banco).

## 4. A consulta-modelo e como adaptá-la ao seu banco

Em todos os bancos a ideia é a mesma: uma consulta `SELECT` que devolve **uma linha por produto, com as colunas já
nomeadas como o GerentAll espera**. A consulta abaixo é do MySQL/MariaDB (a que foi testada). Você troca os nomes das
tabelas e das colunas pelos do seu sistema e ajusta a sintaxe pela tabela seguinte.

```sql
SELECT
  COALESCE(p.cod_barras, '')                      AS codigo_de_barras,
  p.descricao                                     AS produto,
  p.un                                            AS unidade,
  REPLACE(p.preco_venda, '.', ',')                AS preco_de_venda,
  COALESCE(REPLACE(p.preco_custo, '.', ','), '')  AS preco_de_custo,
  REPLACE(p.estoque, '.', ',')                    AS estoque,
  COALESCE(REPLACE(p.est_min, '.', ','), '')      AS estoque_minimo,
  COALESCE(g.nome, '')                            AS categoria,
  COALESCE(p.ncm, '')                             AS ncm
FROM produtos p
LEFT JOIN grupos g ON g.id = p.grupo_id
WHERE p.ativo = 1
ORDER BY p.descricao;
```

E a de clientes:

```sql
SELECT
  c.nome                                       AS nome,
  COALESCE(c.cpf_cnpj, '')                     AS cpf,
  COALESCE(c.cep, '')                          AS cep,
  COALESCE(c.endereco, '')                     AS rua,
  COALESCE(c.numero, '')                       AS numero,
  COALESCE(c.bairro, '')                       AS bairro,
  COALESCE(c.cidade, '')                       AS cidade,
  COALESCE(c.uf, '')                           AS uf,
  COALESCE(REPLACE(c.limite, '.', ','), '')    AS limite_de_credito
FROM clientes c
WHERE c.ativo = 1
ORDER BY c.nome;
```

O que cada parte faz:

- `AS codigo_de_barras`, `AS produto`...: **dá à coluna o nome que o GerentAll reconhece**. Escreva os apelidos sem
  acento e sem aspas, para funcionar em qualquer banco.
- `REPLACE(preco, '.', ',')`: transforma o número em texto com **vírgula decimal** (regra de ouro 1).
- `COALESCE(x, '')`: troca "sem valor" (`NULL`) por vazio. Sem isso, algumas ferramentas escrevem a palavra `NULL` no
  arquivo.
- `LEFT JOIN grupos`: traz o **nome** da categoria no lugar do código.
- `WHERE ativo = 1`: só os ativos. O nome da coluna e o valor mudam de sistema para sistema (`ativo`, `situacao = 'A'`,
  `inativo = 0`, `status`...).

### Como descobrir os nomes das tabelas e das colunas

Você precisa saber em que tabela estão os produtos. Liste as tabelas, ache a dos produtos e olhe algumas linhas.

| | Listar as tabelas | Ver as colunas de uma tabela | Ver 10 linhas |
|---|---|---|---|
| **MySQL/MariaDB** | `SHOW TABLES;` | `DESCRIBE produtos;` | `SELECT * FROM produtos LIMIT 10;` |
| **SQL Server** | `SELECT name FROM sys.tables;` | `EXEC sp_help 'produtos';` | `SELECT TOP 10 * FROM produtos;` |
| **PostgreSQL** | `\dt` (no `psql`) ou `SELECT tablename FROM pg_tables WHERE schemaname='public';` | `\d produtos` | `SELECT * FROM produtos LIMIT 10;` |
| **Firebird** | `SELECT RDB$RELATION_NAME FROM RDB$RELATIONS WHERE RDB$SYSTEM_FLAG = 0;` | `SHOW TABLE produtos;` (no `isql`) | `SELECT FIRST 10 * FROM produtos;` |
| **SQLite** | `.tables` (no `sqlite3`) | `.schema produtos` | `SELECT * FROM produtos LIMIT 10;` |
| **Oracle** | `SELECT table_name FROM user_tables;` | `DESC produtos` | `SELECT * FROM produtos FETCH FIRST 10 ROWS ONLY;` |

No **DBeaver** (seção 5.1) basta expandir a árvore do banco: as tabelas e as colunas aparecem na tela, e um duplo clique
na tabela mostra os dados. É o jeito mais fácil.

### Tradução da consulta para cada banco

| O que fazer | MySQL / MariaDB | SQL Server | PostgreSQL | Firebird | SQLite | Oracle |
|---|---|---|---|---|---|---|
| **Número com vírgula** | `REPLACE(preco, '.', ',')` | `REPLACE(CAST(preco AS VARCHAR(20)), '.', ',')` | `REPLACE(preco::text, '.', ',')` | `REPLACE(CAST(preco AS VARCHAR(20)), '.', ',')` | `REPLACE(printf('%.2f', preco), '.', ',')` | `TO_CHAR(preco, 'FM999999990D00', 'NLS_NUMERIC_CHARACTERS='',.''')` |
| **Vazio no lugar de NULL** | `COALESCE(x, '')` | `COALESCE(x, '')` | `COALESCE(x, '')` | `COALESCE(x, '')` | `COALESCE(x, '')` | deixe o `NULL` (no Oracle vazio e NULL são a mesma coisa) |
| **Primeiras 10 linhas (teste)** | `... LIMIT 10` | `SELECT TOP 10 ...` | `... LIMIT 10` | `SELECT FIRST 10 ...` | `... LIMIT 10` | `... FETCH FIRST 10 ROWS ONLY` |
| **CPF que perdeu o zero** (guardado como número) | `LPAD(cpf, 11, '0')` | `RIGHT('00000000000' + CAST(cpf AS VARCHAR(11)), 11)` | `LPAD(cpf::text, 11, '0')` | `LPAD(CAST(cpf AS VARCHAR(11)), 11, '0')` | `substr('00000000000' \|\| cpf, -11)` | `LPAD(cpf, 11, '0')` |

Observações:

- **SQLite:** `printf('%.2f', NULL)` devolve `0.00`, não `NULL`: um custo vazio vira `0,00`. O GerentAll aceita (custo 0 = "não
  informado" e fica com custo zero). Para deixar vazio de verdade use `CASE WHEN preco_custo IS NULL THEN '' ELSE REPLACE(printf('%.2f',
  preco_custo), '.', ',') END`.
- **Quantidade com três casas** (kg, litro): troque `%.2f` por `%.3f` no SQLite e use o tipo da coluna nos outros
  bancos. Quantidade em unidade inteira (`UN`) pode sair como `40` ou `40,000`: tanto faz.
- **Só use o `LPAD` do CPF** se o sistema guardou o CPF como número e você viu CPFs com menos de 11 dígitos. Se a coluna é
  `CPF/CNPJ` misturados, deixe como está: o cliente com CNPJ (14 dígitos) entra **sem CPF**, com um aviso, e o CPF malformado é recusado.
- **Nomes que o sistema antigo guarda em colunas separadas** (nome e sobrenome): junte na consulta. `CONCAT(nome, ' ',
  sobrenome)` no MySQL/PostgreSQL/SQL Server 2012+; `nome + ' ' + sobrenome` no SQL Server; `nome || ' ' || sobrenome` no
  Firebird, SQLite, PostgreSQL e Oracle.
- **Unidade escrita de outro jeito** (`UNID`, `Und.`, `Quilo`, `Lt`): sem problema, o GerentAll entende as variações
  comuns de UN, KG, L, M, CX, PC, FD e SC. Unidade que ele não conhece (`ROLO`, `DUZIA`) é recusada com o nome na
  mensagem: cadastre a unidade na tela **Unidades** (menu *Sistema*, só o Admin) antes e importe de novo.

## 5. Passo a passo por banco e por ferramenta

### 5.1 DBeaver (qualquer banco, com janelas)

O [DBeaver](https://dbeaver.io/) (edição Community, gratuita) conecta em quase todos os bancos e exporta para CSV por
menus. É o caminho mais simples para quem não quer usar linha de comando, e serve para Firebird, SQL Server, MySQL,
MariaDB, PostgreSQL, SQLite, Oracle e outros.

1. Instale o DBeaver no computador **onde está o banco** (ou em outro computador da rede, se o banco aceita conexão de lá).
2. **Nova conexão** (ícone de tomada com `+`): escolha o banco. Preencha servidor (`localhost` se é o mesmo computador),
   porta, nome do banco, usuário e senha. Na primeira vez ele oferece **baixar o driver** do banco: aceite.
   - Para banco em arquivo (SQLite, Firebird local): aponte para o arquivo **da cópia** (seção 1, item 2).
   - Firebird: se os acentos saírem estragados depois, ajuste o *charset* da conexão para `WIN1252` ou `ISO8859_1` (o
     usual nos sistemas antigos) ou `UTF8` (nos novos).
3. Abra um **editor SQL** (`Ctrl + ]`) na conexão, cole a consulta da seção 4 adaptada e execute (`Ctrl + Enter`).
   Confira a grade de resultado: as colunas devem ter os nomes da tabela da seção 2.
4. Clique com o botão direito na grade de resultado → **Exportar dados** (*Export data*) → **CSV** → *Próximo*.
5. Nas opções de formato (os nomes podem variar um pouco conforme a versão):

   | Opção | Valor |
   |---|---|
   | Delimitador (*Delimiter*) | `;` |
   | Cabeçalho (*Header*) | `top` (no topo) |
   | Caractere de aspas (*Quote character*) | `"` |
   | Aspas sempre (*Quote always*) | desativado (ou *strings*) |
   | Texto para nulo (*NULL string*) | vazio |
   | Formatar números (*Format numbers*) | **desmarcado** |

6. Na página de saída: **codificação UTF-8**, escolha a pasta e o nome (`produtos.csv`) e conclua.
7. Repita a consulta de clientes e exporte `clientes.csv`.

### 5.2 MySQL e MariaDB

**Testado.** Duas formas. Nas duas, troque `servidor`, `usuario` e `banco` pelos seus.

**Forma A: pelo cliente `mysql` (funciona de qualquer computador da rede, o arquivo sai no computador onde você roda).**
Salve a consulta de produtos como `produtos.sql` e rode:

```bash
mysql -h servidor -u usuario -p --default-character-set=utf8mb4 banco < produtos.sql > produtos.txt
```

No Windows, no Prompt de Comando, é igual (o `mysql.exe` fica na pasta `bin` do MySQL/MariaDB). O arquivo sai **separado por
tabulação**, com os nomes das colunas na primeira linha. Se quiser, renomeie para `produtos.csv`: o GerentAll aceita
`.txt` e `.csv`.

Cuidados (do modo em lote do `mysql`): não coloca aspas em nada; escreve a barra invertida dobrada (`\\`) e troca tabulação e
quebra de linha dentro do texto por `\t` e `\n`. Nome de produto com barra invertida é raro, mas se existir, use a forma B
ou o DBeaver. Aspas `"` e `;` no nome (como `Tubo 3/4" PVC`) funcionam normalmente.

**Forma B: `INTO OUTFILE` (gera um CSV completo, mas no computador do servidor).** O arquivo é gravado **no disco do
servidor do banco**, numa pasta que o MySQL permite (veja `SHOW VARIABLES LIKE 'secure_file_priv';`), e o usuário precisa do
privilégio `FILE`. O arquivo não pode existir antes. Como o `SELECT ... INTO OUTFILE` não escreve o cabeçalho, ele vai numa
primeira consulta com `UNION ALL`:

```sql
SELECT 'codigo_de_barras', 'produto', 'unidade', 'preco_de_venda', 'preco_de_custo',
       'estoque', 'estoque_minimo', 'categoria', 'ncm'
UNION ALL
SELECT
  COALESCE(p.cod_barras, ''), p.descricao, p.un,
  REPLACE(p.preco_venda, '.', ','),
  COALESCE(REPLACE(p.preco_custo, '.', ','), ''),
  REPLACE(p.estoque, '.', ','),
  COALESCE(REPLACE(p.est_min, '.', ','), ''),
  COALESCE(g.nome, ''), COALESCE(p.ncm, '')
FROM produtos p
LEFT JOIN grupos g ON g.id = p.grupo_id
WHERE p.ativo = 1
INTO OUTFILE '/var/lib/mysql-files/produtos.csv'
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '"'
LINES TERMINATED BY '\r\n';
```

O `ESCAPED BY '"'` é o que faz uma aspa dentro do texto sair dobrada (`""`), o padrão do CSV. No Windows o caminho é algo como
`'C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/produtos.csv'` (use barras normais `/`). Depois, copie o arquivo do
servidor para o computador do GerentAll.

**MySQL Workbench:** na grade de resultado, o botão **Export recordset to an external file** grava em CSV, com cabeçalho.
Escolha o separador `;` e `UTF-8`.

### 5.3 SQL Server

Não testado aqui. Em todas as formas, antes de usar a consulta, troque `LIMIT`, `COALESCE` e `REPLACE` pela tradução da
tabela da seção 4 (`REPLACE(CAST(preco AS VARCHAR(20)), '.', ',')`).

**Forma A: assistente de exportação do SSMS (recomendada, com janelas).**

1. No **SQL Server Management Studio**, clique com o botão direito no banco → **Tarefas** (*Tasks*) → **Exportar dados**
   (*Export Data*).
2. *Fonte de dados*: **SQL Server Native Client** (ou *Microsoft OLE DB Driver*), servidor e banco já preenchidos.
3. *Destino*: **Destino de arquivo simples** (*Flat File Destination*). Escolha o arquivo (`produtos.csv`). Marque
   **Unicode** ou, em *Página de código*, escolha **65001 (UTF-8)**. *Qualificador de texto*: `"`. Marque **Nomes de
   coluna na primeira linha de dados**.
4. *Especificar uma consulta SQL*: cole a consulta de produtos adaptada.
5. Em *Configurar destino de arquivo simples* → **Editar mapeamentos/Colunas**, deixe o **delimitador de coluna** como
   **ponto e vírgula** (`;`) e o de linha como `{CR}{LF}`. Conclua.

**Forma B: PowerShell (sem instalar nada além do que o Windows traz).** Cole num arquivo `exportar.ps1` e execute. Troque
`servidor`, `banco` e a consulta. `Integrated Security=True` usa o seu login do Windows; para usuário e senha do SQL, use
`User Id=usuario;Password=senha` no lugar.

```powershell
$cn = New-Object System.Data.SqlClient.SqlConnection "Server=servidor\SQLEXPRESS;Database=banco;Integrated Security=True"
$cmd = $cn.CreateCommand()
$cmd.CommandText = Get-Content ".\produtos.sql" -Raw
$tabela = New-Object System.Data.DataTable
(New-Object System.Data.SqlClient.SqlDataAdapter $cmd).Fill($tabela) | Out-Null
$tabela | Select-Object * -ExcludeProperty RowError, RowState, Table, ItemArray, HasErrors |
  Export-Csv -Path ".\produtos.csv" -Delimiter ";" -NoTypeInformation -Encoding UTF8
```

O `Export-Csv` coloca tudo entre aspas e dobra as aspas internas, o que o GerentAll lê normalmente.

**Forma C: `sqlcmd` (linha de comando).** Não escreve aspas e o cabeçalho vem com uma linha de tracinhos; por isso, ponha o
cabeçalho na própria consulta com `UNION ALL` (como na forma B do MySQL), comece o arquivo `.sql` com `SET NOCOUNT ON;` e
troque `;` por `,` nos nomes dos produtos (`REPLACE(descricao, ';', ',')`):

```bat
sqlcmd -S servidor\SQLEXPRESS -d banco -E -i produtos.sql -o produtos.csv -s ";" -W -h -1 -f 65001
```

`-E` usa o login do Windows (ou `-U usuario -P senha`), `-W` tira espaços à direita, `-h -1` desliga o cabeçalho do
`sqlcmd` (o seu vem do `UNION ALL`) e `-f 65001` grava em UTF-8. Se os acentos saírem errados, abra o arquivo no Bloco de
Notas e use *Salvar como* → codificação **UTF-8** (ou deixe como está: o GerentAll também lê Windows-1252).

### 5.4 PostgreSQL

Não testado aqui. O `psql` tem o comando `\copy`, que grava o arquivo **no computador onde você roda o `psql`** e cuida das aspas:

```bash
psql -h servidor -U usuario -d banco -c "\copy (SELECT COALESCE(p.cod_barras,'') AS codigo_de_barras, p.descricao AS produto, p.un AS unidade, REPLACE(p.preco_venda::text,'.',',') AS preco_de_venda, COALESCE(REPLACE(p.preco_custo::text,'.',','),'') AS preco_de_custo, REPLACE(p.estoque::text,'.',',') AS estoque, COALESCE(REPLACE(p.est_min::text,'.',','),'') AS estoque_minimo, COALESCE(g.nome,'') AS categoria, COALESCE(p.ncm,'') AS ncm FROM produtos p LEFT JOIN grupos g ON g.id = p.grupo_id WHERE p.ativo ORDER BY p.descricao) TO 'produtos.csv' WITH (FORMAT csv, HEADER true, DELIMITER ';', ENCODING 'UTF8')"
```

O `\copy` precisa estar **numa linha só**. Se preferir, guarde a consulta num arquivo e use o DBeaver (5.1) ou o
**pgAdmin** (rode a consulta, botão **Download as CSV** na grade, com separador `;` e aspas `"`).

### 5.5 Firebird

Não testado aqui. Firebird é o banco de muitos sistemas de comércio brasileiros. Ele guarda **tudo num só arquivo**
(`.fdb`), então valem os cuidados da seção 1, item 2: **feche o sistema da loja e trabalhe numa cópia do arquivo**, ou
conecte pelo servidor Firebird como o sistema faz.

- **O caminho mais simples é o DBeaver (5.1)**, escolhendo *Firebird* na conexão. Ele baixa o driver (Jaybird). Usuário e
  senha são os do sistema (pergunte ao fornecedor).
- Na consulta, lembre das diferenças do Firebird: sem `LIMIT` (use `SELECT FIRST 10 ...`), texto de conversão com
  `CAST(x AS VARCHAR(20))` e junção de texto com `||`.
- **Acentos estragados** (`Ã§`, `Ã£`): o arquivo foi gravado em outra codificação. Mude o *charset* da conexão (`WIN1252`,
  `ISO8859_1` ou `UTF8`) até o texto ficar certo na grade.
- Se você já usa uma ferramenta própria de Firebird (como o IBExpert), ela também exporta o resultado de uma consulta para
  CSV; use as mesmas opções da tabela da seção 5.1 (separador `;`, cabeçalho, aspas, UTF-8).

### 5.6 SQLite

**Testado.** Se o sistema guarda os dados num arquivo `.db`/`.sqlite` (feche o sistema e use a cópia), use o `sqlite3` (vem
no Linux/macOS e pode ser baixado para Windows em [sqlite.org/download](https://www.sqlite.org/download.html), no pacote
*sqlite-tools*):

```bash
sqlite3 -header -csv -separator ';' copia_do_banco.db < produtos.sql > produtos.csv
```

O `-csv` coloca entre aspas o que precisa (texto com `;` ou `"`) e dobra as aspas internas. Salve a consulta de produtos
como `produtos.sql` usando a tradução do SQLite da seção 4 (`REPLACE(printf('%.2f', preco), '.', ',')`).

### 5.7 Oracle

Não testado aqui (raro em comércio pequeno). No **SQL Developer**: rode a consulta, clique com o botão direito na grade →
**Exportar** → formato **csv**, delimitador `;`, delimitador de texto `"`, cabeçalho marcado, codificação **UTF-8**. A
tradução de números está na tabela da seção 4.

### 5.8 Access (.mdb, .accdb)

Não testado aqui. **Feche o sistema da loja e trabalhe numa cópia do arquivo.**

1. Abra a cópia no Microsoft Access.
2. Para trocar os nomes das colunas e juntar a categoria: **Criar → Design de Consulta**, feche a janela de tabelas, vá em
   **Modo SQL** e cole uma consulta como a da seção 4 (no Access o apelido usa `AS`, o `COALESCE` é `Nz(x, '')`, e para o
   número com vírgula use `Format(preco, "0.00")`, que no Access em português já sai com vírgula). Salve a consulta
   como `produtos_para_gerentall`.
3. Clique na consulta salva, **Dados Externos → Arquivo de Texto** (*Text File*) → **Delimitado** → *Avançar*.
4. Escolha **Ponto e vírgula**, marque **Incluir nomes de campo na primeira linha** e **Qualificador de texto** `"`.
5. Em **Avançado...**, na **Página de código**, escolha **Unicode (UTF-8)** e conclua.

### 5.9 dBase, Clipper e FoxPro (.dbf)

Não testado aqui. Cada tabela é um arquivo `.dbf` (`PRODUTOS.DBF`, `CLIENTES.DBF`...). **Feche o sistema e trabalhe em cópias.**

1. Abra o `.dbf` no **LibreOffice Calc** (*Arquivo → Abrir*). Ele pergunta o **conjunto de caracteres**: sistemas em DOS
   costumam usar **Europa Ocidental (DOS/OS2-850)**; os do Windows, **Windows-1252**. Teste até os acentos aparecerem
   certos na tela de visualização.
2. Renomeie as colunas na primeira linha para os nomes da seção 2 e **apague as colunas que não serve**.
3. Se a categoria está em outro `.dbf` (grupos), traga o nome com `PROCV` (*VLOOKUP*) ou digite à mão se são poucas.
4. **Arquivo → Salvar como → Texto CSV**, marque **Editar configurações de filtro**, e escolha **UTF-8**, delimitador de
   campo `;`, delimitador de texto `"` e **Salvar conteúdo da célula como mostrado** (assim o número sai com vírgula, como
   na tela).
5. Antes de salvar, selecione as colunas de **código de barras, CPF, CEP e NCM** e formate como **Texto**, senão o zero da
   frente se perde.

### 5.10 Excel, LibreOffice e Google Planilhas

- **Excel em português:** *Arquivo → Salvar como → CSV (separado por vírgulas)* (a lista de separador do Windows em português
  é `;`, então sai com `;` e com vírgula nos decimais: ótimo). Também serve **CSV UTF-8 (delimitado por vírgulas)**.
  Antes de salvar, formate as colunas de código de barras, CPF, CEP e NCM como **Texto** (*Formatar Células → Texto*).
  Se o Excel já mostrou `7,89E+12` num código, o número se perdeu: digite de novo ou traga do sistema original.
  "Texto Unicode (.txt)" também funciona.
- **LibreOffice Calc:** *Arquivo → Salvar como → Texto CSV*, marque **Editar configurações de filtro**, UTF-8, `;`, `"`
  e **Salvar conteúdo da célula como mostrado**.
- **Google Planilhas:** *Arquivo → Fazer download → Valores separados por vírgula (.csv)*. Dependendo da configuração
  regional da planilha, os decimais saem com ponto (`24.9`) ou com vírgula. Os dois são lidos, mas um ponto sozinho pode ser
  [ambíguo](#as-cinco-regras-de-ouro-do-formato) (`8.500`): olhe os avisos da conferência e, na dúvida, formate a
  coluna como texto com vírgula antes de baixar.
- Na planilha, **uma linha de cabeçalho só**, sem linhas de título, sem células mescladas e sem linha de total no fim.

### 5.11 Sistema com "Exportar para Excel" ou sem acesso ao banco

1. Procure nos **relatórios** ou no **cadastro** do sistema por *Exportar*, *Gerar Excel*, *Gerar CSV/TXT*, *Lista de preços*,
   *Posição de estoque* ou *Relação de clientes*. Exporte **com todas as colunas**, só dos ativos.
2. Abra o arquivo no Bloco de Notas (não no Excel) para ver o separador e a codificação, e depois siga a seção 6.
3. Se o arquivo veio como `.xls` ou `.xlsx`, abra no Excel/LibreOffice e salve como CSV (seção 5.10).
4. **Se o sistema não exporta nada e você não tem acesso ao banco**, escreva ao fornecedor pedindo "uma planilha (CSV ou Excel)
   com os produtos ativos (código de barras, descrição, unidade, preço de venda, preço de custo, estoque, estoque
   mínimo, grupo e NCM) e os clientes ativos (nome, CPF, endereço, limite)". Dados da sua loja são seus.
5. Último recurso: o GerentAll já **importa o XML da NF-e de compra** dos seus fornecedores (*Notas de entrada → Importar XML da NF-e*), o
   que cadastra os produtos que você realmente compra, com custo e código de barras, ou o cadastro à mão.

## 6. Conferir e limpar o arquivo antes de importar

Faça isto com o arquivo de 10 linhas e depois com o completo.

1. **Abra no Bloco de Notas** (não no Excel, que reformata na hora). Confira:
   - a **primeira linha** tem os nomes das colunas;
   - os **acentos** estão certos (`Feijão`, não `FeijÃ£o` nem `Feij�o`). Se estiverem estragados, a exportação saiu em
     outra codificação: refaça escolhendo UTF-8;
   - os decimais têm **vírgula** (`24,90`) e o código de barras é uma sequência de 13 números, sem `E+`;
   - não há a palavra `NULL` nem `(null)` em lugar nenhum.
2. **Conte as linhas.** O número de linhas do arquivo (menos o cabeçalho) deve bater com o de produtos ativos do sistema
   antigo. O GerentAll mostra "N linhas" na conferência.
3. **Olhe os extremos:** produto com preço `0`, preço absurdo (`24900,00` em vez de `24,90`), estoque negativo, nome vazio.
   O sistema antigo pode ter esses defeitos; é a chance de corrigir.
4. **Duplicados:** o mesmo código de barras em duas linhas, ou o mesmo nome sem código de barras. O GerentAll recusa a
   segunda ocorrência e diz a linha.
5. **Importe as 10 linhas** em *Produtos → Importar planilha*, veja a conferência e o resultado e abra um produto para
   conferir preço, unidade e estoque. Só então importe tudo. Como o que já existe é pulado, importar o arquivo completo
   depois não duplica as 10 do teste.

## 7. Se a conferência reclamar

| O que aparece | Causa provável | O que fazer |
|---|---|---|
| "Falta indicar a coluna de: Nome do produto, Preço de venda" | Os nomes da primeira linha não foram reconhecidos | Escolha as colunas nos campos da tela, ou renomeie o cabeçalho pelos nomes da seção 2 |
| Tudo numa coluna só, ou colunas trocadas | Separador diferente dentro do texto, ou texto sem aspas com `;` | Exporte com aspas (DBeaver, `INTO OUTFILE`, `psql \copy`, `sqlite3 -csv`) ou troque o separador por tabulação |
| "Preço de venda inválido" | Texto no lugar do número, ou `R$` com símbolo estranho, ou milhar com espaço | Deixe só `24,90`. Veja a linha citada |
| "Falta o preço de venda" | Preço vazio ou coluna errada | Corrija na origem; produto sem preço não é importado |
| Acento estragado (`Ã£`, `�`) | Codificação errada na exportação | Exporte de novo em UTF-8 (ou Windows-1252) |
| "O código ... não é um EAN-13 válido; o produto entra sem código de barras" | Código interno curto, UPC de 12 dígitos, dígito verificador errado | O produto entra sem código; se importa, cadastre o código à mão depois |
| "O código de barras veio em notação científica" | O Excel estragou (`7,89E+12`) | Refaça a exportação com a coluna como texto |
| "O ... foi lido com o ponto como milhar (8500)" | `8.500` pode ser 8,5 | Use vírgula decimal e sem milhar na origem (regra 1 da seção 2) |
| "A unidade X não aceita fração" | Estoque `2,5` numa unidade `UN` | Corrija a unidade para `KG`/`L`... ou o estoque para inteiro |
| "Unidade desconhecida: ..." | Sigla que o GerentAll não tem (`ROLO`, `DUZIA`) | Cadastre a unidade na tela **Unidades** (menu *Sistema*) e importe de novo |
| "A categoria ... não existe (marque para criar...)" | A opção de criar categorias está desmarcada | Marque, ou crie a categoria antes |
| "CPF inválido (parece ter perdido o zero da frente...)" | CPF guardado como número (10 dígitos) | Exporte o CPF como texto, ou use o `LPAD` da seção 4 |
| "Falta o endereço (e nenhum endereço padrão foi informado)" | Cliente sem endereço no sistema antigo | Preencha o **endereço padrão** na tela de importação |
| "O arquivo não parece ser um CSV de texto" | Arquivo `.xlsx`, ou UTF-16 sem marca | Abra no Excel/LibreOffice e salve como CSV |
| "A coluna ... não existe no arquivo" | Você escolheu uma coluna e depois trocou o arquivo | Feche a janela e comece de novo com o arquivo certo |
| A importação "parou no meio" | Erro do banco (rede, disco, regra) | O que já entrou **ficou**. Corrija a causa e importe de novo: o que já existe é pulado |

## 8. Segurança e privacidade (LGPD)

- **O GerentAll nunca se conecta ao banco do seu sistema antigo.** Quem exporta é você, com as ferramentas acima; o
  GerentAll só lê o arquivo que você escolher. Isso é de propósito: não há senha do seu outro sistema guardada aqui.
- **O arquivo de clientes tem dados pessoais** (nome, CPF, endereço, limite de crédito). Trate como documento sigiloso:
  exporte **só as colunas necessárias**, guarde numa pasta com acesso restrito, **não envie por WhatsApp ou e-mail** e
  **apague o arquivo (e a cópia da lixeira) quando terminar**. Se alguém de fora fez a exportação, ela também deve apagar a
  cópia dela.
- **A tela mostra o CPF mascarado** (`***.982.247-**`) e a auditoria do GerentAll registra só **quantas** linhas entraram,
  nunca nomes ou CPFs.
- Se usar uma conta do banco, use uma **somente leitura** e peça para desativá-la depois.
- Não instale programas de origem desconhecida para "converter banco": DBeaver, `sqlite3`, `psql`, `mysql` e as ferramentas
  da própria Microsoft/Oracle baixadas dos sites oficiais bastam.
- **Cliente que pediu para ser esquecido** não deve ir para o arquivo: tire-o antes (direito de eliminação, art. 18 da
  LGPD).

## 9. O que não dá para trazer

| Dado | Situação | O que fazer |
|---|---|---|
| **Saldo devedor do fiado** | Não é importado: o fiado do GerentAll nasce das vendas e dos lançamentos dele | Depois de importar os clientes, lance cada dívida antiga em *Contas a receber → Lançar conta* (pede o código do cliente, valor e prazo) |
| **Histórico de vendas** | Não é importado | Guarde o relatório do sistema antigo; o GerentAll começa a contar a partir da virada |
| **Fornecedores** | Não há importação por planilha ainda | Cadastre (o CNPJ completa os dados pela BrasilAPI) ou importe a NF-e de compra |
| **Contas a pagar** | Não é importado | Lance as abertas à mão |
| **Preço por fornecedor, lote e validade** | Não é importado | Entram nas próximas compras (NF-e) e entradas de estoque |
| **Fotos e arquivos** | Não existem no cadastro | — |
| **Código de barras que não é EAN-13** (código interno curto, UPC) | O produto entra sem código | Cadastre à mão, ou imprima etiquetas EAN-13 |
| **Planilha `.xlsx` direto** | Ainda não | Salvar como CSV |
| **Conexão direta ao banco do sistema antigo** | Não existe; **é possível como etapa futura, somente leitura e com a consulta escolhida por você** | Exporte pelo guia acima |

## 10. Precisa de ajuda?

- Rode primeiro o teste com **10 linhas** (seção 1) e guarde a mensagem exata que a conferência mostrar.
- Para tirar dúvidas de um sistema específico, procure o **suporte do fornecedor do sistema antigo**: exportar a própria
  lista de produtos e clientes é um pedido que eles costumam atender.
- Para testar o GerentAll na sua loja com acompanhamento, veja [Quer testar na sua loja?](../README.md#quer-testar-na-sua-loja).
- Os arquivos de exemplo de produtos e de clientes, no formato certo, estão em [`docs/exemplos/`](exemplos/).
