import '../models/home_models.dart';
import '../services/home_repository.dart';

class MockPeopleRepository implements PeopleRepository {
  MockPeopleRepository() {
    reset();
  }
  final _people = <AuthorizedPerson>[];
  int _sequence = 0;

  void reset() {
    final now = DateTime.now();
    _people
      ..clear()
      ..add(
        AuthorizedPerson(
          'demo_person_01',
          'Nadia Morgan',
          PersonRole.resident,
          now.subtract(const Duration(days: 12)),
        ),
      )
      ..add(
        AuthorizedPerson(
          'demo_person_02',
          'Omar Hayes',
          PersonRole.guest,
          now.subtract(const Duration(days: 3)),
        ),
      );
  }

  @override
  Future<List<AuthorizedPerson>> listPeople() async =>
      List.unmodifiable(_people);

  @override
  Future<void> addPerson(
    String name,
    PersonRole role, {
    required bool consent,
  }) async {
    final clean = name.trim();
    if (!consent || clean.isEmpty || clean.length > 80) {
      throw const FormatException(
        'Enter a fictional name and acknowledge consent.',
      );
    }
    if (_people.any(
      (person) => person.name.toLowerCase() == clean.toLowerCase(),
    )) {
      throw const FormatException(
        'A person with that name is already enrolled.',
      );
    }
    _people.add(
      AuthorizedPerson(
        'mock_person_${++_sequence}',
        clean,
        role,
        DateTime.now(),
      ),
    );
  }

  @override
  Future<void> revokePerson(String id) async =>
      _people.removeWhere((person) => person.id == id);
}
