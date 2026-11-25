import 'package:freezed_annotation/freezed_annotation.dart';

part 'health_ping.freezed.dart';
part 'health_ping.g.dart';

/// Sample freezed DTO verifying code generation in the scaffold.
@freezed
abstract class HealthPing with _$HealthPing {
  const factory HealthPing({
    required String status,
    required String service,
  }) = _HealthPing;

  factory HealthPing.fromJson(Map<String, dynamic> json) =>
      _$HealthPingFromJson(json);
}
