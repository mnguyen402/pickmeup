import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../audio_util.dart';
import '../entitlement.dart';
import '../sounds.dart';
import '../theme.dart';
import '../uploads.dart';
import 'paywall_screen.dart';

/// Bottom sheet for choosing the pick-up or put-down sound(s).
/// [onChanged] fires immediately each time the selection changes, so it's
/// persisted right away (the sheet can be dismissed by dragging).
/// On Premium the picker is multi-select (a random one plays each event);
/// otherwise it's single-select.
Future<void> showSoundPickerSheet(
  BuildContext context, {
  required bool isPickup,
  required List<String> current,
  required Plan plan,
  required ValueChanged<List<String>> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SoundPickerSheet(
      isPickup: isPickup,
      current: current,
      plan: plan,
      onChanged: onChanged,
    ),
  );
}

class _SoundPickerSheet extends StatefulWidget {
  const _SoundPickerSheet({
    required this.isPickup,
    required this.current,
    required this.plan,
    required this.onChanged,
  });
  final bool isPickup;
  final List<String> current;
  final Plan plan;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_SoundPickerSheet> createState() => _SoundPickerSheetState();
}

/// How many rows of a long library section show before the "Show all" toggle.
const int _kCollapsedCount = 5;

class _SoundPickerSheetState extends State<_SoundPickerSheet> {
  final AudioPlayer _preview = AudioPlayer();
  late final Set<String> _selected = widget.current.toSet();
  List<UploadedSound> _uploads = [];
  bool _showAllPlus = false;
  bool _showAllPro = false;

  /// Premium can select several sounds (random playback); others pick one.
  bool get _multi => widget.plan == Plan.pro;

  @override
  void initState() {
    super.initState();
    if (_multi) {
      Uploads.list().then((u) {
        if (mounted) setState(() => _uploads = u);
      });
    }
  }

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  /// Select/toggle a raw sound id (used for uploaded clips).
  Future<void> _pickId(String id) async {
    setState(() {
      if (_multi) {
        _selected.contains(id) ? _selected.remove(id) : _selected.add(id);
      } else {
        _selected
          ..clear()
          ..add(id);
      }
    });
    _emit();
    await _preview.stop();
    await _preview.play(sourceFor(id));
  }

