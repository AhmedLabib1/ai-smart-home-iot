import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import '../services/firebase_session.dart';
import '../services/home_repository.dart';
import 'firebase_cloud_config.dart';
import 'firebase_home_repository.dart';

class FirebaseClient implements FirebaseSession {
  FirebaseClient._(this._auth, this._database);

  static const _host = '10.0.2.2';
  static const _databaseUrl =
      'https://demo-smart-home-default-rtdb.firebaseio.com';

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;

  static Future<FirebaseClient> connectToEmulator() async {
    final app = await Firebase.initializeApp(
      name: 'atrium-local-emulator',
      options: const FirebaseOptions(
        apiKey: 'demo-key',
        appId: '1:123456789:android:0000000000000000',
        messagingSenderId: '123456789',
        projectId: 'demo-smart-home',
        databaseURL: _databaseUrl,
      ),
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    await auth.useAuthEmulator(_host, 9099);
    final database = FirebaseDatabase.instanceFor(
      app: app,
      databaseURL: _databaseUrl,
    );
    database.useDatabaseEmulator(_host, 9000);
    return FirebaseClient._(auth, database);
  }

  static Future<FirebaseClient> connectToCloud(
    FirebaseCloudConfig config,
  ) async {
    final app = await Firebase.initializeApp(
      name: 'atrium-cloud',
      options: config.options(),
    );
    return FirebaseClient._(
      FirebaseAuth.instanceFor(app: app),
      FirebaseDatabase.instanceFor(app: app, databaseURL: config.databaseUrl),
    );
  }

  @override
  Future<String?> signIn(String email, String password) async {
    try {
      final result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = result.user;
      if (user == null) return null;
      final approval = await _database.ref('home_access/${user.uid}').get();
      if (approval.value != true) {
        await _auth.signOut();
        throw const HomeAccessDenied();
      }
      return user.email;
    } on FirebaseAuthException catch (error) {
      if (const {
        'invalid-credential',
        'invalid-email',
        'wrong-password',
        'user-not-found',
      }.contains(error.code)) {
        return null;
      }
      rethrow;
    }
  }

  @override
  ConnectedHome openHome() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Sign in before opening the home.');
    return FirebaseHomeRepository(_auth, _database, uid);
  }

  /// The authenticated user token is sent to the secure intent backend only.
  Future<String?> currentIdToken() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    return user.getIdToken();
  }

  @override
  Future<void> signOut() => _auth.signOut();
}
