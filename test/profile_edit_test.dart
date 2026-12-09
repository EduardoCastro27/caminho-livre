import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:via_livre/models/profile_completeness.dart';
import 'package:via_livre/models/user_profile.dart';
import 'package:via_livre/screens/my_data_screen.dart';
import 'package:via_livre/services/moderation.dart';
import 'package:via_livre/services/photo_tools.dart';
import 'package:via_livre/services/profile_service.dart';
import 'package:via_livre/widgets/sos.dart';

void main() {
  group('limite de trocas', () {
    final now = DateTime(2026, 12, 9, 12);

    test('sem troca anterior, pode trocar', () {
      expect(ProfileLimits.nextChange(null, 30, now), isNull);
    });

    test('nome: espera 30 dias', () {
      final last = DateTime(2026, 12, 1);
      expect(
        ProfileLimits.nextChange(last, ProfileLimits.nameDays, now),
        DateTime(2026, 12, 31),
      );
      expect(
        ProfileLimits.nextChange(
          DateTime(2026, 11, 1),
          ProfileLimits.nameDays,
          now,
        ),
        isNull,
      );
    });

    test('telefone: espera 7 dias', () {
      expect(
        ProfileLimits.nextChange(
          DateTime(2026, 12, 5),
          ProfileLimits.phoneDays,
          now,
        ),
        DateTime(2026, 12, 12),
      );
    });
  });

  group('nome social e visibilidade', () {
    test('os outros veem o nome social, se houver', () {
      const p = UserProfile(name: 'Maria da Silva');
      expect(p.publicName, 'Maria da Silva');
      expect(p.copyWith(nickname: ' Mel ').publicName, 'Mel');
    });

    test('visibilidade começa toda ligada e volta do JSON', () {
      const p = UserProfile();
      expect(p.visibility.photo, isTrue);
      expect(p.visibility.needs, isTrue);
      final hidden = p.copyWith(
        nickname: 'Mel',
        visibility: p.visibility.copyWith(photo: false, ratings: false),
      );
      final back = UserProfile.fromJson(hidden.toJson());
      expect(back.nickname, 'Mel');
      expect(back.visibility.photo, isFalse);
      expect(back.visibility.ratings, isFalse);
      expect(back.visibility.region, isTrue);
    });

    test('nome, nome social e telefone são os dados com histórico', () {
      expect(
        UserProfile.identityKeys,
        containsAll(['displayName', 'nickname', 'phone']),
      );
      final data = const UserProfile(
        name: 'Ana',
        phone: '91 99999-0000',
      ).toFirestore();
      for (final key in UserProfile.identityKeys) {
        expect(data.containsKey(key), isTrue, reason: key);
      }
    });
  });

  group('histórico', () {
    test('descrição curta de cada troca', () {
      const name = ChangeEntry(
        field: 'nome social',
        oldValue: '',
        newValue: 'Mel',
      );
      expect(name.description, 'Nome social: (vazio) → Mel');
      const email = ChangeEntry(
        field: 'e-mail',
        oldValue: 'a@x.com',
        newValue: 'b@x.com',
      );
      expect(email.description, contains('troca pedida'));
    });
  });

  group('foto de perfil', () {
    test('recorta em quadrado, diminui e cabe no limite', () {
      final source = img.Image(width: 1200, height: 1600);
      img.fill(source, color: img.ColorRgb8(120, 60, 200));
      // Ruído para a compressão ter trabalho de verdade.
      for (var y = 0; y < source.height; y += 3) {
        for (var x = 0; x < source.width; x += 3) {
          source.setPixelRgb(
            x,
            y,
            (x * 7) % 256,
            (y * 13) % 256,
            (x + y) % 256,
          );
        }
      }
      final out = prepareProfilePhoto(img.encodeJpg(source, quality: 95));
      expect(out, isNotNull);
      expect(out!.length, lessThanOrEqualTo(maxProfilePhotoBytes));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, profilePhotoSize);
      expect(decoded.height, profilePhotoSize);
    });

    test('foto pequena não é ampliada', () {
      final small = img.Image(width: 200, height: 300);
      final out = prepareProfilePhoto(img.encodePng(small))!;
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 200);
      expect(decoded.height, 200);
    });

    test('arquivo que não é imagem não passa', () {
      expect(prepareProfilePhoto(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('dá para denunciar foto', () {
      expect(reportReasons, contains(photoReportReason));
    });
  });

  group('perfil completo', () {
    ProfileCompleteness of({
      bool photo = false,
      bool phone = false,
      bool email = false,
      int contacts = 0,
      bool tested = false,
      bool guide = false,
      bool verified = false,
    }) => ProfileCompleteness.of(
      hasPhoto: photo,
      hasPhone: phone,
      emailVerified: email,
      contacts: contacts,
      contactsTested: tested,
      isGuide: guide,
      verified: verified,
    );

    test('vazio é 0% e lista tudo o que falta', () {
      final c = of();
      expect(c.percent, 0);
      expect(c.missing.map((i) => i.id), [
        'foto',
        'telefone',
        'email',
        'contatos',
        'teste',
      ]);
    });

    test('guia também precisa da verificação', () {
      final c = of(
        photo: true,
        phone: true,
        email: true,
        contacts: 1,
        tested: true,
        guide: true,
      );
      expect(c.complete, isFalse);
      expect(c.missing.single.id, 'verificacao');
      expect(c.percent, 83);
    });

    test('contato testado só conta se houver contato', () {
      expect(
        of(tested: true).items.firstWhere((i) => i.id == 'teste').done,
        isFalse,
      );
    });

    test('tudo pronto é 100%', () {
      expect(
        of(
          photo: true,
          phone: true,
          email: true,
          contacts: 2,
          tested: true,
        ).percent,
        100,
      );
    });
  });

  group('contatos de emergência', () {
    test('data do teste fica salva', () {
      const c = EmergencyContact(
        id: '1',
        name: 'Cláudia',
        relation: 'Irmã',
        phone: '(91) 98888-7777',
      );
      final tested = c.markTested(DateTime(2026, 12, 9, 10));
      final back = EmergencyContact.fromJson(tested.toJson());
      expect(back.testedAt, DateTime(2026, 12, 9, 10));
      expect(EmergencyContact.fromJson(c.toJson()).testedAt, isNull);
    });

    test('mensagem de teste e WhatsApp com o código do Brasil', () {
      expect(contactTestMessage('Ana'), contains('Ana cadastrou você'));
      expect(
        whatsappToUri('91988887777', 'oi').toString(),
        startsWith('https://wa.me/5591988887777?text='),
      );
      expect(
        whatsappToUri('+351912345678', 'oi').toString(),
        startsWith('https://wa.me/351912345678?'),
      );
    });
  });

  testWidgets('"Seus dados, explicados" mostra cada dado e quem vê', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MyDataScreen()));
    expect(find.textContaining('Quem vê'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Foto de perfil (opcional)'),
      300,
    );
    expect(find.text('Foto de perfil (opcional)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Histórico de trocas de nome e contatos'),
      300,
    );
    expect(find.text('Histórico de trocas de nome e contatos'), findsOneWidget);
    expect(dataUses.length, greaterThanOrEqualTo(8));
  });
}
