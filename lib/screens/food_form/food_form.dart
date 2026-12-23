import 'package:flutter/material.dart';
import '../../widgets/form_parts.dart';
import '../../widgets/motion.dart';
import 'food_form_controller.dart';
import 'food_form_parts.dart';

/// What every GrabFood trip needs; the rest opens from chips.
class FoodForm extends StatefulWidget {
  final FoodFormController form;

  const FoodForm({super.key, required this.form});

  @override
  State<FoodForm> createState() => _FoodFormState();
}

class _FoodFormState extends State<FoodForm> {
  FoodFormController get form => widget.form;

  // Start open whatever an edited trip already has.
  late bool _parkir = form.parkir.text.isNotEmpty || form.parkirGanti.text.isNotEmpty;
  late bool _tip = form.tip.text.isNotEmpty;
  late bool _koin = form.logamCount + form.gopekCount > 0;
  late bool _catatan = form.note.text.isNotEmpty;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AmountHero(
            label: 'Ongkos Bersih',
            caption: 'Tanpa parkir',
            color: Colors.green,
            controller: form.ongkos,
          ),
          FormCard(
            children: [
              AnimatedSize(
                duration: kMotion,
                curve: kMotionCurve,
                alignment: Alignment.topCenter,
                child: DeliveryList(form: form),
              ),
            ],
          ),
          ExtraChips(
            children: [
              ExtraChip(
                label: 'Parkir',
                icon: Icons.local_parking,
                open: _parkir,
                onChanged: (v) {
                  if (!v) form.clearParkir();
                  setState(() => _parkir = v);
                },
              ),
              ExtraChip(
                label: 'Tip',
                icon: Icons.card_giftcard,
                open: _tip,
                onChanged: (v) {
                  if (!v) form.clearTip();
                  setState(() => _tip = v);
                },
              ),
              if (_koin || form.order.cashReceived > 0)
                ExtraChip(
                  label: 'Koin',
                  icon: Icons.monetization_on_outlined,
                  open: _koin,
                  onChanged: (v) {
                    if (!v) form.clearCoins();
                    setState(() => _koin = v);
                  },
                ),
              ExtraChip(
                label: 'Catatan',
                icon: Icons.notes,
                open: _catatan,
                onChanged: (v) {
                  if (!v) form.note.clear();
                  setState(() => _catatan = v);
                },
              ),
            ],
          ),
          Reveal(open: _parkir, child: () => FormCard(title: 'Parkir', children: [ParkirFields(form: form)])),
          Reveal(open: _tip, child: () => FormCard(title: 'Tip', children: [TipFields(form: form)])),
          Reveal(
            open: _koin,
            child: () => FormCard(
              title: 'Pisahkan Koin',
              children: [
                CoinFields(
                  logam: form.logamCount,
                  gopek: form.gopekCount,
                  onChanged: (logam, gopek) => form.update(() {
                    form.logamCount = logam;
                    form.gopekCount = gopek;
                  }),
                ),
              ],
            ),
          ),
          Reveal(open: _catatan, child: () => FormCard(children: [FormTextField(controller: form.note)])),
        ],
      );
}
