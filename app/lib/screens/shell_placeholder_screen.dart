import 'package:flutter/material.dart';

// ── app/lib/screens/ ───────────────────────────────────────────────────────
//
// The home for shell screens, and this file is what brings the directory into
// existence (git does not track empty directories).
//
// ⛔ THIS IS A DELIBERATE DEPARTURE FROM SPLENDID, AND IT IS THE POINT OF
// HAVING THE DIRECTORY AT ALL. Splendid has NO screens/ directory: its
// main.dart is 3,264 of 8,483 lines (38% of the app) and holds main(),
// SudokuApp, GameScreen and its ~1,500-line State, the whole grid/painter/
// numberpad render stack, AND SelectionScreen with its option chips. Only
// ads/, auth/ and analytics/ were ever foldered. Killer does not inherit that
// monolith: every screen lands here as its own file from the start, which is
// far cheaper than splitting it later.
//
// ⚠️ This screen itself is a THROWAWAY — it exists so the skeleton has a home:
// to point at, and it is replaced by the first real screen. It renders no
// game state, reads nothing, and writes nothing.

/// Placeholder [MaterialApp.home] for the shell scaffold.
///
/// ⚠️ DELIBERATELY NOT WRAPPED IN `AppBackground`, AND THAT IS NOT THE PATTERN
/// FOR REAL SCREENS. Real screens SHOULD wrap in `AppBackground` — it is what
/// paints the wallpaper and, for an AppBar-less screen, what supplies the
/// system-bar style. This one skips it for one reason: no wallpaper jpg ships
/// in this repo yet, so `AppBackground`'s wallpaper branch would call
/// `Image.asset` on a missing asset the moment anything set
/// `appWallpaperNotifier` to a non-`none` value — including a test exercising
/// the theme-selection branch. Keeping the placeholder a plain [Scaffold] keeps
/// that failure out of a screen whose only job is to prove the skeleton builds.
class ShellPlaceholderScreen extends StatelessWidget {
  const ShellPlaceholderScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Killer Sudoku',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Shell scaffold is up.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
