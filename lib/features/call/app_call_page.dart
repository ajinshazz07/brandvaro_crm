import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/widgets.dart';
import '../../models/lead.dart';
import '../../repositories/lead_repository.dart';
import 'call_line.dart';
import 'livekit_line.dart';
import 'microphone.dart';

enum _Stage { starting, waiting, talking, failed }

/// An in-app call to one lead, recorded by the call server. Pops the seconds
/// talked (0 when nobody joined) once the call was connected, or null when it
/// never started (then no call result form opens).
class AppCallPage extends StatefulWidget {
  final Lead lead;
  final LeadRepository repo;
  final CallLine? line;

  /// Asked before anything starts (no lock, no room when refused).
  final Future<bool> Function()? askMicrophone;

  /// Keeps the screen on while the call screen is open.
  final Future<void> Function(bool on)? keepScreenOn;
  const AppCallPage({super.key, required this.lead, required this.repo, this.line, this.askMicrophone, this.keepScreenOn});

  @override
  State<AppCallPage> createState() => _AppCallPageState();
}

class _AppCallPageState extends State<AppCallPage> {
  late final CallLine _line = widget.line ?? LiveKitLine();
  StreamSubscription<LineEvent>? _sub;
  final _talk = Stopwatch();
  Timer? _tick;
  CallPass? _pass;
  var _stage = _Stage.starting;
  String? _message;
  var _muted = false, _speaker = false, _ending = false, _connected = false;

  late final Future<void> Function(bool) _screen = widget.keepScreenOn ?? keepScreenOn;

  @override
  void initState() {
    super.initState();
    unawaited(_screen(true).catchError((Object _) {}));
    _start();
  }

  /// Ended (End call) or closed while starting: stop and tidy up.
  bool get _stopped => _ending || !mounted;

  Future<void> _start() async {
    final mic = await (widget.askMicrophone ?? askMicrophone)().catchError((Object _) => false);
    if (_stopped) return;
    if (!mic) return _fail('Allow microphone access in Settings to make app calls.');

    CallPass pass;
    try {
      pass = await widget.repo.startAppCall(widget.lead.id);
    } on AppException catch (e) {
      return _fail(e.message);
    } catch (_) {
      return _fail('The call could not start. Please try again.');
    }
    if (_stopped) return _close(pass); // End was tapped while starting
    _pass = pass;
    try {
      _sub = _line.events.listen(_onEvent);
      await _line.connect(pass);
    } catch (e) {
      if (_ending) return; // End already closed the room
      await _close(pass);
      return _fail(e is AppException ? e.message : 'The call could not start. Please try again.');
    }
    if (_stopped) {
      // End was tapped while connecting (it already closed the room).
      await _line.hangUp().catchError((Object _) {});
      return;
    }
    _connected = true;
    await _line.setSpeaker(false).catchError((Object _) {}); // earpiece first
    if (mounted && _stage == _Stage.starting) setState(() => _stage = _Stage.waiting);
  }

  /// A call that never connected: leave the room, close it on the server and
  /// release the attempt, so nothing stays open or recording.
  Future<void> _close(CallPass pass) async {
    await _line.hangUp().catchError((Object _) {});
    await widget.repo.endAppCall(pass.attemptId).catchError((Object _) {});
    await widget.repo.abandonAppCall(widget.lead.id);
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.failed;
      _message = message;
    });
  }

  void _onEvent(LineEvent e) {
    if (!mounted || _ending || !_connected) return;
    switch (e) {
      case LineEvent.otherJoined:
        _talk.start();
        _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
        setState(() => _stage = _Stage.talking);
      case LineEvent.otherLeft:
        _end();
      case LineEvent.dropped:
        showSnack(context, 'The call was disconnected.');
        _end();
    }
  }

  /// Leaves the room and tells the CRM, which closes it so the recording is
  /// finished. A failed "end" is harmless: an empty room closes by itself.
  Future<void> _end() async {
    if (_ending) return;
    setState(() => _ending = true);
    _talk.stop();
    _tick?.cancel();
    final pass = _pass, connected = _connected;
    final nav = Navigator.of(context);
    try {
      await _line.hangUp();
    } catch (_) {}
    if (pass != null) {
      try {
        await widget.repo.endAppCall(pass.attemptId);
      } catch (_) {}
      if (!connected) await widget.repo.abandonAppCall(widget.lead.id);
    }
    // Pass still pending: _start closes whatever the late start opens.
    if (mounted) nav.pop(connected ? _talk.elapsed.inSeconds : null);
  }

  @override
  void dispose() {
    unawaited(_screen(false).catchError((Object _) {}));
    _tick?.cancel();
    _sub?.cancel();
    if (!_ending) _line.hangUp().catchError((Object _) {});
    super.dispose();
  }

  String get _clock {
    final s = _talk.elapsed.inSeconds;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final status = switch (_stage) {
      _Stage.starting => 'Connecting…',
      _Stage.waiting => 'Waiting for the customer to answer…',
      _Stage.talking => 'In call  $_clock',
      _Stage.failed => _message ?? 'The call could not start.',
    };
    final live = _stage == _Stage.waiting || _stage == _Stage.talking;
    final theme = Theme.of(context);
    return PopScope(
      canPop: _stage == _Stage.failed, // otherwise leaving must go through End call, so the room is closed
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.account_circle, size: 96),
              const SizedBox(height: 12),
              Text(widget.lead.name, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(status, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text('This call is recorded.', style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 32),
              if (_stage == _Stage.starting) const CircularProgressIndicator(),
              if (live)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton.filledTonal(
                    tooltip: _muted ? 'Unmute' : 'Mute',
                    isSelected: _muted,
                    onPressed: () {
                      setState(() => _muted = !_muted);
                      _line.setMuted(_muted);
                    },
                    icon: Icon(_muted ? Icons.mic_off : Icons.mic),
                  ),
                  const SizedBox(width: 24),
                  IconButton.filledTonal(
                    tooltip: _speaker ? 'Speaker off' : 'Speaker on',
                    isSelected: _speaker,
                    onPressed: () {
                      setState(() => _speaker = !_speaker);
                      _line.setSpeaker(_speaker);
                    },
                    icon: Icon(_speaker ? Icons.volume_up : Icons.volume_down),
                  ),
                ]),
              if (callPilotAllowed && _stage == _Stage.waiting)
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: '${_pass!.url}\n${_pass!.customerToken}'));
                    if (context.mounted) showSnack(context, 'Customer join pass copied');
                  },
                  child: const Text('Copy customer join pass (testing)'),
                ),
              const SizedBox(height: 32),
              if (_stage == _Stage.failed)
                FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))
              else
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error, foregroundColor: theme.colorScheme.onError),
                  onPressed: _ending ? null : _end,
                  icon: const Icon(Icons.call_end),
                  label: const Text('End call'),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
