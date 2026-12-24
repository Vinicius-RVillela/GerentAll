# Roteiro de teste no Windows 11

Para testar o **GerentAll 2.5 (pré-lançamento)** num Windows 11 de verdade, antes de usar na loja.
Marque cada item. Se algo falhar, anote a mensagem exata e o passo.

> O servidor e a API do GerentAll foram pensados para um servidor Linux. No Windows eles funcionam, mas
> **não há API reserva, contingência nem réplica**: não teste isso aqui.

## Antes

- [ ] Windows 10 (1809+) ou 11, 64 bits, com a conta de administrador.
- [ ] Zip `gerentall-<versão>-windows-x64.zip` e o arquivo `.sha256` na mesma pasta.
- [ ] Confira o hash (PowerShell): `(Get-FileHash .\gerentall-*-windows-x64.zip -Algorithm SHA256).Hash` deve ser igual ao do `.sha256`.

## 1. Instalar

- [ ] Descompacte o zip (clique direito > Extrair tudo) e dê duplo clique em `INSTALAR.bat`; aceite o pedido de administrador.
- [ ] Informe nome e e-mail do administrador e **anote a senha** que aparece no fim. A janela espera você apertar Enter: só feche depois de anotar.
- [ ] A janela termina com "Pronto: GerentAll ... instalado". O Windows pode perguntar sobre rede: marque só **Rede privada**.
- [ ] Menu Iniciar > GerentAll tem os atalhos **GerentAll** e **GerentAll PDV**.
- [ ] `services.msc`: **GerentAllApi** e **MariaDB** em execução, início automático.
- [ ] Reinicie o computador e **espere uns 2 minutos** (a API sobe em início automático atrasado, depois do MariaDB): os dois serviços sobem sozinhos.

## 2. Gestão

- [ ] Abra **GerentAll** e entre com o administrador. Início abre.
- [ ] Cadastre uma categoria, um fornecedor e dois produtos (um com preço de R$ 10,00).
- [ ] Dê entrada de estoque no produto de R$ 10,00: Estoque > clique no produto > **+ Entrada**, **100 unidades** (precisa de estoque para o teste do fiado acima do limite).
- [ ] Cadastre um cliente **Maria** e, em Fiado, marque "Pode comprar no fiado", limite R$ 500,00, prazo 30 dias.
- [ ] Ramo e módulos: **Fiado e contas a receber** aparece ligado.
- [ ] **Importar planilha (CSV do Excel):** no Excel em português, abra `docs/exemplos/produtos.csv`, salve como *CSV (separado por
      vírgulas)* e, em Produtos > **Importar planilha**, escolha o arquivo. A conferência mostra 8 novos e nenhum problema;
      importe e confira os 8 produtos, o estoque do queijo (8,5) e que "Feijão" e "Pão francês (kg)" estão com acento certo.
      Importe de novo: tudo "já existe" e nada duplica. Repita com `clientes.csv` (informe um endereço padrão) em Clientes.

## 3. Caixa (PDV)

- [ ] Abra **GerentAll PDV**, registre o computador (Terminais, na gestão, gera o código de 6 números) e entre como operador.
- [ ] Abra o caixa com R$ 100,00.
- [ ] Venda comum em dinheiro com troco; a gaveta mostra o valor certo.
- [ ] Venda para **Maria** (**F3**, ou Enter na pergunta "O cliente possui código?" e digite o código dela): F10, tecla **F** (Fiado) de R$ 10,00 → venda fecha. Em Contas a receber aparece a conta.
- [ ] Venda para Maria dividida: R$ 4,00 em dinheiro e o resto no fiado.
- [ ] Fiado acima do limite (ex.: 60 unidades de R$ 10,00 = R$ 600,00): pede a senha do gerente; com a senha certa passa, com a errada não.
- [ ] Ao concluir a venda no fiado, a janela mostra "NO FIADO" e quanto ainda cabe, em vez de troco 0,00.
- [ ] Feche o caixa (F12): as contas batem e o relatório vai para a impressora padrão **sem abrir o Bloco de notas**. Se a padrão for "Microsoft Print to PDF", o Windows pergunta onde salvar: é esperado.
- [ ] Tecle Esc nas telas: volta/não. Enter: confirma/sim.

## 4. Contas a receber

- [ ] Gestão > Contas a receber: aparece a conta de Maria em aberto.
- [ ] Abra a conta, receba **parte** em Pix: saldo cai e a situação vira Parcial.
- [ ] Receba o resto em **dinheiro** com o caixa aberto: o dinheiro esperado do caixa sobe o mesmo valor.
- [ ] Receba em dinheiro com o caixa **fechado** (feche antes): o sistema recusa com "Abra o caixa".
- [ ] Estorne um recebimento (com motivo): o saldo volta.
- [ ] Receba em Pix **e** em dinheiro: nenhum dos dois dá erro (era o erro "An error occurred while processing your request" do pacote anterior).
- [ ] (Opcional) Mude a data do computador para depois do vencimento: a conta aparece como vencida, a simulação mostra multa e juros, e Maria fica suspensa depois da tolerância.
- [ ] Devolução em dinheiro: Clientes > Devoluções > Nova devolução, numa venda paga em dinheiro. A tela diz de qual caixa sai; depois de registrar, o fechamento do PDV (F12) mostra a sangria "Devolução da venda nº …" e o valor esperado já vem descontado.
- [ ] Com o caixa fechado, a devolução em dinheiro é recusada; por Pix, passa.

## 5. Atualizar

- [ ] Rode o `INSTALAR.bat` do **mesmo** zip de novo: termina sem erro, os dados continuam (produtos, Maria, contas) e há um backup em `C:\ProgramData\GerentAll\copias-do-instalador`.

O botão de atualizar só dá para testar de ponta a ponta quando houver uma versão publicada **mais nova** que a instalada (o CI testa com versões de mentira). Quando houver:

- [ ] Entre no Windows com um usuário que **não** é administrador (ou com o UAC ligado) e use Configurações > Procurar atualizações > Baixar e instalar: o Windows pede a permissão; o programa fecha, instala e reabre com o resultado.
- [ ] Repita e **negue** a permissão: aparece o aviso de que nada mudou e o programa reabre.
- [ ] Com um caixa aberto, o botão recusa e manda fechar.

## 6. Desinstalar

- [ ] `C:\ProgramData\GerentAll\desinstalar.ps1` (botão direito > Executar com o PowerShell): remove serviço e atalhos; o banco só some se pedir. A janela mostra o resultado e espera Enter.
- [ ] (Opcional) Com `-ApagarDados` e depois instalar de novo: a reinstalação funciona sem pedir a senha do root (ela fica em `C:\ProgramData\GerentAll-MariaDB`).

## 7. PDV em outro computador (opcional)

- [ ] (Com versão mais nova publicada) No PDV, Ctrl+G > **Procurar atualização**, com o caixa fechado: baixa, fecha e reabre na versão nova. Com o caixa aberto, recusa.

- [ ] Rede marcada como **Privada**. No outro computador, no PDV, o endereço da API é `https://<IP do computador principal>:5281` (a 5280 só atende o próprio computador). Anote se o PDV aceita o certificado da rede da loja ou se precisa importá-lo antes.

## Se algo falhar

Anote: o passo, a mensagem na tela e, se der, o que o Visualizador de Eventos (Windows Logs > Aplicativo, fonte **GerentAllApi**, registrada pelo instalador) mostra.
