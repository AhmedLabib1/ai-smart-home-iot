import 'package:firebase_core/firebase_core.dart';

class FirebaseCloudConfig {
  const FirebaseCloudConfig({
    required this.projectId,
    required this.appId,
    required this.apiKey,
    required this.messagingSenderId,
    required this.databaseUrl,
  });

  const FirebaseCloudConfig.fromEnvironment()
    : projectId = const String.fromEnvironment('FIREBASE_PROJECT_ID'),
      appId = const String.fromEnvironment('FIREBASE_APP_ID'),
      apiKey = const String.fromEnvironment('FIREBASE_API_KEY'),
      messagingSenderId = const String.fromEnvironment(
        'FIREBASE_MESSAGING_SENDER_ID',
      ),
      databaseUrl = const String.fromEnvironment('FIREBASE_DATABASE_URL');

  final String projectId;
  final String appId;
  final String apiKey;
  final String messagingSenderId;
  final String databaseUrl;

  FirebaseOptions options() {
    final database = Uri.tryParse(databaseUrl);
    if (projectId.startsWith('demo-') ||
        !RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(projectId) ||
        !RegExp(r'^[0-9]+$').hasMatch(messagingSenderId) ||
        !RegExp('^1:$messagingSenderId:android:[a-f0-9]+\$').hasMatch(appId) ||
        apiKey.trim().isEmpty ||
        apiKey == 'demo-key' ||
        database == null ||
        database.scheme != 'https' ||
        database.userInfo.isNotEmpty ||
        database.hasPort ||
        database.hasQuery ||
        database.hasFragment ||
        (database.path.isNotEmpty && database.path != '/') ||
        !(database.host.endsWith('.firebaseio.com') ||
            database.host.endsWith('.firebasedatabase.app'))) {
      throw const FormatException(
        'Invalid cloud Firebase Android configuration.',
      );
    }
    return FirebaseOptions(
      projectId: projectId,
      appId: appId,
      apiKey: apiKey,
      messagingSenderId: messagingSenderId,
      databaseURL: databaseUrl,
    );
  }
}
