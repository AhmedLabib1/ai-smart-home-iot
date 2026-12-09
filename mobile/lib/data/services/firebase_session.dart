import 'auth_service.dart';
import 'home_repository.dart';

enum FirebaseEnvironment { emulator, cloud }

class HomeAccessDenied implements Exception {
  const HomeAccessDenied();
}

abstract interface class FirebaseSession implements AuthService {
  ConnectedHome openHome();
  Future<void> signOut();
}
