import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Takes the focus from the text field that has it and hides the keyboard, for a field whose Enter key ends the input, such as a search. Flutter unfocuses such a field by itself; on iOS the keyboard was seen to stay up after the search was submitted, so the app also asks the system to hide it. Where the keyboard is already hidden, the request does nothing.
void hideKeyboard() {
  FocusManager.instance.primaryFocus?.unfocus();
  SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
}
