import 'package:dox_mailer/dox_mailer.dart';
import 'package:test/test.dart';

void main() {
  group('SmtpEncryption.fromEnv', () {
    test('ignores the case and outer spaces', () {
      expect(SmtpEncryption.fromEnv('TLS'), SmtpEncryption.tls);
      expect(SmtpEncryption.fromEnv(' StartTls '), SmtpEncryption.starttls);
      expect(SmtpEncryption.fromEnv('none'), SmtpEncryption.none);
    });

    test('a bad value names the key and the value', () {
      expect(
        () => SmtpEncryption.fromEnv('ssl'),
        throwsA(
          isA<ArgumentError>().having(
            (ArgumentError e) => e.toString(),
            'message',
            allOf(
              contains('MAIL_ENCRYPTION must be starttls, tls or none'),
              contains('ssl'),
            ),
          ),
        ),
      );
    });
  });
}
