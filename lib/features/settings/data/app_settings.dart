import 'package:freezed_annotation/freezed_annotation.dart';

part 'app_settings.freezed.dart';
part 'app_settings.g.dart';

/// User-configurable application settings.
///
/// Deliberately a single object (rather than one key per setting) so that
/// adding a field later does not require migrations for the others.
@freezed
sealed class AppSettings with _$AppSettings {
  const factory AppSettings({
    /// Directory that "one-click sync" and the download button write into.
    /// `null` means "ask every time" (legacy behaviour).
    String? downloadDirectory,
  }) = _AppSettings;

  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      _$AppSettingsFromJson(json);

  /// Defaults used when nothing has been stored yet.
  static const AppSettings defaults = AppSettings();
}
