part of '../../main.dart';

extension PhoneRecovery on AppState {
  Future<void> recoverPhone() async {
    final current = generation;
    final outcome = await sheet<String>(
      'Changer de numéro',
      (ctx) => PhoneChangeForm(api: api),
    );
    if (!mounted || generation != current) return;
    if (outcome == 'expired') throw SessionExpired();
    if (outcome == 'confirmed') {
      try {
        await signOut();
      } finally {
        if (me != null) await reset();
        api.clearIdentity();
      }
      say('Numéro modifié. Reconnectez-vous avec le nouveau numéro.');
    }
  }
}

class PhoneChangeForm extends StatefulWidget {
  const PhoneChangeForm({super.key, required this.api});
  final Api api;
  @override
  State<PhoneChangeForm> createState() => _PhoneChangeFormState();
}

class _PhoneChangeFormState extends State<PhoneChangeForm> {
  final form = GlobalKey<FormState>();
  final phone = TextEditingController(),
      oldCode = TextEditingController(),
      newCode = TextEditingController();
  Data? challenge;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    phone.dispose();
    oldCode.dispose();
    newCode.dispose();
    super.dispose();
  }

  String get normalized {
    final raw = phone.text.replaceAll(RegExp(r'[ .-]'), '');
    return raw.length == 10 ? '+225$raw' : raw;
  }

  void restart() {
    setState(() {
      challenge = null;
      oldCode.clear();
      newCode.clear();
      error = null;
    });
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (challenge == null) {
        final result = await widget.api.call('me/phone/challenge', {
          'phone': normalized,
        });
        requireSms(result);
        if (mounted) setState(() => challenge = result);
      } else {
        await widget.api.call('me/phone', {
          'id': challenge!['id'],
          'oldCode': oldCode.text.trim(),
          'newCode': newCode.text.trim(),
        });
        if (mounted) Navigator.pop(context, 'confirmed');
      }
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget codeField(String title, TextEditingController controller) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      bold(title),
      gap,
      txt('Saisissez le code reçu par SMS.', 14, green),
      gap,
      TextFormField(
        key: ValueKey(title),
        enabled: !busy,
        controller: controller,
        obscureText: true,
        keyboardType: TextInputType.number,
        enableSuggestions: false,
        autocorrect: false,
        decoration: const InputDecoration(
          hintText: '6 chiffres',
          errorMaxLines: 3,
        ),
        validator: (v) => RegExp(r'^\d{6}$').hasMatch(v?.trim() ?? '')
            ? null
            : 'Entrez 6 chiffres.',
      ),
      space,
    ],
  );
  @override
  Widget build(BuildContext context) {
    final step = challenge;
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          panel(
            txt(
              step == null
                  ? 'Gardez les deux téléphones à portée de main.'
                  : 'Vérifiez les SMS de chaque numéro. Ne partagez pas ces codes.',
              14,
              green,
            ),
            padding: 14,
            color: mint,
          ),
          space,
          if (step == null) ...[
            bold('Nouveau numéro ivoirien'),
            gap,
            TextFormField(
              key: const ValueKey('newPhone'),
              enabled: !busy,
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                hintText: '10 chiffres',
                errorMaxLines: 4,
              ),
              validator: (_) =>
                  RegExp(r'^\+2250[157]\d{8}$').hasMatch(normalized)
                  ? null
                  : 'Entrez 10 chiffres commençant par 01, 05 ou 07.',
            ),
            space,
            txt(
              'Vous devez avoir accès aux deux numéros. Les autres sessions seront fermées après confirmation.',
              14,
              muted,
            ),
          ] else ...[
            bold('Vérifier les deux numéros'),
            gap,
            txt(
              'Nouveau numéro se terminant par ${normalized.substring(normalized.length - 4)}',
              14,
              muted,
            ),
            space,
            if (step['expires'] != null)
              txt(
                'Codes valables jusqu’au ${dateStr(step['expires'])}',
                14,
                muted,
              ),
            space,
            codeField('Ancien numéro', oldCode),
            codeField('Nouveau numéro', newCode),
          ],
          if (error != null) ...[
            gap,
            Semantics(
              liveRegion: true,
              child: txt(error!, 14, Theme.of(context).colorScheme.error),
            ),
          ],
          space,
          button(
            busy
                ? 'Vérification…'
                : step == null
                ? 'Demander les deux codes'
                : 'Confirmer le changement',
            busy ? null : submit,
          ),
          if (step != null) ...[
            gap,
            button('Recommencer', busy ? null : restart, secondary: true),
          ],
        ],
      ),
    );
  }
}
