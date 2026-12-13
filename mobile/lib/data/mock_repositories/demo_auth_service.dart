import '../services/auth_service.dart';

class DemoAuthService implements AuthService {
  const DemoAuthService();

  static const email = 'demo@atrium.example';
  static const password = 'AtriumDemo';

  @override
  Future<String?> signIn(String email, String password) async =>
      email.toLowerCase() == DemoAuthService.email &&
          password == DemoAuthService.password
      ? DemoAuthService.email
      : null;
}
