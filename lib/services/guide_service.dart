import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import 'geo.dart';
import 'geohash.dart';

/// Situações de um pedido de acompanhamento (`guideRequests`).
const requestStatusLabels = {
  'pendente': 'Aguardando resposta',
  'aceito': 'Aceito',
  'em_andamento': 'Em andamento',
  'recusado': 'Recusado',
  'cancelado': 'Cancelado',
  'concluido': 'Concluído',
  'encerrado': 'Encerrado por segurança',
};

const _openStatuses = ['pendente', 'aceito', 'em_andamento'];

/// "4,8" no padrão brasileiro.
String formatRating(double value) =>
    value.toStringAsFixed(1).replaceAll('.', ',');

/// A busca de guias usa sempre este raio a partir de quem pede, qualquer que
/// seja o raio do mapa.
const guideSearchRadius = 1000.0;

/// Raios de atendimento que o guia pode escolher (até [guideSearchRadius]).
const serviceRadiusOptions = <int>[250, 500, 750, 1000];

/// Passo a pé de um guia até a pessoa (cerca de 4,5 km/h).
const _walkMetersPerMinute = 75.0;

/// Minutos estimados a pé (no mínimo 1).
int walkMinutes(double meters) =>
    (meters / _walkMetersPerMinute).ceil().clamp(1, 24 * 60);

