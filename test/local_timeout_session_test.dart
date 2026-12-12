import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_session_timeout/local_session_timeout.dart';

void main() {
  late SessionConfig config;
  late List<SessionTimeoutState> expirations;
  late StreamController<void> activity;
  late StreamController<SessionState> sessionStates;

  setUp(() {
    config = SessionConfig(
      invalidateSessionForUserInactivity: const Duration(seconds: 10),
    );
    expirations = [];
    config.stream.listen(expirations.add);
    activity = StreamController<void>.broadcast();
    sessionStates = StreamController<SessionState>();
  });

  tearDown(() {
    config.dispose();
    unawaited(activity.close());
    unawaited(sessionStates.close());
  });

  Widget app({Stream<void>? stream, bool controlled = false}) {
    return SessionTimeoutManager(
      sessionConfig: config,
      sessionStateStream: controlled ? sessionStates.stream : null,
      userActivityStream: stream,
      child: const ColoredBox(color: Color(0xFF000000)),
    );
  }

  testWidgets('app activity resets the idle timer without a pointer event',
      (tester) async {
    await tester.pumpWidget(app(stream: activity.stream, controlled: true));
    sessionStates.add(SessionState.startListening);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    activity.add(null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(expirations, isEmpty);
    await tester.pump(const Duration(seconds: 6));
    expect(expirations, [SessionTimeoutState.userInactivityTimeout]);
  });

  testWidgets('app activity does not restart a stopped session',
      (tester) async {
    await tester.pumpWidget(app(stream: activity.stream, controlled: true));
    sessionStates.add(SessionState.startListening);
    await tester.pump();
    sessionStates.add(SessionState.stopListening);
    await tester.pump();
    activity.add(null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    expect(expirations, isEmpty);
  });

  testWidgets('pointer and app activity use the same debounce', (tester) async {
    await tester.pumpWidget(app(stream: activity.stream));
    await tester.tapAt(const Offset(100, 100));
    await tester.pump(const Duration(milliseconds: 500));
    activity.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 9500));
    expect(expirations, [SessionTimeoutState.userInactivityTimeout]);
  });

  testWidgets('replacing or disposing the widget detaches the old stream',
      (tester) async {
    final replacement = StreamController<void>.broadcast();
    addTearDown(() {
      unawaited(replacement.close());
    });
    await tester.pumpWidget(app(stream: activity.stream));
    expect(activity.hasListener, isTrue);
    await tester.pumpWidget(app(stream: replacement.stream));
    expect(activity.hasListener, isFalse);
    expect(replacement.hasListener, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(replacement.hasListener, isFalse);
  });

  testWidgets('ordinary pointer activity still works without opting in',
      (tester) async {
    await tester.pumpWidget(app());
    await tester.tapAt(const Offset(100, 100));
    await tester.pump(const Duration(seconds: 10));
    expect(expirations, [SessionTimeoutState.userInactivityTimeout]);
  });
}
