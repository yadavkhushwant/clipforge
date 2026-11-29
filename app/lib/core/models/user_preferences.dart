import 'package:freezed_annotation/freezed_annotation.dart';

part 'user_preferences.freezed.dart';
part 'user_preferences.g.dart';

@freezed
abstract class UserPreferences with _$UserPreferences {
  const factory UserPreferences({
    @Default(false) bool rightsConfirmed,
    DateTime? rightsConfirmedAt,
    @Default(false) bool creativeCommonsOnlyDefault,
    @Default('') String selectedSlmModelId,
    @Default('algorithmic') String defaultHighlightMode,
    int? defaultClipLengthSeconds,
    @Default(true) bool defaultCaptionsEnabled,
    @Default('classicBold') String defaultCaptionStyle,
    @Default('yellow') String defaultCaptionColor,
    @Default('translucent') String defaultCaptionBg,
    @Default('dark') String themeMode,
  }) = _UserPreferences;

  factory UserPreferences.fromJson(Map<String, dynamic> json) =>
      _$UserPreferencesFromJson(json);
}
