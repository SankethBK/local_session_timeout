import 'dart:async';

import 'package:flutter/widgets.dart';

import 'session_config.dart';

enum SessionState { startListening, stopListening }

class SessionTimeoutManager extends StatefulWidget {
  final SessionConfig _sessionConfig;
  final Widget child;

  /// (Optional) Used for enabling and disabling the SessionTimeoutManager
  ///
  /// you might want to disable listening, is specific cases as user could be reading, waiting for OTP
  /// where there is no user activity but you don't want to redirect user to login page
  /// in such cases SessionTimeoutManager can be disabled and re-enabled when necessary
  final Stream<SessionState>? _sessionStateStream;

  /// Optional activity signals from this session's UI, such as actions
  /// invoked through an accessibility service or a keyboard shortcut.
  ///
  /// Each event counts like a pointer press and respects the same debounce
  /// and listening state. The caller owns and closes the stream.
  final Stream<void>? userActivityStream;

  /// Since updating [Timer] for all user interactions could be expensive, user activity are recorded
  /// only after [userActivityDebounceDuration] interval, by default its 1 minute
  final Duration userActivityDebounceDuration;

  const SessionTimeoutManager(
      {required SessionConfig sessionConfig,
      required this.child,
      Stream<SessionState>? sessionStateStream,
      this.userActivityStream,
      this.userActivityDebounceDuration = const Duration(seconds: 1),
      super.key})
      : _sessionConfig = sessionConfig,
        _sessionStateStream = sessionStateStream;

  @override
  State<StatefulWidget> createState() => _SessionTimeoutManagerState();
}

class _SessionTimeoutManagerState extends State<SessionTimeoutManager>
    with WidgetsBindingObserver {
  Timer? _userInactivityTimer;
  Timer? _activityDebounceTimer;
  StreamSubscription<void>? _userActivitySubscription;
  StreamSubscription<SessionState>? _sessionStateSubscription;
  bool _isListening = false;
  DateTime? _appLostFocusTimestamp;

  bool _userTapActivityRecordEnabled = true;

  void _closeAllTimers() {
    if (_isListening == false) {
      return;
    }

    if (_userInactivityTimer != null) {
      _clearTimeout(_userInactivityTimer!);
    }
    _activityDebounceTimer?.cancel();
    if (mounted) {
      _isListening = false;
      _userTapActivityRecordEnabled = true;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // if there is no stream to handle enabling and disabling of SessionTimeoutManager,
    // we always listen
    if (widget._sessionStateStream == null) {
      _isListening = true;
    }

    _subscribeToUserActivity();
    _sessionStateSubscription =
        widget._sessionStateStream?.listen((SessionState sessionState) {
      if (sessionState == SessionState.startListening && mounted) {
        _isListening = true;

        _recordActivity();
      } else if (sessionState == SessionState.stopListening) {
        _closeAllTimers();
      }
    });
  }

  void _subscribeToUserActivity() {
    _userActivitySubscription =
        widget.userActivityStream?.listen((_) => _recordActivity());
  }

  @override
  void didUpdateWidget(covariant SessionTimeoutManager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userActivityStream != widget.userActivityStream) {
      _userActivitySubscription?.cancel();
      _subscribeToUserActivity();
    }
  }

  @override
  void dispose() {
    _userActivitySubscription?.cancel();
    _sessionStateSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _closeAllTimers();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (_isListening == true &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      if (widget._sessionConfig.invalidateSessionForAppLostFocus != null &&
          _appLostFocusTimestamp == null) {
        _appLostFocusTimestamp = DateTime.now();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_appLostFocusTimestamp != null) {
        final currentTimeStamp = DateTime.now();
        final difference = currentTimeStamp.difference(_appLostFocusTimestamp!);

        _appLostFocusTimestamp = null;

        if (difference >
            widget._sessionConfig.invalidateSessionForAppLostFocus!) {
          widget._sessionConfig.pushAppFocusTimeout();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Attach Listener only if user wants to invalidate session on user inactivity
    if (widget._sessionConfig.invalidateSessionForUserInactivity != null) {
      return Listener(
        onPointerDown: (_) {
          _recordActivity();
        },
        child: widget.child,
      );
    }

    return widget.child;
  }

  void _recordActivity() {
    if (!_isListening) {
      return;
    }

    if (_userTapActivityRecordEnabled &&
        widget._sessionConfig.invalidateSessionForUserInactivity != null) {
      _userInactivityTimer?.cancel();
      _userInactivityTimer = _setTimeout(
        () => widget._sessionConfig.pushUserInactivityTimeout(),
        duration: widget._sessionConfig.invalidateSessionForUserInactivity!,
      );

      /// lock the button for next [userActivityDebounceDuration] duration
      if (mounted) {
        _userTapActivityRecordEnabled = false;
      }

      // Enable it after [userActivityDebounceDuration] duration

      _activityDebounceTimer = Timer(
        widget.userActivityDebounceDuration,
        () {
          if (mounted) {
            _userTapActivityRecordEnabled = true;
          }
        },
      );
    }
  }

  Timer _setTimeout(VoidCallback callback, {required Duration duration}) {
    return Timer(duration, callback);
  }

  void _clearTimeout(Timer t) {
    t.cancel();
  }
}
