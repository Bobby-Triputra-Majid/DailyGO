import 'package:flutter/material.dart';
import '../utils/date_period.dart';
import 'form_parts.dart';
import 'motion.dart';

class PeriodSelector extends StatelessWidget {
  final PeriodType type;
  final PeriodRange range;
  final ValueChanged<PeriodType> onTypeChanged;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback? onToday;

  const PeriodSelector({
    super.key,
    required this.type,
    required this.range,
    required this.onTypeChanged,
    required this.onPrev,
    required this.onNext,
    this.onToday,
  });

  @override
  Widget build(BuildContext context) => Column(
        children: [
          PillToggle<PeriodType>(
            options: const {
              PeriodType.day: 'Harian',
              PeriodType.week: 'Minggu',
              PeriodType.month: 'Bulan',
              PeriodType.year: 'Tahun',
            },
            value: type,
            onChanged: onTypeChanged,
          ),
          const SizedBox(height: 4),
          PeriodStepper(label: range.label, onPrev: onPrev, onNext: onNext, onTap: onToday),
        ],
      );
}

/// "< Desember 2026 >", fading to the new label when it changes.
class PeriodStepper extends StatelessWidget {
  final String label;
  final VoidCallback onPrev;

  /// Null when there's nothing later to show.
  final VoidCallback? onNext;
  final VoidCallback? onTap;

  const PeriodStepper({super.key, required this.label, required this.onPrev, required this.onNext, this.onTap});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          IconButton(tooltip: 'Sebelumnya', onPressed: onPrev, icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: AnimatedSwitcher(
                duration: kMotion,
                child: Text(label, key: ValueKey(label), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
              ),
            ),
          ),
          IconButton(tooltip: 'Berikutnya', onPressed: onNext, icon: const Icon(Icons.chevron_right)),
        ],
      );
}
