import 'indicator.dart';

/// Como a pessoa quer usar o app, escolhido no cadastro.
enum UsageMode {
  guided(
    'guided',
    'Ser guiado',
    'Rotas, alertas e pedidos de guia adaptados a você',
  ),
  volunteer(
    'volunteer',
    'Ser guia',
    'Ajudar outras pessoas em trajetos e travessias',
  ),
  both(
    'both',
    'As duas coisas',
    'Alterne entre ser guiado e ser guia com um toque',
  );

  const UsageMode(this.id, this.label, this.description);

  final String id;
  final String label;
  final String description;

  bool get canBeGuided => this != volunteer;
  bool get canGuide => this != guided;

  static UsageMode fromId(String? id) =>
      values.firstWhere((m) => m.id == id, orElse: () => guided);
}

/// Modo em uso agora. Quem escolheu "as duas coisas" alterna entre eles.
enum AppRole {
  assisted('Modo guiado', 'Você está usando o app para ser guiado.'),
  guide('Modo guia', 'Você está usando o app como guia voluntário.');

  const AppRole(this.label, this.description);

  final String label;
  final String description;

  /// Papel ativo: visitantes usam sempre o modo guiado; quem escolheu um
  /// modo só fica nele; quem escolheu os dois usa a última escolha.
  static AppRole resolve({
    required UsageMode mode,
    required bool registered,
    AppRole preferred = assisted,
  }) {
    if (!registered) return assisted;
    return switch (mode) {
      UsageMode.guided => assisted,
      UsageMode.volunteer => guide,
      UsageMode.both => preferred,
    };
  }
}

enum Difficulty {
  light('Leve'),
  moderate('Moderado'),
  intense('Intenso');

  const Difficulty(this.label);

  final String label;

  static Difficulty fromLabel(String? label) => Difficulty.values.firstWhere(
    (d) => d.label == label,
    orElse: () => Difficulty.moderate,
  );
}

enum TextScale {
  standard('Padrão', 1.0),
  large('Grande', 1.15),
  extra('Extra', 1.3);

  const TextScale(this.label, this.factor);

  final String label;
  final double factor;

  static TextScale fromName(String? name) => TextScale.values.firstWhere(
    (s) => s.name == name,
    orElse: () => TextScale.standard,
  );
}

const conditionOptions = [
  'Mobilidade reduzida',
  'Cadeirante',
  'Deficiência visual',
  'Deficiência auditiva',
  'Deficiência cognitiva',
  'Pessoa idosa',
  'Carrinho de bebê',
  'Outro',
];

const mobilityAidOptions = [
  'Cadeira de rodas',
  'Bengala',
  'Muleta',
  'Andador',
  'Cão-guia',
  'Aparelho auditivo',
];

class FeedbackPreferences {
  const FeedbackPreferences({
    this.voice = true,
    this.vibration = true,
    this.sounds = false,
  });

  final bool voice;
  final bool vibration;
  final bool sounds;

  FeedbackPreferences copyWith({bool? voice, bool? vibration, bool? sounds}) =>
      FeedbackPreferences(
        voice: voice ?? this.voice,
        vibration: vibration ?? this.vibration,
        sounds: sounds ?? this.sounds,
      );

  Map<String, dynamic> toJson() => {
    'voice': voice,
    'vibration': vibration,
    'sounds': sounds,
  };

  factory FeedbackPreferences.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const FeedbackPreferences();
    return FeedbackPreferences(
      voice: json['voice'] as bool? ?? true,
      vibration: json['vibration'] as bool? ?? true,
      sounds: json['sounds'] as bool? ?? false,
    );
  }
}

/// O que os outros veem do perfil. Tudo começa visível; a pessoa escolhe
/// o que esconder.
class ProfileVisibility {
  const ProfileVisibility({
    this.photo = true,
    this.needs = true,
    this.ratings = true,
    this.region = true,
  });

  /// Foto para quem tem um acompanhamento aceito ou em andamento.
  final bool photo;

  /// Resumo de acessibilidade no pedido, para o guia se preparar.
  final bool needs;

  /// Avaliações no cartão de guia.
  final bool ratings;

  /// Região no cartão de guia.
  final bool region;

  ProfileVisibility copyWith({
    bool? photo,
    bool? needs,
    bool? ratings,
    bool? region,
  }) => ProfileVisibility(
    photo: photo ?? this.photo,
    needs: needs ?? this.needs,
    ratings: ratings ?? this.ratings,
    region: region ?? this.region,
  );

  Map<String, dynamic> toJson() => {
    'photo': photo,
    'needs': needs,
    'ratings': ratings,
    'region': region,
  };

  factory ProfileVisibility.fromJson(Object? json) => json is Map
      ? ProfileVisibility(
          photo: json['photo'] as bool? ?? true,
          needs: json['needs'] as bool? ?? true,
          ratings: json['ratings'] as bool? ?? true,
          region: json['region'] as bool? ?? true,
        )
      : const ProfileVisibility();
}

