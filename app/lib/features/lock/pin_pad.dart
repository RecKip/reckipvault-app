import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';

/// PIN dots plus a phone-style keypad. Also accepts a hardware keyboard
/// (digits, Backspace), which matters on the web.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.length,
    required this.onComplete,
    this.error,
    this.leftKey,
    this.enabled = true,
  });

  final int length;
  final ValueChanged<String> onComplete;
  final String? error;

  /// Optional key in the bottom-left corner (e.g. Face ID).
  final Widget? leftKey;
  final bool enabled;

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _pin = '';
  late final AnimationController _shake =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
  final _focus = FocusNode();

  @override
  void dispose() {
    _shake.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Clears the dots; with [shake] plays the wrong-PIN wobble.
  void reset({bool shake = false}) {
    setState(() => _pin = '');
    if (shake) _shake.forward(from: 0);
  }

  void _tap(String d) {
    if (!widget.enabled || _pin.length >= widget.length) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += d);
    if (_pin.length == widget.length) {
      final value = _pin;
      Future.delayed(const Duration(milliseconds: 120), () => widget.onComplete(value));
    }
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final ch = e.character;
    if (ch != null && RegExp(r'^[0-9]$').hasMatch(ch)) {
      _tap(ch);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _shake,
          builder: (_, child) {
            final t = _shake.value;
            final dx = t == 0 ? 0.0 : 10 * (1 - t) * ((t * 10).floor().isEven ? 1 : -1);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < widget.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                margin: const EdgeInsets.symmetric(horizontal: 8),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < _pin.length ? c.accent : Colors.transparent,
                  border: Border.all(color: i < _pin.length ? c.accent : c.border, width: 2),
                ),
              ),
          ]),
        ),
        SizedBox(
          height: 40,
          child: Center(
            child: widget.error == null
                ? null
                : Text(widget.error!, textAlign: TextAlign.center, style: TextStyle(color: c.bad, fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) _Key(label: d, onTap: () => _tap(d))]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 92, height: 76, child: Center(child: widget.leftKey)),
          _Key(label: '0', onTap: () => _tap('0')),
          SizedBox(
            width: 92,
            height: 76,
            child: Center(
              child: IconButton(
                tooltip: 'Delete',
                onPressed: _back,
                icon: Icon(Icons.backspace_outlined, color: c.muted),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Material(
        color: c.surface,
        shape: CircleBorder(side: BorderSide(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 72,
            height: 64,
            child: Center(
              child: Text(label, style: TextStyle(fontFamily: headingFont, fontSize: 28, fontWeight: FontWeight.w600, color: c.ink)),
            ),
          ),
        ),
      ),
    );
  }
}
