import 'dart:async';
import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

class EmailPanel extends StatefulWidget {
  const EmailPanel({super.key, required this.api, required this.initial});
  final Api api;
  final Data initial;
  @override
  State<EmailPanel> createState() => _EmailPanelState();
}

class _EmailPanelState extends State<EmailPanel> {
  final email = TextEditingController(), code = TextEditingController();
  late Data status = widget.initial;
  late final String session;
  Data? challenge;
  bool busy = false, replacing = false, removing = false;
  String? error, feedback;
  int remaining = 0;
  Timer? countdown;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
  }

  @override
  void dispose() {
    countdown?.cancel();
    email.dispose();
    code.dispose();
    super.dispose();
  }

  void reset() {
    challenge = null;
    code.clear();
    replacing = false;
    removing = false;
    error = null;
    feedback = null;
  }

  void cooldown() {
    countdown?.cancel();
    remaining = 60;
    countdown = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || t.tick >= 60) t.cancel();
      if (mounted) setState(() => remaining = t.tick >= 60 ? 0 : 60 - t.tick);
    });
  }

  Future<void> request(Future<void> Function() action) async {
    if (busy || session != widget.api.sessionId) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      feedback = null;
    });
    try {
      await action();
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted)
        error = e is String
            ? e
            : 'Connexion interrompue. Vérifiez votre réseau.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() => request(() async {
    final address = email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      throw 'Adresse e-mail invalide.';
    }
    final result = await widget.api.call('me/email/challenge', {
      'email': address,
    });
    if (!mounted || session != widget.api.sessionId) return;
    challenge = result;
    code.clear();
    cooldown();
  });

  Future<void> commit() => request(() async {
    final pin = code.text.trim();
    if (!removing && !RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw 'Entrez les six chiffres du code.';
    }
    final result = removing
        ? await widget.api.call('me/email', null, 'DELETE')
        : await widget.api.call('me/email/verify', {
            'id': challenge!['id'],
            'code': pin,
          });
    if (!mounted || session != widget.api.sessionId) return;
    status = result;
    email.clear();
    reset();
    feedback = status['email'] == null
        ? 'Adresse retirée.'
        : 'Adresse vérifiée.';
  });

  @override
  Widget build(BuildContext context) {
    final verified = status['email'] != null && status['verified_at'] != null;
    final available = status['available'] == true;
    final local = status['local'] == true;
    final waiting = remaining > 0;
    final editing = !verified || replacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (verified) ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                badge('Adresse privée', icon: Icons.verified_outlined),
                gap,
                bold(status['email'], 17),
                txt("Vérifiée le ${dateStr(status['verified_at'])}", 13, muted),
              ],
            ),
            padding: 14,
            color: paper,
          ),
          space,
        ],
        if (!available)
          txt('Envoi indisponible. Réessayez plus tard.', 14, muted),
        if (removing) ...[
          txt(
            'Retirer cette adresse de votre compte ? Vous pourrez en vérifier une autre plus tard.',
          ),
          space,
          button('Confirmer le retrait', busy ? null : commit),
        ] else if (verified && !replacing) ...[
          if (available)
            button(
              'Changer d’adresse',
              busy
                  ? null
                  : () => setState(() {
                      reset();
                      replacing = true;
                    }),
            ),
          gap,
          button(
            'Retirer l’adresse',
            busy
                ? null
                : () => setState(() {
                    reset();
                    removing = true;
                  }),
            secondary: true,
          ),
        ] else if (available && editing) ...[
          if (challenge == null) ...[
            txt(
              local
                  ? 'Utilisez une adresse de test. Les messages restent dans Mailpit, la boîte de test locale.'
                  : 'Votre adresse reste privée. Vous continuerez à vous connecter par téléphone.',
              14,
              muted,
            ),
            space,
            TextField(
              controller: email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Adresse e-mail',
                hintText: 'parent@example.org',
              ),
            ),
            space,
          ] else ...[
            Semantics(
              liveRegion: true,
              child: txt(
                local
                    ? 'Consultez Mailpit pour obtenir le code destiné à ${email.text.trim()}. Il est valable 5 minutes.'
                    : 'Consultez votre boîte de réception à ${email.text.trim()}. Le code est valable 5 minutes.',
              ),
            ),
            space,
            TextField(
              controller: code,
              enabled: !busy,
              keyboardType: TextInputType.number,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Code à 6 chiffres'),
            ),
            space,
            button('Vérifier l’adresse', busy ? null : commit),
            gap,
          ],
          button(
            waiting
                ? 'Nouvel envoi dans $remaining s'
                : challenge == null
                ? 'Envoyer le code'
                : 'Renvoyer le code',
            busy || waiting ? null : send,
            secondary: challenge != null,
          ),
        ],
        if (challenge != null || replacing || removing) ...[
          gap,
          button(
            challenge != null ? 'Corriger l’adresse' : 'Annuler',
            busy
                ? null
                : () => setState(() {
                    final correcting = challenge != null;
                    reset();
                    replacing = correcting && verified;
                  }),
            secondary: true,
          ),
        ],
        if (busy) ...[space, const LinearProgressIndicator()],
        if (error != null || feedback != null) ...[
          space,
          Semantics(
            liveRegion: true,
            child: txt(
              error ?? feedback!,
              14,
              error == null ? green : Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}
