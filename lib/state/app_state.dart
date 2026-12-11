import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_profile.dart';
import '../services/feedback_service.dart';
import '../services/nearby_service.dart';
import '../services/route_service.dart';

/// Estado global do aplicativo.
///
/// Preferências e contatos de emergência ficam salvos no aparelho (funcionam
/// também para visitantes). Quando a pessoa entra na conta, o perfil assistivo
/// é sincronizado com `users/{uid}` no Firestore. Os contatos de emergência
/// nunca saem do aparelho.
class AppState extends ChangeNotifier {
  AppState._();

  static final AppState instance = AppState._();

  static const _storageKey = 'via_livre_state_v2';

  /// Chave usada antes da troca de nome: lida uma vez para não perder as
  /// preferências e os contatos de emergência guardados no aparelho.
  static const _legacyStorageKey = 'caminho_livre_state_v2';

  final messengerKey = GlobalKey<ScaffoldMessengerState>();

  SharedPreferences? _prefs;
  StreamSubscription<User?>? _authSub;

  UserProfile profile = const UserProfile();
  List<EmergencyContact> contacts = const [];
  bool darkMode = false;
  TextScale textScale = TextScale.standard;
  bool sosBubbleEnabled = true;

  /// Destinos usados recentemente (só no aparelho), para atalhos rápidos.
  List<Place> recents = const [];

  /// A pessoa já leu o aviso de privacidade da gravação de trechos.
  bool recordingPrivacySeen = false;

  /// Na navegação, o mapa gira com a direção da caminhada (falso: norte
  /// sempre para cima).
  bool navHeadingUp = true;

  /// Raio (m) do mapa ao redor da pessoa e dos alertas antecipados.
  double alertRadius = NearbyService.defaultRadius;

  /// Registros que a pessoa já confirmou ou contestou ("colecao/id"), para
  /// não perguntar de novo.
  Set<String> answeredValidations = {};

  /// Perguntas adiadas com "Agora não" nesta sessão.
  final Set<String> snoozedValidations = {};

  /// A pessoa escolheu explorar sem conta a partir da página de abertura.
  bool visitorMode = false;

  User? user;

  bool get firebaseReady => Firebase.apps.isNotEmpty;

  bool get isRegistered => user != null && !user!.isAnonymous;

  bool get canUseApp => isRegistered || visitorMode;

  String get displayName {
    if (profile.name.trim().isNotEmpty) return profile.name.trim();
    final authName = user?.displayName?.trim();
    if (authName != null && authName.isNotEmpty) return authName;
    return isRegistered ? 'Usuário' : 'Visitante';
  }

