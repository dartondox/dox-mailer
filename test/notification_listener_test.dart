import 'package:dox_mailer/dox_mailer.dart';
import 'package:test/test.dart';

class _Ok implements NotificationChannel {
  const _Ok();

  @override
  Future<void> send(Object notifiable, Notification notification) async {}
}

class _Bad implements NotificationChannel {
  const _Bad();

  @override
  Future<void> send(Object notifiable, Notification notification) async =>
      throw StateError('down');
}

class _Hello extends Notification {
  const _Hello();

  @override
  List<NotificationChannel> via(Object notifiable) =>
      const <NotificationChannel>[_Ok(), _Bad()];
}

void main() {
  tearDown(() => Notification.sentListener = null);

  test('sentListener gets each channel send, with its error', () async {
    List<String> seen = <String>[];
    Notification.sentListener = (
      Object who,
      Notification n,
      NotificationChannel c,
      Object? error,
    ) => seen.add('$who ${n.runtimeType} ${c.runtimeType} $error');
    await expectLater(
      Notification.send(<Object>['ann'], const _Hello()),
      throwsA(isA<StateError>()),
    );
    expect(seen, <String>[
      'ann _Hello _Ok null',
      'ann _Hello _Bad Bad state: down',
    ]);
  });
}
