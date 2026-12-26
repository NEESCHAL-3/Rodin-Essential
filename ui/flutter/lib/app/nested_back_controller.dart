class RodinNestedBackController {
  const RodinNestedBackController._();

  static Object? _owner;
  static bool Function()? _handler;
  static bool Function()? _canPreview;
  static bool get canPreview => _canPreview?.call() ?? false;

  static void attach(
    Object owner,
    bool Function() handler, {
    bool Function()? canPreview,
  }) {
    _owner = owner;
    _handler = handler;
    _canPreview = canPreview;
  }

  static void detach(Object owner) {
    if (!identical(_owner, owner)) {
      return;
    }

    _owner = null;
    _handler = null;
    _canPreview = null;
  }

  static bool handleBack() {
    final bool Function()? handler = _handler;

    if (handler == null) {
      return false;
    }

    return handler();
  }
}
