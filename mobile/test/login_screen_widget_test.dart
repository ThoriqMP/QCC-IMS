import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcc_ims_mobile/screens/login_screen.dart';
import 'package:qcc_ims_mobile/services/api_client.dart';
import 'package:qcc_ims_mobile/services/session_store.dart';

void main() {
  testWidgets('LoginScreen menampilkan form Bahasa Indonesia & validasi kosong',
      (tester) async {
    final api = ApiClient(sessionStore: SessionStore());
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          api: api,
          onLoginSuccess: (_) {},
        ),
      ),
    );

    expect(find.text('QCC IMS'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);

    await tester.tap(find.text('Masuk'));
    await tester.pump();

    expect(find.text('Username wajib diisi'), findsOneWidget);
    expect(find.text('Kata sandi wajib diisi'), findsOneWidget);
  });
}
