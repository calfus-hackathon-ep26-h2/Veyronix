import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';

/// Small uppercase label, e.g. "SCOPE JUDGE".
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color = Hms.ember});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: T.eyebrow(color: color));
}

/// Rounded pill with optional icon.
class Pill extends StatelessWidget {
  const Pill(this.label,
      {super.key,
      required this.bg,
      required this.fg,
      this.icon,
      this.large = false});
  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: large ? 14 : 10, vertical: large ? 8 : 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: large ? 18 : 14, color: fg),
            SizedBox(width: large ? 6 : 4),
          ],
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.body(large ? 15 : 12.5,
                    color: fg, weight: FontWeight.w700, height: 1.1)),
          ),
        ],
      ),
    );
  }
}

/// Verdict badges: always a word, never colour alone.
class VerdictBadge extends StatelessWidget {
  const VerdictBadge(this.verdict, {super.key, this.large = false});
  final Verdict verdict;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon, label) = switch (verdict) {
      Verdict.covered => (
          Hms.coveredBg,
          Hms.coveredFg,
          Icons.check_rounded,
          'Covered'
        ),
      Verdict.additional => (
          Hms.additionalBg,
          Hms.additionalFg,
          Icons.add_rounded,
          'Additional'
        ),
      Verdict.clarify => (
          Hms.clarifyBg,
          Hms.clarifyFg,
          Icons.info_outline_rounded,
          'Needs clarification'
        ),
    };
    return Pill(label, bg: bg, fg: fg, icon: icon, large: large);
  }
}

class EventPill extends StatelessWidget {
  const EventPill(this.event, {super.key});
  final TimelineEvent event;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, label) = switch (event.kind) {
      EventKind.hold => (Hms.additionalBg, Hms.additionalFg, 'Hold'),
      EventKind.complaint => (Hms.clarifyBg, Hms.clarifyFg, 'Complaint'),
      EventKind.decided => (Hms.coveredBg, Hms.coveredFg, 'Decided'),
      EventKind.done => (Hms.doneBg, Hms.ink, 'Done'),
      EventKind.billOverdue => (
          Hms.additionalBg,
          Hms.additionalFg,
          'Bill overdue'
        ),
      EventKind.payment => (Hms.coveredBg, Hms.coveredFg, 'Payment'),
    };
    final text = event.label ?? label;
    final approved = text.contains('Approved') || text.contains('Covered');
    final clarify = text.contains('Clarify');
    return Pill(
      text,
      bg: approved
          ? Hms.coveredBg
          : clarify
              ? Hms.clarifyBg
              : bg,
      fg: approved
          ? Hms.coveredFg
          : clarify
              ? Hms.clarifyFg
              : fg,
    );
  }
}

/// Paper card (or ink card when [dark]); orange border when [accent].
class HmsCard extends StatelessWidget {
  const HmsCard({
    super.key,
    required this.child,
    this.dark = false,
    this.accent = false,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.color,
  });
  final Widget child;
  final bool dark;
  final bool accent;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: dark
          ? BorderSide.none
          : BorderSide(
              color: accent ? Hms.orange : Hms.line, width: accent ? 2 : 1),
    );
    return Material(
      color: color ?? (dark ? Hms.ink : Hms.card),
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

enum BtnKind { orange, ink, outline, ghostDark }

class HmsButton extends StatelessWidget {
  const HmsButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = BtnKind.orange,
    this.icon,
    this.height = 60,
    this.fontSize = 19,
  });
  final String label;
  final VoidCallback? onPressed;
  final BtnKind kind;
  final IconData? icon;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    final (bg, fg, side) = switch (kind) {
      BtnKind.orange => (Hms.orange, Hms.ink, BorderSide.none),
      BtnKind.ink => (Hms.ink, Hms.paper, BorderSide.none),
      BtnKind.outline => (
          Colors.transparent,
          Hms.ink,
          const BorderSide(color: Hms.ink, width: 2)
        ),
      BtnKind.ghostDark => (
          Hms.ink2,
          Hms.paper,
          const BorderSide(color: Hms.ink3, width: 1)
        ),
    };
    final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(height * 0.32), side: side);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: disabled ? 0.4 : 1,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Material(
          color: bg,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: fg, size: fontSize + 2),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(label,
                        overflow: TextOverflow.ellipsis,
                        style: T.display(fontSize, color: fg)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Money is the largest type on a screen.
class Money extends StatelessWidget {
  const Money(this.amount,
      {super.key, this.size = 34, this.color = Hms.ink, this.short = false});
  final num amount;
  final double size;
  final Color color;
  final bool short;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(short ? inrShort(amount) : inr(amount),
            style: T.display(size, color: color)),
      );
}

