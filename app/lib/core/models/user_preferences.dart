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
  }) = _UserPreferences;

  factory UserPreferences.fromJson(Map<String, dynamic> json) =>
      _$UserPreferencesFromJson(json);
}
