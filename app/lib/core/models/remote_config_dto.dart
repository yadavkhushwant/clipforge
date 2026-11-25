// ignore_for_file: invalid_annotation_target

import 'package:freezed_annotation/freezed_annotation.dart';

part 'remote_config_dto.freezed.dart';
part 'remote_config_dto.g.dart';

@freezed
abstract class TierLimitsDto with _$TierLimitsDto {
  const factory TierLimitsDto({
    required String tier,
    @JsonKey(name: 'daily_render_limit') required int dailyRenderLimit,
    @JsonKey(name: 'max_resolution') required int maxResolution,
    @JsonKey(name: 'slm_unlocked') required bool slmUnlocked,
  }) = _TierLimitsDto;

  factory TierLimitsDto.fromJson(Map<String, dynamic> json) =>
      _$TierLimitsDtoFromJson(json);
}

@freezed
abstract class SlmModelConfigDto with _$SlmModelConfigDto {
  const factory SlmModelConfigDto({
    required String version,
    required String url,
    required String sha256,
    @JsonKey(name: 'size_bytes') required int sizeBytes,
    @JsonKey(name: 'min_ram_mb') required int minRamMb,
  }) = _SlmModelConfigDto;

  factory SlmModelConfigDto.fromJson(Map<String, dynamic> json) =>
      _$SlmModelConfigDtoFromJson(json);
}

@freezed
abstract class RemoteConfigDto with _$RemoteConfigDto {
  const factory RemoteConfigDto({
    required Map<String, TierLimitsDto> tiers,
    @JsonKey(name: 'slm_model') required SlmModelConfigDto slmModel,
    @JsonKey(name: 'quota_reservation_ttl_seconds')
    required int quotaReservationTtlSeconds,
  }) = _RemoteConfigDto;

  factory RemoteConfigDto.fromJson(Map<String, dynamic> json) =>
      _$RemoteConfigDtoFromJson(json);
}
