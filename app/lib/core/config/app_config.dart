/// 构建时注入服务地址，客户端不保存服务端密钥
abstract final class AppConfig {
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'local',
  );
}
