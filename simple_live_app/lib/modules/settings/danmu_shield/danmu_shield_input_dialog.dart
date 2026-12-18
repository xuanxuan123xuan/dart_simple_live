import 'package:flutter/material.dart';

class DanmuShieldInputDialog extends StatefulWidget {
  const DanmuShieldInputDialog({
    super.key,
    required this.title,
    required this.hintText,
    required this.emptyMessage,
    required this.failureMessage,
    required this.onSubmit,
    this.initialValue = '',
    this.description,
    this.submitLabel = '保存',
    this.multiline = false,
  });

  final String title;
  final String hintText;
  final String emptyMessage;
  final String failureMessage;
  final Future<bool> Function(String value) onSubmit;
  final String initialValue;
  final String? description;
  final String submitLabel;
  final bool multiline;

  @override
  State<DanmuShieldInputDialog> createState() => _DanmuShieldInputDialogState();
}

class _DanmuShieldInputDialogState extends State<DanmuShieldInputDialog> {
  late final _textController = TextEditingController(text: widget.initialValue);
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_error != null) {
      setState(() => _error = null);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;

    final value = _textController.text.trim();
    if (value.isEmpty) {
      setState(() => _error = widget.emptyMessage);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final success = await widget.onSubmit(value);
      if (mounted && success && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = widget.failureMessage);
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        scrollable: true,
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.description case final description?) ...[
              Text(description),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _textController,
              autofocus: !widget.multiline,
              readOnly: _submitting,
              minLines: widget.multiline ? 4 : 1,
              maxLines: widget.multiline ? 8 : 1,
              textInputAction: widget.multiline
                  ? TextInputAction.newline
                  : TextInputAction.done,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: widget.hintText,
                errorText: _error,
                errorMaxLines: 2,
              ),
              onChanged: (_) => _clearError(),
              onSubmitted: widget.multiline ? null : (_) => _submit(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _submitting ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          if (widget.multiline)
            TextButton(
              onPressed: _submitting
                  ? null
                  : () {
                      _textController.clear();
                      _clearError();
                    },
              child: const Text('清空输入'),
            ),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: Text(widget.submitLabel),
          ),
        ],
      ),
    );
  }
}
