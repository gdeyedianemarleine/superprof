part of 'operations.dart';

extension _PermissionAccess on _OperationsPanelState {
  Future<void> editPermissions(Data item) async {
    final session = widget.api.sessionId;
    final status = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _PermissionEditor(account: item, api: widget.api, session: session),
      ),
    );
    if (!mounted || session != widget.api.sessionId) return;
    if (status == 'expired') {
      widget.onExpired?.call();
      return;
    }
    if (status == 'saved') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Permissions enregistrées. Sessions de l’agent fermées.',
          ),
        ),
      );
      await refresh();
    }
  }
}

class _PermissionEditor extends StatefulWidget {
  const _PermissionEditor({
    required this.api,
    required this.account,
    required this.session,
  });
  final Api api;
  final Data account;
  final String session;

  @override
  State<_PermissionEditor> createState() => _PermissionEditorState();
}

class _PermissionEditorState extends State<_PermissionEditor> {
  String get path => "admin/accounts/${widget.account['id']}/permissions";
  int? version;
  List<Data> capabilities = [];
  Set<String> previous = {}, denied = {};
  bool failed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  void checkSession() {
    if (widget.api.sessionId != widget.session) throw SessionExpired();
  }

  Future<void> load() async {
    setState(() {
      failed = false;
      version = null;
    });
    try {
      checkSession();
      final Data response = await widget.api.call(path);
      if (!mounted) return;
      checkSession();
      final available = List<Data>.from(response['capabilities']);
      final restrictions = Set<String>.from(response['denied']);
      final roles = Set<String>.from(response['roles']);
      final keys = available.map((c) => c['key'] as String).toSet();
      if (!roles.every(_staffRoles.contains) ||
          !keys.containsAll(restrictions) ||
          available.any(
            (c) => !roles.contains(c['role']) || c['label'] is! String,
          ) ||
          keys.length != available.length ||
          response['version'] is! int) {
        throw const FormatException();
      }
      setState(() {
        capabilities = available;
        previous = restrictions;
        denied = {...previous};
        version = response['version'];
      });
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  List<Data> get changed => capabilities
      .where((c) => previous.contains(c['key']) != denied.contains(c['key']))
      .toList();

  Future<void> review() async {
    if (changed.isEmpty || version == null) return;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AccessDialog(
        title: 'Confirmer les permissions',
        action: 'permissions',
        account: _accountLabel(widget.account),
        summary: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final c in changed)
              txt(
                "${denied.contains(c['key']) ? 'Retirer' : 'Rétablir'} · ${c['label']}",
              ),
          ],
        ),
        submit: (reason) async {
          checkSession();
          await widget.api.call(path, {
            'version': version,
            'denied': denied.toList()..sort(),
            'reason': reason,
          });
          checkSession();
        },
      ),
    );
    if (!mounted || result == null) return;
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Permissions')),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              bold(_accountLabel(widget.account), 19),
              gap,
              if (failed) ...[
                txt('Impossible de charger les permissions.'),
                button('Réessayer', load),
              ] else if (version == null)
                const LinearProgressIndicator()
              else ...[
                txt(
                  'Activez les actions autorisées pour chaque rôle. Le retrait d’une action ne masque pas les listes de dossiers.',
                  14,
                  muted,
                ),
                for (final role in _staffRoles)
                  if (capabilities.any((c) => c['role'] == role)) ...[
                    space,
                    panel(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bold(_roles[role]!, 17),
                          for (final c in capabilities.where(
                            (c) => c['role'] == role,
                          ))
                            CheckboxListTile(
                              key: ValueKey<String>(c['key']),
                              value: !denied.contains(c['key']),
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: EdgeInsets.zero,
                              title: Text(c['label']),
                              subtitle:
                                  previous.contains(c['key']) ==
                                      denied.contains(c['key'])
                                  ? null
                                  : Text(
                                      denied.contains(c['key'])
                                          ? 'Retrait prévu'
                                          : 'Rétablissement prévu',
                                    ),
                              onChanged: (value) => setState(() {
                                if (value == true) {
                                  denied.remove(c['key']);
                                } else {
                                  denied.add(c['key']);
                                }
                              }),
                            ),
                        ],
                      ),
                      padding: 16,
                    ),
                  ],
                space,
                if (capabilities.isEmpty)
                  txt('Aucune permission modifiable pour ce compte.'),
                button(
                  'Vérifier les changements',
                  changed.isEmpty ? null : review,
                ),
                if (changed.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => denied = {...previous}),
                    child: const Text('Annuler les changements'),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
