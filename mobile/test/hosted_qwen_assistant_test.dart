import 'dart:convert';

import 'package:ai_smart_home/data/services/hosted_qwen_assistant_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const backend = 'http://127.0.0.1:8080';

  test('sends only Firebase bearer token and text to the intent endpoint', () async {
    http.Request? observed;
    final client = MockClient((request) async {
      observed = request;
      return http.Response(
        jsonEncode({
          'device_id': 'lighting',
          'action': 'turn_on',
          'needs_confirmation': false,
          'executed': false,
        }),
        200,
      );
    });
    addTearDown(client.close);
    final assistant = HostedQwenAssistantService(
      baseUrl: backend,
      idTokenProvider: () async => 'firebase-test-token',
      client: client,
    );
    final response = await assistant.reply('ولع نور الصالة', null);
    expect(observed?.method, 'POST');
    expect(observed?.url.path, '/v1/assistant/interpret');
    expect(observed?.headers['authorization'], 'Bearer firebase-test-token');
    expect(jsonDecode(observed!.body), {'text': 'ولع نور الصالة'});
    expect(response, contains('Living room lighting'));
    expect(response, contains('Preview only'));
    expect(response, contains('no device command sent'));
  });

  test('door unlock is a preview and needs confirmation', () async {
    final client = MockClient((_) async => http.Response(
          jsonEncode({
            'device_id': 'door',
            'action': 'unlock',
            'needs_confirmation': true,
            'executed': false,
          }),
          200,
        ));
    addTearDown(client.close);
    final assistant = HostedQwenAssistantService(
      baseUrl: backend,
      idTokenProvider: () async => 'token',
      client: client,
    );
    final response = await assistant.reply('افتح الباب', null);
    expect(response, contains('Unlock'));
    expect(response, contains('confirmation'));
    expect(response, contains('no device command sent'));
  });

  test('rejects responses that claim device execution', () async {
    final client = MockClient((_) async => http.Response(
          jsonEncode({
            'device_id': 'door',
            'action': 'unlock',
            'executed': true,
          }),
          200,
        ));
    addTearDown(client.close);
    final assistant = HostedQwenAssistantService(
      baseUrl: backend,
      idTokenProvider: () async => 'token',
      client: client,
    );
    final response = await assistant.reply('unlock', null);
    expect(response, contains('Unexpected AI result'));
    expect(response, contains('No device command sent'));
  });

  test('clarification never claims an action was executed', () async {
    final client = MockClient((_) async => http.Response(
          jsonEncode({
            'device_id': null,
            'action': 'clarify',
            'executed': false,
          }),
          200,
        ));
    addTearDown(client.close);
    final assistant = HostedQwenAssistantService(
      baseUrl: backend,
      idTokenProvider: () async => 'token',
      client: client,
    );
    expect(await assistant.reply('شغل النور', null), contains('clarify'));
  });

  test('bad URLs never receive Firebase ID tokens', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('unreachable', 200);
    });
    addTearDown(client.close);
    final assistant = HostedQwenAssistantService(
      baseUrl: 'http://192.168.1.11:8080',
      idTokenProvider: () async {
        calls++;
        return 'token';
      },
      client: client,
    );
    expect(await assistant.reply('on', null), contains('not configured securely'));
    expect(calls, 0);
  });

  test('rejects missing Firebase login without contacting backend', () async {
    var called = false;
    final client = MockClient((_) async {
      called = true;
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final assistant = HostedQwenAssistantService(
      baseUrl: backend,
      idTokenProvider: () async => null,
      client: client,
    );
    expect(await assistant.reply('on', null), contains('Sign in to Firebase'));
    expect(called, false);
  });

  for (final status in [401, 403, 422, 429, 503]) {
    test('handles HTTP $status without leaking raw error bodies', () async {
      final client = MockClient((_) async => http.Response(
            '{"detail":"internal secret should not be shown"}',
            status,
          ));
      addTearDown(client.close);
      final assistant = HostedQwenAssistantService(
        baseUrl: backend,
        idTokenProvider: () async => 'token',
        client: client,
      );
      final reply = await assistant.reply('turn off fan', null);
      expect(reply, contains('No device command sent'));
      expect(reply, isNot(contains('internal secret')));
    });
  }
}
