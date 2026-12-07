import 'package:flutter/material.dart';

import '../widgets/common.dart';

/// Termos de uso em linguagem simples.
///
/// Rascunho técnico: precisa de revisão jurídica antes de ir para as lojas.
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const TermsScreen()));

  static const _sections = [
    (
      'O que é o Caminho Livre',
      'Um mapa colaborativo de acessibilidade e um espaço para conectar quem '
          'precisa de apoio para se deslocar com guias voluntários. O app '
          'aproxima as pessoas; não contrata, não emprega e não paga guias, e '
          'não é responsável pelo que cada pessoa faz durante um encontro.',
    ),
    (
      'Sem dinheiro',
      'O acompanhamento é gratuito e voluntário. É proibido pedir ou oferecer '
          'dinheiro, Pix, presentes, senhas ou dados de banco. Quem fizer isso '
          'pode ter a conta suspensa ou banida.',
    ),
    (
      'Guias',
      'Para acompanhar pessoas, o guia passa pela verificação de identidade da '
          'equipe. O selo mostra que os documentos foram conferidos, não é uma '
          'garantia de conduta. Guias novos só aceitam encontros em lugar '
          'público e uma pessoa por vez.',
    ),
    (
      'Conduta',
      'Respeite as pessoas, combine o encontro em lugar público, use o código '
          'do encontro e converse pelo chat do app. Assédio, discriminação, '
          'ameaças, golpes e perfis falsos levam a advertência, suspensão ou '
          'banimento, conforme a gravidade.',
    ),
    (
      'Segurança',
      'Qualquer pessoa pode encerrar um acompanhamento a qualquer momento, sem '
          'penalidade. Em perigo, use o SOS (190 ou 192). Nenhum sistema '
          'elimina todo o risco: fique atento e confie no seu instinto.',
    ),
    (
      'Denúncias e moderação',
      'Denúncias são analisadas pela equipe, que pode ver o pedido e a '
          'conversa citados. As medidas aparecem no app com o motivo.',
    ),
    (
      'Registros no mapa',
      'Envie só o que você viu. Registros falsos ou ofensivos são removidos. '
          'As fotos não devem mostrar o rosto de pessoas ou placas de carro.',
    ),
    (
      'Seus dados',
      'O uso dos seus dados está na política de privacidade. Você pode baixar '
          'seus dados e excluir a conta em Perfil > Seus dados.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Termos de uso')),
      body: PageBody(
        maxWidth: 720,
        children: [
          for (final (title, body) in _sections)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(body, style: const TextStyle(height: 1.4)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
