import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/pool/seen_state_store_prefs.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE DURABLE SEEN-STATE STORE — Phase 3 step 3.
//
// House test pattern, matching Splendid's puzzle_pool_test: bind first, then
// SharedPreferences.setMockInitialValues to control the stored bytes. Nothing
// is injected into the store — its async seam is `load()`, and the mock gives
// a test everything an injection seam would have.
//
// ⚠️ WHAT setMockInitialValues DOES NOT PROVE, STATED SO NO ONE READS MORE INTO
// A GREEN RUN THAN IS THERE: it does NOT prove that a real device persists this
// blob across process death. It proves the ENCODE/DECODE contract and that the
// store reads and writes through the `shared_preferences` API correctly. The
// legacy `SharedPreferences` API also caches in memory, so the "second store"
// round-trip below travels through the prefs layer rather than through platform
// storage. On-device durability is a device check, not a `flutter test` one.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A fixed instant with a non-zero millisecond component, so a round-trip that
  // silently truncates to seconds fails instead of passing by luck.
  final served = DateTime.utc(2026, 8, 3, 17, 45, 12, 345);
  const idA = '9x9-easy-s2000000000000-000000';
  const idB = '6x6-hard-s3000000000000-000007';

  group('the persistence proof', () {
    // ⭐ THE ONE TEST THAT DISTINGUISHES DURABLE FROM IN-MEMORY. Every other
    // test in this file would pass just as happily against
    // InMemorySeenStateStore.
    test('stamp -> flush -> a SECOND store sees it', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final first = await PrefsSeenStateStore.load();
      expect(first.lastServedAt(idA), isNull, reason: 'starts unseen');
      first.stamp(idA, served);
      await first.flush();

      final second = await PrefsSeenStateStore.load();
      expect(second.lastServedAt(idA), served);
      expect(second.seenCount, 1);
    });

    test('a stamp that was never flushed is not in the blob', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final first = await PrefsSeenStateStore.load();
      first.stamp(idA, served);

      // No flush, and the debounce has not elapsed — this pins the documented
      // residual (a hard kill inside the window loses the stamp) as real and
      // understood, rather than leaving it as prose no test agrees with.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsSeenStateStore.storageKey), isNull,
          reason: 'the debounced write must not have happened yet');
      expect((await PrefsSeenStateStore.load()).lastServedAt(idA), isNull);

      // The in-memory store still has it: the loss is the WRITE not having
      // happened, not the stamp having failed.
      expect(first.lastServedAt(idA), served);

      // ⚠️ DRAIN THE PENDING TIMER BEFORE LEAVING. `stamp` scheduled a real
      // 2s Timer; abandoning it live would let it fire DURING A LATER TEST and
      // write this blob into that test's prefs. The assertions above have
      // already been made, so flushing here changes nothing they proved.
      await first.flush();
    });

    test('flush writes the blob under the documented key', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final store = await PrefsSeenStateStore.load();
      store.stamp(idA, served);
      await store.flush();

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(PrefsSeenStateStore.storageKey);
      expect(raw, isNotNull, reason: 'nothing written under storageKey');
      final blob = jsonDecode(raw!) as Map<String, dynamic>;
      // Shape: { id: epochMillisUtc }.
      expect(blob[idA], served.millisecondsSinceEpoch);
    });
  });

  group('contract match with InMemorySeenStateStore', () {
    test('an unseen id reads null, and null is the sole unseen form', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final store = await PrefsSeenStateStore.load();
      expect(store.lastServedAt(idA), isNull);
      expect(store.seenCount, 0);

      // The same question against the engine's in-memory store, so the two
      // answer identically rather than merely both being "reasonable".
      final reference = InMemorySeenStateStore();
      expect(reference.lastServedAt(idA), isNull);
    });

    test('re-stamping overwrites — last write wins, unguarded', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final store = await PrefsSeenStateStore.load();
      final later = served.add(const Duration(hours: 3));
      store.stamp(idA, served);
      store.stamp(idA, later);

      expect(store.lastServedAt(idA), later);
      expect(store.seenCount, 1, reason: 're-stamp must not add an entry');

      final reference = InMemorySeenStateStore()
        ..stamp(idA, served)
        ..stamp(idA, later);
      expect(reference.lastServedAt(idA), later);

      // Drains the pending debounce timer — see the note in the never-flushed
      // test. Any test that stamps must either flush or leave a live Timer.
      await store.flush();
    });

    test('stamps are independent across ids', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final store = await PrefsSeenStateStore.load();
      final later = served.add(const Duration(days: 1));
      store.stamp(idA, served);
      store.stamp(idB, later);
      await store.flush();

      final reloaded = await PrefsSeenStateStore.load();
      expect(reloaded.lastServedAt(idA), served);
      expect(reloaded.lastServedAt(idB), later);
      expect(reloaded.seenCount, 2);
    });
  });

  group('round-trip fidelity', () {
    test('a timestamp survives to the millisecond', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final store = await PrefsSeenStateStore.load();
      store.stamp(idA, served);
      await store.flush();

      final reloaded = await PrefsSeenStateStore.load();
      final got = reloaded.lastServedAt(idA)!;
      expect(got.millisecondsSinceEpoch, served.millisecondsSinceEpoch);
      expect(got.millisecond, 345, reason: 'truncated to seconds');
    });

    test('a LOCAL-time stamp is normalised to UTC and does not shift',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      // ⛔ The store never calls DateTime.now() — the clock is the caller's, so
      // a local-time DateTime genuinely can arrive. It must come back as the
      // SAME INSTANT, in UTC.
      final local = DateTime(2026, 8, 3, 17, 45, 12, 345);
      final store = await PrefsSeenStateStore.load();
      store.stamp(idA, local);

      final inMemory = store.lastServedAt(idA)!;
      expect(inMemory.isUtc, isTrue, reason: 'toUtc() on write');
      expect(inMemory.isAtSameMomentAs(local), isTrue);

      await store.flush();
      final reloaded = (await PrefsSeenStateStore.load()).lastServedAt(idA)!;
      expect(reloaded.isUtc, isTrue);
      expect(reloaded.isAtSameMomentAs(local), isTrue,
          reason: 'the instant shifted by the zone offset');
    });
  });

  group('a bad blob must never brick startup', () {
    test('garbage under the key yields an empty store, no throw', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        PrefsSeenStateStore.storageKey: 'not json at all {{{',
      });

      final store = await PrefsSeenStateStore.load();
      expect(store.seenCount, 0);
      expect(store.lastServedAt(idA), isNull);
    });

    test('valid JSON of the wrong shape yields an empty store', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        PrefsSeenStateStore.storageKey: '["a","list","not","an","object"]',
      });

      final store = await PrefsSeenStateStore.load();
      expect(store.seenCount, 0);
    });

    test('one bad entry drops only itself, not the whole record', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        PrefsSeenStateStore.storageKey:
            jsonEncode(<String, Object>{idA: 'not-a-number', idB: 1234567890}),
      });

      final store = await PrefsSeenStateStore.load();
      expect(store.lastServedAt(idA), isNull, reason: 'bad entry dropped');
      expect(store.lastServedAt(idB),
          DateTime.fromMillisecondsSinceEpoch(1234567890, isUtc: true));
      expect(store.seenCount, 1);
    });

    test('an absent key yields an empty store, no throw', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final store = await PrefsSeenStateStore.load();
      expect(store.seenCount, 0);
      expect(store.lastServedAt(idA), isNull);
    });
  });
}
