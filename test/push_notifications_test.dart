import 'package:eam_platform/features/notifications/data/notifications_repository.dart';
import 'package:eam_platform/features/notifications/presentation/notifications_cubit.dart';
import 'package:eam_platform/features/notifications/presentation/push_notifications.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

AppNotification n(String id, {bool read = false, String? link = '/challans/1'}) => AppNotification(
      id: id,
      title: 'Challan CN000$id approved',
      body: 'BRAC',
      link: link,
      isRead: read,
      createdAt: DateTime(2026, 12, 15),
    );

void main() {
  group('newArrivals', () {
    test('first load after sign-in is the backlog: nothing pops up', () {
      expect(newArrivals(null, [n('1'), n('2')]), isEmpty);
    });

    test('only unread items not seen before', () {
      final items = [n('1'), n('2'), n('3', read: true)];
      expect(newArrivals({'1'}, items).map((e) => e.id), ['2']);
    });
  });

  group('popsFor', () {
    test('one pop-up per item, opening its link', () {
      final pops = popsFor([n('1'), n('2', link: null)]);
      expect(pops.map((p) => p.link), ['/challans/1', '/notifications']);
      expect(pops.first.title, 'Challan CN0001 approved');
      expect(pops.first.body, 'BRAC');
    });

    test('many at once: one summary that opens the inbox', () {
      final pops = popsFor([for (var i = 0; i < 5; i++) n('$i')]);
      expect(pops, hasLength(1));
      expect(pops.single.title, '5 new notifications');
      expect(pops.single.link, '/notifications');
    });
  });

  group('popLocally', () {
    test('without FCM (Windows, web, Android not set up): always', () {
      expect(popLocally(fcm: false, lifecycle: AppLifecycleState.paused), isTrue);
      expect(popLocally(fcm: false, lifecycle: AppLifecycleState.resumed), isTrue);
    });

    test('with FCM: only in front, else Android shows the push itself', () {
      expect(popLocally(fcm: true, lifecycle: AppLifecycleState.resumed), isTrue);
      expect(popLocally(fcm: true, lifecycle: AppLifecycleState.paused), isFalse);
      expect(popLocally(fcm: true, lifecycle: AppLifecycleState.hidden), isFalse);
    });
  });
}
