part of 'public_tutor.dart';

bool _validKey(Object? value) =>
    value is String &&
    value.length == 43 &&
    RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(value);

bool _canShare(Api api) {
  final origin = Uri.tryParse(api.origin);
  return origin != null &&
      origin.scheme == 'https' &&
      origin.host.isNotEmpty &&
      origin.host.length <= 253 &&
      origin.userInfo.isEmpty &&
      !origin.hasQuery &&
      !origin.hasFragment &&
      (origin.path.isEmpty || origin.path == '/');
}

// Rebuild from the public key. Never forward the current URL, session or profile.
String _catalogLink(Api api, Object? key) {
  if (!_validKey(key) || !_canShare(api)) return '';
  return publicWebLink(api, '/profil-public-repetiteur', {
    'fiche': key as String,
  });
}

Future<void> _copyLink(BuildContext context, String link) async {
  String message;
  try {
    await Clipboard.setData(ClipboardData(text: link));
    message = 'Lien copié.';
  } catch (_) {
    message = 'Sélectionnez le lien pour le copier.';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<void> _showCode(BuildContext context, String link) async {
  final image = QrImage(
    QrCode.fromData(data: link, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  await showDialog<void>(
    context: context,
    builder: (dialog) => Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 392),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: bold('Catalogue public', 21)),
                  IconButton(
                    tooltip: 'Fermer',
                    onPressed: () => Navigator.pop(dialog),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              gap,
              txt(
                'Scannez ce code pour voir les matières et les classes. Le répétiteur peut désactiver ce partage à tout moment.',
                14,
                muted,
              ),
              gap,
              Semantics(
                image: true,
                label:
                    'QR code du catalogue public. Le même lien est disponible ci-dessous.',
                child: RepaintBoundary(
                  key: const ValueKey('catalog-qr'),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(painter: _CatalogCode(image)),
                  ),
                ),
              ),
              gap,
              SelectableText(link, style: const TextStyle(fontSize: 14)),
              space,
              button('Copier le lien', () {
                Navigator.pop(dialog);
                _copyLink(context, link);
              }, icon: Icons.copy_outlined),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CatalogCode extends CustomPainter {
  const _CatalogCode(this.image);
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    // Four quiet modules on each edge, with no interpolation or decorative overlay.
    final step = size.shortestSide / (image.moduleCount + 8);
    final paint = Paint()..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, paint..color = Colors.white);
    paint.color = Colors.black;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (!image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH((col + 4) * step, (row + 4) * step, step, step),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CatalogCode oldDelegate) => oldDelegate.image != image;
}
