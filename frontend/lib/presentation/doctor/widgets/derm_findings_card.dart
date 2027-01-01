import 'package:flutter/material.dart';

/// Dermatologist findings of one visit: marked areas (with lesion count), diagnosis + details, skin type, hair details.
/// shortcut: saved only as text in clinical_notes ("Skin findings:"), not re-editable as fields next visit;
/// upgrade to a backend table like dental_findings if the doctor needs the previous chart back.
class DermFindings {
  static const faceDiagnoses = ['Acne', 'Melasma', 'Fungal (Tinea)', 'Eczema', 'Psoriasis', 'Vitiligo', 'Hair fall', 'Warts', 'Pigmentation'];
  static const bodyDiagnoses = ['Fungal (Tinea)', 'Psoriasis', 'Eczema', 'Vitiligo', 'Scabies', 'Urticaria', 'Warts', 'Back acne'];
  static const _acneLesions = ['Comedones', 'Papules', 'Pustules', 'Nodules', 'Scars', 'Dark marks'];
  static const _otherLesions = ['Ring-shaped', 'Scaling edge', 'Patch', 'Plaque', 'Blisters', 'Dark marks'];
  static const _acneSymptoms = ['Itching', 'Pain', 'Oily skin', 'Burning', 'Scaling'];
  static const _otherSymptoms = ['Itching', 'Burning', 'Oozing', 'Family has it'];
  static const patterns = ['Male (Norwood)', 'Female (Ludwig)', 'Patchy'];
  static const scalpConditions = ['Dandruff', 'Itching', 'Oily scalp', 'Dry / flaky', 'Redness', 'Scalp psoriasis', 'Fungal', 'Boils'];
  static const specialAreas = ['Nails', 'Armpits', 'Palms / soles', 'Inside mouth', 'Skin folds'];
  static const distributions = ['One area', 'Many areas', 'Whole body', 'Both sides'];
  static const triggers = ['Recent fever / illness', 'Stress', 'Weight loss', 'Thyroid', 'After delivery', 'Hair treatment / colour', 'Runs in family'];
  static const hairTests = ['CBC', 'Ferritin', 'TSH', 'Vitamin D', 'B12'];
  static const gradeHint = {1: 'comedones only', 2: 'papules and pustules, no nodules', 3: 'many papules, pustules, some nodules', 4: 'nodules and cysts, scarring'};
  static const norwoodHint = {1: 'no recession', 2: 'mild temple recession', 3: 'receding temples, crown thinning starting', 4: 'deeper recession, crown bald patch', 5: 'bald areas getting larger', 6: 'front and crown bald areas joined', 7: 'only a band of hair at the sides'};
  static const skinTypes = ['I', 'II', 'III', 'IV', 'V', 'VI'];

  final Map<String, int> areas = {}; // marked area -> number of lesions
  final Set<String> diagnosis = {}, lesions = {}, symptoms = {}, scalp = {}, special = {}, distribution = {}, trig = {}, tests = {};
  final Map<String, String> hair = {}; // since, daily fall, pull test, thinning, grey hair
  int grade = 0, stage = 0; // acne grade; Norwood / Ludwig stage
  String zone = 'Face'; // Face | Body | Scalp: which part is being examined (the photos follow it)
  String skinType = '', pattern = '', note = '', since = '', usedBefore = '', bsa = ''; // bsa = doctor's override of the estimate

  /// A new problem: empty chart (the zone stays, the tests belong to the visit so they stay too).
  void clear() {
    areas.clear(); diagnosis.clear(); lesions.clear(); symptoms.clear(); scalp.clear(); special.clear(); distribution.clear(); trig.clear(); hair.clear();
    grade = 0; stage = 0; skinType = ''; pattern = ''; note = ''; since = ''; usedBefore = ''; bsa = '';
  }

  bool get isEmpty => areas.isEmpty && diagnosis.isEmpty && skinType.isEmpty && note.isEmpty && scalp.isEmpty && pattern.isEmpty && special.isEmpty && distribution.isEmpty && hair.isEmpty && trig.isEmpty && tests.isEmpty;

  /// Share of the body surface of each marked body area (rule of nines, one side).
  static const _weight = {
    'Face': 4.5, 'Neck': 1.0, 'Chest': 9.0, 'Abdomen': 9.0, 'Groin': 1.0, 'upper arm': 2.0, 'forearm': 1.5, 'hand': 1.0,
    'thigh': 9.0, 'knee': 1.0, 'leg': 6.0, 'foot': 1.5, 'Back of head': 4.5, 'Nape': 1.0, 'Upper back': 9.0, 'Lower back': 9.0, 'Buttocks': 5.0,
  };

