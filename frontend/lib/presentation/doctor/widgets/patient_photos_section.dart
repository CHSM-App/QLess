import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qless/core/network/auth_image_url.dart';
import 'package:qless/core/network/dio_provider.dart';

const _kTeal = Color(0xFF2BB5A0);
const _labels = ['before', 'after', 'progress'];

/// Skin / wound / dental photos on the prescription screen. Photos belong to
/// the patient, so earlier visits' photos show here for before/after checks.
/// New picks are uploaded by the parent through [uploadPending] right before
/// the prescription is saved, so a failed upload stops the save and can be
/// retried without losing the picks.
class PatientPhotosSection extends ConsumerStatefulWidget {
  final int patientId;
  final int userType; // 2 = family member
  final int appointmentId;
  const PatientPhotosSection({
    super.key,
    required this.patientId,
    required this.userType,
    required this.appointmentId,
  });

  @override
  ConsumerState<PatientPhotosSection> createState() =>
      PatientPhotosSectionState();
}

class PatientPhotosSectionState extends ConsumerState<PatientPhotosSection>
    with AutomaticKeepAliveClientMixin {
  // Picked photos live in this state; without keep-alive the parent ListView drops it
  // when scrolled off-screen and the photos silently never upload.
  @override
  bool get wantKeepAlive => true;

  final _picker = ImagePicker();
  // Each pick keeps the label that was selected when it was added.
  final List<({XFile file, String label})> _pending = [];
  String _label = 'before';
  bool _showOlder = false; // only the latest visit's photos until tapped
  bool _labelTouched = false; // once the doctor picks a label, stop auto-choosing
  List<Map<String, dynamic>> _saved = [];
  bool _loading = true;
  bool _expanded = false; // card is closed until the header is tapped

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSaved());
  }

  Future<Dio?> _dio() async => ref.read(dioProvider).value;

  /// Saved photos grouped by visit date, newest first.
  List<MapEntry<String, List<Map<String, dynamic>>>> _groupByDate() {
    final m = <String, List<Map<String, dynamic>>>{};
    for (final p in _saved) {
      (m[_date(p['taken_at'])] ??= []).add(p);
    }
    return m.entries.toList();
  }

  /// The latest visit's photos are always shown. Every earlier visit,
  /// date wise (newest to oldest), appears once the doctor taps "Older photos".
  List<MapEntry<String, List<Map<String, dynamic>>>> _shownGroups() {
    final g = _groupByDate();
    if (g.length < 2) return g;
    return [
      MapEntry('Latest · ${g.first.key}', g.first.value),
      if (_showOlder) ...g.skip(1),
    ];
  }

  Future<void> _loadSaved() async {
    try {
      final dio = await _dio();
      if (dio == null) return;
      final r = await dio.get(
        'doctor/insert/patientPhotos/${widget.patientId}',
        queryParameters: {'user_type': widget.userType},
      );
      final list = (r.data['photos'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      if (mounted) {
        setState(() {
          _saved = list;
          // First photos = baseline "before"; later visits default to "progress".
          if (!_labelTouched) _label = list.isEmpty ? 'before' : 'progress';
        });
      }
    } catch (_) {
      // Offline or no photos yet: the section still works for new picks.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pick(ImageSource source) async {
    try {
      if (source == ImageSource.camera) {
        final f = await _picker.pickImage(
          source: source,
          imageQuality: 80,
          maxWidth: 1600,
        );
        if (f != null) setState(() => _pending.add((file: f, label: _label)));
      } else {
        final fs = await _picker.pickMultiImage(
          imageQuality: 80,
          maxWidth: 1600,
        );
        setState(
          () => _pending.addAll(
            fs.take(5 - _pending.length).map((f) => (file: f, label: _label)),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the camera/gallery')),
        );
      }
    }
  }

  /// Uploads the picked photos, one request per label. Returns an error
  /// message, or null on success (also when nothing was picked). Photos that
  /// did upload leave the pending list, so a retry only resends the failed ones.
  Future<String?> uploadPending() async {
    debugPrint('[RxDebug] photos: pending=${_pending.length}');
    if (_pending.isEmpty) return null;
    final dio = await _dio();
    if (dio == null) return 'Not connected. Photos were not uploaded.';
    for (final label in _labels) {
      final group = _pending.where((p) => p.label == label).toList();
      if (group.isEmpty) continue;
      try {
        final form = FormData.fromMap({
          'appointment_id': widget.appointmentId,
          'label': label,
          'photos': [
            for (final p in group)
              MultipartFile.fromBytes(
                await p.file.readAsBytes(),
                filename: p.file.name.isEmpty ? 'photo.jpg' : p.file.name,
              ),
          ],
        });
        final r = await dio.post('doctor/insert/patientPhoto', data: form);
        if (r.data['success'] != true)
          return (r.data['message'] ?? 'Photo upload failed').toString();
        if (mounted)
          setState(() => _pending.removeWhere((p) => p.label == label));
      } on DioException catch (e) {
        return (e.response?.data is Map
                    ? e.response?.data['message'] ?? e.response?.data['error']
                    : null)
                ?.toString() ??
            'Photo upload failed. Check your connection.';
      } catch (_) {
        return 'Photo upload failed.';
      }
    }
    await _loadSaved();
    return null;
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final dio = await _dio();
    if (dio == null) return;
    try {
      await dio.post(
        'doctor/insert/patientPhoto/delete',
        data: {'photo_id': p['photo_id']},
      );
      await _loadSaved();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete the photo')),
        );
      }
    }
  }

  String _date(dynamic s) {
    final d = DateTime.tryParse('$s')?.toLocal();
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }

  void _view(Map<String, dynamic> p) {
    final img = ref.read(authImageUrlProvider)(p['url'] as String?);
    showPhotoFullScreen(context, 
      _fullImage(img),
      '${(p['label'] as String).toUpperCase()} · ${_date(p['taken_at'])}'
      '${p['body_area'] != null ? ' · ${p['body_area']}' : ''}',
      onDelete: () => _delete(p),
    );
  }

  Future<void> _viewPending(({XFile file, String label}) p) async {
    final bytes = await p.file.readAsBytes();
    if (!mounted) return;
    showPhotoFullScreen(context, 
      Image.memory(bytes, fit: BoxFit.contain),
      '${p.label.toUpperCase()} · not saved yet',
    );
  }

  /// Oldest "before" next to the newest later photo.
  void _compare() {
    final asc = _saved.reversed.toList(); // list is newest first
    final before = asc.firstWhere(
      (p) => p['label'] == 'before',
      orElse: () => {},
    );
    final latest = _saved.firstWhere(
      (p) => p['photo_id'] != before['photo_id'],
      orElse: () => {},
    );
    if (before.isEmpty || latest.isEmpty) return;
    final tok = ref.read(authImageUrlProvider);
    Widget cell(Map<String, dynamic> p) => Expanded(
      child: Column(
        children: [
          Text(
            '${(p['label'] as String).toUpperCase()} · ${_date(p['taken_at'])}',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Image.network(tok(p['url'] as String?) ?? '', fit: BoxFit.contain),
        ],
      ),
    );
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [cell(before), const SizedBox(width: 8), cell(latest)],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tok = ref.watch(authImageUrlProvider);
    final canCompare =
        _saved.length >= 2 && _saved.any((p) => p['label'] == 'before');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Tap the header to open / close the card.
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Photos (before / after)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                ),
                if (_pending.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: _kTeal, borderRadius: BorderRadius.circular(10)),
                    child: Text('${_pending.length} new',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                if (_expanded && canCompare)
                  TextButton(onPressed: _compare, child: const Text('Compare')),
                Icon(_expanded ? Icons.expand_less : Icons.expand_more),
              ],
            ),
          ),
          if (!_expanded)
            Text(
              _saved.isEmpty ? 'Tap to add photos' : '${_saved.length} photos · tap to open',
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          if (_expanded) ...[
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(8),
              child: LinearProgressIndicator(),
            )
          else if (_saved.isNotEmpty) ...[
            const Text(
              'Earlier photos',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
            const SizedBox(height: 6),
            // Grouped by visit date; scrolls when there are many sessions.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 250),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, g) in _shownGroups().indexed) ...[
                      Text(
                        g.key,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 78,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: g.value.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final p = g.value[i];
                            return GestureDetector(
                              onTap: () => _view(p),
                              child: Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      tok(p['url'] as String?) ?? '',
                                      width: 78,
                                      height: 78,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 78,
                                        height: 78,
                                        color: Colors.black12,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 3,
                                    bottom: 3,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '${p['label']}'.toUpperCase(),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 8,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (i == 0 && _groupByDate().length > 1)
                        TextButton(
                          onPressed: () => setState(() => _showOlder = !_showOlder),
                          child: Text(_showOlder
                              ? 'Hide older photos'
                              : 'Older photos (${_groupByDate().length - 1} earlier visit(s))'),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (final l in _labels)
                ChoiceChip(
                  label: Text(l[0].toUpperCase() + l.substring(1)),
                  selected: _label == l,
                  selectedColor: _kTeal,
                  onSelected: (_) => setState(() { _labelTouched = true; _label = l; }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_pending.isNotEmpty)
            SizedBox(
              height: 70,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _pending.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => Stack(
                  children: [
                    GestureDetector(
                      onTap: () => _viewPending(_pending[i]),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: FutureBuilder<List<int>>(
                          future: _pending[i].file.readAsBytes(),
                          builder: (_, s) => s.hasData
                              ? Image.memory(
                                  Uint8List.fromList(s.data!),
                                  width: 70,
                                  height: 70,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  width: 70,
                                  height: 70,
                                  color: Colors.black12,
                                ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 3,
                      bottom: 3,
                      // Tap the badge to change this photo's label.
                      child: PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        tooltip: 'Change label',
                        onSelected: (l) => setState(
                          () =>
                              _pending[i] = (file: _pending[i].file, label: l),
                        ),
                        itemBuilder: (_) => [
                          for (final l in _labels)
                            PopupMenuItem(
                              value: l,
                              child: Text(l[0].toUpperCase() + l.substring(1)),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: _kTeal,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _pending[i].label.toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: GestureDetector(
                        onTap: () => setState(() => _pending.removeAt(i)),
                        child: const CircleAvatar(
                          radius: 9,
                          backgroundColor: Colors.black54,
                          child: Icon(
                            Icons.close,
                            size: 12,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _pending.length >= 5
                    ? null
                    : () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Camera'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _pending.length >= 5
                    ? null
                    : () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Gallery'),
              ),
            ],
          ),
          if (_pending.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${_pending.length} photo(s) will be saved when you complete.',
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Network photo for the full-screen view; shows the reason when it can't load.
Widget _fullImage(String? url) => Image.network(
      url ?? '',
      fit: BoxFit.contain,
      loadingBuilder: (_, child, p) =>
          p == null ? child : const Center(child: CircularProgressIndicator()),
      errorBuilder: (_, e, __) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Could not load photo\n$e',
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ),
      ),
    );

/// Full-screen, pinch-to-zoom preview. [onDelete] adds a delete button.
void showPhotoFullScreen(BuildContext context, Widget image, String caption, {VoidCallback? onDelete}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(child: SizedBox.expand(child: image)),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                  Expanded(
                    child: Text(
                      caption,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (onDelete != null)
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.redAccent,
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        onDelete();
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Read-only photos for a saved prescription: that day's photos always, and
/// every earlier day's (date wise) once "Older photos" is tapped. Photos taken
/// after [asOf] are left out. Shows nothing when there are none.
class PatientPhotosGallery extends ConsumerStatefulWidget {
  final int patientId;
  final DateTime? asOf; // the visit's date
  const PatientPhotosGallery({super.key, required this.patientId, this.asOf});

  @override
  ConsumerState<PatientPhotosGallery> createState() => _PatientPhotosGalleryState();
}

class _PatientPhotosGalleryState extends ConsumerState<PatientPhotosGallery> {
  List<Map<String, dynamic>> _photos = [];
  bool _showOlder = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final dio = ref.read(dioProvider).value;
      if (dio == null) return;
      final r = await dio.get('doctor/insert/patientPhotos/${widget.patientId}');
      var all = (r.data['photos'] as List? ?? []).cast<Map<String, dynamic>>();
      final asOf = widget.asOf;
      if (asOf != null) {
        final cutoff = DateTime(asOf.year, asOf.month, asOf.day + 1);
        all = all.where((p) {
          final d = DateTime.tryParse('${p['taken_at']}')?.toLocal();
          return d == null || d.isBefore(cutoff);
        }).toList();
      }
      if (mounted) setState(() => _photos = all);
    } catch (_) {
      // Offline: the prescription still shows, just without photos.
    }
  }

  String _date(dynamic s) {
    final d = DateTime.tryParse('$s')?.toLocal();
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }

  Widget _strip(List<Map<String, dynamic>> photos, String? Function(String?) tok) => SizedBox(
        height: 116,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: photos.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final p = photos[i];
            final img = tok(p['url'] as String?) ?? '';
            // Skin/hair photos carry the angle or area (Front, Left 45°, Crown…) in body_area.
            final area = '${p['body_area'] ?? ''}'.trim();
            return GestureDetector(
              onTap: () => showPhotoFullScreen(
                context,
                _fullImage(img),
                '${area.isEmpty ? '' : '$area · '}${'${p['label']}'.toUpperCase()} · ${_date(p['taken_at'])}',
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Stack(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(img, width: 90, height: 90, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(width: 90, height: 90, color: Colors.black12)),
                ),
                Positioned(
                  left: 3,
                  bottom: 3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                    child: Text('${p['label']}'.toUpperCase(),
                        style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
              if (area.isNotEmpty)
                SizedBox(width: 90, child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(area, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                )),
              ]),
            );
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_photos.isEmpty) return const SizedBox.shrink();
    final tok = ref.watch(authImageUrlProvider);
    final groups = <String, List<Map<String, dynamic>>>{}; // newest first
    for (final p in _photos) {
      (groups[_date(p['taken_at'])] ??= []).add(p);
    }
    final entries = groups.entries.toList();
    final shown = _showOlder ? entries : entries.take(1).toList();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Photos', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        const SizedBox(height: 8),
        for (final (i, g) in shown.indexed) ...[
          Text(i == 0 ? 'Latest · ${g.key}' : g.key,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          _strip(g.value, tok),
          const SizedBox(height: 8),
          if (i == 0 && entries.length > 1)
            TextButton(
              onPressed: () => setState(() => _showOlder = !_showOlder),
              child: Text(_showOlder ? 'Hide older photos' : 'Older photos (${entries.length - 1} earlier day(s))'),
            ),
        ],
      ]),
    );
  }
}
