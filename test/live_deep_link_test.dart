// Router mapping for custom-scheme deep links (spotilark://live?...).
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/router/app_router.dart';

void main() {
  test('maps spotilark://live invites onto /live preserving query', () {
    expect(
      spotilarkDeepLinkRedirect(
        Uri.parse('spotilark://live?code=ABC123&host=1.2.3.4&port=8787&kind=lan'),
      ),
      '/live?code=ABC123&host=1.2.3.4&port=8787&kind=lan',
    );
    expect(
      spotilarkDeepLinkRedirect(Uri.parse('spotilark://live?code=ABC123')),
      '/live?code=ABC123',
    );
    expect(
      spotilarkDeepLinkRedirect(Uri.parse('spotilark://live')),
      '/live',
    );
  });

  test('maps spotilark join variants onto /live', () {
    expect(
      spotilarkDeepLinkRedirect(Uri.parse('spotilark://live/join?code=ABC123')),
      '/live?code=ABC123',
    );
    expect(
      spotilarkDeepLinkRedirect(Uri.parse('spotilark://join?code=ABC123')),
      '/live?code=ABC123',
    );
  });

  test('leaves normal app paths and unknown spotilark hosts safe', () {
    expect(spotilarkDeepLinkRedirect(Uri.parse('/library')), isNull);
    expect(spotilarkDeepLinkRedirect(Uri.parse('/live')), isNull);
    expect(spotilarkDeepLinkRedirect(Uri.parse('spotilark://other')), '/library');
  });
}
