import 'package:flutter/material.dart';

class PlaylistNameDialog extends StatefulWidget {
  const PlaylistNameDialog({
    required this.title,
    this.initialName = '',
    super.key,
  });

  final String title;
  final String initialName;

  @override
  State<PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<PlaylistNameDialog> {
  late final TextEditingController _controller;
  String? _validationError;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_isSubmitting) {
      return;
    }

    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _validationError = 'Enter a playlist name.');
      return;
    }

    _isSubmitting = true;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          hintText: 'Playlist name',
          errorText: _validationError,
        ),
        onChanged: (value) {
          if (_validationError != null && value.trim().isNotEmpty) {
            setState(() => _validationError = null);
          }
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
