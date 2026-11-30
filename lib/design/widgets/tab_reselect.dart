import 'dart:async';

/// Broadcasts "the active tab was tapped again" so the page can scroll to
/// top. Payload is the tab index (0 = Chat, 1 = Models, 2 = Settings).
class TabReselect {
  TabReselect._();

  static final _controller = StreamController<int>.broadcast();

  static Stream<int> get stream => _controller.stream;

  static void fire(int index) => _controller.add(index);
}
