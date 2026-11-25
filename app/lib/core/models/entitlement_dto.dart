// ignore_for_file: invalid_annotation_target

import 'package:freezed_annotation/freezed_annotation.dart';

import 'remote_config_dto.dart';

part 'entitlement_dto.freezed.dart';
part 'entitlement_dto.g.dart';

@freezed
abstract class EntitlementDto with _$EntitlementDto {
  const EntitlementDto._();

  const factory EntitlementDto({
    @JsonKey(name: 'user_id') required String userId,
    required String tier,
    required String status,
    required TierLimitsDto limits,
    @JsonKey(name: 'expires_at') DateTime? expiresAt,
    @JsonKey(name: 'entitlement_token') required String entitlementToken,
    @JsonKey(name: 'token_expires_at') required DateTime tokenExpiresAt,
  }) = _EntitlementDto;

  factory EntitlementDto.fromJson(Map<String, dynamic> json) =>
      _$EntitlementDtoFromJson(json);

  /// Returns true while the backend-signed short-lived entitlement token is valid.
  bool isTokenValidAt(DateTime now) => tokenExpiresAt.isAfter(now);
}
