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
  const SlmModelConfigDto._();

  const factory SlmModelConfigDto({
    @Default('') String id,
    @Default('') String name,
    @Default('') String description,
    required String version,
    required String url,
    required String sha256,
    @JsonKey(name: 'size_bytes') required int sizeBytes,
    @JsonKey(name: 'min_ram_mb') required int minRamMb,
    @JsonKey(name: 'system_prompt')
    @Default(
      'You are an expert short-form video editor. Analyze the timestamped transcript chunk and return strict JSON matching the requested schema, selecting compelling standalone highlight clips.',
    )
    String systemPrompt,
    @JsonKey(name: 'max_chars_per_chunk') @Default(2400) int maxCharsPerChunk,
  }) = _SlmModelConfigDto;

  factory SlmModelConfigDto.fromJson(Map<String, dynamic> json) =>
      _$SlmModelConfigDtoFromJson(json);

  String get effectiveId => id.trim().isNotEmpty ? id.trim() : version;

  String get displayName =>
      name.trim().isNotEmpty ? name.trim() : 'Local SLM ($version)';
}

@freezed
abstract class IngestConfigDto with _$IngestConfigDto {
  const factory IngestConfigDto({
    @JsonKey(name: 'youtube_enabled') @Default(true) bool youtubeEnabled,
    @JsonKey(name: 'remote_notice') String? remoteNotice,
    @JsonKey(name: 'preferred_clients')
    @Default(['ios', 'android_vr', 'tv', 'mweb', 'android'])
    List<String> preferredClients,
  }) = _IngestConfigDto;

  factory IngestConfigDto.fromJson(Map<String, dynamic> json) =>
      _$IngestConfigDtoFromJson(json);
}

@freezed
abstract class ModeAConfigDto with _$ModeAConfigDto {
  const factory ModeAConfigDto({
    @JsonKey(name: 'min_clip_seconds') @Default(20) int minClipSeconds,
    @JsonKey(name: 'max_clip_seconds') @Default(45) int maxClipSeconds,
    @JsonKey(name: 'max_clips') @Default(5) int maxClips,
    @JsonKey(name: 'window_step_seconds') @Default(5) int windowStepSeconds,
    @JsonKey(name: 'hook_phrases')
    @Default(<String, double>{})
    Map<String, double> hookPhrases,
    @JsonKey(name: 'trigger_words')
    @Default(<String, double>{})
    Map<String, double> triggerWords,
    @JsonKey(name: 'hook_weight') @Default(0.50) double hookWeight,
    @JsonKey(name: 'audio_weight') @Default(0.30) double audioWeight,
    @JsonKey(name: 'scene_weight') @Default(0.20) double sceneWeight,
  }) = _ModeAConfigDto;

  factory ModeAConfigDto.fromJson(Map<String, dynamic> json) =>
      _$ModeAConfigDtoFromJson(json);
}

@freezed
abstract class RenderConfigDto with _$RenderConfigDto {
  const factory RenderConfigDto({
    @JsonKey(name: 'disabled_hardware_encoders')
    @Default(<String>[])
    List<String> disabledHardwareEncoders,
    @JsonKey(name: 'prefer_gblur') @Default(false) bool preferGblur,
    @JsonKey(name: 'bitrate_720p') @Default('3500k') String bitrate720p,
    @JsonKey(name: 'bitrate_1080p') @Default('6000k') String bitrate1080p,
  }) = _RenderConfigDto;

  factory RenderConfigDto.fromJson(Map<String, dynamic> json) =>
      _$RenderConfigDtoFromJson(json);
}

@freezed
abstract class RemoteConfigDto with _$RemoteConfigDto {
  const RemoteConfigDto._();

  const factory RemoteConfigDto({
    required Map<String, TierLimitsDto> tiers,
    @JsonKey(name: 'slm_model') required SlmModelConfigDto slmModel,
    @JsonKey(name: 'slm_models')
    @Default(<SlmModelConfigDto>[])
    List<SlmModelConfigDto> slmModels,
    @JsonKey(name: 'quota_reservation_ttl_seconds')
    required int quotaReservationTtlSeconds,
    @Default(IngestConfigDto()) IngestConfigDto ingest,
    @JsonKey(name: 'mode_a') @Default(ModeAConfigDto()) ModeAConfigDto modeA,
    @Default(RenderConfigDto()) RenderConfigDto render,
  }) = _RemoteConfigDto;

  factory RemoteConfigDto.fromJson(Map<String, dynamic> json) =>
      _$RemoteConfigDtoFromJson(json);

  List<SlmModelConfigDto> get availableSlmModels =>
      slmModels.isNotEmpty ? slmModels : [slmModel];

  SlmModelConfigDto resolveSlmModel(String? selectedId) {
    final models = availableSlmModels;
    final cleanId = selectedId?.trim() ?? '';
    if (cleanId.isNotEmpty) {
      final match = models.where((m) => m.effectiveId == cleanId).firstOrNull;
      if (match != null) {
        return match;
      }
    }
    return slmModel;
  }
}
