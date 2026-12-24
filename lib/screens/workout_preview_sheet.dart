import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../models/live_session.dart';
import '../models/workout.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/glass.dart';
import '../widgets/set_kind.dart';
import '../widgets/svg_icon.dart';
import '../widgets/ui_kit.dart';

Future<bool> showWorkoutPreview(BuildContext context, Routine r, {DateTime? on}) async {
  final go = await showAppSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => WorkoutPreviewSheet(routine: r, on: on),
  );
  return go == true;
}

class WorkoutPreviewSheet extends StatelessWidget {
  const WorkoutPreviewSheet({super.key, required this.routine, this.on});

  final Routine routine;
  final DateTime? on;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final s = fit.previewRoutine(routine, on: on);
    final exercises = s?.exercises ?? const <SessionExercise>[];
    final seen = <String>{};
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
      padding: sheetPad(context),
      decoration: sheetDecoration(gc),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 16),
          SheetTitle(fit.routineTitle(routine),
              subtitle: [t.exerciseCount(exercises.length), if (s?.deload ?? false) t.deloadNow].join(' · ')),
          const SizedBox(height: 16),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final e in exercises) ...[
                    _exercise(gc, e, first: seen.add(e.id)),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // With a workout parked, the callers' startRoutine goes back to it.
          PrimaryButton(
            label: fit.sessionParked ? t.resumeWorkout : t.startWorkout,
            icon: Ic.play,
            onTap: exercises.isEmpty ? null : () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
  }

  Widget _exercise(GymColors gc, SessionExercise e, {required bool first}) {
    final why = first ? fit.nextWhy(e.id) : null;
    var n = 0;
    return SoftCard(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.catalogName(e.id, e.name), style: AppTheme.f(14.5, weight: FontWeight.w700, color: gc.text)),
          if (why != null) ...[
            const SizedBox(height: 2),
            Text(why, style: AppTheme.f(11.5, weight: FontWeight.w400, color: gc.textTertiary)),
          ],
          const SizedBox(height: 6),
          for (final st in e.sets)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    st.kind == SetKind.normal ? '${++n}' : setKindTag(st.kind),
                    style: AppTheme.f(12,
                        weight: FontWeight.w700,
                        color: st.kind == SetKind.normal ? gc.textTertiary : setKindColor(gc, st.kind)),
                  ),
                ),
                Expanded(
                  child: Text(_setText(e.id, st),
                      style: AppTheme.f(13.5,
                          weight: FontWeight.w600,
                          color: st.kind == SetKind.warmup ? gc.textSecondary : gc.text)),
                ),
              ]),
            ),
        ],
      ),
    );
  }

  String _setText(String id, SessionSet st) {
    String weight(double kg) => '${fit.weightValueFor(id, kg)} ${fit.unitsFor(id)}';
    final mode = fit.modeOf(id);
    if (mode.isNotEmpty) {
      return [
        if (st.sec != null) durationLabel(st.sec!),
        if ((st.km ?? 0) > 0) fit.distanceLabelFor(id, st.km!),
        if (st.weight > 0) weight(st.weight),
      ].join(' · ');
    }
    final reps = st.goal ?? (st.repsR != null ? t.sidesReps(st.reps, st.repsR!) : '${st.reps}');
    if (fit.isRepsOnly(id) || st.weight <= 0) return '$reps ${t.repsCol.toLowerCase()}';
    return ltr('$reps × ${weight(st.weight)}');
  }
}

class ViewWorkoutButton extends StatelessWidget {
  const ViewWorkoutButton({super.key, required this.onTap, this.compact = false, this.color});

  final VoidCallback onTap;
  final bool compact;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.gc.textSecondary;
    return Semantics(
      label: t.viewWorkout,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: compact ? const EdgeInsets.all(8) : const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(PhosphorIconsRegular.eye, size: compact ? 18 : 16, color: c),
            if (!compact) ...[
              const SizedBox(width: 6),
              Text(t.viewWorkout, style: AppTheme.f(13, weight: FontWeight.w600, color: c)),
            ],
          ]),
        ),
      ),
    );
  }
}
