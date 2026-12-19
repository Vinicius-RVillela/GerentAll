# NFC-e: o que está pronto e o que falta

A NFC-e (nota fiscal do consumidor) tem duas partes: a **preparação** (dados, fila, numeração, telas) e a **transmissão**
para a SEFAZ (montar o XML, assinar com o certificado, enviar e tratar a resposta). Esta versão traz só a primeira.
**Nenhuma nota é autorizada, e o cupom do caixa continua sendo um comprovante sem valor fiscal.** A transmissão é paga
(certificado, homologação, biblioteca ou serviço de emissão) e ficou de fora de propósito.

## Como ligar

O módulo **NFC-e** nasce **desligado em todos os ramos** (Admin liga em *Ramo e módulos*). Desligado, nada muda: a venda
não entra em fila nenhuma, o CPF na nota é ignorado, as rotas `/api/nfce/*` respondem 403 e o menu não mostra a tela.

## O que já funciona (ligado o módulo)

| O quê | Como é |
| --- | --- |
| Fila de notas | Toda venda finalizada entra como **Pendente**, uma nota por venda. Reenviar a mesma venda não duplica. Vendas da contingência (número a partir de 900000) não entram. |
| A venda nunca falha por causa da nota | O registro na fila é "melhor esforço": se der erro, a venda fecha igual, o erro vai para o log e o cupom sai normal. |
| CPF na nota (opcional) | `cpfNaNota` na venda. Validado **antes** de fechar a venda (CPF inválido volta para o caixa). Fica só no documento fiscal, mascarado (`***.982.247-**`) nas telas e nunca vai para auditoria nem para log. |
| Painel da NFC-e | Dados da empresa que faltam, CSC, certificado digital (validade), produtos sem NCM, transmissor e contagem por situação. |
| Prévia da nota | Para cada venda: itens com NCM, CFOP, CST/CSOSN e PIS/COFINS já resolvidos e **o que falta no cadastro** (produto sem NCM, serviço, dados da empresa). |
| Numeração | Contador por (ambiente, série), **compartilhado por todos os caixas**. O número só nasce na hora de transmitir, dentro da trava da nota, e volta atrás se a gravação falhar. Rejeição guarda o número: tentar de novo reutiliza o mesmo. Validado com 8 emissões simultâneas no MariaDB. |
| Chave de acesso | `ChaveDeAcesso.Montar(...)`: 44 dígitos com modelo 65, série, número, CNPJ e dígito verificador (módulo 11). |
| Auditoria | Cada tentativa de transmissão grava `NFCE_TRANSMISSAO` (sem CPF). |
| Cupom | O cupom (`GET /api/pdv/vendas/{n}/cupom`) traz `nfce` com a situação e o texto "NFC-e pendente…", e continua dizendo "Sem valor fiscal". |
| Telas | *NFC-e* no menu (só gestão, só com o módulo ligado): painel, fila com filtro, prévia e o botão **Emitir**. |

### O botão Emitir hoje

`POST /api/nfce/documentos/{id}/emitir` responde **409** com a explicação ("A transmissão da NFC-e para a SEFAZ ainda
não está disponível nesta versão…"). Nesse caminho **nenhum número é gasto e nada muda na nota**. Quando o transmissor
existir, as mesmas regras valem na ordem: transmissor configurado → empresa e itens sem pendência → numera → transmite
(fora da trava) → grava o resultado.

## O que falta (a parte da SEFAZ)

1. **Transmissor real** (`ITransmissorFiscal`): montar o XML da NFC-e (layout 4.00), assinar (XMLDSig com o certificado A1),
   enviar ao web service da UF, ler o retorno (autorizada, rejeitada, denegada).
2. **QR-Code e DANFE NFC-e** (usa o CSC e o ID do CSC, que já ficam em `loja_config`; a API nunca devolve o CSC).
3. **Contingência offline** da NFC-e (tipo de emissão 9) e a retransmissão depois.
4. **Cancelamento** (evento) e **inutilização** de numeração. A entidade já aceita `Cancelar` (justificativa de 15+ caracteres),
   mas falta o evento na SEFAZ.
5. **Data e hora com fuso** da UF na chave e no XML, e a tabela de CFOP/CST por operação além do Simples Nacional básico.
6. **Teste em homologação** com a empresa real (a SEFAZ de cada estado tem as suas particularidades).

## Como ligar um transmissor de verdade

1. Implementar `ITransmissorFiscal` (`Nome`, `Configurado`, `Motivo`, `TransmitirAsync(PedidoDeEmissao)`). O pedido já traz
   documento, ambiente, série, número, chave de 44 dígitos, CPF do consumidor, empresa, itens e total. Devolver
   `Autorizada(protocolo, quando)`, `Rejeitada(motivo)`, `EmContingencia(motivo)` ou `Indisponivel(motivo)`.
2. Trocar o registro em `Program.cs` (`ITransmissorFiscal → TransmissorNaoConfigurado`) pela implementação nova.
3. Configurar o certificado no **servidor** (nunca no banco nem na tela):

```json
"Nfce": { "Certificado": { "Caminho": "/etc/gerentall/certificado.pfx", "Senha": "…" } }
```

   (ou as variáveis `Nfce__Certificado__Caminho` e `Nfce__Certificado__Senha`). A API só diz se está configurado, até
   quando vale e o problema, sem mostrar caminho nem senha.

Só `Autorizar(protocolo)` deixa uma nota autorizada, e o banco também confere (CHECKs: protocolo de 15 dígitos se e
somente se Autorizada ou Cancelada).

## Banco de dados

`database/mariadb/atualizacoes/2026-12-25_nfce_base.sql` (idempotente): módulo `Nfce` no CHECK de `modulo`, tabelas
`documento_fiscal` (uma por venda, números e chaves únicos) e `numeracao_nfce`. A mesma estrutura está em `01_estrutura.sql`.

## LGPD

- O CPF na nota é opcional, pedido só se a pessoa quiser, e fica **apenas** no documento fiscal (`cpf_consumidor`).
- Aparece sempre mascarado; não entra em auditoria, log nem cupom.
- Como a nota fiscal é documento tributário, a retenção segue a exigência fiscal (em regra, 5 anos) e não o prazo comum
  do cadastro de clientes. Definir a política de descarte junto com o contador antes de emitir de verdade.
- Por minimização, o **caixa ainda não pergunta o CPF**: a API aceita `cpfNaNota`, mas a tela do PDV só vai coletá-lo
  quando existir emissão real (não faz sentido guardar um dado pessoal para uma nota que não sai).
