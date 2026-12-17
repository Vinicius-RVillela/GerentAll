/// As teclas do caixa (PDV), mostradas no F1 e na barra de baixo.
library;

/// Uma tecla e o que ela faz. [emBreve]: já reservada, chega numa próxima versão.
class TeclaDoCaixa {
  const TeclaDoCaixa(this.tecla, this.funcao, {this.emBreve = false});

  final String tecla;
  final String funcao;
  final bool emBreve;
}

/// Um grupo do mapa de teclas ("Na venda", "No pagamento").
class GrupoDeTeclas {
  const GrupoDeTeclas(this.titulo, this.teclas);

  final String titulo;
  final List<TeclaDoCaixa> teclas;
}

/// As teclas do caixa. Mudou uma tecla na tela? Mude aqui também.
const mapaDeTeclas = [
  GrupoDeTeclas('Na venda', [
    TeclaDoCaixa('Enter', 'Lança o produto digitado'),
    TeclaDoCaixa('0 a 9', 'Código de barras ou código do produto'),
    TeclaDoCaixa('*', 'Quantidade antes do código: 3*789… ou 0,350*12'),
    TeclaDoCaixa('F1', 'Ajuda: este mapa de teclas'),
    TeclaDoCaixa('F2', 'Buscar produto pelo nome'),
    TeclaDoCaixa('F3', 'Identificar ou trocar o cliente'),
    TeclaDoCaixa('F4', 'Mudar a quantidade do item escolhido'),
    TeclaDoCaixa('F5', 'Repetir o item escolhido (mais 1)'),
    TeclaDoCaixa('F6', 'Cancelar o item escolhido'),
    TeclaDoCaixa('F7', 'Desconto no item escolhido (com a senha do gerente)'),
    TeclaDoCaixa('Ctrl + D', 'Desconto na venda toda (com a senha do gerente)'),
    TeclaDoCaixa('Ctrl + L', 'Conferência: a compra até agora em letra grande para o cliente'),
    TeclaDoCaixa('Delete', 'Cancelar o item escolhido (o mesmo que F6)'),
    TeclaDoCaixa('F8', 'Cancelar a venda inteira'),
    TeclaDoCaixa('F9', 'Consultar o preço sem lançar'),
    TeclaDoCaixa('F10', 'Pagamento: receber e finalizar'),
    TeclaDoCaixa('F11', 'Ver a última venda (número, total e troco)'),
    TeclaDoCaixa('F12', 'Fechar o caixa (contar a gaveta)'),
    TeclaDoCaixa('↑ ↓', 'Escolher o item na lista'),
    TeclaDoCaixa('Page Up / Page Down', 'Pular 10 itens na lista'),
    TeclaDoCaixa('Home / End', 'Primeiro / último item (com o campo vazio)'),
    TeclaDoCaixa('+', 'Mais 1 no item escolhido (com o campo vazio)'),
    TeclaDoCaixa('-', 'Menos 1 no item escolhido (com o campo vazio)'),
    TeclaDoCaixa('Ctrl + Q', 'Sair (a seta): relatório de vendas do turno, salvar e voltar'),
  ]),
  GrupoDeTeclas('Gaveta, espera e cupom', [
    TeclaDoCaixa('Ctrl + S', 'Sangria: tirar dinheiro da gaveta'),
    TeclaDoCaixa('Ctrl + U', 'Suprimento: reforçar o troco'),
    TeclaDoCaixa('Ctrl + O', 'Pôr a venda em espera / retomar (caixa livre)'),
    TeclaDoCaixa('Ctrl + R', 'Reimprimir o cupom (a última venda ou pelo número)'),
  ]),
  GrupoDeTeclas('No cliente', [
    TeclaDoCaixa('Enter', 'Sim, o cliente tem código: digitar o código'),
    TeclaDoCaixa('Esc', 'Não tem código: buscar pelo CPF (de novo: sem cliente)'),
    TeclaDoCaixa('Delete', 'Tirar o cliente da venda'),
  ]),
  GrupoDeTeclas('No pagamento', [
    TeclaDoCaixa('D', 'Dinheiro'),
    TeclaDoCaixa('P', 'Pix'),
    TeclaDoCaixa('B', 'Débito'),
    TeclaDoCaixa('C', 'Crédito'),
    TeclaDoCaixa('V', 'Vale'),
    TeclaDoCaixa('Enter', 'Confirma o valor (vazio: o que falta)'),
    TeclaDoCaixa('Delete', 'Tira o último pagamento'),
    TeclaDoCaixa('Esc', 'Volta para a venda'),
  ]),
  GrupoDeTeclas('Em breve', [
    TeclaDoCaixa('Ctrl + E', 'Emitir a NFC-e com o CPF na nota', emBreve: true),
    TeclaDoCaixa('Ctrl + K', 'Vender fiado (contas a receber, na versão 2.5)', emBreve: true),
    TeclaDoCaixa('Ctrl + P', 'Ler o peso da balança', emBreve: true),
  ]),
];

/// As teclas que aparecem na barra de baixo do caixa.
const teclasDaBarra = [
  ('F1', 'Ajuda'),
  ('F2', 'Buscar'),
  ('F3', 'Cliente'),
  ('F4', 'Quantidade'),
  ('F6', 'Cancelar item'),
  ('F7', 'Desconto'),
  ('F8', 'Cancelar venda'),
  ('F9', 'Preço'),
  ('F10', 'Pagamento'),
  ('F12', 'Fechar caixa'),
  ('Ctrl+L', 'Conferência'),
  ('Ctrl+O', 'Espera'),
];
