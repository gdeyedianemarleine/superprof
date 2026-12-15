import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

/// Suggestions fixes selon le rôle et l’étape. Aucun nom, lieu, code ou
/// historique n’est interpolé. Le texte ne quitte le formulaire qu’à l’envoi.
class QuickMessageForm extends StatefulWidget {
  const QuickMessageForm({
    super.key,
    required this.parent,
    required this.state,
    required this.send,
    this.english = false,
  });

  final bool parent;
  final bool english;
  final String state;
  final Future<void> Function(String text) send;

  @override
  State<QuickMessageForm> createState() => _QuickMessageState();
}

class _QuickMessageState extends State<QuickMessageForm> {
  final draft = TextEditingController();
  bool sending = false;
  String? error;
  String tr(String fr, String en) => widget.english ? en : fr;

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  List<String> get suggestions {
    final parent = widget.parent;
    final contextual = switch (widget.state) {
      'En attente' || 'Contre-proposition' =>
        parent
            ? tr(
                'Le créneau proposé vous convient-il ?',
                'Does the proposed time work for you?',
              )
            : tr(
                'Quels sont les objectifs de cette séance ?',
                'What are the goals for this lesson?',
              ),
      'Confirmée' =>
        parent
            ? tr(
                'Quel matériel faut-il préparer ?',
                'What materials should we prepare?',
              )
            : tr(
                'Merci de préparer le cahier et les exercices récents.',
                'Please prepare the notebook and recent exercises.',
              ),
      'En route' || 'Sur place' =>
        parent
            ? tr(
                'Pouvez-vous préciser votre heure d’arrivée ?',
                'When do you expect to arrive?',
              )
            : tr(
                'Un adulte pourra-t-il m’accueillir ?',
                'Will an adult be available to meet me?',
              ),
      'En cours' || 'À valider' || 'Terminée' =>
        parent
            ? tr(
                'Que faut-il revoir avant la prochaine séance ?',
                'What should we review before the next lesson?',
              )
            : tr(
                'Avez-vous des questions sur le travail à revoir ?',
                'Any questions about what to review?',
              ),
      _ => tr(
        'Souhaitez-vous discuter d’un autre créneau ?',
        'Would you like to discuss another time?',
      ),
    };
    return [
      contextual,
      tr('Merci pour votre message.', 'Thank you for your message.'),
      tr(
        'Pouvez-vous préciser votre demande ?',
        'Could you clarify your request?',
      ),
    ];
  }

  void insert(String suggestion) {
    final before = draft.text.trimRight();
    final next = before.isEmpty ? suggestion : '$before $suggestion';
    if (next.runes.length > 1500) {
      setState(
        () => error = tr(
          'Le message dépasse 1 500 caractères.',
          'Your message exceeds 1,500 characters.',
        ),
      );
      return;
    }
    draft.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() => error = null);
  }

  Future<void> send() async {
    final text = draft.text.trim();
    if (sending || text.isEmpty) return;
    if (text.runes.length > 1500 ||
        RegExp(
          r'(?:\d[\s.()\-]*){10}|@|https?://|www\.',
          caseSensitive: false,
        ).hasMatch(text)) {
      setState(
        () => error = tr(
          'Vérifiez la longueur et retirez les coordonnées ou liens.',
          'Check the length and remove contact details or links.',
        ),
      );
      return;
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.send(text);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, 'sent');
      }
    } on SessionExpired {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, 'expired');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e is String
            ? e
            : tr(
                'Envoi non confirmé. Consultez la discussion avant de réessayer.',
                'Delivery not confirmed. Check the conversation before trying again.',
              );
        sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.state == 'En revue')
      return txt(tr('Discussion suspendue.', 'Conversation paused.'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold(tr('Réponses rapides', 'Quick replies'), 16),
        gap,
        txt(
          tr(
            'Touchez une réponse pour l’ajouter au brouillon.',
            'Tap a reply to add it to your draft.',
          ),
          14,
          muted,
        ),
        gap,
        for (final suggestion in suggestions) ...[
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: sending ? null : () => insert(suggestion),
            child: Text(suggestion),
          ),
          gap,
        ],
        TextFormField(
          controller: draft,
          enabled: !sending,
          onChanged: (_) => setState(() => error = null),
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.multiline,
          minLines: 3,
          maxLines: 8,
          maxLength: 1500,
          decoration: InputDecoration(
            labelText: tr('Message', 'Message'),
            alignLabelWithHint: true,
            helperText: tr(
              'Gardez vos coordonnées, codes et adresses privés.',
              'Keep your contact details, codes and addresses private.',
            ),
            helperMaxLines: 4,
            border: const OutlineInputBorder(),
          ),
        ),
        if (error != null) ...[Text(error!), gap],
        button(
          tr('Envoyer', 'Send'),
          sending || draft.text.trim().isEmpty ? null : send,
          icon: Icons.send_outlined,
        ),
        if (sending) ...[gap, const LinearProgressIndicator()],
      ],
    );
  }
}
