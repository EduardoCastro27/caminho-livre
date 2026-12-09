import 'package:flutter/material.dart';

import '../widgets/common.dart';

/// Versão da política aceita no cadastro (gravada em `users/{uid}`).
/// Mude a data quando o texto mudar de forma relevante.
const privacyPolicyVersion = '2026-12-09';

/// E-mail do encarregado de dados (DPO). Enquanto estiver vazio, a política
/// orienta a usar as opções do próprio aplicativo.
const privacyContactEmail = '';

/// Política de privacidade em linguagem simples (LGPD).
///
/// Rascunho técnico: antes de publicar nas lojas, precisa de revisão
/// jurídica e da identificação do controlador.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyScreen()));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final contact = privacyContactEmail.isEmpty
        ? 'pelas opções em Perfil > Seus dados'
        : 'pelo e-mail $privacyContactEmail ou pelas opções em Perfil > Seus dados';
    return Scaffold(
      appBar: AppBar(title: const Text('Política de privacidade')),
      body: PageBody(
        maxWidth: 720,
        children: [
          Text(
            'Versão de ${_date(privacyPolicyVersion)}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          const _Section(
            'Em resumo',
            'O Via Livre usa seus dados só para mostrar caminhos acessíveis, '
                'avisar sobre obstáculos e ligar você a guias voluntários. Não '
                'vendemos dados e não mostramos quem enviou cada registro.',
          ),
          const _Section(
            'O que coletamos',
            '• Conta: nome, e-mail, telefone e endereço que você informar. '
                'Se você usar um nome social ou apelido, os outros veem só '
                'ele; o nome completo fica para a equipe.\n'
                '• Foto de perfil (opcional): fica na sua conta. Só quem tem '
                'um acompanhamento aceito ou em andamento com você vê a foto, '
                'e você pode desligar isso ou remover a foto. Em guias, a '
                'equipe compara a foto com a selfie da verificação. Fotos '
                'denunciadas podem ser removidas pela equipe.\n'
                '• Trocas de nome, nome social, telefone e e-mail: pedem a '
                'senha, têm um intervalo mínimo e ficam num histórico que só '
                'você e a equipe veem, usado para proteger a conta e '
                'analisar denúncias. Ao trocar o e-mail, o endereço antigo '
                'recebe um aviso para desfazer.\n'
                '• Perfil assistivo (opcional): condição, grau de dificuldade e '
                'auxílios. São dados de saúde e só vão para a sua conta se você '
                'autorizar; sem isso, ficam só no aparelho.\n'
                '• Localização: usada no aparelho para o mapa, as rotas e os '
                'alertas. Só é enviada quando você grava um trecho ou marca um '
                'ponto, e apenas o trecho ou ponto registrado. Durante um '
                'acompanhamento aceito, você pode compartilhar sua posição com '
                'o guia; ela é apagada quando o acompanhamento termina ou '
                'quando você desliga.\n'
                '• Registros: condições, nível, descrição e foto opcional.\n'
                '• Guias: dados do perfil de guia e dos pedidos de '
                'acompanhamento, vistos só por quem pediu e pelo guia. Depois de '
                'um acompanhamento, você pode avaliar o guia: a média aparece no '
                'perfil dele, e o guia vê a nota e o comentário daquele '
                'atendimento.\n'
                '• Busca de guias: o guia guarda um ponto de atendimento '
                'arredondado (cerca de 100 m). Ao pedir ajuda, sua posição é '
                'usada no aparelho para achar guias a até 1 km; o guia recebe '
                'só a distância aproximada, e a posição exata só depois de '
                'aceitar, se você compartilhar.\n'
                '• Pessoas que o guia acompanha: o vínculo só vale depois que '
                'você confirma, e qualquer um dos dois pode desfazer.\n'
                '• Encontro: as mensagens do chat ficam no pedido e são vistas '
                'só por quem pediu, pelo guia e, em caso de denúncia, pela '
                'equipe. Mensagens que falam de dinheiro, senhas, links ou '
                'contatos fora do app são marcadas. O código do encontro fica '
                'só com quem pediu. O telefone só é passado depois que o guia '
                'confirma o código.\n'
                '• Link do trajeto: se você enviar o link aos seus contatos, '
                'quem tiver o link vê seu nome, o nome do guia, o destino e sua '
                'posição até o fim do acompanhamento; depois disso a posição é '
                'apagada do link.\n'
                '• Verificação de guias: a foto do documento e a selfie ficam '
                'visíveis só para a equipe e são apagadas assim que a '
                'verificação é aprovada ou recusada. Fica guardado apenas o '
                'resultado.\n'
                '• Avaliações dos dois lados: depois de um acompanhamento, o '
                'guia pode avaliar quem acompanhou. Outros guias veem só a '
                'média e a quantidade, e se o e-mail foi confirmado.\n'
                '• Denúncias e bloqueios: a denúncia vai para a equipe, com o '
                'pedido e a conversa citados; a pessoa denunciada não sabe '
                'quem denunciou. Bloqueios são vistos só por quem bloqueou. '
                'Se a equipe aplicar uma advertência, suspensão ou '
                'banimento, você vê a medida e o motivo no app.\n'
                '• Contatos de emergência e destinos recentes ficam só no '
                'aparelho. A mensagem de teste para um contato é aberta no '
                'seu aplicativo de SMS ou WhatsApp; o Via Livre não envia '
                'nada por conta própria.',
          ),
          const _Section(
            'Para que usamos',
            '• Adaptar rotas e alertas ao seu perfil (com seu consentimento '
                'para os dados de saúde).\n'
                '• Publicar o mapa colaborativo de acessibilidade.\n'
                '• Conectar quem pede acompanhamento com guias voluntários.\n'
                '• Moderar conteúdo e evitar abuso, como envio em massa.\n'
                '• Proteger quem usa os acompanhamentos: analisar denúncias e '
                'aplicar medidas da equipe.',
          ),
          const _Section(
            'Com quem compartilhamos',
            '• Google Firebase: o banco de dados fica em São Paulo; o login '
                '(e-mail e senha) pode ser processado fora do Brasil, com as '
                'garantias contratuais do Google.\n'
                '• OpenStreetMap, Nominatim e OSRM recebem as coordenadas e '
                'buscas necessárias para mostrar o mapa, encontrar endereços e '
                'calcular rotas.\n'
                '• Registros publicados (sem identificar quem enviou) ficam '
                'visíveis para todos que usam o mapa.',
          ),
          const _Section(
            'Por quanto tempo',
            'Os dados da conta ficam enquanto ela existir. Ao excluir a conta, '
                'apagamos perfil, foto, histórico de alterações, perfil de '
                'guia e pedidos de acompanhamento. '
                'Você escolhe se seus registros no mapa também são apagados; se '
                'ficarem, deixam de ter ligação com qualquer conta.',
          ),
          const _Section(
            'Seus direitos',
            'Você pode, a qualquer momento: ver e baixar seus dados (em um '
                'arquivo), corrigir nome e contatos, escolher o que os outros '
                'veem, retirar o consentimento dos dados de saúde, apagar seus '
                'registros e excluir a conta. Tudo isso fica em Perfil > Seus '
                'dados, com uma explicação simples de cada dado em "Seus '
                'dados, explicados".',
          ),
          _Section('Contato', 'Fale com o encarregado de dados $contact.'),
        ],
      ),
    );
  }

  static String _date(String iso) {
    final p = iso.split('-');
    return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.body);

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 6),
          Text(body, style: const TextStyle(height: 1.4)),
        ],
      ),
    );
  }
}