/// Placeholder evidence thumbnail (email, photo, sketch).
class EvidenceTile extends StatelessWidget {
  const EvidenceTile({
    super.key,
    required this.label,
    required this.icon,
    this.shade = Hms.shade1,
    this.selected = true,
    this.onTap,
    this.height = 120,
  });
  final String label;
  final IconData icon;
  final Color shade;
  final bool selected;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: height,
      decoration: BoxDecoration(
        color: selected ? shade : Hms.card,
        borderRadius: BorderRadius.circular(20),
        border: selected ? null : Border.all(color: Hms.line, width: 1.5),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 20, color: selected ? Hms.fog : Hms.muted),
                    const Spacer(),
                    if (selected)
                      const Icon(Icons.check_circle_rounded,
                          size: 18, color: Hms.orange)
                    else
                      const Icon(Icons.add_circle_outline_rounded,
                          size: 18, color: Hms.muted),
                  ],
                ),
                const Spacer(),
                Text(label,
                    style: T.body(14,
                        weight: FontWeight.w600,
                        color: selected ? Hms.paper : Hms.slate)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Live countdown for SLA clocks.
class SlaCountdown extends StatefulWidget {
  const SlaCountdown({super.key, required this.deadline, required this.style});
  final DateTime deadline;
  final TextStyle style;

  @override
  State<SlaCountdown> createState() => _SlaCountdownState();
}

class _SlaCountdownState extends State<SlaCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          fmtCountdown(widget.deadline.difference(DateTime.now())),
          style: widget.style,
        ),
      );
}

/// Square initial avatar for companies/contracts.
class InitialTile extends StatelessWidget {
  const InitialTile(this.initial,
      {super.key, this.color = Hms.paper, this.size = 44});
  final String initial;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size * 0.28),
          border: color == Hms.paper ? Border.all(color: Hms.line) : null,
        ),
        child: Text(initial, style: T.display(size * 0.42)),
      );
}

/// Large page title used at the top of full-page lists. Shows a back
/// button when the page was pushed, so it works as a tab or a pushed page.
class PageHeader extends StatelessWidget {
  const PageHeader(
      {super.key, required this.eyebrow, required this.title, this.trailing});
  final String eyebrow;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, MediaQuery.paddingOf(context).top + (canPop ? 4 : 20), 20, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (canPop)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: BackButton(),
                  ),
                Eyebrow(eyebrow),
                const SizedBox(height: 6),
                Text(title, style: T.display(34)),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Horizontal filter chips in brand style.
class FilterChips extends StatelessWidget {
  const FilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
  });
  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        padding: padding,
        scrollDirection: Axis.horizontal,
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final o = options[i];
          final on = o == selected;
          return Material(
            color: on ? Hms.ink : Colors.transparent,
            shape: StadiumBorder(
                side: BorderSide(color: on ? Hms.ink : Hms.line, width: 1.5)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onSelected(o),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(o,
                      style: T.body(14,
                          weight: FontWeight.w600,
                          color: on ? Hms.paper : Hms.ink)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

void showHmsSnack(BuildContext context, String text, {IconData? icon}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(
        children: [
          Icon(icon ?? Icons.check_circle_rounded, color: Hms.orange, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    ));
}
