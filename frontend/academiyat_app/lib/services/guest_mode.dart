/// In-memory, read-only visitor session for public catalogue exploration.
///
/// This is a presentation state only. It never creates credentials, grants API
/// permissions, or substitutes for server-side authorization.
class GuestMode {
  GuestMode._();

  static bool isEnabled = false;

  static void enter() {
    isEnabled = true;
  }

  static void leave() {
    isEnabled = false;
  }
}
