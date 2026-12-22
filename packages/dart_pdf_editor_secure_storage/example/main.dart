import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_secure_storage/dart_pdf_editor_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

void main() => runApp(const MaterialApp(home: SecureStorageExample()));

/// Signs with an identity that stays in the platform keychain, so it is
/// created once and offered again the next time the app runs.
class SecureStorageExample extends StatefulWidget {
  const SecureStorageExample({super.key});

  @override
  State<SecureStorageExample> createState() => _SecureStorageExampleState();
}

class _SecureStorageExampleState extends State<SecureStorageExample> {
  static const _identityId = 'default';

  final _identities = SecureIdentityStore();

  // Values typed into password fields are kept in the keychain too, never in
  // the PDF.
  late final _editor = PdfEditingController(
    samplePdf(),
    formSecretStore: SecureFormSecretStore(),
  );

  Future<void> _sign() async {
    var identity = await _identities.load(_identityId);
    if (!mounted) return;
    identity ??= await showCreateSigningIdentityDialog(
      context,
      store: _identities,
      storeId: _identityId,
    );
    if (identity == null) return; // cancelled
    await _editor.addSelfSignedSignature(identity, reason: 'Approved');
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Keychain signing'),
          actions: [
            TextButton(onPressed: _sign, child: const Text('Sign')),
          ],
        ),
        body: PdfEditorView(controller: _editor),
      );
}

/// A one-page PDF to work on; a real app would open a file.
Uint8List samplePdf() {
  final editor = PdfEditor(PdfDocument.open(PdfBlankDocument.create()));
  editor.stampPage(0, (page) {
    page.text('Service agreement', x: 72, y: 720, size: 24);
    page.text('Choose Sign to create an identity and sign this page.',
        x: 72, y: 688, size: 12);
  });
  return editor.save();
}
