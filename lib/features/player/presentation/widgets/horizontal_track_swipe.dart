import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';

/// 横スワイプの方向。
enum TrackSwipeDirection { next, previous }

/// 横スワイプで曲を送るジェスチャー領域。
///
/// 指に追従して [offset] を動かし、離した時点で閾値を超えていれば
/// [onSwipe] を呼ぶ。曲が実際に切り替わる場合（[willChangeTrack] が true）は
/// その方向へ抜けて反対側から入るアニメ、切り替わらない場合はバネで元へ戻す。
///
/// [offset] は外部の別レイヤー（例: キューのモーフアートワーク）と共有できるよう
/// 呼び出し側が所有する。子ウィジェットには自動で同じずれとフェードを適用する。
class HorizontalTrackSwipe extends StatefulWidget {
  const HorizontalTrackSwipe({
    super.key,
    required this.offset,
    required this.child,
    required this.onSwipe,
    required this.willChangeTrack,
    this.distanceThreshold = 36.0,
    this.velocityThreshold = 240.0,
    this.travel = 72.0,
    this.enabled = true,
  });

  /// 横ずれ量（px）。正は右方向。
  final ValueNotifier<double> offset;
  final Widget child;

  /// 閾値を超えて離したときに呼ぶ（頭出しのように曲が変わらない操作も含む）。
  final void Function(TrackSwipeDirection direction) onSwipe;

  /// 離した時点で、その方向の操作が別の曲への切り替えになるか。
  final bool Function(TrackSwipeDirection direction) willChangeTrack;

  final double distanceThreshold;
  final double velocityThreshold;

  /// 抜けていく／入ってくるときの移動量（px）。
  final double travel;
  final bool enabled;

  static const Duration outDuration = Duration(milliseconds: 130);
  static const Duration inDuration = Duration(milliseconds: 240);

  @override
  State<HorizontalTrackSwipe> createState() => _HorizontalTrackSwipeState();
}

class _HorizontalTrackSwipeState extends State<HorizontalTrackSwipe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController.unbounded(vsync: this)
      ..addListener(() => widget.offset.value = _anim.value);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _onStart(DragStartDetails _) {
    ++_gen;
    _anim.stop();
  }

  void _onUpdate(DragUpdateDetails details) {
    final dx = details.delta.dx;
    final current = widget.offset.value;
    // 閾値を大きく超えた先は抵抗を付け、指から離れすぎないようにする
    final resistance = current.abs() > widget.travel ? 0.35 : 1.0;
    widget.offset.value = current + dx * resistance;
  }

  void _onEnd(DragEndDetails details) {
    final vx = details.primaryVelocity ?? 0.0;
    final dx = widget.offset.value;
    TrackSwipeDirection? direction;
    if (vx < -widget.velocityThreshold || dx <= -widget.distanceThreshold) {
      direction = TrackSwipeDirection.next;
    } else if (vx > widget.velocityThreshold ||
        dx >= widget.distanceThreshold) {
      direction = TrackSwipeDirection.previous;
    }
    if (direction == null) {
      _springBack(vx);
      return;
    }
    final changes = widget.willChangeTrack(direction);
    if (!changes) {
      widget.onSwipe(direction);
      _springBack(vx);
      return;
    }
    unawaited(_slideThrough(direction));
  }

  void _onCancel() => _springBack(0.0);

  void _springBack(double velocity) {
    final gen = ++_gen;
    if (_reduceMotion) {
      widget.offset.value = 0.0;
      return;
    }
    _anim.value = widget.offset.value;
    unawaited(
      _anim
          .animateWith(
            SpringSimulation(
              AppMotion.sheetSpring,
              _anim.value,
              0.0,
              velocity,
              tolerance: const Tolerance(distance: 0.5, velocity: 5),
            ),
          )
          .orCancel
          .then((_) {
            if (mounted && gen == _gen) widget.offset.value = 0.0;
          })
          .catchError((_) {}),
    );
  }

  Future<void> _slideThrough(TrackSwipeDirection direction) async {
    final gen = ++_gen;
    final sign = direction == TrackSwipeDirection.next ? -1.0 : 1.0;
    if (_reduceMotion) {
      widget.offset.value = 0.0;
      widget.onSwipe(direction);
      return;
    }
    _anim.value = widget.offset.value;
    try {
      await _anim
          .animateTo(
            sign * widget.travel,
            duration: HorizontalTrackSwipe.outDuration,
            curve: AppMotion.exit,
          )
          .orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted || gen != _gen) return;
    widget.onSwipe(direction);
    // 新しい曲は反対側から入ってくる
    _anim.value = -sign * widget.travel;
    try {
      await _anim
          .animateTo(
            0.0,
            duration: HorizontalTrackSwipe.inDuration,
            curve: AppMotion.standard,
          )
          .orCancel;
    } on TickerCanceled {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: widget.enabled ? _onStart : null,
      onHorizontalDragUpdate: widget.enabled ? _onUpdate : null,
      onHorizontalDragEnd: widget.enabled ? _onEnd : null,
      onHorizontalDragCancel: widget.enabled ? _onCancel : null,
      child: TrackSwipeShift(offset: widget.offset, child: widget.child),
    );
  }
}

/// [HorizontalTrackSwipe] のずれ量を、別レイヤーの子にも同じように適用する。
class TrackSwipeShift extends StatelessWidget {
  const TrackSwipeShift({
    super.key,
    required this.offset,
    required this.child,
    this.fadeDistance = 120.0,
  });

  final ValueListenable<double> offset;
  final Widget child;

  /// この距離だけずれると透明度が最小（0.35）になる。
  final double fadeDistance;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: offset,
      child: child,
      builder: (context, dx, child) {
        // ずれの有無でツリー構造を変えない（子の State を作り直さないため）
        final fade = (1.0 - (dx.abs() / fadeDistance) * 0.65).clamp(0.35, 1.0);
        return Opacity(
          opacity: fade,
          child: Transform.translate(offset: Offset(dx, 0), child: child),
        );
      },
    );
  }
}
