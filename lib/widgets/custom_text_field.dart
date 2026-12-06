import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pillnote/widgets/app_ui.dart';

class CustomTextField extends StatelessWidget {
  final String label;
  final String hint;
  final bool isPassword;
  final TextInputType keyboardType;
  final TextEditingController? controller;
  final Function(String)? onSubmitted;
  final Function(String)? onChanged;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;
  final bool showSearchIcon;
  final String? errorText;
  final bool enabled;

  const CustomTextField({
    super.key,
    required this.label,
    required this.hint,
    this.isPassword = false,
    this.keyboardType = TextInputType.text,
    this.controller,
    this.onSubmitted,
    this.onChanged,
    this.autofillHints,
    this.inputFormatters,
    this.textInputAction,
    this.showSearchIcon = false,
    this.errorText,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: .start,
      children: [
        SizedBox(height: 8),
        TextField(
          controller: controller,
          enabled: enabled,
          obscureText: isPassword,
          keyboardType: keyboardType,
          onSubmitted: onSubmitted,
          onChanged: onChanged,
          autofillHints: autofillHints,
          inputFormatters: inputFormatters,
          textInputAction: textInputAction,
          autocorrect:
              keyboardType != TextInputType.emailAddress &&
              keyboardType != TextInputType.number,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            errorText: errorText,
            errorMaxLines: 3,
            hintStyle: TextStyle(color: muted, fontSize: 15),
            contentPadding: .symmetric(vertical: 15, horizontal: 0),
            suffixIcon: showSearchIcon && onSubmitted != null
                ? IconButton(
                    icon: Icon(Icons.search),
                    onPressed: () {
                      if (controller != null) {
                        onSubmitted!(controller!.text);
                      }
                    },
                  )
                : null,
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: controlBorder),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: blue, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}