/// "~400 m" ou "~2,3 km": distância aproximada, sem falsa precisão.
String distanceLabel(double meters) {
  if (meters < 1000) {
    final rounded = ((meters / 50).round() * 50).clamp(50, 950);
    return '~$rounded m';
  }
  return '~${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}

/// "~2,3 km • cerca de 31 min a pé".
String distanceAndEta(double meters) =>
    '${distanceLabel(meters)} • cerca de ${walkMinutes(meters)} min a pé';

/// Ponto de atendimento do guia, arredondado (cerca de 100 m) para não
/// expor onde ele está exatamente.
LatLng roundedBase(LatLng p) => LatLng(
  (p.latitude * 1000).roundToDouble() / 1000,
  (p.longitude * 1000).roundToDouble() / 1000,
);

/// Um guia na lista de quem pede ajuda.
class GuideMatch {
  const GuideMatch(this.guide, {this.distance, this.preferred = false});

  final GuideInfo guide;

  /// Metros entre quem pede e o ponto de atendimento do guia.
  final double? distance;

  /// Guia de preferência (vínculo confirmado pelos dois).
  final bool preferred;
}

/// Monta a lista de guias de quem pede ajuda: primeiro os de preferência
/// (a qualquer distância), depois os mais próximos que atendem até onde a
/// pessoa está (dentro de 1 km e do raio de atendimento de cada guia).
List<GuideMatch> rankGuides({
  required Iterable<GuideInfo> guides,
  required Set<String> preferredIds,
  required LatLng? me,
  String? myUid,
}) {
  final preferred = <GuideMatch>[];
  final nearby = <GuideMatch>[];
  final seen = <String>{};
  for (final g in guides) {
    // Só guias com identidade conferida pela equipe.
    if (!g.active || !g.verified || g.id == myUid || !seen.add(g.id)) {
      continue;
    }
    final d = me != null && g.base != null ? Geo.meters(me, g.base!) : null;
    if (preferredIds.contains(g.id)) {
      preferred.add(GuideMatch(g, distance: d, preferred: true));
    } else if (d != null && d <= guideSearchRadius && d <= g.serviceRadius) {
      nearby.add(GuideMatch(g, distance: d));
    }
  }
  int byDistance(GuideMatch a, GuideMatch b) =>
      (a.distance ?? double.infinity).compareTo(b.distance ?? double.infinity);
  return [...preferred..sort(byDistance), ...nearby..sort(byDistance)];
}

/// Perfil público de um guia voluntário (`guides/{uid}`).
class GuideInfo {
  const GuideInfo({
    required this.id,
    required this.name,
    this.region = '',
    this.availability = '',
    this.notes = '',
    this.skills = const [],
    this.active = false,
    this.verified = false,
    this.photoVerified = false,
    this.hideRatings = false,
    this.hideRegion = false,
    this.since,
    this.ratingSum = 0,
    this.ratingCount = 0,
    this.base,
    this.baseAt,
    this.serviceRadius = 1000,
  });

  /// Ponto de atendimento (arredondado) e quando foi definido.
  final LatLng? base;
  final DateTime? baseAt;

  /// Até onde o guia aceita ir, em metros (no máximo 1 km).
  final int serviceRadius;

  final String id;
  final String name;
  final String region;
  final String availability;
  final String notes;
  final List<String> skills;
  final bool active;

  /// Conferido pela equipe do Via Livre no portal.
  final bool verified;

  /// A equipe comparou a foto de perfil com a selfie da verificação.
  final bool photoVerified;

  /// Escolhas do guia sobre o cartão (as notas ainda contam na busca).
  final bool hideRatings;
  final bool hideRegion;
  final DateTime? since;
  final int ratingSum;
  final int ratingCount;

  double? get average => ratingCount == 0 ? null : ratingSum / ratingCount;

  /// Avaliações e média para o selo "Guia confiável".
  static const trustedMinRatings = 5;
  static const trustedMinAverage = 4.5;

  /// Até ter [newGuideRatings] avaliações, o guia só aceita encontros em
  /// lugar público e acompanha uma pessoa por vez.
  static const newGuideRatings = 3;

  /// Selo de confiança: identidade e foto conferidas, e boas avaliações.
  bool get trusted =>
      verified &&
      photoVerified &&
      ratingCount >= trustedMinRatings &&
      (average ?? 0) >= trustedMinAverage;

  bool get isNew => ratingCount < newGuideRatings;

  String get ratingLabel {
    final avg = average;
    if (avg == null) return 'Ainda sem avaliações';
    return '${formatRating(avg)} de 5 • '
        '$ratingCount ${ratingCount == 1 ? 'avaliação' : 'avaliações'}';
  }

  String get initials => name
      .split(' ')
      .where((p) => p.isNotEmpty)
      .take(2)
      .map((p) => p[0].toUpperCase())
      .join();

  static GuideInfo fromMap(String id, Map<String, dynamic> data) => GuideInfo(
    id: id,
    name: (data['name'] as String?)?.trim().isNotEmpty == true
        ? (data['name'] as String).trim()
        : 'Guia',
    region: data['region'] as String? ?? '',
    availability: data['availability'] as String? ?? '',
    notes: data['notes'] as String? ?? '',
    skills: (data['skills'] as List<dynamic>? ?? [])
        .whereType<String>()
        .toList(),
    active: data['active'] as bool? ?? false,
    verified: data['verified'] as bool? ?? false,
    photoVerified: data['photoVerified'] as bool? ?? false,
    hideRatings: data['hideRatings'] as bool? ?? false,
    hideRegion: data['hideRegion'] as bool? ?? false,
    since: (data['since'] as Timestamp?)?.toDate(),
    ratingSum: (data['ratingSum'] as num?)?.toInt() ?? 0,
    ratingCount: (data['ratingCount'] as num?)?.toInt() ?? 0,
    base: switch (data['base']) {
      GeoPoint p => LatLng(p.latitude, p.longitude),
      _ => null,
    },
    baseAt: (data['baseAt'] as Timestamp?)?.toDate(),
    serviceRadius: ((data['serviceRadius'] as num?)?.toInt() ?? 1000).clamp(
      250,
      1000,
    ),
  );
}

/// Pedido de acompanhamento.
class GuideRequest {
  const GuideRequest({
    required this.id,
    required this.status,
    this.reference,
    this.requesterId = '',
    this.requesterName = '',
    this.requesterPhone = '',
    this.requesterProfile = '',
    this.guideId = '',
    this.guideName = '',
    this.guidePhone = '',
    this.origin = '',
    this.destination = '',
    this.schedule = '',
    this.notes = '',
    this.createdAt,
    this.rating,
    this.ratingComment = '',
    this.requesterLocation,
    this.locationAt,
    this.approxDistance,
    this.publicPlace,
    this.codeTries = 0,
    this.startedAt,
    this.endedBy = '',
    this.endReason = '',
    this.guideRating,
    this.guideRatingComment = '',
  });

  /// Nota que o guia deu a quem acompanhou (só outros guias veem a média).
  final int? guideRating;
  final String guideRatingComment;

  /// Quem pediu marcou o ponto de encontro como lugar público e movimentado
  /// (nulo em pedidos antigos).
  final bool? publicPlace;

  /// Códigos que o guia já digitou para iniciar (no máximo
  /// [maxCodeTries]).
  final int codeTries;

  /// Quando o guia confirmou o código e o acompanhamento começou.
  final DateTime? startedAt;

  /// Quem encerrou por segurança ('guia' ou 'solicitante') e o motivo.
  final String endedBy;
  final String endReason;

  static const maxCodeTries = 5;

  /// Distância aproximada (m) entre quem pediu e o ponto do guia, calculada
  /// no aparelho de quem pediu. O guia não recebe a posição antes de aceitar.
  final double? approxDistance;

  final String id;
  final DocumentReference<Map<String, dynamic>>? reference;
  final String status;
  final String requesterId;
  final String requesterName;
  final String requesterPhone;
  final String requesterProfile;
  final String guideId;
  final String guideName;
  final String guidePhone;
  final String origin;
  final String destination;
  final String schedule;
  final String notes;
  final DateTime? createdAt;

  /// Nota de 1 a 5 dada por quem pediu, depois de concluído.
  final int? rating;
  final String ratingComment;

  /// Posição compartilhada por quem pediu durante o acompanhamento.
  final LatLng? requesterLocation;
  final DateTime? locationAt;

  bool get open => _openStatuses.contains(status);
  bool get accepted => status == 'aceito';

  /// O guia conferiu o código: os dois estão juntos.
  bool get inProgress => status == 'em_andamento';

  /// Aceito ou em andamento: a posição pode ser compartilhada.
  bool get active => accepted || inProgress;
  bool get done => status == 'concluido';
  bool get canRate => done && rating == null;
  bool get canGuideRate => done && guideRating == null;
  bool get sharingLocation => active && requesterLocation != null;
  int get codeTriesLeft => (maxCodeTries - codeTries).clamp(0, maxCodeTries);

  String get statusLabel => requestStatusLabels[status] ?? status;

  static GuideRequest fromMap(
    String id,
    Map<String, dynamic> data, {
    DocumentReference<Map<String, dynamic>>? reference,
  }) {
    final loc = data['requesterLocation'];
    return GuideRequest(
      id: id,
      reference: reference,
      status: data['status'] as String? ?? 'pendente',
      requesterId: data['requesterId'] as String? ?? '',
      requesterName: data['requesterName'] as String? ?? 'Pessoa',
      requesterPhone: (data['requesterPhone'] as String? ?? '').trim(),
      requesterProfile: data['requesterProfile'] as String? ?? '',
      guideId: data['guideId'] as String? ?? '',
      guideName: data['guideName'] as String? ?? 'Guia',
      guidePhone: (data['guidePhone'] as String? ?? '').trim(),
      origin: data['origin'] as String? ?? '',
      destination: data['destination'] as String? ?? '',
      schedule: data['schedule'] as String? ?? '',
      notes: data['notes'] as String? ?? '',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      rating: (data['rating'] as num?)?.toInt(),
      ratingComment: data['ratingComment'] as String? ?? '',
      requesterLocation: loc is GeoPoint
          ? LatLng(loc.latitude, loc.longitude)
          : null,
      locationAt: (data['locationAt'] as Timestamp?)?.toDate(),
      approxDistance: (data['approxDistance'] as num?)?.toDouble(),
      publicPlace: data['publicPlace'] as bool?,
      codeTries: (data['codeTries'] as num?)?.toInt() ?? 0,
      startedAt: (data['startedAt'] as Timestamp?)?.toDate(),
      endedBy: data['endedBy'] as String? ?? '',
      endReason: data['endReason'] as String? ?? '',
      guideRating: (data['guideRating'] as num?)?.toInt(),
      guideRatingComment: data['guideRatingComment'] as String? ?? '',
    );
  }

  static GuideRequest fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      fromMap(doc.id, doc.data() ?? const {}, reference: doc.reference);

  /// Pedido recém-criado, ainda sem data do servidor: fica no topo.
  static const _pending = 8640000000000000;

  /// Mais recentes primeiro.
  static List<GuideRequest> sorted(Iterable<GuideRequest> items) =>
      [...items]..sort(
        (a, b) => (b.createdAt?.millisecondsSinceEpoch ?? _pending).compareTo(
          a.createdAt?.millisecondsSinceEpoch ?? _pending,
        ),
      );
}

/// Resumo do histórico de um guia.
class GuideStats {
  const GuideStats({this.done = 0, this.ratingCount = 0, this.ratingSum = 0});

  factory GuideStats.of(Iterable<GuideRequest> requests) {
    var done = 0, count = 0, sum = 0;
    for (final r in requests) {
      if (!r.done) continue;
      done++;
      if (r.rating != null) {
        count++;
        sum += r.rating!;
      }
    }
    return GuideStats(done: done, ratingCount: count, ratingSum: sum);
  }

  final int done;
  final int ratingCount;
  final int ratingSum;

  double? get average => ratingCount == 0 ? null : ratingSum / ratingCount;
}

/// Ações sobre pedidos de acompanhamento.
class GuideService {
  GuideService._();

  static final _db = FirebaseFirestore.instance;

  static const _locationFields = ['requesterLocation', 'locationAt'];

  /// O guia aceita, recusa ou conclui. Ao encerrar, a posição compartilhada
  /// é apagada do pedido. O telefone do guia só vai para a pessoa quando o
  /// acompanhamento começa (ver MeetingService.start).
  static Future<void> respond(GuideRequest request, String status) =>
      request.reference!.update({
        'status': status,
        if (status != 'aceito')
          for (final f in _locationFields) f: FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Quem pediu cancela; a posição compartilhada também sai.
  static Future<void> cancel(GuideRequest request) =>
      request.reference!.update({
        'status': 'cancelado',
        for (final f in _locationFields) f: FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Avalia o guia depois de concluído. A nota entra no pedido e na média
  /// pública do guia na mesma gravação (as regras conferem as duas).
  static Future<void> rate(
    GuideRequest request,
    int stars, {
    String comment = '',
  }) async {
    final guideRef = _db.collection('guides').doc(request.guideId);
    final guideExists = (await guideRef.get()).exists;
    final batch = _db.batch()
      ..update(request.reference!, {
        'rating': stars,
        if (comment.trim().isNotEmpty) 'ratingComment': comment.trim(),
        'ratedAt': FieldValue.serverTimestamp(),
      });
    if (guideExists) {
      batch.update(guideRef, {
        'ratingSum': FieldValue.increment(stars),
        'ratingCount': FieldValue.increment(1),
        'lastRatedRequest': request.id,
      });
    }
    await batch.commit();
  }
}

/// Resumo público de quem pede ajuda (`people/{uid}`), visto pelos guias:
/// média das notas dadas pelos guias e se o e-mail foi confirmado.
class PersonSummary {
  const PersonSummary({
    this.ratingSum = 0,
    this.ratingCount = 0,
    this.emailVerified = false,
  });

  final int ratingSum;
  final int ratingCount;
  final bool emailVerified;

  double? get average => ratingCount == 0 ? null : ratingSum / ratingCount;

  String get label => [
    if (average == null)
      'Ainda sem avaliações de guias'
    else
      'Nota dos guias: ${formatRating(average!)} de 5 '
          '($ratingCount)',
    if (emailVerified) 'e-mail confirmado',
  ].join(' • ');

  static PersonSummary fromMap(Map<String, dynamic>? data) => PersonSummary(
    ratingSum: (data?['ratingSum'] as num?)?.toInt() ?? 0,
    ratingCount: (data?['ratingCount'] as num?)?.toInt() ?? 0,
    emailVerified: data?['emailVerified'] as bool? ?? false,
  );
}

/// Resumo de quem pede ajuda e avaliação feita pelo guia.
class People {
  People._();

  static final _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> doc(String uid) =>
      _db.collection('people').doc(uid);

  static Future<PersonSummary> summary(String uid) async =>
      PersonSummary.fromMap((await doc(uid).get()).data());

  /// Guarda se o e-mail está confirmado (as regras conferem pelo login).
  static Future<void> syncEmail(String uid, bool verified) =>
      doc(uid).set({'emailVerified': verified}, SetOptions(merge: true));

  /// O guia avalia quem acompanhou. A nota entra no pedido e no resumo da
  /// pessoa na mesma gravação.
  static Future<void> rate(
    GuideRequest request,
    int stars, {
    String comment = '',
  }) async {
    final batch = _db.batch()
      ..update(request.reference!, {
        'guideRating': stars,
        if (comment.trim().isNotEmpty) 'guideRatingComment': comment.trim(),
        'guideRatedAt': FieldValue.serverTimestamp(),
      })
      ..set(doc(request.requesterId), {
        'ratingSum': FieldValue.increment(stars),
        'ratingCount': FieldValue.increment(1),
        'lastRatedRequest': request.id,
      }, SetOptions(merge: true));
    await batch.commit();
  }
}

/// Vínculo "pessoa que acompanho" (`guideLinks/{guideId}_{personId}`).
///
/// O guia propõe a partir de um pedido que atendeu; a pessoa confirma.
/// Só depois disso os pedidos dela chegam ao guia a qualquer distância.
/// Qualquer um dos dois pode desfazer quando quiser.
class GuideLink {
  const GuideLink({
    required this.guideId,
    required this.personId,
    this.guideName = 'Guia',
    this.personName = 'Pessoa',
    this.confirmed = false,
    this.reference,
  });

  final String guideId;
  final String personId;
  final String guideName;
  final String personName;
  final bool confirmed;
  final DocumentReference<Map<String, dynamic>>? reference;

  static String idFor(String guideId, String personId) =>
      '${guideId}_$personId';

  static GuideLink fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return GuideLink(
      guideId: data['guideId'] as String? ?? '',
      personId: data['personId'] as String? ?? '',
      guideName: data['guideName'] as String? ?? 'Guia',
      personName: data['personName'] as String? ?? 'Pessoa',
      confirmed: data['status'] == 'aceito',
      reference: doc.reference,
    );
  }
}

/// Vínculos, ponto de atendimento e cálculo de distância dos pedidos.
class GuideLinks {
  GuideLinks._();

  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _links =>
      _db.collection('guideLinks');

  static Stream<QuerySnapshot<Map<String, dynamic>>> ofGuide(String uid) =>
      _links.where('guideId', isEqualTo: uid).limit(100).snapshots();

  static Stream<QuerySnapshot<Map<String, dynamic>>> ofPerson(String uid) =>
      _links.where('personId', isEqualTo: uid).limit(100).snapshots();

  /// O guia propõe acompanhar quem ele atendeu em [request].
  static Future<void> propose(GuideRequest request, String guideName) =>
      _links.doc(GuideLink.idFor(request.guideId, request.requesterId)).set({
        'guideId': request.guideId,
        'personId': request.requesterId,
        'guideName': guideName,
        'personName': request.requesterName,
        'fromRequest': request.id,
        'status': 'pendente',
        'createdAt': FieldValue.serverTimestamp(),
      });

  /// A pessoa confirma o vínculo.
  static Future<void> confirm(GuideLink link) => link.reference!.update({
    'status': 'aceito',
    'acceptedAt': FieldValue.serverTimestamp(),
  });

  /// Qualquer um dos dois desfaz (ou a pessoa recusa o convite).
  static Future<void> remove(GuideLink link) => link.reference!.delete();

  /// Grava o ponto de atendimento do guia (arredondado) e o índice de região.
  static Future<void> setBase(String uid, LatLng where) {
    final base = roundedBase(where);
    return _db.collection('guides').doc(uid).update({
      'base': GeoPoint(base.latitude, base.longitude),
      'geohash': Geohash.encode(base),
      'baseAt': FieldValue.serverTimestamp(),
    });
  }

  /// Guias com ponto de atendimento a até 1 km de [me].
  static Future<List<GuideInfo>> near(LatLng me) async {
    final snaps = await Future.wait([
      for (final (start, end) in Geohash.queryBounds(me, guideSearchRadius))
        _db
            .collection('guides')
            .orderBy('geohash')
            .startAt([start])
            .endAt([end])
            .limit(50)
            .get(),
    ]);
    return [
      for (final s in snaps)
        for (final d in s.docs) GuideInfo.fromMap(d.id, d.data()),
    ];
  }

  /// Perfis dos guias de preferência, a qualquer distância.
  static Future<List<GuideInfo>> byIds(Iterable<String> ids) async {
    final list = ids.toList();
    final out = <GuideInfo>[];
    for (var i = 0; i < list.length; i += 30) {
      final snap = await _db
          .collection('guides')
          .where(FieldPath.documentId, whereIn: list.skip(i).take(30).toList())
          .get();
      out.addAll(snap.docs.map((d) => GuideInfo.fromMap(d.id, d.data())));
    }
    return out;
  }
}