  static String _base(String key) => key.replaceAll(' (back)', '').replaceFirst(RegExp(r'^[RL] '), '');

  /// shortcut: assumes about 15% of each marked region is actually involved; the doctor can overwrite it.
  double get estimatedBsa => areas.keys.fold(0.0, (s, k) => s + (_weight[_base(k)] ?? 0)) * .15;

  /// Kept with the history so the next visit opens with this chart (tests are left out: they belong to that visit).
  Map<String, dynamic> toJson() => {
        'areas': areas, 'diagnosis': diagnosis.toList(), 'lesions': lesions.toList(), 'symptoms': symptoms.toList(), 'scalp': scalp.toList(),
        'special': special.toList(), 'distribution': distribution.toList(), 'trig': trig.toList(), 'hair': hair,
        'grade': grade, 'stage': stage, 'zone': zone, 'skin_type': skinType, 'pattern': pattern, 'note': note, 'since': since, 'used_before': usedBefore, 'bsa': bsa,
      };

  void fromJson(Map<String, dynamic> j) {
    void set(Set<String> s, String k) => s..clear()..addAll([for (final e in (j[k] as List? ?? const [])) '$e']);
    areas..clear()..addAll({for (final e in ((j['areas'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num?)?.toInt() ?? 1});
    hair..clear()..addAll({for (final e in ((j['hair'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'});
    set(diagnosis, 'diagnosis'); set(lesions, 'lesions'); set(symptoms, 'symptoms'); set(scalp, 'scalp');
    set(special, 'special'); set(distribution, 'distribution'); set(trig, 'trig');
    grade = (j['grade'] as num?)?.toInt() ?? 0;
    stage = (j['stage'] as num?)?.toInt() ?? 0;
    zone = '${j['zone'] ?? 'Face'}';
    skinType = '${j['skin_type'] ?? ''}'; pattern = '${j['pattern'] ?? ''}'; note = '${j['note'] ?? ''}';
    since = '${j['since'] ?? ''}'; usedBefore = '${j['used_before'] ?? ''}'; bsa = '${j['bsa'] ?? ''}';
  }

  /// "Areas: Forehead (6), R cheek (12). Diagnosis: Acne (Grade 2; Comedones; Itching). Skin type IV. Note: ..."
  String toNotes() {
    final detail = [if (grade > 0) 'Grade $grade', ...lesions, ...symptoms, if (since.trim().isNotEmpty) 'since ${since.trim()}', if (usedBefore.trim().isNotEmpty) 'used before: ${usedBefore.trim()}'];
    final body = areas.keys.any(bodyAreas);
    final hairBits = [for (final e in hair.entries) '${e.key} ${e.value}', ...trig];
    return [
      if (areas.isNotEmpty) 'Areas: ${areas.entries.map((e) => e.value > 1 ? '${e.key} (${e.value})' : e.key).join(', ')}',
      if (body) 'Body area: ${bsa.trim().isNotEmpty ? bsa.trim() : estimatedBsa.round()}%',
      if (special.isNotEmpty) 'Special areas: ${special.join(', ')}',
      if (distribution.isNotEmpty) 'Distribution: ${distribution.join(', ')}',
      if (diagnosis.isNotEmpty) 'Diagnosis: ${diagnosis.join(', ')}${detail.isEmpty ? '' : ' (${detail.join('; ')})'}',
      if (pattern.isNotEmpty) 'Hair loss: $pattern${stage > 0 ? ' $stage' : ''}',
      if (scalp.isNotEmpty) 'Scalp: ${scalp.join(', ')}',
      if (hairBits.isNotEmpty) 'Hair details: ${hairBits.join(', ')}',
      if (skinType.isNotEmpty) 'Skin type $skinType',
      if (note.trim().isNotEmpty) 'Note: ${note.trim()}',
    ].join('. ');
  }

  static const faceAreas = {'Forehead', 'R temple', 'Nose', 'L temple', 'R cheek', 'Upper lip', 'L cheek', 'R jaw', 'Chin', 'L jaw'};
  static const scalpAreas = {'Front hairline', 'R temple (scalp)', 'Crown', 'L temple (scalp)', 'Back (occiput)', 'Beard', 'Moustache', 'Eyebrows'};
  static bool bodyAreas(String k) => !faceAreas.contains(k) && !scalpAreas.contains(k);
}

const _teal = Color(0xFF0F7B6C);
const _red = Color(0xFFD32F2F);
const _skin = Color(0xFFF3E6DC); // unmarked body / scalp box
const _swatch = [Color(0xFFF7E3D4), Color(0xFFEBCBB0), Color(0xFFD4A57E), Color(0xFFB07A55), Color(0xFF7A4E34), Color(0xFF4A2E20)];

const _faceRows = [
  ['Forehead'],
  ['R temple', 'Nose', 'L temple'],
  ['R cheek', 'Upper lip', 'L cheek'],
  ['R jaw', 'Chin', 'L jaw'],
];
// Body silhouette, in the order: head, neck, chest, abdomen, groin, upper arm R/L, forearm R/L, hand R/L, thigh R/L, knee R/L, leg R/L, foot R/L.
const _front = ['Face', 'Neck', 'Chest', 'Abdomen', 'Groin', 'R upper arm', 'L upper arm', 'R forearm', 'L forearm', 'R hand', 'L hand', 'R thigh', 'L thigh', 'R knee', 'L knee', 'R leg', 'L leg', 'R foot', 'L foot'];
const _backTrunk = ['Back of head', 'Nape', 'Upper back', 'Lower back', 'Buttocks'];

class DermFindingsCard extends StatefulWidget {
  final DermFindings data;
  final VoidCallback onChanged;
  final bool open; // folded on a phone, open on a tablet; the screen owns it so the photos can follow
  final VoidCallback onToggle;
  const DermFindingsCard({super.key, required this.data, required this.onChanged, required this.open, required this.onToggle});

  @override
  State<DermFindingsCard> createState() => _DermFindingsCardState();
}

class _DermFindingsCardState extends State<DermFindingsCard> {
  bool get _open => widget.open;
  String get _zone => d.zone;
  bool _back = false;
  late final _note = TextEditingController(text: widget.data.note);
  late final _since = TextEditingController(text: widget.data.since);
  late final _used = TextEditingController(text: widget.data.usedBefore);
  late final _bsa = TextEditingController(text: widget.data.bsa);

  DermFindings get d => widget.data;

  @override
  void dispose() { _note.dispose(); _since.dispose(); _used.dispose(); _bsa.dispose(); super.dispose(); }

  void _change(VoidCallback f) { setState(f); widget.onChanged(); }

  /// Body: tap marks / unmarks. Face and scalp: tap marks; tapping a marked area sets its lesion count or removes it.
  Future<void> _tap(String a, {bool counted = false}) async {
    if (!counted || !d.areas.containsKey(a)) {
      _change(() => d.areas.containsKey(a) ? d.areas.remove(a) : d.areas[a] = 1);
      return;
    }
    var n = d.areas[a]!;
    final remove = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
        title: Text(a.replaceAll(' (scalp)', '')),
        content: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
          IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: n > 1 ? () => set(() => n--) : null),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text('$n', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const Text('lesions', style: TextStyle(fontSize: 12, color: Color(0xFF718096))),
          ]),
          IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => set(() => n++)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Remove', style: TextStyle(color: Colors.red.shade700))),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Done')),
        ],
      )),
    );
    if (remove == null || !mounted) return;
    _change(() => remove ? d.areas.remove(a) : d.areas[a] = n);
  }

  Future<void> _other() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Other diagnosis'),
        content: TextField(controller: c, autofocus: true, maxLength: 60),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v.isNotEmpty && mounted) _change(() => d.diagnosis.add(v));
  }

  Widget _pill(String t, bool on, VoidCallback tap, {bool tick = true}) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFE3F5F1) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? _teal : const Color(0xFFE2E8F0)),
          ),
          child: Text(on && tick ? '✓ $t' : t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? _teal : const Color(0xFF2D3748))),
        ),
      );

  Widget _chips(Iterable<String> opts, Set<String> sel) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in opts) _pill(o, sel.contains(o), () => _change(() => sel.contains(o) ? sel.remove(o) : sel.add(o))),
      ]);

  Widget _caption(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF718096), letterSpacing: .4)));

  Widget _hint(String t) => Padding(padding: const EdgeInsets.only(top: 8), child: Center(child: Text(t, style: const TextStyle(fontSize: 12, color: Color(0xFF718096)))));

  InputDecoration _field(String hint) => InputDecoration(counterText: '', isDense: true, filled: true, fillColor: Colors.white, hintText: hint, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)));

  Widget _card(Widget child) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE2E8F0))),
        child: child,
      );

  /// A labelled single-choice row ("Since  < 3 mo | 3–12 mo | > 1 yr"); tapping the chosen one clears it.
  Widget _choice(String label, List<String> opts, Map<String, String> store, String key) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 84, height: 36, child: Align(alignment: Alignment.centerLeft, child: Text(label, style: const TextStyle(fontSize: 13.5, color: Color(0xFF4A5568))))),
          Expanded(child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in opts) _pill(o, store[key] == o, () => _change(() => store[key] == o ? store.remove(key) : store[key] = o), tick: false),
          ])),
        ]),
      );

  /// One tappable area. [badge] shows the lesion count (face / scalp); [plain] is the skin-tone box of the body figure and scalp.
  Widget _areaBox(String a, {String? label, bool badge = false, bool plain = false, double? w, double? h, BorderRadius? radius, bool pill = false}) {
    final n = d.areas[a];
    final box = Container(
      width: w, height: h,
      padding: EdgeInsets.symmetric(horizontal: pill ? 14 : (plain ? 1 : 4), vertical: pill ? 8 : (plain ? 2 : 10)),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: n != null ? const Color(0xFFFDE8E8) : (plain ? _skin : Colors.white),
        borderRadius: radius ?? BorderRadius.circular(pill ? 20 : (plain ? 12 : 10)),
        border: Border.all(color: n != null ? _red : (plain ? const Color(0xFFE6D3C4) : const Color(0xFFE2E8F0)), width: n != null ? 1.4 : 1),
      ),
      child: () {
        final text = Text(label ?? a, textAlign: TextAlign.center, softWrap: !plain, style: TextStyle(fontSize: plain ? 11 : 13, height: 1.1, fontWeight: pill ? FontWeight.w600 : FontWeight.w700, color: n != null ? _red : (pill ? const Color(0xFF2D3748) : const Color(0xFF4A3B30))));
        // body figure: never wrap mid-word or cut letters; the label shrinks to fit its box (and ignores the phone's font size setting)
        return plain ? FittedBox(fit: BoxFit.scaleDown, child: MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling), child: text)) : text;
      }(),
    );
    return GestureDetector(
      onTap: () => _tap(a, counted: badge),
      child: Stack(clipBehavior: Clip.none, children: [
        box,
        if (n != null && badge)
          Positioned(top: -7, right: -5, child: Container(
            constraints: const BoxConstraints(minWidth: 22),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: _red, borderRadius: BorderRadius.circular(11)),
            child: Text('$n', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
          )),
      ]),
    );
  }

  Widget _faceGrid() => Column(children: [
        for (final r in _faceRows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              for (var i = 0; i < r.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: _areaBox(r[i], badge: true, h: r.length == 1 ? 36 : 40, radius: BorderRadius.circular(12))),
              ],
            ]),
          ),
      ]);

  Widget _faceOval() => Container(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 10),
        decoration: BoxDecoration(color: const Color(0xFFFDF1EC), borderRadius: const BorderRadius.only(topLeft: Radius.circular(56), topRight: Radius.circular(56), bottomLeft: Radius.circular(92), bottomRight: Radius.circular(92)), border: Border.all(color: const Color(0xFFF6E4DC))),
        child: _faceGrid(),
      );

  /// Top view of the head: hairline, temples, crown, back.
  Widget _scalpMap() {
    const g = SizedBox(width: 8, height: 8);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(color: const Color(0xFFFDF1EC), shape: BoxShape.rectangle, borderRadius: BorderRadius.circular(120), border: Border.all(color: const Color(0xFFF3DCD2))),
      child: Column(children: [
        _areaBox('Front hairline', badge: true, plain: true, h: 44, radius: const BorderRadius.only(topLeft: Radius.circular(40), topRight: Radius.circular(40), bottomLeft: Radius.circular(10), bottomRight: Radius.circular(10))),
        g,
        Row(children: [
          Expanded(child: _areaBox('R temple (scalp)', label: 'R temple', badge: true, plain: true, h: 80, radius: BorderRadius.circular(14))),
          g,
          SizedBox(width: 84, child: _areaBox('Crown', badge: true, plain: true, h: 80, radius: BorderRadius.circular(42))),
          g,
          Expanded(child: _areaBox('L temple (scalp)', label: 'L temple', badge: true, plain: true, h: 80, radius: BorderRadius.circular(14))),
        ]),
        g,
        _areaBox('Back (occiput)', badge: true, plain: true, h: 44, radius: const BorderRadius.only(topLeft: Radius.circular(10), topRight: Radius.circular(10), bottomLeft: Radius.circular(40), bottomRight: Radius.circular(40))),
      ]),
    );
  }

  /// The front / back figure: head, neck, trunk, arms, legs. Pinch to zoom.
  Widget _figure() {
    final n = _back ? [..._backTrunk, ..._front.skip(5).map((s) => '$s (back)')] : _front;
    String lbl(String k) {
      final s = k.replaceAll(' (back)', '');
      if (RegExp(r'^[RL] thigh$').hasMatch(s)) return s.replaceFirst(' ', '\n'); // R thigh on two lines
      if (!RegExp(r'^[RL] (upper arm|forearm|hand|knee|leg|foot)$').hasMatch(s)) return s;
      final base = s.substring(2);
      return switch (base) { 'upper arm' => 'Upper\narm', 'forearm' => 'Fore-\narm', _ => '${base[0].toUpperCase()}${base.substring(1)}' };
    }
    // (index in n, left, top, width, height, corner radius) on a 160 x 364 canvas: narrow arms hanging out to the sides.
    const spots = <(int, double, double, double, double, double)>[
      (0, 60, 0, 56, 42, 20), (1, 70, 44, 34, 14, 7),
      (5, 10, 62, 28, 46, 9), (2, 42, 60, 78, 52, 14), (6, 122, 62, 28, 46, 9),
      (7, 5, 120, 26, 54, 9), (3, 46, 117, 70, 45, 10), (8, 131, 120, 26, 54, 9),
      (9, 1, 178, 24, 24, 8), (4, 53, 168, 55, 22, 8), (10, 133, 178, 24, 24, 8),
      (11, 46, 192, 32, 65, 9), (12, 82, 192, 32, 65, 9),
      (13, 50, 264, 24, 18, 7), (14, 86, 264, 24, 18, 7),
      (15, 49, 287, 26, 55, 9), (16, 85, 287, 26, 55, 9),
      (17, 44, 346, 34, 18, 7), (18, 83, 346, 34, 18, 7),
    ];
    return InteractiveViewer(
      panEnabled: false,
      minScale: 1,
      maxScale: 2.5,
      // drawn on a 160 x 364 canvas, shown 1.4x bigger so the labels read clearly
      child: Center(child: SizedBox(
        width: 224, height: 510,
        child: FittedBox(child: SizedBox(
          width: 160, height: 364,
          child: Stack(children: [
            for (final (i, l, t, w, h, r) in spots)
              Positioned(left: l, top: t, child: _areaBox(n[i], label: lbl(n[i]), plain: true, w: w, h: h, radius: BorderRadius.circular(r))),
          ]),
        )),
      )),
    );
  }

  Widget _markedChips() => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final k in d.areas.keys.where(DermFindings.bodyAreas))
            GestureDetector(
              onTap: () => _tap(k),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: const Color(0xFFFDE8E8), borderRadius: BorderRadius.circular(18)),
                child: Text('${k == 'Abdomen' ? 'Abdomen (waist)' : k} ×', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _red)),
              ),
            ),
        ]),
      );

  Widget _bsaBox() {
    final est = d.estimatedBsa.round();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD5EAE6))),
      child: Row(children: [
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('AFFECTED BODY AREA', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .4, color: Color(0xFF4A5568))),
          SizedBox(height: 2),
          Text('Estimated from marked areas · edit if needed', style: TextStyle(fontSize: 12, color: Color(0xFF718096))),
        ])),
        const SizedBox(width: 8),
        SizedBox(
          width: 86,
          child: TextField(
            controller: _bsa,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 3,
            onChanged: (v) { d.bsa = v; widget.onChanged(); },
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _teal),
            decoration: _field('≈ $est').copyWith(suffixText: '%', hintStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _teal)),
          ),
        ),
      ]),
    );
  }

  Widget _pattern() {
    final scale = d.pattern.startsWith('Male') ? 7 : (d.pattern.startsWith('Female') ? 3 : 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in DermFindings.patterns) _pill(p, d.pattern == p, () => _change(() { d.pattern = d.pattern == p ? '' : p; d.stage = 0; }), tick: false),
      ]),
      if (scale > 0) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: const Color(0xFFEDF1F2), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            for (var i = 1; i <= scale; i++)
              Expanded(child: GestureDetector(
                onTap: () => _change(() => d.stage = d.stage == i ? 0 : i),
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: d.stage == i ? _teal : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                  child: Text('$i', style: TextStyle(fontWeight: FontWeight.w700, color: d.stage == i ? Colors.white : const Color(0xFF4A5568))),
                ),
              )),
          ]),
        ),
        if (d.stage > 0 && scale == 7)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('Norwood ${d.stage} · ${DermFindings.norwoodHint[d.stage]}', style: const TextStyle(fontSize: 12.5, color: Color(0xFF4A5568)))),
      ],
    ]);
  }

  Widget _map() {
    switch (_zone) {
      case 'Face': return Column(children: [
          _faceOval(),
          _hint('Tap an area to mark it · badge = number of lesions'),
        ]);
      case 'Scalp': return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Center(child: Text('FACE SIDE ↑ · TOP VIEW', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .4, color: Color(0xFF718096)))),
          const SizedBox(height: 8),
          _scalpMap(),
          const SizedBox(height: 14),
          Center(child: Wrap(spacing: 8, runSpacing: 8, children: [for (final a in const ['Beard', 'Moustache', 'Eyebrows']) _areaBox(a, badge: true, pill: true)])),
          _caption('HAIR LOSS PATTERN'),
          _pattern(),
          _caption('SCALP CONDITION'),
          _chips(DermFindings.scalpConditions, d.scalp),
        ]);
      default: return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _pill('Front', !_back, () => setState(() => _back = false)),
            const SizedBox(width: 8),
            _pill('Back', _back, () => setState(() => _back = true)),
            const SizedBox(width: 16),
            const Flexible(child: Text('Patient’s R is on your left', style: TextStyle(fontSize: 11.5, color: Color(0xFF718096)))),
          ]),
          const SizedBox(height: 12),
          _figure(),
          _hint('Pinch to zoom · tap again to unmark'),
          _markedChips(),
          _bsaBox(),
          _caption('SPECIAL AREAS'),
          _chips(DermFindings.specialAreas, d.special),
          _caption('DISTRIBUTION'),
          _chips(DermFindings.distributions, d.distribution),
        ]);
    }
  }

  Widget _details() {
    final acne = d.diagnosis.contains('Acne');
    final label = d.diagnosis.length == 1 ? '${d.diagnosis.first} · details' : 'Details';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD5EAE6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        if (acne) ...[
          _caption('GRADE'),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: const Color(0xFFEDF1F2), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              for (var g = 1; g <= 4; g++)
                Expanded(child: GestureDetector(
                  onTap: () => _change(() => d.grade = d.grade == g ? 0 : g),
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: d.grade == g ? _teal : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                    child: Text('$g', style: TextStyle(fontWeight: FontWeight.w700, color: d.grade == g ? Colors.white : const Color(0xFF4A5568))),
                  ),
                )),
            ]),
          ),
          if (d.grade > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Grade ${d.grade} · ${DermFindings.gradeHint[d.grade]}', style: const TextStyle(fontSize: 12.5, color: Color(0xFF4A5568)))),
        ],
        _caption(acne ? 'LESION TYPE' : 'LESION'),
        _chips(acne ? DermFindings._acneLesions : DermFindings._otherLesions, d.lesions),
        _caption('SYMPTOMS'),
        _chips(acne ? DermFindings._acneSymptoms : DermFindings._otherSymptoms, d.symptoms),
        if (!acne) ...[
          const SizedBox(height: 12),
          Row(children: [
            const SizedBox(width: 76, child: Text('Since', style: TextStyle(fontSize: 13.5, color: Color(0xFF4A5568)))),
            Expanded(child: TextField(controller: _since, maxLength: 40, onChanged: (v) { d.since = v; widget.onChanged(); }, decoration: _field(''))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            const SizedBox(width: 76, child: Text('Used before', style: TextStyle(fontSize: 13.5, color: Color(0xFF4A5568)))),
            Expanded(child: TextField(controller: _used, maxLength: 80, onChanged: (v) { d.usedBefore = v; widget.onChanged(); }, decoration: _field(''))),
          ]),
        ],
      ]),
    );
  }

  Widget _skinTypes() => Row(children: [
        for (var i = 0; i < 6; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: GestureDetector(
            onTap: () => _change(() => d.skinType = d.skinType == DermFindings.skinTypes[i] ? '' : DermFindings.skinTypes[i]),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _swatch[i],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: d.skinType == DermFindings.skinTypes[i] ? _teal : Colors.transparent, width: 2.5),
              ),
              child: Text(DermFindings.skinTypes[i], style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: i < 3 ? const Color(0xFF4A3B30) : Colors.white)),
            ),
          )),
        ],
      ]);

  Widget _hairDetails() => _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Hair details', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        _choice('Since', const ['< 3 mo', '3–12 mo', '> 1 yr'], d.hair, 'since'),
        _choice('Daily fall', const ['Normal', 'Moderate', 'Heavy'], d.hair, 'daily fall'),
        _choice('Pull test', const ['Positive', 'Negative'], d.hair, 'pull test'),
        _choice('Thinning', const ['Yes', 'No'], d.hair, 'thinning'),
        _choice('Grey hair', const ['Yes', 'No'], d.hair, 'grey hair'),
        _caption('POSSIBLE TRIGGERS'),
        _chips(DermFindings.triggers, d.trig),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFEAF3FD), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFCFE2F7))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Suggested tests for hair fall', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            _chips(DermFindings.hairTests, d.tests),
            const SizedBox(height: 8),
            const Text('Ticked tests go to Investigation automatically.', style: TextStyle(fontSize: 12, color: Color(0xFF4A5568))),
          ]),
        ),
      ]));

  /// Patient came with a different problem: empty the chart (last visit's findings stay in its record).
  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Start a new problem?'),
        content: const Text('The marked areas, diagnosis and details are cleared. Last visit\'s findings stay in its record.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Clear findings')),
        ],
      ),
    );
    if (ok != true) return;
    _change(() { d.clear(); _note.text = ''; });
  }

  @override
  Widget build(BuildContext context) {
    final diagnoses = _zone == 'Body' ? DermFindings.bodyDiagnoses : DermFindings.faceDiagnoses;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: InkWell(
            onTap: widget.onToggle,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Findings', softWrap: false, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              if (!_open && d.diagnosis.isNotEmpty) Text(d.diagnosis.join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Color(0xFF718096))),
            ]),
          )),
          InkWell(onTap: widget.onToggle, child: Padding(padding: const EdgeInsets.only(left: 8), child: Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: const Color(0xFF718096)))),
        ]),
        if (_open) ...[
        const SizedBox(height: 10),
        Row(children: [
          SegmentedButton<String>(
          showSelectedIcon: false,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            side: const WidgetStatePropertyAll(BorderSide.none),
            backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? _teal : const Color(0xFFEDF1F2)),
            foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : const Color(0xFF718096)),
            textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18)),
            shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          ),
          segments: const [ButtonSegment(value: 'Face', label: Text('Face')), ButtonSegment(value: 'Body', label: Text('Body')), ButtonSegment(value: 'Scalp', label: Text('Scalp'))],
          selected: {_zone},
          onSelectionChanged: (s) => _change(() => d.zone = s.first),
        ),
          const Spacer(),
          if (!d.isEmpty) TextButton.icon(
            onPressed: _confirmClear,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('New problem'),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFF718096), visualDensity: VisualDensity.compact, textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 14),
        _map(),
        if (_zone != 'Scalp') ...[
          _caption('DIAGNOSIS'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in [...diagnoses, ...d.diagnosis.where((x) => !DermFindings.faceDiagnoses.contains(x) && !DermFindings.bodyDiagnoses.contains(x))])
              _pill(o, d.diagnosis.contains(o), () => _change(() => d.diagnosis.contains(o) ? d.diagnosis.remove(o) : d.diagnosis.add(o))),
            _pill('+ Other', false, _other),
          ]),
          if (d.diagnosis.isNotEmpty) _details(),
        ],
        if (_zone == 'Face') ...[
          _caption('SKIN TYPE (FITZPATRICK)'),
          _skinTypes(),
          _caption('NOTE (OPTIONAL)'),
          TextField(controller: _note, maxLength: 500, onChanged: (v) { d.note = v; widget.onChanged(); }, decoration: _field('')),
        ],
        ],
      ])),
      if (_open && _zone == 'Scalp') ...[const SizedBox(height: 10), _hairDetails()],
    ]);
  }
}
