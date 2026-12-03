import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocabify_app/core/constants/app_constants.dart';
import 'package:vocabify_app/core/utils/helpers.dart';

void main() {
  test('AppConstants.appVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9.]+)\+',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(AppConstants.appVersion, match!.group(1));
  });

  test('formatPronunciation wraps in exactly one pair of slashes', () {
    expect(AppHelpers.formatPronunciation('ˈmiːtɪŋ'), '/ˈmiːtɪŋ/');
    expect(AppHelpers.formatPronunciation('/ˈmiːtɪŋ/'), '/ˈmiːtɪŋ/');
    expect(AppHelpers.formatPronunciation(' //x// '), '/x/');
  });
}
