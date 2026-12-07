/// Motivos para alertar sobre uma mensagem do chat.
enum SafetyFlag {
  money('pede dinheiro ou pagamento'),
  bank('fala de dados bancários ou cartão'),
  password('pede senha ou código'),
  link('tem um link'),
  contact('passa telefone ou rede social antes do encontro');

  const SafetyFlag(this.reason);

  /// Complemento de "Esta mensagem ...".
  final String reason;

  static SafetyFlag? byName(String? name) {
    for (final f in values) {
      if (f.name == name) return f;
    }
    return null;
  }
}

/// Detecta mensagens suspeitas no chat (pedidos de dinheiro, links, dados
/// bancários, senhas e, antes do encontro, contatos fora do app).
///
/// Não bloqueia nada: avisa quem envia, destaca para quem recebe e fica
/// registrado para a moderação.
class SafetyFilter {
  SafetyFilter._();

  static final _money = RegExp(
    r'\b(pix|dinheiro|pagamento|pagar|pague|transfer[eê]ncia|transferir|'
    r'dep[oó]sito|depositar|empr[eé]stimo|emprestar|gorjeta|'
    r'cobrar|cobran[çc]a|reais)\b|r\$\s*\d',
    caseSensitive: false,
  );
  static final _bank = RegExp(
    // "banco" sozinho também é o de praça; só conta junto de dados.
    r'\b(cart[aã]o|cvv|ag[eê]ncia|conta banc[aá]ria|dados do banco|'
    r'conta no banco|app do banco|boleto|n[uú]mero da conta|chave pix)\b',
    caseSensitive: false,
  );
  static final _password = RegExp(
    r'\b(senha|token|c[oó]digo do banco|c[oó]digo de verifica[çc][aã]o|'
    r'c[oó]digo que chegou|sms)\b',
    caseSensitive: false,
  );
  static final _link = RegExp(
    r'(https?://|www\.|\b[a-z0-9-]+\.(com|net|org|br|me|ly|io|app)\b)',
    caseSensitive: false,
  );
  static final _contact = RegExp(
    r'\b(whats|whatsapp|zap|wpp|telegram|insta|instagram|facebook|'
    r'face|tiktok|meu n[uú]mero|me liga|liga pra mim)\b|@[a-z0-9_.]{3,}|'
    r'(\d[\s.-]?){8,}',
    caseSensitive: false,
  );

  /// Motivos encontrados em [text]. Antes do encontro ([beforeStart]),
  /// telefone e redes sociais também contam.
  static List<SafetyFlag> check(String text, {bool beforeStart = true}) => [
    if (_money.hasMatch(text)) SafetyFlag.money,
    if (_bank.hasMatch(text)) SafetyFlag.bank,
    if (_password.hasMatch(text)) SafetyFlag.password,
    if (_link.hasMatch(text)) SafetyFlag.link,
    if (beforeStart && _contact.hasMatch(text)) SafetyFlag.contact,
  ];

  /// "Esta mensagem pede dinheiro ou pagamento e tem um link."
  static String describe(List<SafetyFlag> flags) {
    final parts = flags.map((f) => f.reason).toList();
    if (parts.isEmpty) return '';
    final joined = parts.length == 1
        ? parts.first
        : '${parts.sublist(0, parts.length - 1).join(', ')} e ${parts.last}';
    return 'Esta mensagem $joined.';
  }
}

/// Orientações de segurança mostradas nos dois lados.
class SafetyTips {
  SafetyTips._();

  static const forEveryone = [
    'O Caminho Livre não tem pagamento. Ninguém deve pedir ou aceitar '
        'dinheiro, Pix, senhas ou objetos.',
    'Combine o encontro em um lugar público e movimentado.',
    'Converse pelo chat do app. Telefone só depois do encontro confirmado.',
    'Em perigo, use o botão SOS: ele liga para 190 ou 192 e avisa seus '
        'contatos.',
  ];

  static const forPerson = [
    'Confira o nome e o selo do guia antes do encontro.',
    'Só passe o código do encontro quando o guia estiver com você.',
    'Mantenha celular, carteira e documentos com você.',
    'Seus contatos de confiança podem acompanhar o trajeto pelo link.',
  ];

  static const forGuide = [
    'Nunca segure o celular, a carteira ou os documentos da pessoa.',
    'Peça o código do encontro para iniciar o acompanhamento.',
    'Avise alguém de confiança quando sair para um atendimento.',
    'Você pode recusar ou encerrar a qualquer momento, sem penalidade.',
  ];

  static const disclaimer =
      'Nenhum sistema elimina todo o risco. O app dificulta o mau uso e ajuda '
      'a pedir socorro, mas fique atento e confie no seu instinto.';
}
