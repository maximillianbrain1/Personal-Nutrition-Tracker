import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/features/recipes/data/recipe_website_reader.dart';

void main() {
  const recipe =
      '<script type="application/ld+json">{"@type":"Recipe","name":"Rice","recipeIngredient":["100 g rice"]}</script>';
  test('redirect preserves final source and extracts recipe', () async {
    final urls = <Uri>[];
    final reader = RecipeWebsiteReader(
      clientFactory: () => MockClient((request) async {
        urls.add(request.url);
        if (urls.length == 1) {
          return http.Response('', 302, headers: {'location': '/final'});
        }
        return http.Response(recipe, 200);
      }),
    );
    final result = await reader.read('https://example.org/start');
    expect(urls.map((u) => u.path), ['/start', '/final']);
    expect(result.single.source, 'https://example.org/final');
    expect(result.single.name, 'Rice');
  });
  test('rejects plaintext links before making a request', () async {
    var called = false;
    final reader = RecipeWebsiteReader(
      clientFactory: () => MockClient((_) async {
        called = true;
        return http.Response(recipe, 200);
      }),
    );
    await expectLater(reader.read('http://example.org'), throwsFormatException);
    expect(called, isFalse);
  });
  test('redirect cannot downgrade HTTPS', () async {
    var calls = 0;
    final reader = RecipeWebsiteReader(
      clientFactory: () => MockClient((_) async {
        calls++;
        return http.Response(
          '',
          301,
          headers: {'location': 'http://example.org'},
        );
      }),
    );
    await expectLater(
      reader.read('https://example.org'),
      throwsFormatException,
    );
    expect(calls, 1);
  });
  test('blocked websites return recoverable extraction error', () async {
    final reader = RecipeWebsiteReader(
      clientFactory: () =>
          MockClient((_) async => http.Response('Sign in', 403)),
    );
    await expectLater(
      reader.read('https://example.org'),
      throwsFormatException,
    );
  });
  test('large pages are bounded', () async {
    final reader = RecipeWebsiteReader(
      clientFactory: () => MockClient(
        (_) async =>
            http.Response('x' * (RecipeWebsiteReader.maxBytes + 1), 200),
      ),
    );
    await expectLater(
      reader.read('https://example.org'),
      throwsFormatException,
    );
  });
}
