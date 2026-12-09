import 'package:flutter/material.dart';

import '../widgets/common.dart';

/// Um tipo de dado, explicado em linguagem simples (LGPD).
class DataUse {
  const DataUse({
    required this.icon,
    required this.what,
    required this.why,
    required this.who,
    required this.change,
  });

  final IconData icon;
  final String what;
  final String why;
  final String who;

  /// Como corrigir ou apagar.
  final String change;
}

/// Lista usada na tela e nos testes.
const dataUses = [
  DataUse(
    icon: Icons.badge_rounded,
    what: 'Nome completo e nome social',
    why: 'Identificar você nos acompanhamentos e nas denúncias.',
    who:
        'Os outros veem o nome social, se houver; senão, o nome completo. '
        'A equipe vê os dois.',
    change: 'Perfil > Nome e contatos (uma troca a cada 30 dias).',
  ),
  DataUse(
    icon: Icons.phone_rounded,
    what: 'Telefone',
    why: 'Combinar o encontro com o guia ou com quem você acompanha.',
    who: 'Só a outra parte, depois do encontro confirmado pelo código.',
    change: 'Perfil > Nome e contatos.',
  ),
  DataUse(
    icon: Icons.alternate_email_rounded,
    what: 'E-mail',
    why: 'Entrar na conta, recuperar a senha e confirmar trocas.',
    who: 'Ninguém além da equipe. Os guias veem só se ele foi confirmado.',
    change: 'Perfil > Nome e contatos (vale depois do link de confirmação).',
  ),
  DataUse(
    icon: Icons.account_circle_rounded,
    what: 'Foto de perfil (opcional)',
    why: 'Reconhecer a pessoa no encontro e dar mais confiança.',
    who:
        'Quem tem um acompanhamento aceito ou em andamento com você, e a '
        'equipe ao conferir guias.',
    change: 'Perfil > Foto de perfil: trocar ou remover quando quiser.',
  ),
  DataUse(
    icon: Icons.accessibility_new_rounded,
    what: 'Condições e auxílios de mobilidade (opcional)',
    why:
        'Adaptar rotas e alertas. Com sua escolha, o resumo vai no pedido '
        'para o guia se preparar.',
    who: 'Ficam no aparelho; vão para a conta só com seu consentimento.',
    change: 'Perfil > Editar perfil assistivo e O que os outros veem.',
  ),
  DataUse(
    icon: Icons.my_location_rounded,
    what: 'Localização',
    why:
        'Mostrar o mapa perto de você e, durante um acompanhamento, '
        'ajudar o guia a encontrar você.',
    who:
        'O guia, só com o pedido aceito ou em andamento; seus contatos, '
        'se você mandar o link do trajeto.',
    change: 'Apagada ao concluir, cancelar ou encerrar o acompanhamento.',
  ),
  DataUse(
    icon: Icons.contact_emergency_rounded,
    what: 'Contatos de emergência',
    why: 'Avisar quem você escolheu no SOS.',
    who: 'Ninguém: ficam só neste aparelho.',
    change: 'Perfil > Contatos de emergência.',
  ),
  DataUse(
    icon: Icons.history_rounded,
    what: 'Histórico de trocas de nome e contatos',
    why: 'Proteger sua conta e ajudar a equipe a analisar denúncias.',
    who: 'Você e a equipe.',
    change: 'Não dá para editar; é apagado junto com a conta.',
  ),
  DataUse(
    icon: Icons.add_location_alt_rounded,
    what: 'Registros no mapa',
    why: 'Mostrar a todos como estão as calçadas e os trechos.',
    who: 'Todos, sem seu nome.',
    change: 'Você pode apagar os seus ao excluir a conta.',
  ),
];

/// "Seus dados, explicados": o que o app guarda, para quê e quem vê.
class MyDataScreen extends StatelessWidget {
  const MyDataScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const MyDataScreen()));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Seus dados, explicados')),
      body: PageBody(
        children: [
          const Text(
            'Pela LGPD, você pode ver, corrigir, baixar e apagar seus dados. '
            'Aqui está o que o Via Livre usa, para quê e quem vê.',
          ),
          const SizedBox(height: 16),
          for (final d in dataUses)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ExcludeSemantics(child: Icon(d.icon)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              d.what,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _Line('Para quê', d.why),
                    _Line('Quem vê', d.who),
                    _Line('Como mudar', d.change),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            'Baixe uma cópia de tudo em Perfil > Baixar meus dados. Para '
            'apagar tudo, use Perfil > Excluir minha conta.',
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.text);

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: text),
        ],
      ),
    ),
  );
}
