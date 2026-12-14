part of '../../main.dart';

String phoneCodeHint(String? sample) => sample == null || sample.isEmpty
    ? 'Saisissez le code reçu par SMS.'
    : 'Code simulé · $sample';

extension PhoneRecovery on AppState {
  Future<void> recoverPhone() async {
    if (me?['fixture'] == true) {
      await sheet<void>(
        'Changer de numéro',
        (ctx) => txt(
          'Les comptes de démonstration gardent leur numéro. Pour essayer ce parcours local, déconnectez-vous et inscrivez-vous avec un numéro fictif.',
        ),
      );
      return;
    }
    final current = generation;
    final outcome = await sheet<String>(
      'Changer de numéro',
      (ctx) => PhoneChangeForm(api: api),
    );
    if (!mounted || generation != current) return;
    if (outcome == 'expired') throw SessionExpired();
    if (outcome == 'confirmed')
      say('Numéro modifié. Les autres sessions ont été fermées.');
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

  Widget codeField(
    String title,
    String? sample,
    TextEditingController controller,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      bold(title),
      gap,
      txt(phoneCodeHint(sample), 14, green),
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
                  ? 'En simulation locale, utilisez des numéros fictifs. En mode SMS, gardez les deux téléphones à portée de main.'
                  : step['oldCode'] != null
                  ? 'Simulation locale. Aucun SMS réel envoyé.'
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
                hintText: '01 00 00 00 00',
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
            codeField('Ancien numéro', step['oldCode'], oldCode),
            codeField('Nouveau numéro', step['newCode'], newCode),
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
