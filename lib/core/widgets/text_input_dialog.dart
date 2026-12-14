import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A one-field text dialog that owns its [TextEditingController].
///
/// The controller is disposed when the dialog's own element unmounts, not when
/// the `showDialog` future resolves. Resolving a route starts its exit
/// animation; disposing the controller at that moment lets the still-mounted
/// TextField rebuild against a disposed controller ("A TextEditingController
/// was used after being disposed").
Future<String?> showTextInputDialog({
  required BuildContext context,
  required String title,
  String? initialValue,
  InputDecoration? decoration,
  String confirmLabel = 'OK',
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextInputDialog(
      title: title,
      initialValue: initialValue,
      decoration: decoration ?? const InputDecoration(),
      confirmLabel: confirmLabel,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
    ),
  );
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initialValue,
    required this.decoration,
    required this.confirmLabel,
    required this.keyboardType,
    required this.inputFormatters,
  });

  final String title;
  final String? initialValue;
  final InputDecoration decoration;
  final String confirmLabel;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: widget.keyboardType,
        inputFormatters: widget.inputFormatters,
        textInputAction: TextInputAction.go,
        decoration: widget.decoration,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
