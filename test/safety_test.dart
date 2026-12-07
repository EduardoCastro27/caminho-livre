import 'package:caminho_livre/services/guide_service.dart';
import 'package:caminho_livre/services/meeting_service.dart';
import 'package:caminho_livre/services/safety.dart';
import 'package:caminho_livre/widgets/sos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('Mensagens suspeitas no chat', () {
    test('pedido de dinheiro, banco, senha e link', () {
      expect(SafetyFilter.check('Me manda um pix de 20 reais'), [
        SafetyFlag.money,
      ]);
      expect(SafetyFilter.check('Qual o número do cartão?'), [SafetyFlag.bank]);
      expect(SafetyFilter.check('Me passa a senha do app'), [
        SafetyFlag.password,
      ]);
      expect(SafetyFilter.check('Entra em www.promo.com'), [SafetyFlag.link]);
      expect(SafetyFilter.check('Custa R\$ 50'), [SafetyFlag.money]);
    });

    test('contato fora do app só conta antes do encontro', () {
      const text = 'Meu whats é 91 98888-7777';
      expect(SafetyFilter.check(text), [SafetyFlag.contact]);
      expect(SafetyFilter.check(text, beforeStart: false), isEmpty);
      expect(SafetyFilter.check('me chama no @fulano.silva'), [
        SafetyFlag.contact,
      ]);
    });

    test('conversa normal não gera alerta', () {
      for (final text in [
        'Estou no ponto de ônibus, de camisa azul.',
        'Chego em 5 minutos',
        'Vou sentar no banco da praça',
        'Obrigada pela ajuda!',
      ]) {
        expect(SafetyFilter.check(text), isEmpty, reason: text);
      }
    });

    test('descrição junta os motivos', () {
      expect(
        SafetyFilter.describe([SafetyFlag.money, SafetyFlag.link]),
        'Esta mensagem pede dinheiro ou pagamento e tem um link.',
      );
      expect(SafetyFilter.describe(const []), '');
      expect(SafetyFlag.byName('money'), SafetyFlag.money);
      expect(SafetyFlag.byName('outro'), isNull);
    });
  });

  group('Encontro seguro', () {
    test('código de 4 números', () {
      for (var i = 0; i < 50; i++) {
        expect(MeetingService.newCode(), matches(RegExp(r'^\d{4}$')));
      }
    });

    test('link do trajeto com token longo e sem caracteres ambíguos', () {
      final token = LiveShare.newToken();
      expect(token.length, 24);
      expect(token, isNot(matches(RegExp('[0O1lI]'))));
      expect(
        LiveShare.linkFor('abc'),
        'https://caminho-livre-mvp-20261120.web.app/?acompanhar=abc',
      );
    });

    test('fluxo do pedido: aceito, em andamento e encerrado', () {
      final accepted = GuideRequest.fromMap('a', {
        'status': 'aceito',
        'codeTries': 2,
        'publicPlace': false,
      });
      expect(accepted.active, isTrue);
      expect(accepted.inProgress, isFalse);
      expect(accepted.codeTriesLeft, 3);
      expect(accepted.publicPlace, isFalse);

      final going = GuideRequest.fromMap('b', {'status': 'em_andamento'});
      expect(going.open, isTrue);
      expect(going.active, isTrue);
      expect(going.canRate, isFalse);
      expect(going.statusLabel, 'Em andamento');

      final ended = GuideRequest.fromMap('c', {
        'status': 'encerrado',
        'endedBy': 'guia',
        'endReason': 'A pessoa não apareceu',
      });
      expect(ended.open, isFalse);
      expect(ended.active, isFalse);
      expect(ended.statusLabel, 'Encerrado por segurança');
      expect(ended.endedBy, 'guia');
      expect(GuideRequest.fromMap('d', {'codeTries': 9}).codeTriesLeft, 0);
    });

    test('mensagens para os contatos', () {
      expect(
        mapsLink(const LatLng(-1.4558, -48.4902)),
        'https://maps.google.com/?q=-1.455800,-48.490200',
      );
      expect(
        trustedContactsMessage(
          personName: 'Ana',
          guideName: 'Rui',
          link: 'https://x/?acompanhar=t',
        ),
        contains('Ana está em um acompanhamento com Rui'),
      );
      final sms = smsUri(['+5591988887777', '91977776666'], 'Oi, tudo bem?');
      expect(sms.scheme, 'sms');
      expect(sms.toString(), contains('+5591988887777,91977776666'));
      expect(sms.toString(), contains('body=Oi%2C%20tudo%20bem%3F'));
      expect(whatsappUri('Oi').toString(), 'https://wa.me/?text=Oi');
    });
  });
}
