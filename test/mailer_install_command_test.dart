import 'dart:async';
import 'dart:io';

import 'package:dox_annotation/install.dart';
import 'package:dox_mailer/commands.dart';
import 'package:test/test.dart';

/// records the `dart` commands, runs nothing
class FakeRunner extends ProcessRunner {
  final List<String> calls = <String>[];

  @override
  Future<int> run(String executable, List<String> args, String folder) async {
    calls.add(args.join(' '));
    return 0;
  }
}

void main() {
  late Directory root;
  late FakeRunner runner;

  void setUpApp() {
    root = Directory.systemTemp.createTempSync('dox_mailer_install_');
    File('${root.path}/pubspec.yaml').writeAsStringSync(
      'name: my_app\n\ndependencies:\n  dox_core: ^3.1.0\n'
      '  dox_builder: ^3.1.0\n',
    );
    File('${root.path}/.env').writeAsStringSync('APP_KEY=x\n');
    runner = FakeRunner();
    exitCode = 0;
  }

  setUp(setUpApp);

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  /// a fresh app folder, in the middle of a test
  Future<void> tearDownAndSetUp() async {
    root.deleteSync(recursive: true);
    setUpApp();
  }

  String read(String path) => File('${root.path}/$path').readAsStringSync();

  Future<void> install(List<String> args) {
    return MailerInstallCommand(root: root, runner: runner).run(args);
  }

  /// every file of the app and its text
  Map<String, String> snapshot() {
    Map<String, String> files = <String, String>{};
    for (FileSystemEntity f in root.listSync(recursive: true)) {
      if (f is File) files[f.path] = f.readAsStringSync();
    }
    return files;
  }

  test('sets up the log transport by default', () async {
    await install(<String>[]);
    expect(exitCode, 0);
    expect(runner.calls, <String>[
      'pub add --dev build_runner',
      'run build_runner build',
    ]);
    expect(
      read('lib/config/mail.dart'),
      allOf(
        contains("Env.get('MAIL_MAILER', 'log')"),
        contains("'log': LogTransport()"),
        isNot(contains('SmtpTransport')),
      ),
    );
    expect(
      read('lib/providers/mail_provider.dart'),
      allOf(
        contains("import 'package:my_app/config/mail.dart';"),
        contains('AppMailProvider extends MailProvider'),
      ),
    );
    expect(
      read('.env'),
      'APP_KEY=x\nMAIL_MAILER=log\nMAIL_FROM=hello@example.com\n',
    );
  });

  test('every transport writes its mailer and its keys', () async {
    Map<String, List<String>> expected = <String, List<String>>{
      'smtp': <String>['SmtpTransport(', 'MAIL_HOST=smtp.example.com'],
      'resend': <String>['ResendTransport(', 'RESEND_API_KEY='],
      'mailgun': <String>['MailgunTransport(', 'MAILGUN_DOMAIN='],
      'postmark': <String>['PostmarkTransport(', 'POSTMARK_TOKEN='],
      'cloudflare': <String>['CloudflareTransport(', 'CLOUDFLARE_API_TOKEN='],
      'ses': <String>['SesV2Transport(', 'AWS_REGION=us-east-1'],
    };
    for (String transport in expected.keys) {
      await tearDownAndSetUp();
      await install(<String>['--transport=$transport']);
      expect(exitCode, 0, reason: transport);
      expect(
        read('lib/config/mail.dart'),
        allOf(
          contains(expected[transport]![0]),
          contains("'MAIL_MAILER', '$transport'"),
          contains("'log': LogTransport()"),
        ),
        reason: transport,
      );
      expect(read('.env'), contains(expected[transport]![1]));
      expect(read('.env'), contains('MAIL_MAILER=$transport\n'));
    }
  });

  test('smtp reads the encryption from MAIL_ENCRYPTION', () async {
    List<String> printed = <String>[];
    await runZoned(
      () => install(<String>['--transport=smtp']),
      zoneSpecification: ZoneSpecification(
        print: (Zone self, ZoneDelegate parent, Zone zone, String line) =>
            printed.add(line),
      ),
    );
    expect(
      read('lib/config/mail.dart'),
      allOf(
        contains('encryption: SmtpEncryption.fromEnv('),
        contains('// starttls (port 587), tls (port 465) or none'),
        contains("Env.get('MAIL_ENCRYPTION', 'starttls')"),
      ),
    );
    expect(read('.env'), contains('MAIL_ENCRYPTION=starttls\n'));
    expect(printed.join('\n'), contains('MAIL_ENCRYPTION=none'));
  });

  test('an older config gets no MAIL_ENCRYPTION key, but a note', () async {
    Directory('${root.path}/lib/config').createSync(recursive: true);
    File('${root.path}/lib/config/mail.dart').writeAsStringSync(
      "defaultMailer: Env.get('MAIL_MAILER', 'smtp'),\n"
      "'smtp': SmtpTransport(host: 'localhost'),\n",
    );
    List<String> printed = <String>[];
    await runZoned(
      () => install(<String>['--transport=smtp']),
      zoneSpecification: ZoneSpecification(
        print: (Zone self, ZoneDelegate parent, Zone zone, String line) =>
            printed.add(line),
      ),
    );
    expect(
      read('.env'),
      'APP_KEY=x\nMAIL_MAILER=smtp\nMAIL_FROM=hello@example.com\n'
      'MAIL_HOST=smtp.example.com\nMAIL_PORT=587\nMAIL_USERNAME=\n'
      'MAIL_PASSWORD=\n',
    );
    expect(
      printed.join('\n'),
      allOf(
        contains('add or replace'),
        contains('encryption: SmtpEncryption.fromEnv('),
        contains("Env.get('MAIL_ENCRYPTION', 'starttls')"),
        isNot(contains('MAIL_ENCRYPTION=none')),
      ),
    );
  });

  /// run the smtp install over [config], give what it printed
  Future<String> installOver(String config) async {
    Directory('${root.path}/lib/config').createSync(recursive: true);
    File('${root.path}/lib/config/mail.dart').writeAsStringSync(config);
    List<String> printed = <String>[];
    await runZoned(
      () => install(<String>['--transport=smtp']),
      zoneSpecification: ZoneSpecification(
        print: (Zone self, ZoneDelegate parent, Zone zone, String line) =>
            printed.add(line),
      ),
    );
    return printed.join('\n');
  }

  test('MAIL_ENCRYPTION only in a comment does not count', () async {
    String out = await installOver(
      "'smtp': SmtpTransport(\n"
      "  // encryption: SmtpEncryption.fromEnv(Env.get('MAIL_ENCRYPTION')),\n"
      '  /* MAIL_ENCRYPTION\n'
      '     MAIL_ENCRYPTION */\n'
      '),\n',
    );
    expect(read('.env'), isNot(contains('MAIL_ENCRYPTION')));
    expect(out, contains('add or replace'));
  });

  test('a config with no SmtpTransport gets no note', () async {
    String out = await installOver("Env.get('MAIL_MAILER', 'smtp');\n");
    expect(read('.env'), isNot(contains('MAIL_ENCRYPTION')));
    expect(out, isNot(contains('encryption:')));
  });

  test('a config that reads MAIL_ENCRYPTION gets the key', () async {
    Directory('${root.path}/lib/config').createSync(recursive: true);
    File('${root.path}/lib/config/mail.dart').writeAsStringSync(
      "Env.get('MAIL_MAILER', 'smtp'), Env.get('MAIL_ENCRYPTION', 'tls')",
    );
    await install(<String>['--transport=smtp']);
    expect(read('.env'), contains('MAIL_ENCRYPTION=starttls\n'));
  });

  test('--transport with a space works', () async {
    await install(<String>['--transport', 'smtp']);
    expect(read('lib/config/mail.dart'), contains('SmtpTransport('));
  });

  test('the emails folder is made only with dox_view', () async {
    await install(<String>[]);
    expect(Directory('${root.path}/resources').existsSync(), isFalse);
    await tearDownAndSetUp();
    File('${root.path}/pubspec.yaml').writeAsStringSync(
      'name: my_app\ndependencies:\n  dox_core: ^3.1.0\n  dox_view: ^3.1.0\n',
    );
    await install(<String>[]);
    expect(
      Directory('${root.path}/resources/views/emails').existsSync(),
      isTrue,
    );
  });

  test('a second run changes nothing', () async {
    await install(<String>['--transport=smtp']);
    File('${root.path}/lib/config/mail.dart').writeAsStringSync('mine');
    Map<String, String> before = snapshot();
    await install(<String>['--transport=smtp']);
    expect(snapshot(), before);
  });

  test('a bad option stops with exit code 1 and writes nothing', () async {
    for (List<String> args in <List<String>>[
      <String>['--transport=pigeon'],
      <String>['--transpor=smtp'],
      <String>['--transport'],
      <String>['--transport='],
      <String>['smtp'],
    ]) {
      Map<String, String> before = snapshot();
      await install(args);
      expect(exitCode, 1, reason: '$args');
      expect(runner.calls, isEmpty, reason: '$args');
      expect(snapshot(), before, reason: '$args');
      exitCode = 0;
    }
  });

  test('existing .env keys and comments stay the same', () async {
    String env = '# mine\nMAIL_FROM=me@mine.dev # keep\nAPP_KEY=x\n';
    File('${root.path}/.env').writeAsStringSync(env);
    await install(<String>[]);
    expect(read('.env'), startsWith(env));
    expect(read('.env'), isNot(contains('hello@example.com')));
  });

  test(
    'another transport on a second run keeps the config and its keys',
    () async {
      await install(<String>['--transport=smtp']);
      Map<String, String> before = snapshot();
      await install(<String>['--transport=resend']);
      expect(snapshot(), before);
      expect(read('.env'), isNot(contains('RESEND')));
      expect(read('lib/config/mail.dart'), contains("'MAIL_MAILER', 'smtp'"));
    },
  );
}
