// ignore_for_file: invalid_annotation_target

import 'package:freezed_annotation/freezed_annotation.dart';

part 'quota_dto.freezed.dart';
part 'quota_dto.g.dart';

@freezed
abstract class QuotaReserveDto with _$QuotaReserveDto {
  const factory QuotaReserveDto({
    @JsonKey(name: 'reservation_id') required String reservationId,
    required String status,
    @JsonKey(name: 'daily_limit') required int dailyLimit,
    @JsonKey(name: 'used_count') required int usedCount,
    @JsonKey(name: 'reserved_count') required int reservedCount,
    required int remaining,
    @JsonKey(name: 'expires_at') required DateTime expiresAt,
  }) = _QuotaReserveDto;

  factory QuotaReserveDto.fromJson(Map<String, dynamic> json) =>
      _$QuotaReserveDtoFromJson(json);
}

@freezed
abstract class QuotaCommitDto with _$QuotaCommitDto {
  const factory QuotaCommitDto({
    @JsonKey(name: 'reservation_id') required String reservationId,
    required String status,
    @JsonKey(name: 'daily_limit') required int dailyLimit,
    @JsonKey(name: 'used_count') required int usedCount,
    required int remaining,
    @JsonKey(name: 'committed_at') required DateTime committedAt,
  }) = _QuotaCommitDto;

  factory QuotaCommitDto.fromJson(Map<String, dynamic> json) =>
      _$QuotaCommitDtoFromJson(json);
}

@freezed
abstract class QuotaReleaseDto with _$QuotaReleaseDto {
  const factory QuotaReleaseDto({
    @JsonKey(name: 'reservation_id') required String reservationId,
    required String status,
    @JsonKey(name: 'daily_limit') required int dailyLimit,
    @JsonKey(name: 'used_count') required int usedCount,
    @JsonKey(name: 'reserved_count') required int reservedCount,
    required int remaining,
  }) = _QuotaReleaseDto;

  factory QuotaReleaseDto.fromJson(Map<String, dynamic> json) =>
      _$QuotaReleaseDtoFromJson(json);
}

@freezed
abstract class QuotaStatusDto with _$QuotaStatusDto {
  const factory QuotaStatusDto({
    @JsonKey(name: 'daily_limit') required int dailyLimit,
    @JsonKey(name: 'used_count') required int usedCount,
    @JsonKey(name: 'reserved_count') required int reservedCount,
    required int remaining,
  }) = _QuotaStatusDto;

  factory QuotaStatusDto.fromJson(Map<String, dynamic> json) =>
      _$QuotaStatusDtoFromJson(json);
}
