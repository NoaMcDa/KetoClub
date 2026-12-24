/// Why a menu has no facts (D64), and so no verdicts under the preferences
/// a person chose.
library;

/// Every way reading a menu's facts can end with none.
///
/// Apart from `MenuAnalysisFailureReason` on purpose: when that one is not
/// Keton's the rule engine answers, and here nothing does. The menu is
/// shown with no verdicts, so each reason needs copy of its own.
enum MenuFactsFailureReason {
  /// This build has no backend, or the backend reads no facts.
  notConfigured,

  /// The backend's money for this month is spent.
  budgetSpent,

  /// The person has not allowed analysis, so nothing was sent.
  consentWithheld,

  /// The request got no answer, and the device looks offline.
  offline,

  /// The backend, or the model behind it, took too long.
  timeout,

  /// The backend does not know this menu, and a new one needs an account
  /// (architecture.md D105).
  signInRequired,

  /// The account has used the new menus everybody may open.
  tasteSpent,

  /// The account's pass has no new menu left for now.
  passSpent,

  /// This install asked for too many menus lately.
  rateLimited,

  /// The answer could not be read, or was about another menu.
  badResponse,

  /// The backend read nothing on this menu, and will not try again for a
  /// day (#765).
  nothingRead,

  /// The backend could not be reached, or does not know the route.
  backendUnreachable,

  /// The backend answered with a server error.
  unavailable,

  /// The menu is too large for the backend.
  tooLarge,

  /// The menu lists no dish.
  noDishesFound,

  /// The menu is in English, which nothing reads yet (D40).
  unsupportedLanguage,

  /// The menu is in neither Hebrew nor English.
  otherLanguage;

  /// Whether asking again can end differently.
  bool get canRetry => switch (this) {
    offline ||
    timeout ||
    rateLimited ||
    badResponse ||
    backendUnreachable ||
    unavailable => true,
    notConfigured ||
    nothingRead ||
    budgetSpent ||
    consentWithheld ||
    signInRequired ||
    tasteSpent ||
    passSpent ||
    tooLarge ||
    noDishesFound ||
    unsupportedLanguage ||
    otherLanguage => false,
  };

  /// Whether the person, not the menu or the backend, may open no new menu
  /// now. Said under keto too, though the classifier still answers it.
  bool get limitsThePerson => switch (this) {
    signInRequired || tasteSpent || passSpent => true,
    _ => false,
  };
}
