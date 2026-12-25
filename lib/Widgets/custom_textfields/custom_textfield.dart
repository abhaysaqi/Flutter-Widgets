import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

class CustomTextField extends StatelessWidget {
  final EdgeInsetsGeometry? contentPadding;
  final TextEditingController controller;
  final String hintText;
  final String? labelText;

  final TextInputType keyboardType;
  final TextInputAction? textInputAction;

  final ValueChanged<String>? onChanged;
  final String? errorText;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;

  final Widget? prefix;
  final Widget? suffixIcon;
  final VoidCallback? onPrefixTap;
  final VoidCallback? onSuffixTap;

  final bool readOnly;
  final bool isEnabled;
  final VoidCallback? onTap;
  final bool obscureText;
  final TextCapitalization textCapitalization;

  final int? maxLines;

  final double borderRadius;
  final BorderSide? focusedBorderSide;

  final TextStyle? hintStyle;
  final TextStyle? labelStyle;

  const CustomTextField({
    super.key,
    required this.controller,
    required this.hintText,
    this.labelText,
    this.keyboardType = TextInputType.text,
    this.textInputAction,
    this.onChanged,
    this.contentPadding,
    this.errorText,
    this.maxLength,
    this.inputFormatters,
    this.prefix,
    this.obscureText = false,
    this.suffixIcon,
    this.onPrefixTap,
    this.onSuffixTap,
    this.readOnly = false,
    this.isEnabled = true,
    this.onTap,
    this.maxLines = 1,
    this.textCapitalization = TextCapitalization.words,
    this.borderRadius = 24,
    this.focusedBorderSide,
    this.hintStyle,
    this.labelStyle,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadiusValue = BorderRadius.circular(borderRadius);

    return TextFormField(
      controller: controller,
      textCapitalization: textCapitalization,
      keyboardType: keyboardType,
      textInputAction: textInputAction ?? TextInputAction.next,
      maxLength: maxLength,
      onChanged: onChanged,
      onTap: onTap,
      obscureText: obscureText,
      readOnly: readOnly,
      enabled: isEnabled,
      maxLines: obscureText ? 1 : maxLines,
      inputFormatters: inputFormatters,
      onTapOutside: (_) {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      style: TextStyle(
        color: context.text,
        fontSize: 14,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        labelText: labelText,

        hintStyle: hintStyle ??
            TextStyle(
              color: context.hint,
              fontSize: 14,
            ),

        labelStyle: labelStyle ??
            TextStyle(
              color: context.secText,
              fontSize: 14,
            ),

        errorText: errorText,
        counterText: maxLength != null ? '' : null,

        filled: true,
        fillColor: context.textFieldBg,

        contentPadding: contentPadding ??
            const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 10,
            ),

        // Prefix
        prefixIcon: prefix == null
            ? null
            : InkWell(
                onTap: onPrefixTap,
                borderRadius: borderRadiusValue,
                child: prefix,
              ),

        prefixIconConstraints: const BoxConstraints(
          minWidth: 48,
          minHeight: 48,
        ),

        // Suffix
        suffixIcon: suffixIcon == null
            ? null
            : InkWell(
                onTap: onSuffixTap,
                borderRadius: borderRadiusValue,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: suffixIcon,
                ),
              ),

        // Borders
        border: OutlineInputBorder(
          borderRadius: borderRadiusValue,
          borderSide: BorderSide.none,
        ),

        enabledBorder: OutlineInputBorder(
          borderRadius: borderRadiusValue,
          borderSide: BorderSide(
            color: context.border,
            width: 1,
          ),
        ),

        focusedBorder: OutlineInputBorder(
          borderRadius: borderRadiusValue,
          borderSide: focusedBorderSide ??
              BorderSide(
                color: context.border,
                width: 1,
              ),
        ),

        disabledBorder: OutlineInputBorder(
          borderRadius: borderRadiusValue,
          borderSide: BorderSide(
            color: context.border,
            width: 1,
          ),
        ),

        errorBorder: OutlineInputBorder(
          borderRadius: borderRadiusValue,
          borderSide: BorderSide(
            color: context.error,
          ),
        ),

        focusedErrorBorder: OutlineInputBorder(
          borderRadius: borderRadiusValue,
          borderSide: BorderSide(
            color: context.error,
            width: 1,
          ),
        ),

        errorStyle: TextStyle(
          color: context.error,
          fontSize: 12,
        ),
      ),
    );
  }
}

