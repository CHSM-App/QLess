/// Warning shown on a medicine card when it clashes with the patient's recorded allergy or pregnancy.
/// shortcut: a small fixed name list (brand and generic names), a warning only (the doctor decides), not a drug database.
/// The lists are a starting point: have a doctor / pharmacist confirm and extend them.
const _allergyGroups = <String, List<String>>{
  'penicillin': ['penicillin', 'amoxicillin', 'amoxycillin', 'ampicillin', 'cloxacillin', 'flucloxacillin', 'piperacillin', 'augmentin', 'clavulan', 'mox ', 'novamox'],
  'sulfa': ['sulfa', 'sulpha', 'sulfamethoxazole', 'cotrimoxazole', 'co-trimoxazole', 'septran', 'bactrim', 'sulfasalazine', 'dapsone'],
  'cephalosporin': ['cef', 'ceph', 'cefixime', 'ceftriaxone', 'cefuroxime', 'cefpodoxime'],
  'nsaid': ['aspirin', 'ibuprofen', 'diclofenac', 'naproxen', 'nimesulide', 'ketorolac', 'etoricoxib', 'aceclofenac', 'piroxicam', 'mefenamic'],
  'aspirin': ['aspirin', 'ecosprin', 'disprin'],
  'macrolide': ['azithromycin', 'clarithromycin', 'erythromycin', 'azee'],
  'tetracycline': ['tetracycline', 'doxycycline', 'minocycline'],
  'fluoroquinolone': ['floxacin'],
};

/// Not for a pregnant or breastfeeding patient (oral retinoids, methotrexate, 5-alpha-reductase inhibitors, tetracyclines...).
const _pregnancyAvoid = [
  'isotretinoin', 'acitretin', 'methotrexate', 'finasteride', 'dutasteride', 'spironolactone', 'misoprostol', 'warfarin',
  'doxycycline', 'minocycline', 'tetracycline', 'tretinoin', 'adapalene', 'tazarotene', 'retino', 'isotroin', 'sotret',
];

/// A one-line warning, or null when nothing clashes. [allergies] are the patient's recorded allergies (free text).
String? drugWarning(String? medicine, {Iterable<String> allergies = const [], bool pregnant = false}) {
  final name = '${medicine ?? ''} '.toLowerCase();
  if (name.trim().isEmpty) return null;
  for (final a in allergies) {
    final al = a.toLowerCase().trim();
    if (al.isEmpty) continue;
    if (name.contains(al)) return 'Patient is allergic to $a';
    for (final g in _allergyGroups.entries) {
      if (al.contains(g.key) && g.value.any(name.contains)) return 'Patient is allergic to $a: this medicine is in that group';
    }
  }
  if (pregnant) {
    for (final w in _pregnancyAvoid) {
      if (name.contains(w)) return 'Patient is pregnant / breastfeeding: avoid this medicine';
    }
  }
  return null;
}