/// Perfil do usuário. Todas as informações sobre condições são opcionais e
/// servem apenas para adaptar alertas e rotas.
class UserProfile {
  const UserProfile({
    this.name = '',
    this.nickname = '',
    this.visibility = const ProfileVisibility(),
    this.email = '',
    this.phone = '',
    this.cep = '',
    this.street = '',
    this.number = '',
    this.neighborhood = '',
    this.usageMode = UsageMode.guided,
    this.conditions = const [],
    this.difficulty = Difficulty.moderate,
    this.mobilityAids = const [],
    this.feedback = const FeedbackPreferences(),
    this.avoidBlocked = true,
    this.healthConsent = false,
  });

  /// Nome real (o do documento, para guias verificados). A equipe vê.
  final String name;

  /// Nome social ou apelido: é o que as outras pessoas veem, se preenchido.
  final String nickname;

  final ProfileVisibility visibility;

  /// Nome mostrado a outras pessoas.
  String get publicName =>
      nickname.trim().isNotEmpty ? nickname.trim() : name.trim();

  final String email;
  final String phone;
  final String cep;
  final String street;
  final String number;
  final String neighborhood;
  final UsageMode usageMode;
  final List<String> conditions;
  final Difficulty difficulty;
  final List<String> mobilityAids;
  final FeedbackPreferences feedback;
  final bool avoidBlocked;

  /// Consentimento específico (LGPD, art. 11) para guardar na conta as
  /// condições, o grau de dificuldade e os auxílios. Sem ele, essas
  /// informações ficam só no aparelho.
  final bool healthConsent;

  bool get usesWheels =>
      conditions.contains('Cadeirante') ||
      conditions.contains('Carrinho de bebê') ||
      mobilityAids.contains('Cadeira de rodas');

  bool get hasLowVision =>
      conditions.contains('Deficiência visual') ||
      mobilityAids.contains('Cão-guia');

  bool get hasHearingLoss =>
      conditions.contains('Deficiência auditiva') ||
      mobilityAids.contains('Aparelho auditivo');

  bool get hasAssistiveProfile =>
      conditions.isNotEmpty || mobilityAids.isNotEmpty;

  /// Ajusta o nível de um problema ao perfil da pessoa: o mesmo obstáculo pode
  /// ser apenas "atenção" para uma pessoa e intransponível para outra.
  IndicatorLevel personalLevel(IndicatorLevel base, ProblemType type) {
    if (base == IndicatorLevel.safe) return base;
    if (base == IndicatorLevel.blocked) return base;
    final critical = switch (type.name) {
      'Calçada estreita' ||
      'Buraco' ||
      'Piso irregular' ||
      'Rampa muito inclinada' ||
      'Obstáculo na calçada' => usesWheels && difficulty != Difficulty.light,
      'Sem piso tátil' => hasLowVision && difficulty == Difficulty.intense,
      'Semáforo sem som' => hasLowVision && difficulty == Difficulty.intense,
      _ => false,
    };
    if (critical || difficulty == Difficulty.intense && usesWheels) {
      return IndicatorLevel.blocked;
    }
    return base;
  }

  /// Explica, em uma frase, por que o problema importa para este perfil.
  String? personalNote(ProblemType type) {
    if (usesWheels &&
        const [
          'Calçada estreita',
          'Degrau sem rampa',
          'Rampa muito inclinada',
          'Piso irregular',
          'Sem rampa',
          'Obra',
          'Buraco',
        ].contains(type.name)) {
      return 'Pode impedir a passagem de cadeira de rodas ou carrinho.';
    }
    if (hasLowVision &&
        const [
          'Sem piso tátil',
          'Semáforo sem som',
          'Obstáculo na calçada',
          'Obra',
        ].contains(type.name)) {
      return 'Atenção para quem se orienta pela bengala ou cão-guia.';
    }
    return null;
  }

  String get summary {
    final parts = <String>[
      if (conditions.isNotEmpty) conditions.join(', '),
      if (mobilityAids.isNotEmpty)
        'Uso de ${mobilityAids.join(', ').toLowerCase()}',
    ];
    return parts.isEmpty
        ? 'Perfil padrão de acessibilidade'
        : parts.join(' • ');
  }

  UserProfile copyWith({
    String? name,
    String? nickname,
    ProfileVisibility? visibility,
    String? email,
    String? phone,
    String? cep,
    String? street,
    String? number,
    String? neighborhood,
    UsageMode? usageMode,
    List<String>? conditions,
    Difficulty? difficulty,
    List<String>? mobilityAids,
    FeedbackPreferences? feedback,
    bool? avoidBlocked,
    bool? healthConsent,
  }) => UserProfile(
    name: name ?? this.name,
    nickname: nickname ?? this.nickname,
    visibility: visibility ?? this.visibility,
    email: email ?? this.email,
    phone: phone ?? this.phone,
    cep: cep ?? this.cep,
    street: street ?? this.street,
    number: number ?? this.number,
    neighborhood: neighborhood ?? this.neighborhood,
    usageMode: usageMode ?? this.usageMode,
    conditions: conditions ?? this.conditions,
    difficulty: difficulty ?? this.difficulty,
    mobilityAids: mobilityAids ?? this.mobilityAids,
    feedback: feedback ?? this.feedback,
    avoidBlocked: avoidBlocked ?? this.avoidBlocked,
    healthConsent: healthConsent ?? this.healthConsent,
  );

