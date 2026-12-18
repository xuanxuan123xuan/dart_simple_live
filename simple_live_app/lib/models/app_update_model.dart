enum AppUpdateChannel {
  stable,
  dev;

  String get label => switch (this) {
        AppUpdateChannel.stable => 'stable',
        AppUpdateChannel.dev => 'dev',
      };

  String get displayName => switch (this) {
        AppUpdateChannel.stable => '稳定版',
        AppUpdateChannel.dev => '开发版',
      };

  static AppUpdateChannel fromValue(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'dev' => AppUpdateChannel.dev,
      _ => AppUpdateChannel.stable,
    };
  }
}

class AppUpdateRelease {
  const AppUpdateRelease({
    required this.channel,
    required this.tag,
    required this.version,
    required this.buildNumber,
    required this.publishedAt,
    required this.body,
    required this.releaseUrl,
  });

  final AppUpdateChannel channel;
  final String tag;
  final String version;
  final int buildNumber;
  final DateTime? publishedAt;
  final String body;
  final String releaseUrl;

  String get channelLabel => channel.displayName;
}

class AppUpdateCatalog {
  const AppUpdateCatalog({
    required this.stable,
    required this.dev,
  });

  final AppUpdateRelease? stable;
  final AppUpdateRelease? dev;

  AppUpdateRelease? releaseForChannel(AppUpdateChannel channel) =>
      switch (channel) {
        AppUpdateChannel.stable => stable,
        AppUpdateChannel.dev => dev,
      };
}
