import 'package:flutter/material.dart';

class DevSettingsSaveButton extends StatefulWidget {
  const DevSettingsSaveButton({super.key, required this.onSave});
  final Future<void> Function() onSave;
  @override
  State<DevSettingsSaveButton> createState() => _DevSettingsSaveButtonState();
}

class _DevSettingsSaveButtonState extends State<DevSettingsSaveButton> {
  bool _saving = false;
  Future<void> _save() async {
    setState(() => _saving = true);
    var message = 'Settings saved';
    try {
      await widget.onSave();
    } catch (_) {
      message = 'Could not save settings. Try again.';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const Key('save-devtools-settings'),
    onPressed: _saving ? null : _save,
    icon: Icon(_saving ? Icons.hourglass_top : Icons.save_outlined, size: 18),
    label: Text(_saving ? 'Saving…' : 'Save'),
  );
}