  /// Campos de saúde (dados sensíveis pela LGPD). Só vão para a conta com
  /// [healthConsent]; sem ele ficam apenas no aparelho.
  static const sensitiveKeys = [
    'conditions',
    'difficulty',
    'mobilityAids',
    'mobilityProfile',
  ];

  Map<String, dynamic> get _sensitive => {
    'conditions': conditions,
    'difficulty': difficulty.label,
    'mobilityAids': mobilityAids,
    // Mantido para compatibilidade com a primeira versão do perfil.
    'mobilityProfile': conditions.isEmpty ? null : conditions.first,
  };

  /// Nome, nome social e telefone: só mudam pela tela "Nome e contatos",
  /// com senha, limite de trocas e histórico (ver as regras).
  static const identityKeys = ['displayName', 'nickname', 'phone'];

  /// Campos gravados em `users/{uid}` (o e-mail vem do Firebase Auth).
  /// Os campos de saúde entram só com consentimento.
  Map<String, dynamic> toFirestore() => {
    'displayName': name,
    'nickname': nickname,
    'phone': phone,
    'visibility': visibility.toJson(),
    'cep': cep,
    'street': street,
    'number': number,
    'neighborhood': neighborhood,
    'usageMode': usageMode.id,
    'feedback': feedback.toJson(),
    'avoidBlocked': avoidBlocked,
    'healthConsent': healthConsent,
    // Mantido para compatibilidade com a primeira versão do perfil.
    'voiceGuidance': feedback.voice,
    if (healthConsent) ..._sensitive,
  };

  /// Cópia completa salva no aparelho.
  Map<String, dynamic> toJson() => {
    ...toFirestore(),
    ..._sensitive,
    'email': email,
  };

  /// Mantém no aparelho as informações de saúde que não foram para a conta.
  UserProfile withLocalHealthFrom(UserProfile local) => healthConsent
      ? this
      : copyWith(
          conditions: local.conditions,
          difficulty: local.difficulty,
          mobilityAids: local.mobilityAids,
        );

  factory UserProfile.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const UserProfile();
    List<String> list(Object? value) =>
        (value as List<dynamic>?)?.whereType<String>().toList() ?? const [];
    final legacyMobility = json['mobilityProfile'] as String?;
    final conditions = list(json['conditions']);
    return UserProfile(
      name: json['displayName'] as String? ?? '',
      nickname: json['nickname'] as String? ?? '',
      visibility: ProfileVisibility.fromJson(json['visibility']),
      email: json['email'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      cep: json['cep'] as String? ?? '',
      street: json['street'] as String? ?? '',
      number: json['number'] as String? ?? '',
      neighborhood: json['neighborhood'] as String? ?? '',
      usageMode: UsageMode.fromId(json['usageMode'] as String?),
      conditions: conditions.isEmpty && legacyMobility != null
          ? [legacyMobility]
          : conditions,
      difficulty: Difficulty.fromLabel(json['difficulty'] as String?),
      mobilityAids: list(json['mobilityAids']),
      feedback: json['feedback'] is Map<String, dynamic>
          ? FeedbackPreferences.fromJson(
              json['feedback'] as Map<String, dynamic>,
            )
          : FeedbackPreferences(voice: json['voiceGuidance'] as bool? ?? true),
      avoidBlocked: json['avoidBlocked'] as bool? ?? true,
      healthConsent: json['healthConsent'] as bool? ?? false,
    );
  }
}

/// Contato de emergência. Fica apenas no aparelho, por privacidade.
class EmergencyContact {
  const EmergencyContact({
    required this.id,
    required this.name,
    required this.relation,
    required this.phone,
    this.testedAt,
  });

  final String id;
  final String name;
  final String relation;
  final String phone;

  /// Última mensagem de teste enviada para este contato.
  final DateTime? testedAt;

  String get dialNumber => phone.replaceAll(RegExp(r'[^0-9+]'), '');

  EmergencyContact markTested(DateTime at) => EmergencyContact(
    id: id,
    name: name,
    relation: relation,
    phone: phone,
    testedAt: at,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'relation': relation,
    'phone': phone,
    if (testedAt != null) 'testedAt': testedAt!.toIso8601String(),
  };

  factory EmergencyContact.fromJson(Map<String, dynamic> json) =>
      EmergencyContact(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        relation: json['relation'] as String? ?? 'Contato de confiança',
        phone: json['phone'] as String? ?? '',
        testedAt: DateTime.tryParse(json['testedAt'] as String? ?? ''),
      );
}
