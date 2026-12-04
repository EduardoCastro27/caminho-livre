import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Contatos acionados pelo botão SOS. Ficam salvos apenas no aparelho.
class EmergencyContactsScreen extends StatefulWidget {
  const EmergencyContactsScreen({super.key});

  @override
  State<EmergencyContactsScreen> createState() =>
      _EmergencyContactsScreenState();
}

class _EmergencyContactsScreenState extends State<EmergencyContactsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _relation = TextEditingController();
  final _phone = TextEditingController();
  final _nameFocus = FocusNode();
  String? _editingId;

  @override
  void dispose() {
    _name.dispose();
    _relation.dispose();
    _phone.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _edit(EmergencyContact c) {
    setState(() => _editingId = c.id);
    _name.text = c.name;
    _relation.text = c.relation;
    _phone.text = c.phone;
    _nameFocus.requestFocus();
  }

  void _cancel() {
    setState(() => _editingId = null);
    _name.clear();
    _relation.clear();
    _phone.clear();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    AppState.instance.saveContact(
      EmergencyContact(
        id: _editingId ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: _name.text.trim(),
        relation: _relation.text.trim().isEmpty
            ? 'Contato de confiança'
            : _relation.text.trim(),
        phone: _phone.text.trim(),
      ),
    );
    _cancel();
  }

  Future<void> _delete(EmergencyContact c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover contato?'),
        content: Text('${c.name} deixará de aparecer no botão SOS.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (ok == true) {
      if (_editingId == c.id) _cancel();
      AppState.instance.deleteContact(c.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Contatos de emergência')),
      body: ListenableBuilder(
        listenable: AppState.instance,
        builder: (context, _) {
          final contacts = AppState.instance.contacts;
          return Form(
            key: _formKey,
            child: PageBody(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.emergency_rounded,
                        color: scheme.onErrorContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Estes contatos podem ser acionados rapidamente pelo '
                          'botão SOS durante um deslocamento. Ficam salvos só '
                          'neste aparelho.',
                          style: TextStyle(color: scheme.onErrorContainer),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SectionTitle(
                  'Contatos salvos',
                  subtitle:
                      '${contacts.length} '
                      '${contacts.length == 1 ? 'contato cadastrado' : 'contatos cadastrados'}',
                ),
                if (contacts.isEmpty)
                  const Text(
                    'Nenhum contato salvo ainda. Use o formulário abaixo para '
                    'adicionar seu primeiro contato de confiança.',
                  ),
                for (final c in contacts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        minTileHeight: 72,
                        leading: const Icon(Icons.person_rounded),
                        title: Text(
                          c.name,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text('${c.relation}\n${c.phone}'),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Editar ${c.name}',
                              icon: const Icon(Icons.edit_rounded),
                              onPressed: () => _edit(c),
                            ),
                            IconButton(
                              tooltip: 'Remover ${c.name}',
                              icon: const Icon(Icons.delete_rounded),
                              onPressed: () => _delete(c),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                SectionTitle(
                  _editingId == null
                      ? 'Adicionar novo contato'
                      : 'Editar contato',
                ),
                TextFormField(
                  controller: _name,
                  focusNode: _nameFocus,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nome do contato',
                    hintText: 'Ex.: Cláudia Ferreira',
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Informe o nome.' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _relation,
                  decoration: const InputDecoration(
                    labelText: 'Parentesco ou relação',
                    hintText: 'Ex.: familiar, amigo ou cuidador',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Telefone',
                    hintText: '(91) 90000-0000',
                  ),
                  validator: (v) =>
                      v == null || v.replaceAll(RegExp(r'\D'), '').length < 3
                      ? 'Informe um telefone válido.'
                      : null,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _submit,
                  icon: Icon(
                    _editingId == null
                        ? Icons.person_add_rounded
                        : Icons.save_rounded,
                  ),
                  label: Text(
                    _editingId == null ? 'Salvar contato' : 'Salvar alterações',
                  ),
                ),
                if (_editingId != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _cancel,
                    child: const Text('Cancelar edição'),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