  Future<void> _handleUpload() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kUploadExtensions,
    );
    final path = res?.files.single.path;
    if (path == null) return;
    try {
      final sound = await Uploads.add(path, res!.files.single.name);
      if (!mounted) return;
      setState(() {
        _uploads = [..._uploads, sound];
        if (_multi) {
          _selected.add(sound.path);
        } else {
          _selected
            ..clear()
            ..add(sound.path);
        }
      });
      _emit();
      _toast('Added “${sound.name}”');
    } on UploadException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Could not add that file.');
    }
  }

  Future<void> _deleteUpload(UploadedSound u) async {
    await Uploads.remove(u.path);
    if (!mounted) return;
    setState(() {
      _uploads = _uploads.where((x) => x.path != u.path).toList();
      _selected.remove(u.path);
    });
    _emit();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  void _emit() => widget.onChanged(_selected.toList());

  /// Tap a selectable sound: preview it, then set (single) or toggle (multi).
  Future<void> _pick(SoundPreset p) async {
    setState(() {
      if (_multi) {
        _selected.contains(p.asset)
            ? _selected.remove(p.asset)
            : _selected.add(p.asset);
      } else {
        _selected
          ..clear()
          ..add(p.asset);
      }
    });
    _emit();
    await _preview.stop();
    await _preview.play(AssetSource(p.asset));
  }

  void _selectNoSound() {
    setState(_selected.clear);
    _emit();
    _preview.stop();
  }

  /// Play a sound without selecting it (preview a locked premium sound).
  Future<void> _previewOnly(String asset) async {
    if (asset.isEmpty) return;
    await _preview.stop();
    await _preview.play(AssetSource(asset));
  }

  Future<void> _goPro() async {
    final plan = await Entitlement.current();
    if (mounted) showPaywall(context, current: plan);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF160A0D),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: AppColors.cardBorder)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.faint,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(widget.isPickup ? 'Pick-up sound' : 'Put-down sound',
                        style: AppText.sheetTitle),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(_multi ? 'Tap to add or remove' : 'Tap to set',
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 14)),
                    ),
                  ],
                ),
              ),
              if (_multi)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                  child: Row(
                    children: [
                      const Icon(Icons.shuffle_rounded,
                          color: AppColors.accentBright, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selected.length > 1
                              ? '${_selected.length} selected — a random one plays each time'
                              : 'Pick several — a random one plays each time',
                          style: AppText.rowSub,
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                  children: [
                    _noSoundRow(),
                    const SizedBox(height: 20),
                    ..._librarySection(
                      'PLUS SOUNDS',
                      kPlusLibrary,
                      pillLabel: 'PLUS',
                      expanded: _showAllPlus,
                      onToggle: () =>
                          setState(() => _showAllPlus = !_showAllPlus),
                    ),
                    ..._librarySection(
                      'PREMIUM SOUNDS',
                      kProLibrary,
                      pillLabel: 'PREMIUM',
                      expanded: _showAllPro,
                      onToggle: () => setState(() => _showAllPro = !_showAllPro),
                    ),
                    if (_multi) ...[
                      // Premium: functional uploads.
                      _sectionHeader('YOUR UPLOADS',
                          pro: true, pillLabel: 'PREMIUM'),
                      const SizedBox(height: 12),
                      _uploadButtonRow(),
                      for (final u in _uploads) _uploadRow(u),
                      const SizedBox(height: 20),
                    ] else ...[
                      // Everyone else: the upsell.
                      _sectionHeader('YOUR OWN SOUNDS',
                          pro: true, pillLabel: 'PREMIUM'),
                      const SizedBox(height: 12),
                      _proActionRow(Icons.upload_rounded, 'Upload a sound',
                          'Any clip under 5 seconds, from your files'),
                      _proActionRow(Icons.shuffle_rounded,
                          'Pick several, play at random',
                          'A different sound every lift and every drop'),
                      const SizedBox(height: 12),
                    ],
                    _footerCard(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionHeader(String label,
      {String? trailing, bool pro = false, String pillLabel = 'PRO'}) {
    return Row(
      children: [
        Text(label, style: AppText.sectionLabel),
        if (pro) ...[const SizedBox(width: 10), ProPill(label: pillLabel)],
        const Spacer(),
        if (trailing != null)
          Text(trailing,
              style: const TextStyle(color: AppColors.faint, fontSize: 13)),
      ],
    );
  }

  /// One of the big extracted-clip libraries. These run to 25+ sounds each, so
  /// only the first few rows render until the user asks for the rest —
  /// unrolling all of them would bury everything below in the sheet.
  List<Widget> _librarySection(
    String label,
    List<SoundPreset> presets, {
    required bool expanded,
    required VoidCallback onToggle,
    String pillLabel = 'PRO',
  }) {
    if (presets.isEmpty) return const [];
    final shown = expanded ? presets : presets.take(_kCollapsedCount).toList();
    return [
      _sectionHeader(label, pro: true, pillLabel: pillLabel),
      const SizedBox(height: 12),
      for (final p in shown)
        if (soundAllowedForPlan(p.tier, widget.plan))
          _presetRow(p, selected: _selected.contains(p.asset))
        else
          _lockedRow(p),
      if (presets.length > _kCollapsedCount)
        _showAllRow(expanded, presets.length, onToggle),
      const SizedBox(height: 20),
    ];
  }

  Widget _showAllRow(bool expanded, int total, VoidCallback onToggle) {
    return GestureDetector(
      onTap: onToggle,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              expanded ? 'Show fewer' : 'Show all $total',
              style: const TextStyle(
                color: AppColors.accentBright,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              color: AppColors.accentBright,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  /// "No sound" — silences this event. Represented as an empty selection.
  Widget _noSoundRow() {
    final selected = _selected.isEmpty;
    return GestureDetector(
      onTap: _selectNoSound,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.10)
              : AppColors.cardFill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.cardBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: const Icon(Icons.volume_off_rounded,
                  color: AppColors.muted, size: 22),
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No sound', style: AppText.rowTitle),
                  SizedBox(height: 2),
                  Text('Stay silent for this event', style: AppText.rowSub),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_rounded,
                  color: AppColors.accent, size: 24),
          ],
        ),
      ),
    );
  }

  /// A sound the current plan can't use yet: still previewable (try before you
  /// buy), but tapping the row opens the paywall, and a lock badge marks it.
  Widget _lockedRow(SoundPreset p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          _playButton(onTap: () => _previewOnly(p.asset)),
          const SizedBox(width: 16),
          Expanded(
            child: GestureDetector(
              onTap: _goPro,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: AppText.rowTitle),
                  const SizedBox(height: 2),
                  Text(p.description, style: AppText.rowSub),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _goPro,
            child: const Icon(Icons.lock_outline_rounded,
                color: AppColors.faint, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _presetRow(SoundPreset p, {required bool selected}) {
    return GestureDetector(
      onTap: () => _pick(p),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.10)
              : AppColors.cardFill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.cardBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            _playButton(),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: AppText.rowTitle),
                  const SizedBox(height: 2),
                  Text(p.description, style: AppText.rowSub),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_rounded,
                  color: AppColors.accent, size: 24),
          ],
        ),
      ),
    );
  }

  /// Functional "Upload a sound" button (Premium).
  Widget _uploadButtonRow() {
    return GestureDetector(
      onTap: _handleUpload,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            const Icon(Icons.upload_rounded,
                color: AppColors.accentBright, size: 26),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Upload a sound', style: AppText.rowTitle),
                  SizedBox(height: 2),
                  Text('An audio or video clip under 5 seconds',
                      style: AppText.rowSub),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// An uploaded clip: tap to select (preview), trailing delete.
  Widget _uploadRow(UploadedSound u) {
    final selected = _selected.contains(u.path);
    return GestureDetector(
      onTap: () => _pickId(u.path),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.10)
              : AppColors.cardFill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.cardBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            _playButton(),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(u.name, style: AppText.rowTitle),
                  const SizedBox(height: 2),
                  const Text('Your upload', style: AppText.rowSub),
                ],
              ),
            ),
            if (selected)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(Icons.check_rounded,
                    color: AppColors.accent, size: 24),
              ),
            GestureDetector(
              onTap: () => _deleteUpload(u),
              behavior: HitTestBehavior.opaque,
              child: const Icon(Icons.delete_outline_rounded,
                  color: AppColors.faint, size: 22),
            ),
          ],
        ),
      ),
    );
  }

  Widget _proActionRow(IconData icon, String title, String sub) {
    return GestureDetector(
      onTap: _goPro,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.accentBright, size: 26),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.rowTitle),
                  const SizedBox(height: 2),
                  Text(sub, style: AppText.rowSub),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footerCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Preview any sound here while the app is open.',
              style: TextStyle(
                  color: AppColors.cream,
                  fontSize: 15,
                  fontWeight: FontWeight.w600)),
          SizedBox(height: 4),
          Text('Plus and Premium unlock their libraries on their price plans, '
              'plus your own uploads and random picks.',
              style: AppText.rowSub),
        ],
      ),
    );
  }

  Widget _playButton({VoidCallback? onTap}) {
    final button = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.accent.withValues(alpha: 0.12),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
      ),
      child: const Icon(Icons.play_arrow_rounded,
          color: AppColors.accentBright, size: 24),
    );
    if (onTap == null) return button;
    return GestureDetector(onTap: onTap, child: button);
  }
}
