/// Um item do indicador de perfil completo.
class CompletenessItem {
  const CompletenessItem(this.id, this.label, this.hint, {required this.done});

  final String id;
  final String label;

  /// O que fazer para completar (ou por que ajuda).
  final String hint;
  final bool done;
}

/// Quanto do perfil está preenchido e o que falta para ganhar mais
/// confiança. Para guias, a verificação de identidade também conta.
class ProfileCompleteness {
  const ProfileCompleteness(this.items);

  factory ProfileCompleteness.of({
    required bool hasPhoto,
    required bool hasPhone,
    required bool emailVerified,
    required int contacts,
    required bool contactsTested,
    required bool isGuide,
    required bool verified,
  }) => ProfileCompleteness([
    CompletenessItem(
      'foto',
      'Foto de perfil',
      'Quem acompanha ou é acompanhado reconhece você no encontro.',
      done: hasPhoto,
    ),
    CompletenessItem(
      'telefone',
      'Telefone',
      'Para combinar o encontro depois de confirmado.',
      done: hasPhone,
    ),
    CompletenessItem(
      'email',
      'E-mail confirmado',
      'Mostra aos guias que a conta é de verdade.',
      done: emailVerified,
    ),
    CompletenessItem(
      'contatos',
      'Contatos de emergência',
      'Recebem sua localização no SOS e o link do trajeto.',
      done: contacts > 0,
    ),
    CompletenessItem(
      'teste',
      'Contatos testados',
      'Uma mensagem de teste confirma que o número está certo.',
      done: contacts > 0 && contactsTested,
    ),
    if (isGuide)
      CompletenessItem(
        'verificacao',
        'Identidade verificada',
        'Só guias verificados aparecem na busca.',
        done: verified,
      ),
  ]);

  final List<CompletenessItem> items;

  int get done => items.where((i) => i.done).length;

  /// De 0 a 100.
  int get percent => items.isEmpty ? 100 : (done * 100 / items.length).round();

  List<CompletenessItem> get missing => items.where((i) => !i.done).toList();

  bool get complete => missing.isEmpty;
}
