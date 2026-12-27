import 'package:flutter/material.dart';

/// Inline in the class draft, and reused by the live song editor.
class SongThemeField extends StatelessWidget {
  const SongThemeField({
    super.key,
    required this.initial,
    required this.onChanged,
    this.autofocus = false,
    this.compact = false,
  });
  final String initial;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  final bool compact;

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: initial,
    autofocus: autofocus,
    onChanged: onChanged,
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.done,
    onTapOutside: (_) => FocusScope.of(context).unfocus(),
    decoration: InputDecoration(
      isDense: true,
      labelText: compact ? 'Theme' : 'Song theme (optional)',
      hintText: 'Standing climb',
      prefixIcon: compact ? null : const Icon(Icons.flag_outlined, size: 18),
    ),
  );
}
