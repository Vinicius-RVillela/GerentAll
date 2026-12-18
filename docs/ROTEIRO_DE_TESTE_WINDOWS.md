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
- [ ] Informe nome e e-mail do administrador e **anote a senha** que aparece no fim.
- [ ] A janela termina com "Pronto: GerentAll ... instalado". O Windows pode perguntar sobre rede: marque só **Rede privada**.
- [ ] Menu Iniciar > GerentAll tem os atalhos **GerentAll** e **GerentAll PDV**.
- [ ] `services.msc`: **GerentAllApi** e **MariaDB** em execução, início automático.
- [ ] Reinicie o computador: os dois serviços sobem sozinhos.

## 2. Gestão

- [ ] Abra **GerentAll** e entre com o administrador. Início abre.
- [ ] Cadastre uma categoria, um fornecedor e dois produtos (um com preço de R$ 10,00).
- [ ] Dê entrada de estoque (Estoque > Entrada) de 20 unidades.
- [ ] Cadastre um cliente **Maria** e, em Fiado, marque "Pode comprar no fiado", limite R$ 500,00, prazo 30 dias.
- [ ] Ramo e módulos: **Fiado e contas a receber** aparece ligado.

## 3. Caixa (PDV)

- [ ] Abra **GerentAll PDV**, registre o computador (Terminais, na gestão, gera o código de 6 números) e entre como operador.
- [ ] Abra o caixa com R$ 100,00.
- [ ] Venda comum em dinheiro com troco; a gaveta mostra o valor certo.
- [ ] Venda para **Maria** (F4): F10, tecla **F** (Fiado) de R$ 10,00 → venda fecha. Em Contas a receber aparece a conta.
- [ ] Venda para Maria dividida: R$ 4,00 em dinheiro e o resto no fiado.
- [ ] Fiado acima do limite (ex.: R$ 600,00): pede a senha do gerente; com a senha certa passa, com a errada não.
- [ ] Tecle Esc nas telas: volta/não. Enter: confirma/sim.

## 4. Contas a receber

- [ ] Gestão > Contas a receber: aparece a conta de Maria em aberto.
- [ ] Abra a conta, receba **parte** em Pix: saldo cai e a situação vira Parcial.
- [ ] Receba o resto em **dinheiro** com o caixa aberto: o dinheiro esperado do caixa sobe o mesmo valor.
- [ ] Receba em dinheiro com o caixa **fechado** (feche antes): o sistema recusa com "Abra o caixa".
- [ ] Estorne um recebimento (com motivo): o saldo volta.
- [ ] (Opcional) Mude a data do computador para depois do vencimento: a conta aparece como vencida, a simulação mostra multa e juros, e Maria fica suspensa depois da tolerância.

## 5. Atualizar

- [ ] Rode o `INSTALAR.bat` do **mesmo** zip de novo: termina sem erro, os dados continuam (produtos, Maria, contas) e há um backup em `C:\ProgramData\GerentAll\backups`.

## 6. Desinstalar

- [ ] `C:\ProgramData\GerentAll\desinstalar.ps1` (botão direito > Executar com o PowerShell): remove serviço e atalhos; o banco só some se pedir.

## Se algo falhar

Anote: o passo, a mensagem na tela e, se der, o que o Visualizador de Eventos (Windows Logs > Application, fonte GerentAllApi) mostra. Leve também o arquivo `C:\ProgramData\GerentAll\logs\` se existir.
