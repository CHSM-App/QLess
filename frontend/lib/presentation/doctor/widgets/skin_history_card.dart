import 'package:flutter/material.dart';
import 'package:qless/presentation/doctor/widgets/dental_history_card.dart' show DentalHistory, PastVisit;

const _teal = Color(0xFF0F7B6C);
const _red = Color(0xFFD32F2F);

/// The dermatologist's "Skin history" (the dentist's Dental history card). Kept in [DentalHistory] so it is saved
/// with the Medical history and copied forward to every visit.
class SkinHistoryCard extends StatefulWidget {
  final DentalHistory data;
  final VoidCallback onChanged;
  final bool showWomen; // periods / pregnancy, for female patients only
  final List<PastVisit> visits; // earlier visits of this patient, listed under "In QLess records"
  final ValueChanged<PastVisit>? onOpenVisit;
  final bool initiallyOpen; // phone: folded under its title; tablet: open
  const SkinHistoryCard({super.key, required this.data, required this.onChanged, this.showWomen = false, this.visits = const [], this.onOpenVisit, this.initiallyOpen = false});

  static const past = ['Nothing', 'Other doctor', 'Chemist, own choice', 'Home remedy', 'Peel / laser'];
  static const family = ['Acne', 'Psoriasis', 'Vitiligo', 'Baldness', 'Eczema', 'Same problem at home', 'None'];
  static const atopy = ['Eczema as a child', 'Asthma', 'Sneezing / dust allergy', 'Hives (urticaria)', 'None'];
  static const life = ['Outdoor / sun', 'Sweating a lot', 'Water / wet work', 'Less sleep', 'Stress', 'Junk food'];

  @override
  State<SkinHistoryCard> createState() => _SkinHistoryCardState();
}

class _SkinHistoryCardState extends State<SkinHistoryCard> {
  late bool _open = widget.initiallyOpen;
  late final _notes = TextEditingController(text: widget.data.skinNotes);
  late final _steroid = TextEditingController(text: widget.data.skinSteroidNote);

  @override
  void dispose() { _notes.dispose(); _steroid.dispose(); super.dispose(); }

  DentalHistory get d => widget.data;
  void _change(VoidCallback f) { setState(f); widget.onChanged(); }

  Widget _pill(String t, bool on, VoidCallback tap, {bool danger = false}) {
    final c = danger ? _red : _teal;
    return GestureDetector(
      onTap: tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: on ? (danger ? const Color(0xFFFDE8E8) : const Color(0xFFE3F5F1)) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? c : const Color(0xFFE2E8F0)),
        ),
        child: Text(on ? '✓ $t' : t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? c : const Color(0xFF2D3748))),
      ),
    );
  }

  Widget _label(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)));

  /// Multi choice; "Nothing" / "None" clears the others.
  Widget _multi(List<String> opts, Set<String> sel) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in opts)
          _pill(o, sel.contains(o), () => _change(() {
                if (sel.contains(o)) {
                  sel.remove(o);
                } else if (o == 'None' || o == 'Nothing') {
                  sel..clear()..add(o);
                } else {
                  sel..remove('None')..remove('Nothing')..add(o);
                }
              })),
      ]);

  Widget _single(List<String> opts, String value, void Function(String) set, {bool dangerOn = false}) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in opts) _pill(o, value == o, () => _change(() => set(value == o ? '' : o)), danger: dangerOn && o == 'Yes'),
      ]);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE2E8F0))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Skin history', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                if (!_open && d.skinText.isNotEmpty) Text(d.skinText, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Color(0xFF718096))),
              ])),
              Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: const Color(0xFF718096)),
            ]),
          ),
          if (_open) ...[
          if (widget.visits.isNotEmpty) ...[
            _label('IN QLESS RECORDS'),
            for (final v in widget.visits)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: const Color(0xFFF7FAFC),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: widget.onOpenVisit == null || v.appointmentId == null ? null : () => widget.onOpenVisit!(v),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(children: [
                        SizedBox(width: 46, child: Text(v.date, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF4A5568)))),
                        const SizedBox(width: 8),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(v.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                          if (v.sub.isNotEmpty) Text(v.sub, style: const TextStyle(fontSize: 12, color: Color(0xFF718096))),
                        ])),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: const Color(0xFFE3F5F1), borderRadius: BorderRadius.circular(12)),
                          child: Text(v.status, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _teal)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
          _label('PAST SKIN TREATMENT (OUTSIDE)'),
          _multi(SkinHistoryCard.past, d.skinPast),
          if (d.skinPast.contains('Chemist, own choice'))
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFFE9E9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF5C6C6))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const SizedBox(width: 92, child: Text('Steroid cream', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFB71C1C)))),
                  Expanded(child: _single(const ['Yes', 'No', 'Not sure'], d.skinSteroid, (v) => d.skinSteroid = v, dangerOn: true)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  const SizedBox(width: 92, child: Text('Which / how long', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                  Expanded(child: TextField(
                    controller: _steroid, maxLength: 60,
                    onChanged: (v) { d.skinSteroidNote = v; widget.onChanged(); },
                    decoration: InputDecoration(counterText: '', isDense: true, filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                  )),
                ]),
              ]),
            ),
          _label('FAMILY HISTORY'),
          _multi(SkinHistoryCard.family, d.skinFamily),
          _label('ALLERGY TENDENCY'),
          _multi(SkinHistoryCard.atopy, d.skinAtopy),
          _label('LIFESTYLE'),
          _multi(SkinHistoryCard.life, d.skinLife),
          if (widget.showWomen)
            Container(
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD5EAE6))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Female patient', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Row(children: [const SizedBox(width: 72, child: Text('Periods')), Expanded(child: _single(const ['Regular', 'Irregular'], d.skinPeriods, (v) => d.skinPeriods = v))]),
                const SizedBox(height: 10),
                Row(children: [const SizedBox(width: 72, child: Text('Pregnant')), Expanded(child: _single(const ['No', 'Yes', 'Breastfeeding'], d.skinPregnant, (v) => d.skinPregnant = v))]),
                const SizedBox(height: 8),
                const Text('“Yes” or “Breastfeeding” adds an alert strip at the top.', style: TextStyle(fontSize: 12, color: Color(0xFF4A5568))),
              ]),
            ),
          _label('NOTES (OPTIONAL)'),
          TextField(
            controller: _notes, maxLength: 300,
            onChanged: (v) { d.skinNotes = v; widget.onChanged(); },
            decoration: InputDecoration(counterText: '', isDense: true, filled: true, fillColor: Colors.white, hintText: 'Anything else…', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
          ),
          ],
        ]),
      );
}
