import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

/// Situações de um pedido de acompanhamento (`guideRequests`).
const requestStatusLabels = {
  'pendente': 'Aguardando resposta',
  'aceito': 'Aceito',
  'recusado': 'Recusado',
  'cancelado': 'Cancelado',
  'concluido': 'Concluído',
};

const _openStatuses = ['pendente', 'aceito'];

/// "4,8" no padrão brasileiro.
String formatRating(double value) =>
    value.toStringAsFixed(1).replaceAll('.', ',');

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
    this.since,
    this.ratingSum = 0,
    this.ratingCount = 0,
  });

  final String id;
  final String name;
  final String region;
  final String availability;
  final String notes;
  final List<String> skills;
  final bool active;

  /// Conferido pela equipe do Caminho Livre no portal.
  final bool verified;
  final DateTime? since;
  final int ratingSum;
  final int ratingCount;

  double? get average => ratingCount == 0 ? null : ratingSum / ratingCount;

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
    since: (data['since'] as Timestamp?)?.toDate(),
    ratingSum: (data['ratingSum'] as num?)?.toInt() ?? 0,
    ratingCount: (data['ratingCount'] as num?)?.toInt() ?? 0,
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
  });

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
  bool get done => status == 'concluido';
  bool get canRate => done && rating == null;
  bool get sharingLocation => accepted && requesterLocation != null;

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
  /// é apagada do pedido.
  static Future<void> respond(
    GuideRequest request,
    String status, {
    String guidePhone = '',
  }) => request.reference!.update({
    'status': status,
    if (status == 'aceito') 'guidePhone': guidePhone,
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
