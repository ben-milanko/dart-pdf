import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_secure_storage/dart_pdf_editor_secure_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('SecureFormSecretStore round-trips through flutter_secure_storage',
      () async {
    final PdfFormSecretStore store = SecureFormSecretStore();
    await store.write('doc-a', 'pin', '1234');
    await store.write('doc-a', 'pw', 'hunter2');
    await store.write('doc-b', 'pw', 'other');
    expect(await store.readAll('doc-a'), {'pin': '1234', 'pw': 'hunter2'});
    await store.remove('doc-a', 'pin');
    expect(await store.read('doc-a', 'pin'), isNull);
    await store.clearDocument('doc-a');
    expect(await store.readAll('doc-a'), isEmpty);
    expect(await store.read('doc-b', 'pw'), 'other');
    await (store as SecureFormSecretStore).clearAll();
    expect(await store.readAll('doc-b'), isEmpty);
  });

  test('SecureIdentityStore round-trips through flutter_secure_storage',
      () async {
    final PdfIdentityStore store = SecureIdentityStore();
    final ada = PdfSigningIdentity.generate(name: 'Ada Lovelace');
    await store.save('ada', ada);
    await store.save('grace', PdfSigningIdentity.generate(name: 'Grace'));
    await store.save('ada', ada); // replacing keeps one index entry
    expect(await store.ids(), ['ada', 'grace']);

    final loaded = await store.load('ada');
    expect(loaded, isNotNull);
    expect(loaded!.toPem(), ada.toPem());

    await store.delete('ada');
    expect(await store.load('ada'), isNull);
    expect(await store.ids(), ['grace']);
  });

  test('the two stores share one keychain without colliding', () async {
    const storage = FlutterSecureStorage();
    final identities = SecureIdentityStore(storage: storage);
    final secrets = SecureFormSecretStore(storage: storage);
    await identities.save('x', PdfSigningIdentity.generate(name: 'X'));
    await secrets.write('x', 'pw', 'secret');
    await secrets.clearAll();
    expect(await identities.ids(), ['x']);
    expect(await identities.load('x'), isNotNull);
  });
}
