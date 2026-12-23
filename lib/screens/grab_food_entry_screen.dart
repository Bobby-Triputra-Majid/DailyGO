import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/finance_provider.dart';
import '../utils/grouping.dart';
import '../widgets/form_parts.dart';
import '../widgets/grab_trip_breakdown.dart';
import 'food_form/food_form.dart';
import 'food_form/food_form_controller.dart';

/// Entry form for one GrabFood trip. A combined order is still one entry
/// with one payout; each delivery point has its own payment method. See
/// [FinanceProvider.saveGrabFood] for how it's booked.
class GrabFoodEntryScreen extends StatefulWidget {
  final DisplayEntry? existing;

  const GrabFoodEntryScreen({super.key, this.existing});

  @override
  State<GrabFoodEntryScreen> createState() => _GrabFoodEntryScreenState();
}

class _GrabFoodEntryScreenState extends State<GrabFoodEntryScreen> {
  late final _form = FoodFormController(widget.existing?.primary);

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _form,
        builder: (context, _) => FormPage(
          title: widget.existing != null ? 'Edit GrabFood' : 'GrabFood',
          date: _form.date,
          onDate: (d) => _form.update(() => _form.date = d),
          bar: SaveBar(
            problem: _form.problem,
            value: _form.order.net,
            details: () => GrabTripBreakdown.order(_form.order),
            onSave: _save,
          ),
          children: [FoodForm(form: _form)],
        ),
      );

  Future<void> _save() async {
    final note = _form.note.text.trim();
    await context.read<FinanceProvider>().saveGrabFood(
          groupId: widget.existing?.groupId,
          order: _form.order,
          date: _form.date,
          note: note.isEmpty ? null : note,
        );
    if (mounted) Navigator.pop(context);
  }
}
