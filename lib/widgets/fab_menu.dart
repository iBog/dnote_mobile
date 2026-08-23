import 'package:flutter/material.dart';

/// A single action shown by [FabMenu].
class FabMenuEntry {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  const FabMenuEntry({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
}

/// Material 3 FAB menu: a main FAB that expands into labeled actions with a
/// dimmed backdrop to dismiss.
class FabMenu extends StatefulWidget {
  final List<FabMenuEntry> entries;

  const FabMenu({super.key, required this.entries});

  @override
  State<FabMenu> createState() => _FabMenuState();
}

class _FabMenuState extends State<FabMenu> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  void _select(FabMenuEntry entry) {
    setState(() => _open = false);
    entry.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        if (_open)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _open = false),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < widget.entries.length; i++) ...[
                _FabAction(
                  entry: widget.entries[i],
                  visible: _open,
                  onPressed: () => _select(widget.entries[i]),
                ),
                if (i < widget.entries.length - 1) const SizedBox(height: 8),
              ],
              const SizedBox(height: 16),
              FloatingActionButton(
                heroTag: null,
                tooltip: _open ? 'Close' : 'Add',
                onPressed: _toggle,
                child: AnimatedRotation(
                  turns: _open ? 0.125 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(Icons.add),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FabAction extends StatelessWidget {
  final FabMenuEntry entry;
  final bool visible;
  final VoidCallback onPressed;

  const _FabAction({
    required this.entry,
    required this.visible,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSlide(
      offset: visible ? Offset.zero : const Offset(0, 1),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 150),
        child: IgnorePointer(
          ignoring: !visible,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(entry.label,
                      style: Theme.of(context).textTheme.labelMedium),
                ),
              ),
              const SizedBox(width: 8),
              FloatingActionButton.small(
                heroTag: null,
                tooltip: entry.label,
                onPressed: onPressed,
                child: Icon(entry.icon),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
