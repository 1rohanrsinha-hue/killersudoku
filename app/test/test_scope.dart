/// The account scope every test passes EXPLICITLY.
///
/// ⛔ ITS WHOLE PURPOSE IS TO BE PASSED, NEVER DEFAULTED TO. `StatsStore` and
/// `SavedGameStore` are uid-scoped, and the screens that use them resolve their
/// scope through `currentUserScope()` when none is supplied — which reads
/// `FirebaseAuth.instance` and throws under `flutter_test`. A test that omits
/// the scope does not fall back to something harmless; it fails at mount, by
/// design (see `test/auth/user_scope_seam_test.dart`, which proves it).
///
/// ⚠️ SO A HELPER THAT COMPILES GREEN BY LETTING THE DEFAULT RESOLVE IS NOT A
/// PASSING TEST, IT IS AN UNEXERCISED ONE. Passing this const is what makes the
/// storage key in a test the same shape as the storage key in production.
///
/// The literal matches the port source's own test scope.
const kTestScope = 'test_uid';

/// A second, DIFFERENT scope, for the one thing a single scope cannot show:
/// that two accounts on one device do not see each other's data.
const kOtherTestScope = 'other_uid';

/// The account email every mount that renders the ACCOUNT section supplies.
///
/// ⛔ SAME RULE AS [kTestScope], SAME REASON. `SettingsScreen` resolves the
/// signed-in identity in `initState` through `AuthService`, which reads
/// `FirebaseAuth.instance` and throws under `flutter_test`. Supplying this is
/// not decoration; omitting it is a failed mount.
///
/// ⚠️ AND IT MUST BE SUPPLIED ON THE NAVIGATION-REACHED PATH TOO. A test that
/// taps the gear on `SelectionScreen` mounts `SettingsScreen` through a
/// production push, so the scope AND the email both have to thread through that
/// push. Counting only direct pumps misses it, which is exactly how A6's first
/// sweep came up short.
const kTestAccountEmail = 'player@example.com';
