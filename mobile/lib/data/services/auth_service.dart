abstract interface class AuthService {
  Future<String?> signIn(String email, String password);
}
