import 'package:via_livre/services/guide_service.dart';
import 'package:via_livre/widgets/guide_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  GuideInfo g({
    bool verified = true,
    bool photo = true,
    int count = 0,
    int sum = 0,
  }) => GuideInfo.fromMap('g', {
    'name': 'Ana',
    'verified': verified,
    'photoVerified': photo,
    'ratingCount': count,
    'ratingSum': sum,
  });

  test('guia confiável: verificado, foto conferida, 5 avaliações e 4,5', () {
    expect(g(count: 5, sum: 23).trusted, isTrue);
    expect(g(count: 5, sum: 22).trusted, isFalse);
    expect(g(count: 4, sum: 20).trusted, isFalse);
    expect(g(verified: false, count: 10, sum: 50).trusted, isFalse);
    expect(g(photo: false, count: 10, sum: 50).trusted, isFalse);
  });

  test('escolhas do cartão vêm do documento do guia', () {
    final info = GuideInfo.fromMap('g', {
      'name': 'Ana',
      'hideRatings': true,
      'hideRegion': true,
    });
    expect(info.hideRatings, isTrue);
    expect(info.hideRegion, isTrue);
    expect(g().hideRatings, isFalse);
  });

  test('guia novo até 3 avaliações', () {
    expect(g(count: 2).isNew, isTrue);
    expect(g(count: 3).isNew, isFalse);
  });

  test('nota do guia para a pessoa, uma vez depois de concluído', () {
    final done = GuideRequest.fromMap('r', {'status': 'concluido'});
    expect(done.canGuideRate, isTrue);
    final rated = GuideRequest.fromMap('r', {
      'status': 'concluido',
      'guideRating': 4,
    });
    expect(rated.canGuideRate, isFalse);
    expect(rated.guideRating, 4);
  });

  test('resumo de quem pede ajuda', () {
    expect(
      PersonSummary.fromMap({
        'ratingSum': 9,
        'ratingCount': 2,
        'emailVerified': true,
      }).label,
      'Nota dos guias: 4,5 de 5 (2) • e-mail confirmado',
    );
    expect(PersonSummary.fromMap(null).label, 'Ainda sem avaliações de guias');
  });

  testWidgets('cartão mostra o selo de guia confiável', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GuideProfileCard(
              guide: g(count: 6, sum: 29),
              onRequest: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Guia confiável'), findsOneWidget);
  });
}
