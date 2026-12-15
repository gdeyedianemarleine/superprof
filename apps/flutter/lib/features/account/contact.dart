import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class ContactForm extends StatefulWidget {
  const ContactForm({super.key, required this.api});
  final Api api;

  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final subject = TextEditingController();
  final message = TextEditingController();
  bool consent = false, waiting = false;
  String? error, reference;

  @override
  void dispose() {
    email.dispose();
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (waiting || !consent || !form.currentState!.validate()) return;
    setState(() {
      waiting = true;
      error = null;
    });
    try {
      final result = await widget.api.call('public/contact', {
        'email': email.text.trim(),
        'subject': subject.text.trim(),
        'message': message.text.trim(),
        'consent': true,
      });
      if (!mounted) return;
      reference = result['id'];
      email.clear();
      subject.clear();
      message.clear();
      consent = false;
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (reference != null) ...[
              const Icon(Icons.check_circle_outline, size: 48),
              space,
              bold('Demande reçue', 22),
              txt(
                'Conservez cette référence pour vos échanges avec notre équipe.',
              ),
              space,
              SelectableText(reference!),
              space,
              button(
                'Nouvelle demande',
                () => setState(() => reference = null),
                secondary: true,
              ),
            ] else ...[
              bold('Contacter MINPROF', 24),
              gap,
              txt(
                'Notre équipe pourra vous répondre par e-mail. Évitez de partager des informations sur un enfant, des mots de passe ou des données bancaires.',
              ),
              space,
              TextFormField(
                controller: email,
                enabled: !waiting,
                maxLength: 254,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Adresse e-mail'),
                validator: (v) =>
                    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v!.trim())
                    ? null
                    : 'Vérifiez votre adresse e-mail.',
              ),
              TextFormField(
                controller: subject,
                enabled: !waiting,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Objet'),
                validator: (v) =>
                    v!.trim().isEmpty ? 'Indiquez un objet.' : null,
              ),
              TextFormField(
                controller: message,
                enabled: !waiting,
                maxLength: 2000,
                minLines: 4,
                maxLines: 9,
                decoration: const InputDecoration(labelText: 'Message'),
                validator: (v) =>
                    v!.trim().length < 10 ? '10 caractères minimum.' : null,
              ),
              CheckboxListTile(
                value: consent,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: waiting
                    ? null
                    : (v) => setState(() => consent = v == true),
                title: txt(
                  'J’autorise MINPROF à utiliser ces informations pour traiter ma demande. Le contenu et mon e-mail seront supprimés à la clôture.',
                ),
              ),
              if (error != null) txt(error!),
              space,
              button(
                waiting ? 'Envoi…' : 'Envoyer la demande',
                consent && !waiting ? send : null,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

const _states = {
  'new': 'Nouvelles',
  'active': 'En cours',
  'closed': 'Clôturées',
  'spam': 'Indésirables',
};
const _actions = {
  'active': 'Prendre en charge',
  'closed': 'Clôturer',
  'spam': 'Classer comme indésirable',
};

class ContactInbox extends StatefulWidget {
  const ContactInbox({super.key, required this.api});
  final Api api;
  @override
  State<ContactInbox> createState() => _ContactInboxState();
}

class _ContactInboxState extends State<ContactInbox> {
  String state = 'new';
  String? error;
  int page = 1;
  bool waiting = false, more = false;
  List<Data> items = [];
  Data? detail;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({String? id, String? action}) async {
    if (waiting) return;
    setState(() {
      waiting = true;
      error = null;
    });
    try {
      if (action != null) {
        await widget.api.call('admin/contact/${detail!['id']}', {
          'version': detail!['version'],
          'state': action,
        });
      }
      if (!mounted) return;
      detail = null;
      items = [];
      if (id != null) {
        detail = await widget.api.call('admin/contact/$id');
      } else {
        final result = await widget.api.call(
          'admin/contact?state=$state&page=$page',
        );
        items = (result['items'] as List).cast<Data>();
        more = result['more'];
      }
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  Future<void> transition(String next) async {
    if (next != 'active') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(_actions[next]!),
          content: const Text(
            'Le message, son objet et l’adresse e-mail seront définitivement supprimés. Seul le suivi administratif sera conservé.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmer'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    await load(action: next);
  }

  @override
  Widget build(BuildContext context) {
    final row = detail;
    return Scaffold(
      appBar: AppBar(title: const Text('Demandes de contact')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (waiting)
                const LinearProgressIndicator()
              else if (error != null) ...[
                txt(error!),
                button('Actualiser la liste', () => load()),
              ] else if (row != null) ...[
                button('Retour à la liste', () => load(), secondary: true),
                space,
                txt('Reçue le ${dateStr(row['created'])}'),
                SelectableText(row['id']),
                space,
                if (row['message'] != null) ...[
                  bold(row['subject'], 20),
                  space,
                  SelectableText(row['message']),
                  space,
                  txt(
                    'Adresse déclarée, non vérifiée. Répondez depuis votre messagerie professionnelle sans transmettre de données confidentielles.',
                    14,
                    muted,
                  ),
                  SelectableText(row['email']),
                  space,
                  button(
                    row['state'] == 'new'
                        ? _actions['active']!
                        : _actions['closed']!,
                    () =>
                        transition(row['state'] == 'new' ? 'active' : 'closed'),
                  ),
                  space,
                  button(
                    _actions['spam']!,
                    () => transition('spam'),
                    secondary: true,
                  ),
                ] else
                  txt('Contenu supprimé le ${dateStr(row['updated'])}.'),
              ] else ...[
                Wrap(
                  spacing: 6,
                  children: [
                    for (final choice in _states.entries)
                      ChoiceChip(
                        label: Text(choice.value),
                        selected: state == choice.key,
                        onSelected: (_) {
                          state = choice.key;
                          page = 1;
                          load();
                        },
                      ),
                  ],
                ),
                space,
                if (items.isEmpty) txt('Aucune demande pour cette sélection.'),
                for (final item in items)
                  ListTile(
                    title: Text(
                      'Demande ${item['id'].toString().substring(0, 8)}',
                    ),
                    subtitle: Text(dateStr(item['created'])),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => load(id: item['id']),
                  ),
                Wrap(
                  children: [
                    if (page > 1)
                      TextButton(
                        onPressed: () {
                          page--;
                          load();
                        },
                        child: const Text('Précédent'),
                      ),
                    if (more)
                      TextButton(
                        onPressed: () {
                          page++;
                          load();
                        },
                        child: const Text('Suivant'),
                      ),
                    TextButton(
                      onPressed: () => load(),
                      child: const Text('Actualiser'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
