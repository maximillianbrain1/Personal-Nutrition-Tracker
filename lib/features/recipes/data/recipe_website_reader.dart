import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

class RecipeWebsiteReader {
  static const maxBytes = 4 * 1024 * 1024;
  final http.Client Function() _clientFactory;

  RecipeWebsiteReader({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;

  Future<List<RecipeImportDraft>> read(String url) async {
    final client = _clientFactory();
    try {
      return await _read(client, url).timeout(const Duration(seconds: 25));
    } finally {
      client.close();
    }
  }

  Future<List<RecipeImportDraft>> _read(http.Client client, String url) async {
    var uri = Uri.parse(url.trim());
    for (var redirects = 0; redirects <= 5; redirects++) {
      if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('Use an HTTPS recipe link');
      }
      final request = http.Request('GET', uri)..followRedirects = false;
      request.headers['Accept'] =
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8';
      request.headers['Accept-Language'] = 'en-US,en;q=0.9';
      request.headers['User-Agent'] =
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) '
          'Version/17.0 Safari/605.1.15';
      final response = await client.send(request);
      if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
        final location = response.headers['location'];
        if (location == null) throw const FormatException('Missing redirect');
        await response.stream.listen((_) {}).cancel();
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        throw const FormatException('Website unavailable');
      }
      if ((response.contentLength ?? 0) > maxBytes) {
        throw const FormatException('Page too large');
      }
      final bytes = <int>[];
      await for (final chunk in response.stream) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          throw const FormatException('Page too large');
        }
      }
      return RecipeImportDraft.fromHtml(
        utf8.decode(bytes, allowMalformed: true),
        uri.toString(),
      );
    }
    throw const FormatException('Too many redirects');
  }
}
