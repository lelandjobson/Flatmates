part of 'controller.dart';

extension LibraryReading on RoomBuilderController {
  String? readingIssue(String bookId, String craft) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    final economy = paper;
    if (economy == null) return 'Open the paper economy first';
    if (!economy.ownedBooks.contains(bookId)) return 'Buy this book first';
    if (!(craftBooks[bookId]?.crafts.contains(craft) ?? false) ||
        !craftDefinitions.containsKey(craft)) {
      return 'Blueprint unavailable';
    }
    if (economy.unlocked.contains(craft)) return 'Already read';
    if (economy.readingEnergy <= 0) return 'No reading energy';
    return null;
  }

  bool isReading(String book, String craft) =>
      _reading == (book: book, craft: craft);

  String? beginReading(String book, String craft) {
    final issue = readingIssue(book, craft);
    if (issue != null) return issue;
    if (_reading != null) return 'Another blueprint is being read';
    _reading = (book: book, craft: craft);
    _readingHasHistory = false;
    return null;
  }

  /// Called at bounded checkpoints and once on release. Animation is UI-local.
  /// A hold creates one undo snapshot, including its energy and learned recipe.
  double advanceReading(double seconds) {
    final session = _reading;
    if (session == null || !seconds.isFinite || seconds <= 0) return 0;
    if (readingIssue(session.book, session.craft) != null) {
      endReading();
      return 0;
    }
    final economy = paper!;
    final prior = economy.readProgress(session.craft);
    final cost = craftDefinitions[session.craft]!.readingEnergyCost;
    final amount = math.min(
      1 - prior,
      math.min(seconds / 5, cost > 0 ? economy.readingEnergy / cost : 1.0),
    );
    if (amount <= 0) return 0;
    if (!_readingHasHistory) {
      _undo.add(_worldJson());
      if (_undo.length > 100) _undo.removeAt(0);
      _redo.clear();
      _readingHasHistory = true;
    }
    final next = (prior + amount).clamp(0.0, 1.0);
    economy.readingEnergy = (economy.readingEnergy - amount * cost).clamp(
      0,
      100,
    );
    if (next >= 1 - 1e-9) {
      economy.readingProgress.remove(session.craft);
      economy.unlocked.add(session.craft);
      endReading();
    } else {
      economy.readingProgress[session.craft] = next;
      if (economy.readingEnergy <= 1e-9) {
        economy.readingEnergy = 0;
        endReading();
      }
    }
    if (!_readingNotificationPending) {
      _readingNotificationPending = true;
      scheduleMicrotask(() {
        _readingNotificationPending = false;
        if (!_readingDisposed) _craftingChanged();
      });
    }
    return amount;
  }

  void endReading() {
    _reading = null;
    _readingHasHistory = false;
  }
}
