import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:qless/core/network/auth_image_url.dart';
import 'package:qless/core/network/dio_provider.dart';
import 'package:qless/presentation/doctor/widgets/derm_findings_card.dart';

const _teal = Color(0xFF0F7B6C);

/// "Photos · today" of a dermatologist: the same angles every visit (face 3, scalp 4) or one set per marked
/// body area (wide / close-up / dermoscopy). Each photo is saved with its angle in the existing
/// `body_area` field of patient_photos, so no backend change. The parent calls [DermPhotosCardState.uploadPending]
/// before saving the prescription, like the general photo section.
/// Full-screen photo. With [canEdit] the bottom has Retake / Remove; returns 'retake', 'remove' or null.
Future<String?> showPhotoViewer(BuildContext context, {required ImageProvider image, required String title, bool canEdit = true}) => showDialog<String>(
      context: context,
      builder: (c) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(child: Column(children: [
          Row(children: [
            IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close, color: Colors.white)),
            Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700))),
          ]),
          Expanded(child: InteractiveViewer(maxScale: 5, child: Center(child: Image(image: image, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Text('Photo could not be loaded', style: TextStyle(color: Colors.white70)))))),
          if (canEdit) Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'retake'), icon: const Icon(Icons.photo_camera_outlined), label: const Text('Retake'), style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54), padding: const EdgeInsets.symmetric(vertical: 13)))),
              const SizedBox(width: 12),
              Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'remove'), icon: const Icon(Icons.delete_outline), label: const Text('Remove'), style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFF8A80), side: const BorderSide(color: Color(0xFFFF8A80)), padding: const EdgeInsets.symmetric(vertical: 13)))),
            ]),
          ),
        ])),
      ),
    );

/// Centre dialog: take the photo with the camera or choose one from the gallery. [onRemove] adds a "Remove photo" link.
Future<ImageSource?> pickPhotoSource(BuildContext context, {required String title, VoidCallback? onRemove}) {
  Widget option(BuildContext c, IconData icon, String label, ImageSource src) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.pop(c, src),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 18),
            decoration: BoxDecoration(color: const Color(0xFFF4FAF9), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFD5EAE6))),
            child: Column(children: [
              Icon(icon, size: 32, color: const Color(0xFF0F7B6C)),
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
  return showDialog<ImageSource>(
    context: context,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Add a photo', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Color(0xFF718096))),
            const SizedBox(height: 16),
            Row(children: [
              option(c, Icons.photo_camera_outlined, 'Camera', ImageSource.camera),
              const SizedBox(width: 12),
              option(c, Icons.photo_library_outlined, 'Gallery', ImageSource.gallery),
            ]),
            if (onRemove != null) TextButton.icon(
              onPressed: () { Navigator.pop(c); onRemove(); },
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Remove photo'),
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFD32F2F)),
            ),
          ]),
        ),
      ),
    ),
  );
}

class DermPhotosCard extends ConsumerStatefulWidget {
  final int patientId, userType, appointmentId;
  final DermFindings findings;
  const DermPhotosCard({super.key, required this.patientId, required this.userType, required this.appointmentId, required this.findings});

  @override
  ConsumerState<DermPhotosCard> createState() => DermPhotosCardState();
}

