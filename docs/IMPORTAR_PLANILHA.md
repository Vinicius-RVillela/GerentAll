# Importar produtos e clientes de uma planilha

Para quem já tem o cadastro em outro sistema ou numa planilha e não quer digitar tudo de novo. Serve para **produtos**
(com o estoque de abertura) e para **clientes**. Só Admin e Gerente importam.

O GerentAll **não lê o banco de dados de outro sistema**. O caminho é: exportar do sistema atual para uma planilha
(CSV) e importar aqui. A seção [Vindo de outro sistema ou banco](#vindo-de-outro-sistema-ou-banco) explica o porquê e
como exportar.

## Passo a passo

1. **Prepare o arquivo.** Na primeira linha, o nome de cada coluna; nas seguintes, um produto (ou cliente) por linha.
   No **Excel**: *Arquivo > Salvar como > CSV (separado por vírgulas)*. No **LibreOffice**: *Salvar como > Texto CSV*.
   O arquivo do Excel em português usa `;` entre as colunas e `,` nos centavos: o GerentAll entende. Planilha `.xlsx`
   direto ainda não: salve como CSV.
2. No GerentAll abra **Produtos** (ou **Clientes**) e clique em **Importar planilha**. Escolha o arquivo.
3. **Confira.** O sistema liga cada campo a uma coluna pelo nome (você pode trocar) e mostra, **sem gravar nada**:
   quantos vão entrar, quantos já existem e serão pulados, e quais linhas têm problema, com o número da linha e o motivo.
4. Corrija o arquivo e escolha de novo (ou importe só o que está certo) e clique em **Importar**.

Arquivos de exemplo para testar: [produtos.csv](exemplos/produtos.csv) e [clientes.csv](exemplos/clientes.csv).

## Produtos

Colunas reconhecidas (basta o nome parecido; maiúscula, acento e espaço não importam):

| Campo | Nomes aceitos (exemplos) | Obrigatório |
|---|---|---|
| Nome | Nome, Produto, Descrição, Item | sim |
| Preço de venda | Preço, Preço de venda, Valor, Venda | sim |
| Código de barras | Código de barras, EAN, GTIN, Barras | não |
| Unidade | Unidade, UN, Und, Medida (UN, KG, CX, L, FD, M, PC, PAR, SC...) | não (vira UN) |
| Preço de custo | Custo, Preço de custo | não |
| Estoque | Estoque, Quantidade, Qtd, Saldo | não |
| Estoque mínimo | Estoque mínimo, Mínimo | não |
| Categoria | Categoria, Grupo, Departamento, Seção | não |
| NCM | NCM | não |

Regras:

- **Nunca altera o que já existe.** Produto que já está no cadastro é pulado: pelo código de barras; sem código de
  barras, pelo nome (sem contar acento nem maiúscula). Linha **com** código também é pulada se o cadastro tiver um
  produto de mesmo nome **sem** código: se for o mesmo, cadastre o código nele à mão. Dá para importar o mesmo arquivo
  duas vezes sem duplicar nada.
- **Estoque da planilha** entra como uma *entrada de estoque inicial* (aparece no extrato do produto) e só se a unidade
  aceitar a quantidade (1,5 em UN é recusado). Dá para desmarcar e importar com o estoque zerado.
- **Categorias** que não existem são criadas (ou recusadas, se você desmarcar).
- **Código de barras** só vale se for um EAN-13 correto. Se não for (códigos internos curtos, UPC de 12 dígitos), o
  produto entra **sem código de barras** e a conferência avisa. Se o Excel transformou o código em `7,89E+12`, o
  número se perdeu: formate a coluna como **Texto** antes de salvar.
- O mesmo nome duas vezes no arquivo só entra se as duas linhas tiverem códigos de barras diferentes; se uma delas
  estiver sem código, a segunda é recusada (não dá para saber se são dois).
- **NCM com 7 dígitos** é o zero da frente que o Excel apagou: o sistema completa e avisa.
- Linha com problema não entra, mas **não impede as outras**. No fim, a lista das recusadas fica na tela.

## Clientes

| Campo | Nomes aceitos (exemplos) | Obrigatório |
|---|---|---|
| Nome | Nome, Cliente | sim |
| CPF | CPF, Documento | não |
| CEP, Rua, Número, Complemento, Bairro, Cidade, UF | os mesmos nomes (Rua ou Endereço; Cidade ou Município) | veja abaixo |
| Limite do fiado | Limite, Limite de crédito, Limite do fiado | não |
| Prazo do fiado | Prazo, Prazo em dias | não |
| Desconto | Desconto | não |

- O **cadastro exige endereço**. Quem não tem endereço na planilha é recusado, a menos que você preencha o **endereço
  padrão** (ex.: o da loja) na tela de importação: ele vale só para essas linhas, e a conferência marca quais.
- Cliente com **limite de fiado maior que zero** já entra com o fiado liberado.
- **Cliente que já existe é pulado**: pelo CPF; sem CPF, pelo nome (se for outra pessoa com o mesmo nome, cadastre à mão).
- **CPF inválido** recusa a linha. Documento com 14 dígitos (CNPJ) entra sem CPF, com aviso.
- O **CEP que perdeu o zero** da frente (`1001000`) é corrigido. O CPF que perdeu o zero **não** dá para corrigir:
  formate a coluna como Texto.
- Na tela, o CPF aparece só mascarado (`***.982.247-**`). A auditoria registra apenas as contagens, nunca nomes ou CPFs.
- **O saldo devedor antigo do fiado não é importado.** O fiado do GerentAll nasce das vendas e dos lançamentos do
  próprio sistema; o que o cliente já devia se lança à mão como *conta a receber*.

## Limites

- Até **5.000 linhas** e 5 MB por arquivo (divida arquivos maiores). Grava uns 10 ms por linha: 2.000 produtos levam
  cerca de 20 segundos, e a tela espera.
- Arquivos salvos pelo Excel em português costumam estar em Windows-1252 (ANSI) e não em UTF-8: o GerentAll tenta os dois.
- Se a importação parar no meio por um erro do banco, **o que já entrou fica** e a tela diz em que linha parou. Corrija
  e importe de novo: o que já existe é pulado.
- Fica registrado na auditoria quem importou, quando e quantos (nunca o conteúdo).

## Vindo de outro sistema ou banco

**Por que não há um botão "ligar ao banco do meu sistema atual"?**

- Cada sistema de mercado tem um banco diferente (Firebird, SQL Server, MySQL, o próprio arquivo do programa...), com
  tabelas e nomes que só o fabricante conhece. Ler direto sem conhecer aquilo gera dado trocado sem ninguém perceber.
- Mandar o servidor do GerentAll entrar no banco de outro sistema, com a senha dele, é um risco de segurança e pode
  estragar a base que está em uso na loja.
- A planilha tem uma vantagem: você **vê tudo antes de entrar**.

**O que fazer:** quase todo sistema tem *Exportar para Excel/CSV* nos relatórios de produtos e de clientes. Se não tem
e você (ou o suporte do sistema) tem acesso ao banco, uma consulta `SELECT` salva como CSV resolve. Troque os nomes das
colunas para os da tabela acima e importe.

**O passo a passo, por tipo de banco** (Firebird, SQL Server, MySQL/MariaDB, PostgreSQL, SQLite, Oracle, Access, DBF e
planilhas), com a consulta pronta, os comandos e os problemas mais comuns, está em
[EXPORTAR_DADOS_PARA_O_GERENTALL.md](EXPORTAR_DADOS_PARA_O_GERENTALL.md).

Uma conexão direta, **somente leitura e com a consulta escolhida por você**, é possível como etapa futura; ainda não
existe.
