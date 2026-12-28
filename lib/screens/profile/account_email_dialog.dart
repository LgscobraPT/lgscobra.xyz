import 'package:flutter/material.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';

final _address = RegExp(r'^[^\s@]+@[^\s@.]+(\.[^\s@.]+)*\.[^\s@.]{2,}$');

/// The shape only: nothing here can tell whether anybody reads it.
bool isEmailAddress(String text) => _address.hasMatch(text);

/// An address someone can recognise as theirs, for a page others may see.
String maskEmail(String email) {
  final at = email.lastIndexOf('@');
  return at < 1 ? email : '${email.characters.first}•••${email.substring(at)}';
}

/// Asks for the email to attach to the account [user]. Null when cancelled.
Future<String?> askForAccountEmail(BuildContext context, {required String user, String? current}) => showDialog<String>(
  context: context,
  useRootNavigator: true,
  builder: (_) => _AccountEmailDialog(user: user, current: current),
);

class _AccountEmailDialog extends StatefulWidget {
  const _AccountEmailDialog({required this.user, this.current});

  final String user;
  final String? current;

  @override
  State<_AccountEmailDialog> createState() => _AccountEmailDialogState();
}

class _AccountEmailDialogState extends State<_AccountEmailDialog> {
  late final _email = TextEditingController(text: widget.current);
  final _emailFocus = FocusNode(debugLabel: 'AccountEmail:Field');
  final _saveFocus = FocusNode(debugLabel: 'AccountEmail:Save');
  bool _invalid = false;

  @override
  void dispose() {
    _email.dispose();
    _emailFocus.dispose();
    _saveFocus.dispose();
    super.dispose();
  }

  void _save() {
    final email = _email.text.trim();
    if (isEmailAddress(email)) return Navigator.of(context).pop(email);
    setState(() => _invalid = true);
    _emailFocus.requestFocus();
  }

  void _cancel() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t.profiles.accountEmail),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(t.profiles.accountEmailExplain(user: widget.user)),
            const SizedBox(height: 16),
            FocusableTextField(
              controller: _email,
              focusNode: _emailFocus,
              autofocus: true,
              autocorrect: false,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: t.profiles.emailHint,
                errorText: _invalid ? t.profiles.emailInvalid : null,
              ),
              onChanged: (_) {
                if (_invalid) setState(() => _invalid = false);
              },
              onSubmitted: (_) => _save(),
              onNavigateDown: _saveFocus.requestFocus,
            ),
          ],
        ),
      ),
      actions: [
        FocusableButton(
          useBackgroundFocus: true,
          onPressed: _cancel,
          child: TextButton(onPressed: _cancel, child: Text(t.common.cancel)),
        ),
        FocusableButton(
          focusNode: _saveFocus,
          useBackgroundFocus: true,
          onPressed: _save,
          child: FilledButton(onPressed: _save, child: Text(t.common.save)),
        ),
      ],
    );
  }
}
