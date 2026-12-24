# Histórico de versões

O formato segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e
as versões seguem o [versionamento semântico](https://semver.org/lang/pt-BR/).

## [Não lançado]

Já está no código (branch de desenvolvimento), mas ainda sem versão publicada.

### Novo

- **Botão de atualizar no Windows:** Configurações > Procurar atualizações (só o Admin, no computador do servidor) baixa
  o pacote, confere a assinatura e instala, pedindo a permissão de administrador. Exige os caixas fechados. Se a versão
  nova não subir, programas, banco e serviço voltam como estavam.
- **Botão de atualizar no PDV (Linux e Windows):** no menu de configuração (Ctrl+G), **Procurar atualização**. O caixa
  baixa pelo servidor da loja, só com o turno fechado, confere a assinatura com a chave que tem na própria pasta e
  guarda a versão anterior. O PDV nunca passa na frente do servidor.
- **Cobrança do fiado:** a tela de cobrança lista os vencidos, mostra o total a cobrar hoje e deixa a mensagem pronta
  para copiar.
- **Extrato do cliente:** compras, fiado, recebimentos e estornos, com o saldo devedor correndo, para copiar e imprimir.
- **Inventário (contagem do estoque):** abre a contagem, conta produto por produto, confere as diferenças e aplica como
  ajustes de estoque. Cancelar não mexe no saldo.
- **Vários caixas:** criar, renomear e desativar caixas. Cada computador nasce no caixa escolhido, cada caixa tem o seu
  turno, e o fiado recebido em dinheiro entra no caixa aberto escolhido.
- **Base da NFC-e (módulo "NFC-e", desligado de fábrica em todos os ramos):**
  - cada venda entra numa **fila de notas** como "pendente" (uma nota por venda, sem duplicar no reenvio);
  - **CPF na nota** opcional: conferido antes de a venda fechar, guardado só na nota, mascarado nas telas e fora do log
    e da auditoria;
  - **numeração** por ambiente e série, um contador só para todos os caixas, que só gasta número ao transmitir;
  - **prévia** da nota (NCM, CFOP, CST/CSOSN, PIS/COFINS e o que falta no cadastro), painel da situação (empresa, CSC,
    certificado digital A1, produtos sem NCM) e tela de gestão;
  - o cupom do caixa passa a dizer "NFC-e pendente" e continua **sem valor fiscal**.
  Veja [docs/NFCE_PREPARACAO.md](docs/NFCE_PREPARACAO.md).
- Menu: a tela **NFC-e** só aparece para a gestão e só com o módulo ligado.
- **Importar planilha (CSV) de produtos e de clientes** (Admin e Gerente): a conferência lê e confere o arquivo sem
  gravar nada, liga as colunas pelos nomes (dá para trocar), mostra o erro de cada linha e só então importa.
  - Não altera nem duplica o que já existe (produto por código de barras ou nome; cliente por CPF ou nome).
  - O estoque da planilha entra como entrada de estoque inicial; categorias novas são criadas (ou recusadas).
  - Cliente sem endereço usa o endereço padrão informado na tela; o saldo antigo do fiado **não** é importado.
  - Lê o CSV do Excel em português (UTF-8 ou Windows-1252, `;`, vírgula nos centavos). Até 5.000 linhas por arquivo.
  - Auditoria só com contagens (nunca nomes ou CPF). Veja [docs/IMPORTAR_PLANILHA.md](docs/IMPORTAR_PLANILHA.md).
  Não há leitura direta do banco de outro sistema: exporta-se para CSV e importa-se aqui. O guia
  [docs/EXPORTAR_DADOS_PARA_O_GERENTALL.md](docs/EXPORTAR_DADOS_PARA_O_GERENTALL.md) ensina a exportar de Firebird, SQL Server,
  MySQL/MariaDB, PostgreSQL, SQLite, Oracle, Access, DBF e planilhas (testados: MySQL/MariaDB e SQLite).

### Fiado: o que faltava do plano

- **Devolução de item vendido no fiado abate a dívida** (antes o cliente continuava devendo o valor inteiro, e a tela
  mandava devolver o dinheiro). Primeiro abate o que ele ainda deve daquela venda; só o resto volta para ele. A tela
  mostra os dois valores, e o extrato, o fluxo de caixa e a auditoria acompanham. A migração
  `2026-12-27_devolucao_abate_fiado.sql` cria as colunas. **Devoluções feitas antes desta versão não são refeitas:**
  confira em Contas a receber as vendas no fiado que tiveram devolução.
- **Devolução em dinheiro sai do caixa:** a tela mostra de qual caixa o dinheiro sai (com mais de um aberto, pede
  para escolher) e a retirada fica gravada como sangria ligada à devolução, já descontada no fechamento. Sem caixa
  aberto ou sem dinheiro suficiente na gaveta, nada é registrado. **Não lance mais uma sangria à parte para a
  devolução**, senão o valor sai duas vezes. Devoluções antigas não são refeitas. Migração
  `2026-12-28_devolucao_sai_do_caixa.sql`.
- **Corrigido:** o banco recusava a sangria de um dinheiro que tinha entrado como fiado recebido (a mesma migração).
- A janela de **Lançar conta a receber** avisa que o lançamento fica registrado, mas não conta como venda no
  resultado.
- O **módulo Fiado não desliga** (nem pela troca de ramo) enquanto houver conta em aberto.
- **Resultado do período:** multa e juros recebidos passam a somar no resultado; o fiado recebido no cartão ou no Pix
  paga a taxa da forma; e a tela mostra, só como informação, quanto foi vendido e recebido no fiado.

### Corrigido

Achados no teste manual no Windows 11 e na revisão do código:

- **Instalador do Windows ao atualizar:** o serviço agora para **antes** do backup; se algo falhar, o banco volta junto
  com os programas; reinstalar não religa mais o celular coletor nem volta as portas para o padrão.
- **Backup pelo programa dava erro 500**: o nome do arquivo não cabia na auditoria (a coluna passou a 120
  caracteres; a migração `2026-12-26_auditoria_entidade_id.sql` faz isso em quem já tem o banco).
- **Atualizador do Linux**: não falha mais quando o script de atualização do banco já se registrou.
- **Caixa (PDV) no computador**: um clique com o mouse fora do campo deixava o teclado sem responder (teclas F,
  `P`, `Enter` e `Esc`, inclusive na janela "Venda concluída"). `Ctrl+K` não diz mais que o fiado "chega na 2.5".
- O backup feito **antes de conferir a contingência** não aparecia na lista (não dava para baixar nem restaurar) e
  nunca era apagado.
- **Importação**: NCM que perdeu o zero da frente é completado; produto com código não duplica um de mesmo nome sem
  código; mensagens sem o "(Parameter 'x')".
- **LGPD**: a lista de clientes mostra o CPF mascarado (o número inteiro só no editar).
- **Margens**: produto sem preço de custo aparece como "Sem custo", não mais com 100% de margem.
- Erro inesperado da API em português; limite de crédito com centavos; "Situação" legível no tema claro; terminais
  revogados escondidos; a cópia do backup sempre termina em `.sql.gz`; no Windows o aviso do Restaurar não manda mais
  rodar script de Linux.
- **Numeração da NFC-e**: a conferência contra o banco real achou um deadlock entre dois caixas e um erro de leitura
  por snapshot no MariaDB novo, que os testes em memória não mostravam. Usa agora uma instrução só e isolamento
  READ COMMITTED.

### Documentação

- README (português e inglês) reorganizado para o dono do comércio, com a seção **Estado e limites**, o convite a
  comércios-piloto e o **Aviso de responsabilidade e suporte** (software "como está", conforme a Licença Apache 2.0).

### Limites desta versão

- **A primeira atualização para a 2.5 continua manual** (instalador do zip novo): as versões anteriores não têm o
  atualizador do Windows nem o do PDV. Quem estiver num pré-lançamento (rc) também instala a 2.5.0 pelo zip.
- **A NFC-e não emite.** Não há transmissão para a SEFAZ (XML, assinatura com certificado A1, envio, QR-Code, DANFE,
  contingência offline, cancelamento e inutilização). O botão **Emitir** responde com a explicação e não gasta número.
- O PDV ainda não pergunta o CPF na nota: a API já aceita, e o caixa só vai coletar o dado quando a emissão existir.
- A numeração foi conferida com 8 emissões simultâneas num MariaDB de verdade (números de 1 a 8, sem repetir).

## [2.5.0-rc.1] - em teste

Pré-lançamento: vira a 2.5.0 depois que o roteiro de teste no Windows
([docs/ROTEIRO_DE_TESTE_WINDOWS.md](docs/ROTEIRO_DE_TESTE_WINDOWS.md)) passar.

### Novo

- **Windows 10 e 11:** os programas de gestão e do PDV rodam no Windows, e o zip
  `gerentall-<versão>-windows-x64.zip` instala tudo (MariaDB, banco, a API como
  serviço do Windows, menu Iniciar) com o `INSTALAR.bat`. Rodar de novo
  atualiza no lugar: o banco ganha backup antes e, se a versão nova não subir, a
  anterior volta sozinha. Segredos ficam em `C:\ProgramData\GerentAll\config`,
  só para administradores e para a conta do serviço.
- **Fiado e contas a receber (módulo Fiado):** o cliente ganha liberação,
  limite de crédito e prazo. No caixa, "Fiado" (tecla F) vira conta a receber do
  cliente, junto com a venda na mesma transação; passar do limite pede a senha
  do gerente. Recebimento parcial ou total com multa (até 2%, uma vez) e juros
  (até 1% ao mês, proporcionais aos dias); o gerente pode dispensar os encargos
  e estornar um recebimento no mesmo dia, com motivo. Cliente com conta vencida
  além da tolerância fica suspenso. Fiado recebido em dinheiro entra no
  dinheiro esperado do caixa. Tela nova: **Contas a receber**.

### Limites desta versão

- **O servidor e a API do GerentAll foram pensados para um servidor Linux.**
  No Windows eles funcionam (serviço do Windows), mas a **API reserva, a
  contingência e a réplica do banco são só para Linux**.
- O fiado não funciona na API reserva (contingência): o caixa precisa do saldo
  do cliente na API principal.
- A atualização pelo botão do programa continua sendo do Linux; no Windows,
  rode o `INSTALAR.bat` do zip novo.

## [2.0.0] - 2026-12-17

A 2.0 deixa o GerentAll de ser só "de mercadinho" e separa o caixa do resto.
Quem atualiza da 1.0 vê o sistema como antes: todos os produtos continuam como
produto, o ramo começa em "Mercado ou mercearia" e os módulos continuam ligados.

### Novo

- **GerentAll PDV:** programa só do caixa, separado do programa de gestão.
  Entra com o código do operador, registra o computador com um código de 6
  números gerado pelo Admin (Terminais) e guarda o registro no chaveiro do
  sistema. Manual: [docs/MANUAL_DO_PDV.md](docs/MANUAL_DO_PDV.md).
- **API reserva:** se a API principal não responde, o PDV troca para a reserva
  sozinho (faixa amarela "Usando API reserva") e volta só entre vendas, depois
  de 60 segundos de principal estável. Cada venda, sangria e suprimento leva uma
  chave de idempotência, então nada duplica quando a resposta se perde.
- **Reserva com banco próprio (contingência):** cobre a queda do servidor
  inteiro. A principal gera uma cópia do banco a cada hora e a reserva a
  restaura. Durante a queda a reserva aceita só as operações de caixa e numera
  as vendas a partir de 900.000. Na volta, o conferidor importa o que a reserva
  vendeu pela chave de idempotência e abre pendências para o que não bateu
  (estoque, preço, número repetido, pacote adulterado). Guia:
  [docs/API_RESERVA.md](docs/API_RESERVA.md).
- **Qualquer negócio:** ramo do negócio (mercado, loja, oficina, salão,
  serviços...) com módulos que ligam e desligam, unidades de medida
  configuráveis e cadastro de **produto ou serviço**.
- **Resultado (DRE gerencial)**, **fluxo de caixa** com projeção, **relatório
  por operador** (dia, semana e mês) e **fechamentos de caixa** com 2ª via.
- **Auditoria** com cadeia de hash: cada registro guarda o hash do anterior, e
  a tela confere se a sequência continua inteira.
- **Telas de gestão novas:** Empresa e módulos, Unidades, Terminais,
  Auditoria, Contingência (exportar, conferir e resolver pendências),
  Resultado, Fluxo de caixa, Operadores e Fechamentos.
- **Instalação:** o zip traz o PDV (`instalar-pdv.sh` para computadores só de
  caixa), a instalação da reserva (`instalar-reserva.sh`), a cópia horária do
  banco (`exportar-replica.sh` e `sincronizar-reserva.sh`) e a conferência da
  volta (`conferir-contingencia.sh`). A Release publica também o pacote `pdv`.

### Mudou

- O programa de gestão deixou de oferecer o botão do PDV: o caixa é o GerentAll
  PDV.
- A unidade de medida deixou de ser uma lista fixa: vem do cadastro de Unidades.
- Os dois programas Linux passam a precisar de `libsecret-1-0` e de um
  chaveiro rodando (o instalador cuida disso).
- O nome do programa nas janelas é "GerentAll" e "GerentAll PDV".

### Banco

Os scripts de `database/mariadb/atualizacoes/` do `2026-12-18` ao `2026-12-22`
são idempotentes. Testados num MariaDB descartável: uma 1.0 atualizada (duas
vezes seguidas) fica com a mesma estrutura de uma instalação nova (927 itens
comparados entre colunas, índices, gatilhos, rotinas, views e restrições).

### Limites conhecidos

- A **NFC-e** ainda não é emitida; o **fiado** fica para a 2.5.
- O PDV não se atualiza pelo botão: para atualizar, rode o `instalar-pdv.sh` do
  zip novo (o registro do terminal e os endereços ficam). O programa de gestão
  e a API continuam com o botão "Procurar atualizações".
- Na reserva com banco próprio, terminal revogado depois da última cópia ainda
  funciona lá, e terminal pareado depois dela recebe 403, até a próxima cópia.
- **Ainda não testado em máquina real:** o serviço do systemd e o chaveiro
  (Secret Service) numa sessão limpa, o PDV em um Linux Mint 21 de verdade e a
  janela do PDV com a impressora térmica.
- O arquivo do pacote de contingência exportado pela tela tem todas as vendas
  da queda, sem criptografia: guarde-o como guardaria um backup.

## [1.0.0]

Primeira versão estável: cadastros, estoque por lote e validade, NF-e por XML,
contas a pagar, relatórios, coletor de celular, backup do banco, instalador e
atualização pelo botão, e a primeira versão do PDV dentro do programa.
Veja a [Release v1.0.0](https://github.com/Vinicius-RVillela/GerentAll/releases/tag/v1.0.0).
