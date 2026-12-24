abstract final class HubApi {
  static final Uri base = Uri.parse(
    const String.fromEnvironment(
      'HUB_API_BASE_URL',
      defaultValue: 'https://mysztech.com/api/',
    ),
  );
}
