import 'package:airchat/shared/layout/window_size.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Material 3 breakpoints', () {
    expect(WindowSize.forWidth(360), WindowSize.compact);
    expect(WindowSize.forWidth(599.9), WindowSize.compact);
    expect(WindowSize.forWidth(600), WindowSize.medium);
    expect(WindowSize.forWidth(839), WindowSize.medium);
    expect(WindowSize.forWidth(840), WindowSize.expanded);
    expect(WindowSize.forWidth(1199), WindowSize.expanded);
    expect(WindowSize.forWidth(1200), WindowSize.large);
    expect(WindowSize.forWidth(2560), WindowSize.large);
  });

  test('layout decisions follow the size class', () {
    expect(WindowSize.compact.usesRail, isFalse);
    expect(WindowSize.compact.showsTwoPanes, isFalse);
    expect(WindowSize.medium.usesRail, isTrue);
    expect(WindowSize.medium.showsTwoPanes, isFalse);
    expect(WindowSize.expanded.showsTwoPanes, isTrue);
    expect(WindowSize.large.showsTwoPanes, isTrue);
  });
}
