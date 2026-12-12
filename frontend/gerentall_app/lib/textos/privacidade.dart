// RASCUNHO. Os dados entre colchetes precisam ser preenchidos, e os textos
// devem passar por revisão jurídica antes de o GerentAll ser vendido.

const String dataDosTextos = '12/12/2026';

/// Um trecho dos textos: título e parágrafos.
class Secao {
  const Secao(this.titulo, this.texto);
  final String titulo;
  final String texto;
}

const List<Secao> politicaDePrivacidade = [
  Secao('Quem cuida dos seus dados',
      'O GerentAll é fornecido por [NOME DA EMPRESA], CNPJ [CNPJ], que é a '
      'controladora dos dados de quem usa o sistema (art. 5º, VI, da LGPD). '
      'Os dados que cada mercadinho cadastra (fornecedores, clientes, produtos, vendas) '
      'são do mercadinho; o GerentAll trata esses dados em nome dele, como operador.'),
  Secao('Quais dados guardamos',
      '• Usuários do sistema: nome, e-mail, perfil de acesso e a senha guardada '
      'só como hash (uma impressão digital da senha que não permite descobri-la).\n'
      '• Registro de acesso: cada tentativa de login, com data, hora, endereço IP '
      'e se deu certo.\n'
      '• Cadastros do mercadinho: fornecedores (CNPJ ou, se for pessoa física, CPF; '
      'razão social ou nome; nome fantasia; telefone e e-mail comerciais; endereço '
      'fiscal e dados de tributação) e categorias de produtos.\n'
      '• Clientes do mercadinho: nome, CPF (opcional), endereço, se está bloqueado '
      'por motivo financeiro (e o motivo), o desconto combinado e um código de 4 letras '
      'e números para achar o cliente no caixa. O operador de caixa vê só o nome, a '
      'cidade, o código, a situação, o desconto e o CPF parcialmente escondido.\n'
      '• Vendas do caixa: produtos, valores, formas de pagamento, quem vendeu e, se o '
      'cliente se identificou pelo código ou CPF, qual cliente (para aplicar o desconto '
      'dele). O CPF não fica gravado na venda. Se o cliente for apagado, a venda continua '
      'para o fisco, mas sem o cliente.\n'
      '• Devoluções de clientes: venda de origem, produtos, valor, como o cliente foi '
      'ressarcido, motivo e quem registrou. A devolução não guarda dados do cliente.\n'
      '• Notas fiscais de compra: número, chave de acesso, emitente e itens. '
      'O arquivo XML não é guardado, só esses dados.\n'
      '• Contas a pagar e devoluções: fornecedor, valores, vencimentos, pagamentos '
      '(com quem registrou cada um) e o que foi devolvido. O documento da devolução, '
      'salvo no computador para mandar ao fornecedor ou ao contador, leva o nome e o '
      'CNPJ ou CPF do fornecedor, porque a nota de devolução exige.\n'
      '• Histórico: quem mudou o preço ou o cadastro de cada produto e quem fez cada '
      'movimentação de estoque.'),
  Secao('Para que usamos',
      '• Identificar quem entra no sistema e o que pode fazer (execução do contrato, art. 7º, V).\n'
      '• Proteger as contas contra tentativas de invasão, bloqueando após várias '
      'senhas erradas (legítimo interesse e segurança, art. 7º, IX, e art. 46).\n'
      '• Cadastro de clientes do mercadinho: identificar o cliente no caixa, aplicar o '
      'desconto combinado e avisar quando a compra a prazo está bloqueada (execução de '
      'contrato e proteção do crédito, art. 7º, V e X).\n'
      '• Enviar o código de troca de senha para o e-mail cadastrado.\n'
      'Não vendemos dados e não usamos os dados para publicidade.'),
  Secao('Com quem compartilhamos',
      '• Serviço de envio de e-mail (Brevo, empresa da União Europeia), só para '
      'entregar o código de troca de senha.\n'
      '• Empresa de hospedagem do servidor [NOME E PAÍS].\n'
      'Os dois agem como operadores, com contrato e só para essas finalidades.\n'
      '• Consulta de CNPJ (BrasilAPI): quando você clica em "Consultar na Receita", '
      'só o número do CNPJ é enviado, para buscar os dados públicos da Receita Federal. '
      'CPF nunca é enviado.'),
  Secao('Por quanto tempo',
      '• Dados de usuários: enquanto a conta existir. Usuários desativados ficam '
      'guardados para manter o histórico de quem fez cada movimentação.\n'
      '• Registro de acesso: 6 meses, como exige o Marco Civil da Internet (art. 15). '
      'Depois disso o sistema apaga sozinho.\n'
      '• Código de troca de senha: vale 15 minutos. Quando o e-mail é gravado em '
      'arquivo no servidor (sem serviço de e-mail), o arquivo é apagado em 7 dias.\n'
      '• Fornecedores, notas fiscais, contas a pagar e devoluções ao fornecedor: enquanto '
      'o mercadinho precisar guardar esses registros (obrigação fiscal de 5 anos). Fornecedor '
      'sem nota importada e sem conta a pagar pode ser apagado a pedido dele.\n'
      '• Clientes: enquanto o mercadinho mantiver o cadastro. Gerente ou administrador '
      'apaga o cliente a pedido dele, e o código deixa de valer.\n'
      '• Vendas e devoluções de clientes: pelo prazo fiscal de 5 anos.\n'
      '• Cópias de segurança (backup) do banco: uma por dia, guardada por 14 dias, e '
      'até 10 feitas à mão (mais as 3 guardadas antes de cada restauração). Um dado '
      'apagado continua nessas cópias até elas serem '
      'substituídas; se uma cópia antiga for restaurada, o pedido de eliminação é '
      'refeito.'),
  Secao('Como protegemos',
      'Senhas com hash PBKDF2, acesso só com login, bloqueio após 5 senhas erradas, '
      'limite de tentativas por minuto e registro de cada acesso. Trocar a senha '
      'encerra os logins abertos em todos os computadores. Os backups ficam numa pasta '
      'que só o sistema lê, e só o administrador baixa ou restaura. Quando o servidor fica '
      'em outra máquina, a conexão passa por uma rede privada criptografada ou por HTTPS.'),
  Secao('Seus direitos (art. 18 da LGPD)',
      'Você pode pedir: confirmação de que tratamos seus dados, acesso a eles, '
      'correção, anonimização ou eliminação do que for desnecessário, portabilidade, '
      'informação sobre com quem compartilhamos e revisão de decisões automatizadas. '
      'Também pode reclamar à ANPD (Autoridade Nacional de Proteção de Dados).'),
  Secao('Fale com o encarregado',
      'Encarregado pelo tratamento de dados: [NOME]\n'
      'E-mail: [E-MAIL DO ENCARREGADO]\n'
      'Respondemos em até 15 dias.'),
];

const List<Secao> termosDeUso = [
  Secao('O serviço',
      'O GerentAll ajuda mercadinhos a controlar cadastros, estoque e vendas. '
      'O acesso é por usuário e senha, criados pelo administrador do mercadinho.'),
  Secao('Sua conta',
      'A senha é pessoal. Não compartilhe com outras pessoas: tudo o que for feito '
      'com o seu login fica registrado em seu nome. Se suspeitar que alguém sabe a '
      'sua senha, troque-a em "Esqueci minha senha" e avise o administrador.'),
  Secao('Uso correto',
      'Use o sistema só para as atividades do mercadinho. Não tente acessar dados de '
      'outros mercadinhos, contornar as proteções ou sobrecarregar o servidor.'),
  Secao('Disponibilidade',
      'Fazemos o possível para o sistema ficar no ar o tempo todo, mas pode haver '
      'paradas para manutenção ou por falhas. Os dados têm cópia de segurança [FREQUÊNCIA].'),
  Secao('Mudanças',
      'Estes termos podem mudar. Quando isso acontecer, a nova versão aparece aqui '
      'com a data atualizada.'),
];
