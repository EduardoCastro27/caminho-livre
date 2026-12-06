import 'package:caminho_livre/models/user_profile.dart';
import 'package:caminho_livre/services/guide_service.dart';
import 'package:caminho_livre/widgets/guide_widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Forma de uso e modo ativo', () {
    test('lê os três modos e cai em "ser guiado" quando desconhecido', () {
      expect(UsageMode.fromId('guided'), UsageMode.guided);
      expect(UsageMode.fromId('volunteer'), UsageMode.volunteer);
      expect(UsageMode.fromId('both'), UsageMode.both);
      expect(UsageMode.fromId('outro'), UsageMode.guided);
      expect(UsageMode.fromId(null), UsageMode.guided);
    });

    test('cada modo libera só as funções do seu perfil', () {
      expect(UsageMode.guided.canBeGuided, isTrue);
      expect(UsageMode.guided.canGuide, isFalse);
      expect(UsageMode.volunteer.canBeGuided, isFalse);
      expect(UsageMode.volunteer.canGuide, isTrue);
      expect(UsageMode.both.canBeGuided, isTrue);
      expect(UsageMode.both.canGuide, isTrue);
    });

    test('o modo ativo segue a forma de uso; visitante é sempre guiado', () {
      AppRole r(UsageMode m, {bool reg = true, AppRole p = AppRole.assisted}) =>
          AppRole.resolve(mode: m, registered: reg, preferred: p);

      expect(r(UsageMode.guided, p: AppRole.guide), AppRole.assisted);
      expect(r(UsageMode.volunteer), AppRole.guide);
      expect(r(UsageMode.both), AppRole.assisted);
      expect(r(UsageMode.both, p: AppRole.guide), AppRole.guide);
      expect(r(UsageMode.volunteer, reg: false), AppRole.assisted);
    });

    test('forma de uso vai para a conta e volta', () {
      const profile = UserProfile(usageMode: UsageMode.both);
      expect(profile.toFirestore()['usageMode'], 'both');
      final back = UserProfile.fromJson(profile.toJson());
      expect(back.usageMode, UsageMode.both);
    });
  });

  group('Guias e avaliações', () {
    test('perfil do guia mostra média e quantidade de avaliações', () {
      final g = GuideInfo.fromMap('g1', {
        'name': 'Ana Maria Souza',
        'active': true,
        'verified': true,
        'ratingSum': 14,
        'ratingCount': 3,
        'skills': ['Libras'],
      });
      expect(g.initials, 'AM');
      expect(g.verified, isTrue);
      expect(g.average, closeTo(4.67, .01));
      expect(g.ratingLabel, '4,7 de 5 • 3 avaliações');

      final novo = GuideInfo.fromMap('g2', {'name': ''});
      expect(novo.name, 'Guia');
      expect(novo.average, isNull);
      expect(novo.ratingLabel, 'Ainda sem avaliações');
    });

    test('pedido concluído sem nota pode ser avaliado uma vez', () {
      final done = GuideRequest.fromMap('r1', {'status': 'concluido'});
      expect(done.canRate, isTrue);
      final rated = GuideRequest.fromMap('r2', {
        'status': 'concluido',
        'rating': 5,
      });
      expect(rated.canRate, isFalse);
      expect(GuideRequest.fromMap('r3', {'status': 'aceito'}).canRate, isFalse);
    });

    test('posição compartilhada só conta com o pedido aceito', () {
      final loc = {'requesterLocation': const GeoPoint(-1.45, -48.49)};
      final on = GuideRequest.fromMap('r1', {'status': 'aceito', ...loc});
      expect(on.sharingLocation, isTrue);
      expect(on.requesterLocation!.latitude, -1.45);
      final over = GuideRequest.fromMap('r2', {'status': 'concluido', ...loc});
      expect(over.sharingLocation, isFalse);
    });

    test('histórico em ordem do mais recente; pedido recém-criado no topo', () {
      GuideRequest at(String id, DateTime? d) => GuideRequest.fromMap(id, {
        'status': 'pendente',
        if (d != null) 'createdAt': Timestamp.fromDate(d),
      });
      final sorted = GuideRequest.sorted([
        at('velho', DateTime(2026, 1, 1)),
        at('novo', DateTime(2026, 12, 1)),
        at('enviando', null),
      ]);
      expect(sorted.map((r) => r.id), ['enviando', 'novo', 'velho']);
    });

    test('resumo do guia conta só os concluídos', () {
      final stats = GuideStats.of([
        GuideRequest.fromMap('a', {'status': 'concluido', 'rating': 5}),
        GuideRequest.fromMap('b', {'status': 'concluido', 'rating': 4}),
        GuideRequest.fromMap('c', {'status': 'concluido'}),
        GuideRequest.fromMap('d', {'status': 'recusado', 'rating': 1}),
      ]);
      expect(stats.done, 3);
      expect(stats.ratingCount, 2);
      expect(formatRating(stats.average!), '4,5');
    });
  });

  testWidgets('cartão do guia mostra selo, avaliação e pedido', (tester) async {
    var requested = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GuideProfileCard(
              guide: GuideInfo.fromMap('g1', {
                'name': 'Ana',
                'region': 'Centro',
                'verified': true,
                'ratingSum': 9,
                'ratingCount': 2,
              }),
              preferred: true,
              distance: 420,
              onRemovePreferred: () {},
              onRequest: () => requested = true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Verificado pela equipe'), findsOneWidget);
    expect(find.text('Guia de preferência'), findsOneWidget);
    expect(find.text('4,5 de 5 • 2 avaliações'), findsOneWidget);
    expect(
      find.text('Distância: ~400 m • cerca de 6 min a pé'),
      findsOneWidget,
    );
    expect(find.text('Deixar de ser guia de preferência'), findsOneWidget);
    await tester.tap(find.text('Pedir acompanhamento'));
    expect(requested, isTrue);
  });

  testWidgets('estrelas sozinhas são lidas como nota', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: RatingStars(4))),
      ),
    );
    expect(find.bySemanticsLabel('4,0 de 5 estrelas'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);
  });
}
