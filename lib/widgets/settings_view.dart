import 'package:flutter/material.dart';

const String eucaPlayerAppName = 'EUCA Player';
const String eucaPlayerAppVersion = '1.0.0+1';
const Color _settingsAccent = Color(0xFFB9F66A);

class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.musicFolderPath,
    required this.defaultVolume,
    required this.isLoading,
    required this.isScanning,
    required this.onChooseFolder,
    required this.onRescanLibrary,
    required this.onDefaultVolumeChanged,
    required this.onResetSettings,
  });

  final String? musicFolderPath;
  final double defaultVolume;
  final bool isLoading;
  final bool isScanning;
  final Future<void> Function() onChooseFolder;
  final Future<void> Function() onRescanLibrary;
  final Future<bool> Function(double) onDefaultVolumeChanged;
  final Future<void> Function() onResetSettings;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late double _volume = widget.defaultVolume;

  @override
  void didUpdateWidget(covariant SettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.defaultVolume != widget.defaultVolume) {
      _volume = widget.defaultVolume;
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'Settings',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
          _settingsCard(
            title: 'Music Library',
            icon: Icons.library_music_rounded,
            children: [
              const Text(
                'Music folder',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                widget.isLoading
                    ? 'Loading saved settings...'
                    : widget.musicFolderPath ?? 'No music folder selected',
                key: const ValueKey('settings-music-folder'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.isLoading || widget.isScanning
                        ? null
                        : widget.onChooseFolder,
                    icon: const Icon(Icons.folder_open, size: 17),
                    label: const Text('Choose folder'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        widget.isLoading ||
                            widget.isScanning ||
                            widget.musicFolderPath == null
                        ? null
                        : widget.onRescanLibrary,
                    icon: widget.isScanning
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 17),
                    label: Text(widget.isScanning ? 'Scanning...' : 'Rescan'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _settingsCard(
            title: 'Playback',
            icon: Icons.tune_rounded,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Default volume',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${(_volume * 100).round()}%',
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ],
              ),
              Slider(
                value: _volume,
                min: 0,
                max: 1,
                divisions: 100,
                label: '${(_volume * 100).round()}%',
                activeColor: _settingsAccent,
                onChanged: widget.isLoading
                    ? null
                    : (value) => setState(() => _volume = value),
                onChangeEnd: widget.isLoading
                    ? null
                    : (value) async {
                        final saved = await widget.onDefaultVolumeChanged(
                          value,
                        );
                        if (!saved && mounted) {
                          setState(() => _volume = widget.defaultVolume);
                        }
                      },
              ),
              const Text(
                'Applied when playback starts and saved for the next launch.',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _settingsCard(
            title: 'Appearance',
            icon: Icons.palette_outlined,
            children: const [
              Row(
                children: [
                  Icon(Icons.dark_mode_outlined, color: _settingsAccent),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Dark Aurora',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    'Current theme',
                    style: TextStyle(color: Colors.white54, fontSize: 10),
                  ),
                ],
              ),
              SizedBox(height: 8),
              Text(
                'The current dark aurora appearance is kept as the app theme.',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _settingsCard(
            title: 'Application',
            icon: Icons.info_outline_rounded,
            children: [
              _applicationInfoRow('Name', eucaPlayerAppName),
              const SizedBox(height: 9),
              _applicationInfoRow('Version', eucaPlayerAppVersion),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: widget.isLoading || widget.isScanning
                    ? null
                    : _confirmReset,
                icon: const Icon(Icons.restart_alt_rounded, size: 17),
                label: const Text('Reset settings'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFFB4AB),
                  side: BorderSide(
                    color: const Color(0xFFFFB4AB).withValues(alpha: 0.4),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _settingsCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xCC102526),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: _settingsAccent, size: 19),
              const SizedBox(width: 9),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _applicationInfoRow(String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: Colors.white60, fontSize: 11),
          ),
        ),
        Text(value, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  Future<void> _confirmReset() async {
    final shouldReset = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset settings?'),
        content: const Text(
          'This clears the saved music folder and playback defaults. '
          'Playlists and favorites will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (shouldReset == true && mounted) {
      await widget.onResetSettings();
    }
  }
}