  /// Nome que as outras pessoas veem: o nome social, se houver.
  String get publicName {
    final nickname = profile.nickname.trim();
    return nickname.isNotEmpty ? nickname : displayName;
  }

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw =
        _prefs!.getString(_storageKey) ?? _prefs!.getString(_legacyStorageKey);
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        profile = UserProfile.fromJson(
          json['profile'] as Map<String, dynamic>?,
        );
        contacts = (json['contacts'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(EmergencyContact.fromJson)
            .toList();
        darkMode = json['darkMode'] as bool? ?? false;
        textScale = TextScale.fromName(json['textScale'] as String?);
        sosBubbleEnabled = json['sosBubbleEnabled'] as bool? ?? true;
        visitorMode = json['visitorMode'] as bool? ?? false;
        preferredRole = json['activeRole'] == AppRole.guide.name
            ? AppRole.guide
            : AppRole.assisted;
        recordingPrivacySeen = json['recordingPrivacySeen'] as bool? ?? false;
        navHeadingUp = json['navHeadingUp'] as bool? ?? true;
        alertRadius = NearbyService.snapRadius(
          (json['alertRadius'] as num?)?.toDouble() ??
              NearbyService.defaultRadius,
        );
        answeredValidations = {
          ...(json['answeredValidations'] as List<dynamic>? ?? [])
              .whereType<String>(),
        };
        recents = (json['recents'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(
              (m) => Place(
                m['name'] as String? ?? '',
                LatLng(
                  (m['lat'] as num?)?.toDouble() ?? 0,
                  (m['lng'] as num?)?.toDouble() ?? 0,
                ),
                detail: m['detail'] as String? ?? '',
              ),
            )
            .where((p) => p.name.isNotEmpty)
            .toList();
      } catch (_) {
        // Estado salvo corrompido: segue com os padrões.
      }
    }

    if (firebaseReady) {
      user = FirebaseAuth.instance.currentUser;
      _authSub = FirebaseAuth.instance.authStateChanges().listen((next) {
        final changed = next?.uid != user?.uid;
        user = next;
        if (changed && isRegistered) unawaited(_pullRemoteProfile());
        notifyListeners();
      });
      if (isRegistered) unawaited(_pullRemoteProfile());
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _persist() async {
    try {
      await _prefs?.setString(
        _storageKey,
        jsonEncode({
          'profile': profile.toJson(),
          'contacts': contacts.map((c) => c.toJson()).toList(),
          'darkMode': darkMode,
          'textScale': textScale.name,
          'sosBubbleEnabled': sosBubbleEnabled,
          'visitorMode': visitorMode,
          'activeRole': preferredRole.name,
          'recordingPrivacySeen': recordingPrivacySeen,
          'navHeadingUp': navHeadingUp,
          'alertRadius': alertRadius,
          // Guarda só as respostas mais recentes.
          'answeredValidations': answeredValidations
              .toList()
              .reversed
              .take(300)
              .toList(),
          'recents': [
            for (final p in recents)
              {
                'name': p.name,
                'detail': p.detail,
                'lat': p.point.latitude,
                'lng': p.point.longitude,
              },
          ],
        }),
      );
    } catch (_) {}
  }

  Future<void> _pullRemoteProfile() async {
    final uid = user?.uid;
    if (uid == null) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final data = snap.data();
      // E-mail trocado pelo link de confirmação: a conta passa a mostrar o
      // novo.
      final email = user?.email;
      if (data != null && email != null && data['email'] != email) {
        unawaited(
          FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .set({'email': email}, SetOptions(merge: true))
              .catchError((_) {}),
        );
      }
      final hasProfile =
          data != null &&
          (data.containsKey('usageMode') ||
              data.containsKey('mobilityProfile') ||
              data.containsKey('highContrast'));
      if (!hasProfile) {
        // Conta nova ou da versão anterior: envia o perfil local.
        await _pushRemoteProfile();
        return;
      }
      {
        profile = UserProfile.fromJson({...data, 'email': user?.email ?? ''})
            .withLocalHealthFrom(profile);
        darkMode =
            data['darkMode'] as bool? ??
            data['highContrast'] as bool? ??
            darkMode;
        textScale = data['textScale'] is String
            ? TextScale.fromName(data['textScale'] as String)
            : textScale;
        await _persist();
        notifyListeners();
      }
    } catch (_) {
      // Sem conexão: usa o que está salvo no aparelho.
    }
  }

  /// Envia o perfil. Nome, nome social e telefone só vão com [identity]
  /// (no cadastro); depois mudam pela tela "Nome e contatos", que grava o
  /// histórico junto (ver `ProfileService`).
  Future<void> _pushRemoteProfile({bool identity = false}) async {
    if (!isRegistered) return;
    final data = profile.toFirestore();
    if (!identity) {
      for (final key in UserProfile.identityKeys) {
        data.remove(key);
      }
    }
    try {
      await FirebaseFirestore.instance.collection('users').doc(user!.uid).set({
        ...data,
        // Sem consentimento, apaga da conta o que tiver sido salvo antes.
        if (!profile.healthConsent)
          for (final key in UserProfile.sensitiveKeys) key: FieldValue.delete(),
        'darkMode': darkMode,
        'textScale': textScale.name,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // O Firestore reenvia quando a conexão voltar.
    }
  }

  void _changed({bool sync = true}) {
    notifyListeners();
    unawaited(_persist());
    if (sync) unawaited(_pushRemoteProfile());
  }

  // ---------------------------------------------------------------- perfil

  void updateProfile(UserProfile next) {
    profile = next;
    _changed();
  }

  void toggleFeedback({bool? voice, bool? vibration, bool? sounds}) {
    final f = profile.feedback;
    profile = profile.copyWith(
      feedback: f.copyWith(
        voice: voice == null ? null : !f.voice,
        vibration: vibration == null ? null : !f.vibration,
        sounds: sounds == null ? null : !f.sounds,
      ),
    );
    _changed();
  }

  void toggleDarkMode() {
    darkMode = !darkMode;
    _changed();
    announce(
      darkMode
          ? 'Tema escuro de alto contraste ativado.'
          : 'Tema claro ativado.',
      speakIt: false,
    );
  }

  void setTextScale(TextScale scale) {
    textScale = scale;
    _changed();
    announce('Tamanho do texto: ${scale.label}.', speakIt: false);
  }

  void setSosBubbleEnabled(bool enabled) {
    sosBubbleEnabled = enabled;
    _changed(sync: false);
  }

  /// Guarda o destino no topo da lista de recentes (até 4, sem repetir).
  void addRecent(Place place) {
    recents = [
      place,
      for (final p in recents)
        if (p.name != place.name) p,
    ].take(4).toList();
    _changed(sync: false);
  }

  void clearRecents() {
    recents = const [];
    _changed(sync: false);
    announce('Destinos recentes apagados.', speakIt: false);
  }

  void setNavHeadingUp(bool headingUp) {
    navHeadingUp = headingUp;
    _changed(sync: false);
    announce(
      headingUp
          ? 'Mapa gira com a sua direção.'
          : 'Mapa com o norte para cima.',
      speakIt: false,
    );
  }

  void setAlertRadius(double meters) {
    alertRadius = meters;
    _changed(sync: false);
    announce(
      'Raio de cobertura: ${NearbyService.radiusLabel(meters)}.',
      speakIt: false,
    );
  }

  void markAnswered(String key) {
    answeredValidations = {...answeredValidations, key};
    _changed(sync: false);
  }

  void snoozeValidation(String key) {
    snoozedValidations.add(key);
    notifyListeners();
  }

  void markRecordingPrivacySeen() {
    recordingPrivacySeen = true;
    _changed(sync: false);
  }

  void enterAsVisitor() {
    visitorMode = true;
    _changed(sync: false);
  }

  Future<void> signOut() async {
    visitorMode = false;
    profile = UserProfile(feedback: profile.feedback);
    await FirebaseAuth.instance.signOut();
    _changed(sync: false);
  }

  /// Depois de excluir a conta: apaga do aparelho tudo o que era dela e
  /// volta à página inicial. Preferências de acessibilidade (tema, texto,
  /// voz) continuam, porque não identificam a pessoa.
  Future<void> forgetAccount() async {
    visitorMode = false;
    profile = UserProfile(feedback: profile.feedback);
    recents = const [];
    answeredValidations = {};
    snoozedValidations.clear();
    recordingPrivacySeen = false;
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    _changed(sync: false);
  }

  /// Grava o perfil completo logo após o cadastro.
  Future<void> saveProfileNow(UserProfile next) async {
    profile = next;
    notifyListeners();
    await _persist();
    await _pushRemoteProfile(identity: true);
  }

  /// Nome, nome social ou telefone já gravados na conta pelo
  /// `ProfileService`: só atualiza o aparelho.
  void applyIdentity({String? name, String? nickname, String? phone}) {
    profile = profile.copyWith(name: name, nickname: nickname, phone: phone);
    _changed(sync: false);
  }

  /// Registra que a mensagem de teste foi enviada ao contato.
  void markContactTested(String id) {
    final now = DateTime.now();
    contacts = [
      for (final c in contacts)
        if (c.id == id) c.markTested(now) else c,
    ];
    _changed(sync: false);
  }

  // ------------------------------------------------------------ perfis

  /// Última escolha de quem usa o app das duas formas.
  AppRole preferredRole = AppRole.assisted;

  /// Modo em uso: define o menu, as telas e os alertas.
  AppRole get role => AppRole.resolve(
    mode: profile.usageMode,
    registered: isRegistered,
    preferred: preferredRole,
  );

  bool get isGuideMode => role == AppRole.guide;

  /// Pode trocar de modo com um toque.
  bool get canSwitchRole => isRegistered && profile.usageMode == UsageMode.both;

  void setRole(AppRole next) {
    if (!canSwitchRole || next == role) return;
    preferredRole = next;
    _changed(sync: false);
    announce('${next.label} ativado.', speakIt: false);
  }

  void switchRole() =>
      setRole(role == AppRole.guide ? AppRole.assisted : AppRole.guide);

  /// Muda a forma de uso e já abre o modo novo.
  void setUsageMode(UsageMode mode, {AppRole? open}) {
    profile = profile.copyWith(usageMode: mode);
    if (open != null) preferredRole = open;
    _changed();
  }

  // -------------------------------------------------- contatos de emergência

  void saveContact(EmergencyContact contact) {
    final index = contacts.indexWhere((c) => c.id == contact.id);
    contacts = index < 0
        ? [...contacts, contact]
        : [
            for (final c in contacts)
              if (c.id == contact.id) contact else c,
          ];
    _changed(sync: false);
    announce(
      index < 0
          ? 'Contato ${contact.name} adicionado.'
          : 'Contato ${contact.name} atualizado.',
    );
  }

  void deleteContact(String id) {
    contacts = contacts.where((c) => c.id != id).toList();
    _changed(sync: false);
    announce('Contato removido da lista de emergência.', speakIt: false);
  }

  // --------------------------------------------------------------- avisos

  /// Mostra um aviso na tela, anuncia ao leitor de tela e, conforme as
  /// preferências, fala, vibra e toca um sinal.
  void announce(
    String message, {
    bool speakIt = true,
    AlertTone tone = AlertTone.info,
    bool assistive = true,
  }) {
    // Com [assistive] falso (modo guia), o aviso aparece só na tela e no
    // leitor de tela, sem voz, vibração ou sons.
    final messenger = messengerKey.currentState;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.campaign_rounded, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          duration: const Duration(seconds: 4),
          showCloseIcon: true,
        ),
      );
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view != null && (!profile.feedback.voice || !assistive)) {
      unawaited(
        SemanticsService.sendAnnouncement(view, message, TextDirection.ltr),
      );
    }
    if (!assistive) return;
    unawaited(
      FeedbackService.instance.alert(
        message,
        profile.feedback,
        tone: tone,
        speakIt: speakIt,
      ),
    );
  }
}
