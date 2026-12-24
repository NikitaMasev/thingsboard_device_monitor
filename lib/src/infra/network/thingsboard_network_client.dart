import 'dart:async';
import 'dart:convert';
import 'dart:io';

final class NetworkResponse {
  const NetworkResponse({
    required this.statusCode,
    required this.body,
    this.retryAfter,
  });

  final int statusCode;
  final String body;
  final Duration? retryAfter;
}

abstract interface class ThingsBoardNetworkClient {
  Future<NetworkResponse> request(Uri url, {List<int>? body});
}

final class HttpThingsBoardClient implements ThingsBoardNetworkClient {
  const HttpThingsBoardClient();

  @override
  Future<NetworkResponse> request(
    final Uri url, {
    final List<int>? body,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      return await _send(client, url, body).timeout(const Duration(seconds: 8));
    } finally {
      client.close(force: true);
    }
  }

  Future<NetworkResponse> _send(
    final HttpClient client,
    final Uri url,
    final List<int>? body,
  ) async {
    final request = await client.openUrl(body == null ? 'GET' : 'POST', url);
    // URLs and provisioning bodies contain credentials.
    request.followRedirects = false;
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(body);
    }

    final response = await request.close();
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 16384) {
        if (response.statusCode ~/ 100 != 2) {
          break;
        }
        throw const FormatException('Response too large');
      }
      bytes.addAll(chunk);
    }

    return NetworkResponse(
      statusCode: response.statusCode,
      body: response.statusCode == 200 ? utf8.decode(bytes) : '',
      retryAfter: parseRetryAfter(
        response.headers[HttpHeaders.retryAfterHeader]?.first,
      ),
    );
  }

  static Duration? parseRetryAfter(final String? header) {
    if (header == null) {
      return null;
    }
    final seconds = int.tryParse(header);
    if (seconds != null) {
      return seconds < 0 ? null : Duration(seconds: seconds.clamp(0, 86400));
    }
    try {
      final delay = HttpDate.parse(header).difference(DateTime.now());
      return delay.isNegative ? null : delay;
    } on HttpException {
      return null;
    } on FormatException {
      return null;
    }
  }
}