class DermPhotosCardState extends ConsumerState<DermPhotosCard> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true; // picks live here until the visit is saved

  final _picker = ImagePicker();
  final Map<String, ({XFile file, Uint8List bytes})> _pending = {}; // slot (body_area text) -> today's photo
  List<Map<String, dynamic>> _saved = []; // newest first

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSaved());
  }

  Future<void> _loadSaved() async {
    try {
      final dio = ref.read(dioProvider).value;
      if (dio == null) return;
      final r = await dio.get('doctor/insert/patientPhotos/${widget.patientId}', queryParameters: {'user_type': widget.userType});
      final list = (r.data['photos'] as List? ?? []).cast<Map<String, dynamic>>();
      if (mounted) setState(() => _saved = list);
    } catch (_) {} // offline or no photos yet: new picks still work
  }

  bool get hasPending => _pending.isNotEmpty;

  DermFindings get d => widget.findings;

  /// (heading, hint, slots) of the zone being examined.
  (String, List<String>) get _slots {
    switch (d.zone) {
      case 'Scalp': return ('Same 4 angles every visit', ['Front hairline', 'Crown (top)', 'Left side', 'Right side']);
      case 'Body':
        final group = d.areas.keys.where(DermFindings.bodyAreas).map((a) => a.replaceAll(' (back)', '')).join(' + ');
        return ('One set per marked area', [for (final s in const ['Wide', 'Close-up', 'Dermoscopy']) group.isEmpty ? s : '$group · $s']);
      default: return ('Same angles every visit', ['Front', 'Left 45°', 'Right 45°']);
    }
  }

  static String _slotLabel(String slot) => slot.contains(' · ') ? slot.split(' · ').last : slot;

  Map<String, dynamic>? _lastSaved(String slot) => _saved.where((p) => p['body_area'] == slot).firstOrNull;

  Future<void> _pick(String slot) async {
    final src = await pickPhotoSource(context, title: _slotLabel(slot), onRemove: _pending.containsKey(slot) ? () => setState(() => _pending.remove(slot)) : null);
    if (src == null) return;
    try {
      final f = await _picker.pickImage(source: src, imageQuality: 80, maxWidth: 1600);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (mounted) setState(() => _pending[slot] = (file: f, bytes: bytes));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the camera/gallery')));
    }
  }

  /// Uploads today's photos, one request per angle. Null = ok (or nothing picked), else the error to show.
  Future<String?> uploadPending() async {
    if (_pending.isEmpty) return null;
    final dio = ref.read(dioProvider).value;
    if (dio == null) return 'Not connected. Photos were not uploaded.';
    for (final slot in _pending.keys.toList()) {
      final p = _pending[slot]!;
      try {
        final form = FormData.fromMap({
          'appointment_id': widget.appointmentId,
          'label': _lastSaved(slot) == null ? 'before' : 'progress', // the first photo of an angle is the baseline
          'body_area': slot.length > 50 ? slot.substring(0, 50) : slot,
          'photos': [MultipartFile.fromBytes(p.bytes, filename: p.file.name.isEmpty ? 'photo.jpg' : p.file.name)],
        });
        final r = await dio.post('doctor/insert/patientPhoto', data: form);
        if (r.data['success'] != true) return (r.data['message'] ?? 'Photo upload failed').toString();
        if (mounted) setState(() => _pending.remove(slot));
      } on DioException catch (e) {
        return (e.response?.data is Map ? e.response?.data['message'] : null)?.toString() ?? 'Photo upload failed. Check your connection.';
      } catch (_) {
        return 'Photo upload failed.';
      }
    }
    await _loadSaved();
    return null;
  }

  IconData _icon(String label) => switch (label) {
        'Front' => Icons.face_outlined,
        'Left 45°' || 'Left side' => Icons.face_3_outlined,
        'Right 45°' || 'Right side' => Icons.face_4_outlined,
        'Front hairline' => Icons.circle_outlined,
        'Crown (top)' => Icons.adjust,
        'Wide' => Icons.crop_free,
        'Close-up' => Icons.zoom_in,
        _ => Icons.center_focus_strong_outlined,
      };

  Widget _tile(String slot, int perRow) {
    final label = _slotLabel(slot);
    final today = _pending[slot];
    return Expanded(child: GestureDetector(
      onTap: () async {
        if (today != null) {
          final a = await showPhotoViewer(context, image: MemoryImage(today.bytes), title: label);
          if (a == 'remove') { setState(() => _pending.remove(slot)); return; }
          if (a != 'retake') return;
        }
        _pick(slot);
      },
      child: Container(
        height: perRow == 2 ? 92 : 76,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: const Color(0xFFF7F9FA), borderRadius: BorderRadius.circular(14), border: Border.all(color: today == null ? const Color(0xFFCBD5E0) : _teal, width: today == null ? 1 : 1.6)),
        child: today != null
            ? Stack(fit: StackFit.expand, children: [
                Image.memory(today.bytes, fit: BoxFit.cover),
                Positioned(left: 0, right: 0, bottom: 0, child: Container(color: Colors.black54, padding: const EdgeInsets.symmetric(vertical: 3), child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)))),
              ])
            : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(_icon(label), size: 24, color: const Color(0xFF8A94A6)),
                const SizedBox(height: 4),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF4A5568)))),
              ]),
      ),
    ));
  }

  Widget _rows(List<String> slots) {
    final per = slots.length == 4 ? 2 : slots.length;
    return Column(children: [
      for (var i = 0; i < slots.length; i += per)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            for (var j = i; j < i + per; j++) ...[
              if (j > i) const SizedBox(width: 8),
              _tile(slots[j], per),
            ],
          ]),
        ),
    ]);
  }

  /// Face: the last visit's front photo next to today's.
  Widget _compare(String slot) {
    final tok = ref.watch(authImageUrlProvider);
    final last = _lastSaved(slot);
    final today = _pending[slot];
    final lastDate = DateTime.tryParse('${last?['taken_at']}')?.toLocal();
    Widget box(Widget? img, {ImageProvider? full, required String title, bool mine = false}) => GestureDetector(
        onTap: full == null ? null : () async {
          final a = await showPhotoViewer(context, image: full, title: title, canEdit: mine);
          if (a == 'remove') { setState(() => _pending.remove(slot)); } else if (a == 'retake') { _pick(slot); }
        },
        child: Container(
          height: 120,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: const Color(0xFFEFE4DC), borderRadius: BorderRadius.circular(12)),
          child: img ?? const Center(child: Text('Photo', style: TextStyle(color: Color(0xFF8A7A6E)))),
        ));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 2),
      Text('COMPARE · ${_slotLabel(slot).toUpperCase()}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .4, color: Color(0xFF718096))),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: box(last == null ? null : Image.network(tok(last['url'] as String?) ?? '', fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()), full: last == null ? null : NetworkImage(tok(last['url'] as String?) ?? ''), title: lastDate == null ? 'Earlier photo' : 'Earlier · ${DateFormat('d MMM yyyy').format(lastDate)}')),
        const SizedBox(width: 8),
        Expanded(child: box(today == null ? null : Image.memory(today.bytes, fit: BoxFit.cover), full: today == null ? null : MemoryImage(today.bytes), title: 'Today · ${_slotLabel(slot)}', mine: true)),
      ]),
      const SizedBox(height: 2),
      Row(children: [
        Expanded(child: Text(lastDate == null ? 'No earlier photo' : DateFormat('d MMM').format(lastDate), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
        Expanded(child: Text('Today${d.grade > 0 ? ' · Grade ${d.grade}' : ''}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _teal))),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final (hint, slots) = _slots;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Photos · today', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const Spacer(),
          Flexible(child: Text(hint, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: Color(0xFF718096)))),
        ]),
        if (d.zone == 'Body' && d.areas.keys.any(DermFindings.bodyAreas))
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(d.areas.keys.where(DermFindings.bodyAreas).join(' + '), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
        const SizedBox(height: 8),
        _rows(slots),
        if (d.zone == 'Face') ...[
          _compare('Front'),
        ],
        if (d.zone == 'Scalp') const Text('Treatment plan then shows shampoo and lotion options, and PRP / GFC session packages.', style: TextStyle(fontSize: 12, color: Color(0xFF718096))),
      ]),
    );
  }
}
