part of '../training_page.dart';

class _RestTimerBanner extends StatefulWidget {
  const _RestTimerBanner({
    required this.restEndsAt,
    required this.restLabel,
    required this.skipLabel,
    required this.onSkip,
    this.onAdjust,
  });

  final DateTime restEndsAt;
  final String restLabel;
  final String skipLabel;
  final VoidCallback onSkip;
  final void Function(int deltaSeconds)? onAdjust;

  @override
  State<_RestTimerBanner> createState() => _RestTimerBannerState();
}

class _RestTimerBannerState extends State<_RestTimerBanner> {
  Timer? _ticker;
  bool _completedAlertFired = false;

  int get _remaining => widget.restEndsAt.difference(DateTime.now()).inSeconds;

  @override
  void initState() {
    super.initState();
    _syncTicker(scheduleNotification: true);
  }

  @override
  void didUpdateWidget(covariant _RestTimerBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restEndsAt != widget.restEndsAt) {
      _completedAlertFired = false;
      _syncTicker(scheduleNotification: true);
    }
  }

  void _syncTicker({bool scheduleNotification = false}) {
    _ticker?.cancel();
    _ticker = null;
    if (scheduleNotification) {
      _scheduleOsNotification();
    }
    if (_remaining > 0) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_remaining <= 0) {
          _ticker?.cancel();
          _ticker = null;
          _fireCompletionFeedback();
        }
        setState(() {});
      });
    }
  }

  void _fireCompletionFeedback() {
    if (_completedAlertFired) return;
    _completedAlertFired = true;
    unawaited(HapticFeedback.heavyImpact());
    unawaited(SystemSound.play(SystemSoundType.alert));
    _cancelOsNotification();
  }

  void _scheduleOsNotification() {
    if (!locator.isRegistered<NotificationService>()) return;
    if (_remaining <= 1) return;
    unawaited(
      locator<NotificationService>()
          .scheduleRestTimerComplete(
            when: widget.restEndsAt,
            title: widget.restLabel,
            body: 'Rest complete — ready for your next set.',
          )
          .catchError((Object e, StackTrace st) {
            _trainingLog.fine('Rest timer OS notification skipped', e, st);
          }),
    );
  }

  void _cancelOsNotification() {
    if (!locator.isRegistered<NotificationService>()) return;
    unawaited(
      locator<NotificationService>().cancelRestTimerComplete().catchError((
        Object e,
        StackTrace st,
      ) {
        _trainingLog.fine('Rest timer OS notification cancel skipped', e, st);
      }),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    if (_remaining <= 0) {
      _cancelOsNotification();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = _remaining;
    if (remaining <= 0) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            const Icon(Icons.timer_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${widget.restLabel}: ${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}',
              ),
            ),
            if (widget.onAdjust != null) ...[
              _sem(
                'training-rest-minus-15',
                TextButton(
                  onPressed: () => widget.onAdjust!(-15),
                  child: const Text('−15s'),
                ),
              ),
              _sem(
                'training-rest-plus-30',
                TextButton(
                  onPressed: () => widget.onAdjust!(30),
                  child: const Text('+30s'),
                ),
              ),
            ],
            _sem(
              'training-skip-rest',
              TextButton(
                onPressed: () {
                  _cancelOsNotification();
                  widget.onSkip();
                },
                child: Text(widget.skipLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
