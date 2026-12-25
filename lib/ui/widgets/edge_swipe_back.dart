import 'dart:async';

import 'package:flutter/material.dart';
import '../../services/haptics_service.dart';

/// Swipe right from the left edge to go back (spec §1 navigation).
///
/// A translucent [Listener] around a screen: it never competes in the
/// gesture arena, it only watches. A press that starts within [edgeWidth]
/// of the left edge and travels more than [fireDistance] rightwards fires
/// exactly once per press. The default action is the duller close thud
/// (§1 haptics) plus a pop; screens with their own back behaviour (Home,
/// which also wakes on any touch) pass [onEdgeBack]/[onDown] instead.
///
/// Deliberately NOT used on Blue (bottle drags start near the left edge)
/// or the Signal Tuner (the left stick lives there) — both keep their
/// status-bar and dock backs.
class EdgeSwipeBack extends StatefulWidget {
  const EdgeSwipeBack({
    required this.child,
    this.onEdgeBack,
    this.onDown,
    this.hapticOnEdge = true,
    super.key,
  });

  final Widget child;

  /// Fires once when the edge swipe crosses [fireDistance]. Defaults to a
  /// haptic thud (unless [hapticOnEdge] is false) and a pop.
  final VoidCallback? onEdgeBack;

  /// Called on every pointer-down anywhere inside (Home's wake hook).
  final VoidCallback? onDown;

  /// The close thud is part of the default action; pass false when
  /// [onEdgeBack] already plays one (Home's `_backToTitle` does).
  final bool hapticOnEdge;

  static const double edgeWidth = 28;
  static const double fireDistance = 90;

  @override
  State<EdgeSwipeBack> createState() => _EdgeSwipeBackState();
}

class _EdgeSwipeBackState extends State<EdgeSwipeBack> {
  double? _startX;
  bool _fired = false;

  void _fire() {
    _fired = true;
    final VoidCallback? custom = widget.onEdgeBack;
    if (custom != null) {
      if (widget.hapticOnEdge) {
        unawaited(const HapticsService().closeThud());
      }
      custom();
      return;
    }
    unawaited(const HapticsService().closeThud());
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (PointerEvent event) {
        widget.onDown?.call();
        _fired = false;
        _startX =
            event.position.dx < EdgeSwipeBack.edgeWidth ? event.position.dx : null;
      },
      onPointerMove: (PointerEvent event) {
        final double? start = _startX;
        if (start != null &&
            !_fired &&
            event.position.dx - start > EdgeSwipeBack.fireDistance) {
          _fire();
        }
      },
      onPointerUp: (PointerEvent event) => _startX = null,
      onPointerCancel: (PointerEvent event) => _startX = null,
      child: widget.child,
    );
  }
}
